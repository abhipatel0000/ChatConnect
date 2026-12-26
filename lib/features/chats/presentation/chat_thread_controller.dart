import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/app_result.dart';
import '../../attachments/data/supabase_storage_service.dart';
import '../../attachments/domain/attachment_models.dart';
import '../../attachments/presentation/attachment_transfer_controller.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../notifications/data/push_notification_service.dart';
import '../../settings/presentation/privacy_settings_provider.dart';
import '../domain/chat_repository.dart';
import '../domain/chat_state.dart';
import '../domain/message_model.dart';
import 'chat_list_controller.dart';

/// Arguments identifying a 1-on-1 or group chat thread.
final class ChatThreadArgs {
  const ChatThreadArgs({
    required this.chatId,
    required this.peerUid,
    this.isGroup = false,
  });

  final String chatId;
  final String peerUid;
  final bool isGroup;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is ChatThreadArgs &&
            other.chatId == chatId &&
            other.peerUid == peerUid &&
            other.isGroup == isGroup);
  }

  @override
  int get hashCode => Object.hash(chatId, peerUid, isGroup);
}

/// Manages real-time message streaming, older-message pagination, sending,
/// retry, and recipient read-receipt acknowledgements.
class ChatThreadController extends Notifier<ChatThreadState> {
  ChatThreadController(this.args);

  final ChatThreadArgs args;
  static const int pageSize = 25;

  StreamSubscription<MessagePage>? _messagesSub;
  StreamSubscription<DateTime?>? _clearedAtSub;
  StreamSubscription<Set<String>>? _hiddenIdsSub;
  AppLifecycleListener? _lifecycleListener;
  final Set<String> _inFlightReadIds = <String>{};
  bool _isMarkingRead = false;
  bool _didResetUnread = false;
  bool _isAppInForeground = true;
  int _localIdCounter = 0;

  @override
  ChatThreadState build() {
    final lifecycleState = WidgetsBinding.instance.lifecycleState;
    _isAppInForeground =
        lifecycleState == null || lifecycleState == AppLifecycleState.resumed;

    _lifecycleListener?.dispose();
    _lifecycleListener = AppLifecycleListener(
      onResume: () {
        _isAppInForeground = true;
        if (ref.mounted && state.liveMessages.isNotEmpty) {
          _acknowledgeReadIfNeeded(state.liveMessages);
        }
      },
      onInactive: () => _isAppInForeground = false,
      onPause: () => _isAppInForeground = false,
      onHide: () => _isAppInForeground = false,
      onDetach: () => _isAppInForeground = false,
    );

    ref.onDispose(() {
      _messagesSub?.cancel();
      _clearedAtSub?.cancel();
      _hiddenIdsSub?.cancel();
      _lifecycleListener?.dispose();
    });

    final repo = ref.watch(chatRepositoryProvider);
    final currentUid = ref.read(authControllerProvider).user?.uid ?? '';
    _messagesSub?.cancel();
    _clearedAtSub?.cancel();
    _hiddenIdsSub?.cancel();

    if (currentUid.isNotEmpty) {
      _clearedAtSub = repo
          .watchChatClearedAt(uid: currentUid, chatId: args.chatId)
          .listen((clearedAt) {
        if (!ref.mounted) return;
        state = state.copyWith(clearedAt: clearedAt);
      });
      _hiddenIdsSub = repo
          .watchHiddenMessageIds(uid: currentUid, chatId: args.chatId)
          .listen((hiddenIds) {
        if (!ref.mounted) return;
        state = state.copyWith(hiddenMessageIds: hiddenIds);
      });
    }

    _messagesSub = repo
        .watchLatestMessages(chatId: args.chatId, limit: pageSize)
        .listen(
          _onLivePage,
          onError: (Object error) {
            state = state.copyWith(
              isInitialLoading: false,
              errorMessage:
                  'Unable to load messages. Check your connection and try again.',
            );
          },
        );

    return const ChatThreadState(isInitialLoading: true);
  }

  void _onLivePage(MessagePage page) {
    final confirmedLiveIds = page.messages
        .where((m) => !m.hasPendingWrites)
        .map((m) => m.messageId)
        .toSet();
    final remainingPending = state.pendingOrFailedMessages
        .where((m) => !confirmedLiveIds.contains(m.messageId))
        .toList();

    final shouldUsePageCursor = state.olderMessages.isEmpty;

    state = state.copyWith(
      isInitialLoading: false,
      liveMessages: page.messages,
      pendingOrFailedMessages: remainingPending,
      hasMore: shouldUsePageCursor ? page.hasMore : state.hasMore,
      oldestCursor: shouldUsePageCursor ? page.cursor : state.oldestCursor,
      clearError: true,
    );

    _acknowledgeReadIfNeeded(page.messages);
  }

  Future<void> _acknowledgeReadIfNeeded(List<MessageModel> messages) async {
    if (!_isAppInForeground || _isMarkingRead || !ref.mounted) return;
    final currentUid = ref.read(authControllerProvider).user?.uid;
    if (currentUid == null || currentUid.isEmpty) return;

    if (args.isGroup) {
      final chat = ref.read(groupChatProvider(args.chatId)).value;
      final lastReadAt = chat?.lastReadAtFor(currentUid);
      final unread = computeGroupUnreadCount(
        messages: messages,
        currentUid: currentUid,
        lastReadAt: lastReadAt,
      );
      final hasBadgeUnread =
          (chat?.unreadCountFor(currentUid) ?? 0) > 0 && !_didResetUnread;
      if (unread == 0 && !hasBadgeUnread) return;

      _isMarkingRead = true;
      try {
        final result = await ref.read(chatRepositoryProvider).markGroupAsRead(
              chatId: args.chatId,
              uid: currentUid,
            );
        if (result is AppSuccess<void>) {
          _didResetUnread = true;
        }
      } finally {
        _isMarkingRead = false;
      }
      return;
    }

    if (!ref.read(privacySettingsProvider).readReceipts) {
      return;
    }

    final eligible = messages
        .where(
          (m) =>
              m.senderId != currentUid &&
              m.status != MessageReceiptStatus.read &&
              !_inFlightReadIds.contains(m.messageId),
        )
        .toList();

    final hasChatUnread = !_didResetUnread &&
        ref.read(chatListProvider).maybeWhen(
              data: (items) => items.any(
                (i) =>
                    i.chat.chatId == args.chatId &&
                    i.unreadCountPlaceholder > 0,
              ),
              orElse: () => false,
            );

    if (eligible.isEmpty && !hasChatUnread) return;

    final ids = eligible.map((m) => m.messageId).toList();
    _inFlightReadIds.addAll(ids);
    _isMarkingRead = true;

    try {
      final result = await ref.read(chatRepositoryProvider).markMessagesAsRead(
            chatId: args.chatId,
            recipientUid: currentUid,
            messages: eligible,
          );
      if (!ref.mounted) return;

      if (result is AppError<void>) {
        _inFlightReadIds.removeAll(ids);
      } else {
        _didResetUnread = true;
      }
    } finally {
      _isMarkingRead = false;
    }
  }

  Future<void> loadOlderMessages() async {
    final cursor = state.oldestCursor;
    if (state.isLoadingOlder || !state.hasMore || cursor == null) return;

    state = state.copyWith(isLoadingOlder: true, clearError: true);

    final result = await ref.read(chatRepositoryProvider).fetchOlderMessages(
          chatId: args.chatId,
          cursor: cursor,
          limit: pageSize,
        );
    if (!ref.mounted) return;

    switch (result) {
      case AppSuccess<MessagePage>(:final data):
        final existingIds = {
          ...state.liveMessages.map((m) => m.messageId),
          ...state.olderMessages.map((m) => m.messageId),
        };
        final newOlder = data.messages
            .where((m) => !existingIds.contains(m.messageId))
            .toList();
        state = state.copyWith(
          isLoadingOlder: false,
          olderMessages: [...state.olderMessages, ...newOlder],
          hasMore: data.hasMore,
          oldestCursor: data.cursor ?? cursor,
        );
        await _acknowledgeReadIfNeeded(newOlder);
      case AppError<MessagePage>(:final failure):
        state = state.copyWith(
          isLoadingOlder: false,
          errorMessage: failure.message,
        );
    }
  }

  Future<void> sendMessage(String rawText, {MessageReply? replyTo}) async {
    final text = rawText.trim();
    if (text.isEmpty) return;

    final senderId = ref.read(authControllerProvider).user?.uid;
    if (senderId == null || senderId.isEmpty) {
      state = state.copyWith(
        errorMessage: 'You must be signed in to send messages.',
      );
      return;
    }

    _localIdCounter += 1;
    final messageId =
        '${DateTime.now().microsecondsSinceEpoch}_${senderId}_$_localIdCounter';

    final pending = MessageModel(
      messageId: messageId,
      senderId: senderId,
      text: text,
      status: MessageReceiptStatus.sent,
      createdAt: DateTime.now(),
      replyTo: replyTo,
      deliveryState: MessageDeliveryState.sending,
    );

    state = state.copyWith(
      pendingOrFailedMessages: [...state.pendingOrFailedMessages, pending],
      clearError: true,
    );

    await _dispatchSend(pending);
  }

  Future<void> sendAttachment(
    PendingAttachment attachment, {
    MessageReply? replyTo,
  }) async {
    final senderId = ref.read(authControllerProvider).user?.uid;
    if (senderId == null || senderId.isEmpty) {
      state = state.copyWith(
        errorMessage: 'You must be signed in to send attachments.',
      );
      return;
    }

    final validation = AttachmentUtils.validateAttachment(
      type: attachment.type,
      fileName: attachment.fileName,
      fileSize: attachment.fileSize,
    );
    if (!validation.isValid) {
      state = state.copyWith(
        errorMessage: validation.errorMessage ?? 'Invalid attachment.',
      );
      return;
    }

    _localIdCounter += 1;
    final messageId =
        '${DateTime.now().microsecondsSinceEpoch}_${senderId}_$_localIdCounter';
    final storagePath = AttachmentUtils.buildStoragePath(
      chatId: args.chatId,
      senderId: senderId,
      messageId: messageId,
      fileName: validation.sanitizedFileName,
    );

    final pending = MessageModel(
      messageId: messageId,
      senderId: senderId,
      text: attachment.caption.trim(),
      messageType: attachment.type.firestoreValue,
      status: MessageReceiptStatus.sent,
      createdAt: DateTime.now(),
      replyTo: replyTo,
      storagePath: storagePath,
      fileName: validation.sanitizedFileName,
      mimeType: validation.mimeType,
      fileSize: attachment.fileSize,
      durationMs: attachment.durationMs,
      uploadStatus: 'uploading',
      localPath: attachment.localPath,
      deliveryState: MessageDeliveryState.sending,
    );

    state = state.copyWith(
      pendingOrFailedMessages: [...state.pendingOrFailedMessages, pending],
      clearError: true,
    );

    await _dispatchAttachmentSend(pending);
  }

  Future<void> retryMessage(MessageModel failedMessage) async {
    final updatedList = state.pendingOrFailedMessages.map((m) {
      if (m.messageId == failedMessage.messageId) {
        return m.copyWith(deliveryState: MessageDeliveryState.sending);
      }
      return m;
    }).toList();

    state = state.copyWith(
      pendingOrFailedMessages: updatedList,
      clearError: true,
    );

    if (failedMessage.isAttachment) {
      await _dispatchAttachmentSend(failedMessage);
    } else {
      await _dispatchSend(failedMessage);
    }
  }

  Future<void> _dispatchAttachmentSend(MessageModel message) async {
    final localPath = message.localPath;
    final storagePath = message.storagePath;
    final mimeType = message.mimeType;
    final fileName = message.fileName;
    final fileSize = message.fileSize;
    if (localPath == null ||
        storagePath == null ||
        mimeType == null ||
        fileName == null ||
        fileSize == null) {
      _markPendingFailed(message.messageId, 'Missing attachment metadata.');
      return;
    }

    final transferNotifier = ref.read(attachmentTransferProvider.notifier);
    final cancelToken = CancelToken();
    transferNotifier.setProgress(
      message.messageId,
      progress: 0.0,
      isActive: true,
      cancelToken: cancelToken,
      localPath: localPath,
    );

    final storageService = ref.read(supabaseStorageServiceProvider);
    final uploadResult = await storageService.uploadFile(
      chatId: args.chatId,
      messageId: message.messageId,
      messageType: message.messageType,
      fileName: fileName,
      storagePath: storagePath,
      localPath: localPath,
      mimeType: mimeType,
      fileSize: fileSize,
      cancelToken: cancelToken,
      onProgress: (progress) {
        if (!ref.mounted) return;
        transferNotifier.setProgress(
          message.messageId,
          progress: progress,
          isActive: true,
          cancelToken: cancelToken,
          localPath: localPath,
        );
      },
    );
    if (!ref.mounted) return;

    if (uploadResult is AppError<String>) {
      transferNotifier.setFailed(
        message.messageId,
        uploadResult.failure.message,
      );
      _markPendingFailed(message.messageId, uploadResult.failure.message);
      return;
    }

    final previewText = AttachmentUtils.previewTextFor(
      type: message.contentType,
      fileName: fileName,
      caption: message.text,
    );

    final commitResult = args.isGroup
        ? await ref.read(chatRepositoryProvider).sendGroupAttachmentMessage(
              chatId: args.chatId,
              messageId: message.messageId,
              senderId: message.senderId,
              participantUids:
                  ref.read(groupChatProvider(args.chatId)).value?.participants ??
                      [message.senderId],
              messageType: message.messageType,
              text: message.text,
              previewText: previewText,
              storagePath: storagePath,
              fileName: fileName,
              mimeType: mimeType,
              fileSize: fileSize,
              durationMs: message.durationMs,
              replyTo: message.replyTo,
            )
        : await ref.read(chatRepositoryProvider).sendAttachmentMessage(
              chatId: args.chatId,
              messageId: message.messageId,
              senderId: message.senderId,
              peerUid: args.peerUid,
              messageType: message.messageType,
              text: message.text,
              previewText: previewText,
              storagePath: storagePath,
              fileName: fileName,
              mimeType: mimeType,
              fileSize: fileSize,
              durationMs: message.durationMs,
              replyTo: message.replyTo,
            );
    if (!ref.mounted) return;

    if (commitResult is AppError<void>) {
      // Keep failed message retryable; HTTP 409 idempotency on retry prevents
      // duplicate uploads if the file is already in storage.
      transferNotifier.setFailed(
        message.messageId,
        commitResult.failure.message,
      );
      _markPendingFailed(message.messageId, commitResult.failure.message);
      return;
    }

    transferNotifier.setCompleted(message.messageId, localPath: localPath);
    final updatedList = state.pendingOrFailedMessages.map((m) {
      if (m.messageId == message.messageId) {
        return m.copyWith(
          deliveryState: MessageDeliveryState.sent,
          uploadStatus: 'uploaded',
        );
      }
      return m;
    }).toList();
    state = state.copyWith(pendingOrFailedMessages: updatedList);

    unawaited(
      ref.read(pushNotificationServiceProvider).sendPushNotification(
            chatId: args.chatId,
            messageId: message.messageId,
            previewText: message.text,
            messageType: message.messageType,
          ),
    );
  }

  void _markPendingFailed(String messageId, String errorMessage) {
    final updatedList = state.pendingOrFailedMessages.map((m) {
      if (m.messageId == messageId) {
        return m.copyWith(deliveryState: MessageDeliveryState.failed);
      }
      return m;
    }).toList();
    state = state.copyWith(
      pendingOrFailedMessages: updatedList,
      errorMessage: errorMessage,
    );
  }

  void cancelPendingAttachment(String messageId) {
    ref.read(attachmentTransferProvider.notifier).cancel(messageId);
  }

  Future<void> discardFailedAttachment(MessageModel message) async {
    final storagePath = message.storagePath;
    final nextPending = state.pendingOrFailedMessages
        .where((m) => m.messageId != message.messageId)
        .toList();
    state = state.copyWith(pendingOrFailedMessages: nextPending);
    ref.read(attachmentTransferProvider.notifier).clear(message.messageId);

    // Clean up orphaned object if upload had succeeded before Firestore failed.
    if (storagePath != null && storagePath.isNotEmpty) {
      await ref.read(supabaseStorageServiceProvider).deleteObject(storagePath);
    }
  }

  Future<void> _dispatchSend(MessageModel message) async {
    final result = args.isGroup
        ? await ref.read(chatRepositoryProvider).sendGroupTextMessage(
              chatId: args.chatId,
              messageId: message.messageId,
              senderId: message.senderId,
              participantUids:
                  ref.read(groupChatProvider(args.chatId)).value?.participants ??
                      [message.senderId],
              text: message.text,
              replyTo: message.replyTo,
            )
        : await ref.read(chatRepositoryProvider).sendTextMessage(
              chatId: args.chatId,
              messageId: message.messageId,
              senderId: message.senderId,
              peerUid: args.peerUid,
              text: message.text,
              replyTo: message.replyTo,
            );
    if (!ref.mounted) return;

    switch (result) {
      case AppSuccess<void>():
        final updatedList = state.pendingOrFailedMessages.map((m) {
          if (m.messageId == message.messageId) {
            return m.copyWith(deliveryState: MessageDeliveryState.sent);
          }
          return m;
        }).toList();
        state = state.copyWith(pendingOrFailedMessages: updatedList);

        unawaited(
          ref.read(pushNotificationServiceProvider).sendPushNotification(
                chatId: args.chatId,
                messageId: message.messageId,
                previewText: message.text,
                messageType: message.messageType,
              ),
        );
      case AppError<void>(:final failure):
        final updatedList = state.pendingOrFailedMessages.map((m) {
          if (m.messageId == message.messageId) {
            return m.copyWith(deliveryState: MessageDeliveryState.failed);
          }
          return m;
        }).toList();
        state = state.copyWith(
          pendingOrFailedMessages: updatedList,
          errorMessage: failure.message,
        );
    }
  }

  Future<bool> editMessage(MessageModel message, String rawNewText) async {
    final newText = rawNewText.trim();
    if (newText.isEmpty || newText == message.text || message.isDeleted) {
      return false;
    }

    final currentUid = ref.read(authControllerProvider).user?.uid;
    if (currentUid == null || currentUid != message.senderId) {
      state = state.copyWith(
        errorMessage: 'You can only edit your own messages.',
      );
      return false;
    }

    final isLatest = state.liveMessages.isNotEmpty &&
        state.liveMessages.first.messageId == message.messageId;

    final result = await ref.read(chatRepositoryProvider).editMessage(
          chatId: args.chatId,
          messageId: message.messageId,
          senderId: currentUid,
          newText: newText,
          isLatestMessage: isLatest,
        );
    if (!ref.mounted) return false;

    if (result is AppError<void>) {
      state = state.copyWith(errorMessage: result.failure.message);
      return false;
    }
    _updateOlderMessage(
      message.messageId,
      (m) => m.copyWith(text: newText, isEdited: true),
    );
    return true;
  }

  Future<bool> deleteMessageForEveryone(MessageModel message) async {
    if (message.isDeleted) return false;

    final currentUid = ref.read(authControllerProvider).user?.uid;
    if (currentUid == null || currentUid != message.senderId) {
      state = state.copyWith(
        errorMessage: 'You can only delete your own messages.',
      );
      return false;
    }

    final isLatest = state.liveMessages.isNotEmpty &&
        state.liveMessages.first.messageId == message.messageId;

    final result =
        await ref.read(chatRepositoryProvider).deleteMessageForEveryone(
              chatId: args.chatId,
              messageId: message.messageId,
              senderId: currentUid,
              isLatestMessage: isLatest,
              isAttachment: message.isAttachment,
            );
    if (!ref.mounted) return false;

    if (result is AppError<void>) {
      state = state.copyWith(errorMessage: result.failure.message);
      return false;
    }

    // Safely delete remote storage object ONLY when no other active message
    // references the same storagePath (RLS also guarantees uploader-only delete).
    final storagePath = message.storagePath;
    if (message.isAttachment &&
        storagePath != null &&
        storagePath.isNotEmpty &&
        message.senderId == currentUid) {
      final refCheck =
          await ref.read(chatRepositoryProvider).isStoragePathReferenced(
                chatId: args.chatId,
                storagePath: storagePath,
                excludingMessageId: message.messageId,
              );
      final stillReferenced = switch (refCheck) {
        AppSuccess<bool>(:final data) => data,
        AppError<bool>() => true, // Fail safe: do not delete if check failed.
      };
      if (!stillReferenced) {
        await ref
            .read(supabaseStorageServiceProvider)
            .deleteObject(storagePath);
      }
    }

    _updateOlderMessage(
      message.messageId,
      (m) => m.copyWith(
        text: '',
        isDeleted: true,
        uploadStatus: m.isAttachment ? 'deleted' : m.uploadStatus,
      ),
    );
    return true;
  }

  Future<bool> deleteMessageForMe(MessageModel message) async {
    final currentUid = ref.read(authControllerProvider).user?.uid;
    if (currentUid == null || currentUid.isEmpty) {
      state = state.copyWith(
        errorMessage: 'You must be signed in to delete messages.',
      );
      return false;
    }

    // Optimistic hide for snappy UX.
    final nextHidden = <String>{...state.hiddenMessageIds, message.messageId};
    state = state.copyWith(hiddenMessageIds: nextHidden, clearError: true);

    final result = await ref.read(chatRepositoryProvider).deleteMessageForMe(
          uid: currentUid,
          chatId: args.chatId,
          messageId: message.messageId,
        );
    if (!ref.mounted) return false;
    if (result is AppError<void>) {
      final reverted = Set<String>.from(state.hiddenMessageIds)
        ..remove(message.messageId);
      state = state.copyWith(
        hiddenMessageIds: reverted,
        errorMessage: result.failure.message,
      );
      return false;
    }
    return true;
  }

  Future<bool> clearChatForMe() async {
    final currentUid = ref.read(authControllerProvider).user?.uid;
    if (currentUid == null || currentUid.isEmpty) {
      state = state.copyWith(
        errorMessage: 'You must be signed in to clear this chat.',
      );
      return false;
    }

    final result = await ref.read(chatRepositoryProvider).clearChatForMe(
          uid: currentUid,
          chatId: args.chatId,
        );
    if (!ref.mounted) return false;
    if (result is AppError<void>) {
      state = state.copyWith(errorMessage: result.failure.message);
      return false;
    }
    return true;
  }

  void _updateOlderMessage(
    String messageId,
    MessageModel Function(MessageModel) transform,
  ) {
    if (!state.olderMessages.any((m) => m.messageId == messageId)) return;
    state = state.copyWith(
      olderMessages: state.olderMessages
          .map((m) => m.messageId == messageId ? transform(m) : m)
          .toList(),
    );
  }
}

final chatThreadControllerProvider = NotifierProvider.autoDispose.family<
    ChatThreadController, ChatThreadState, ChatThreadArgs>(
  ChatThreadController.new,
);
