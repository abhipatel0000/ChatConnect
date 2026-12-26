import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/firebase_service.dart';
import '../../../core/utils/app_result.dart';
import '../../attachments/domain/attachment_models.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../users/domain/discovered_user.dart';
import '../data/firebase_chat_data_source.dart';
import '../data/firebase_chat_repository.dart';
import '../domain/chat_model.dart';
import '../domain/chat_repository.dart';
import '../domain/chat_state.dart';
import '../domain/message_model.dart';

final firebaseChatDataSourceProvider = Provider<FirebaseChatDataSource>((ref) {
  return FirebaseChatDataSource(firestore: ref.watch(firestoreProvider));
});

final chatRepositoryProvider = Provider<ChatRepository>((ref) {
  return FirebaseChatRepository(ref.watch(firebaseChatDataSourceProvider));
});

/// Tracks the currently open chat thread ID so delivery acks don't race with read acks.
class ActiveChatIdNotifier extends Notifier<String?> {
  @override
  String? build() => null;

  void setActive(String? chatId) {
    state = chatId;
  }
}

final activeChatIdProvider = NotifierProvider<ActiveChatIdNotifier, String?>(
  ActiveChatIdNotifier.new,
);

/// Watches the authenticated user's conversations, caches peer profiles,
/// exposes unread counts, and acknowledges delivery for incoming messages.
final chatListProvider = StreamProvider<List<ChatListItem>>((ref) async* {
  final initStatus = ref.watch(firebaseInitStatusProvider);
  final authState = ref.watch(authControllerProvider);
  final currentUid = authState.user?.uid;

  if (!initStatus.isInitialized ||
      !authState.isAuthenticated ||
      currentUid == null) {
    yield const [];
    return;
  }

  final repo = ref.watch(chatRepositoryProvider);
  final peerCache = <String, DiscoveredUser>{};
  final lastAckedByChat = <String, String>{};

  await for (final chats in repo.watchConversations(currentUid)) {
    final activeChatId = ref.read(activeChatIdProvider);
    final items = <ChatListItem>[];

    for (final chat in chats) {
      if (chat.isGroup) {
        final groupName = chat.displayGroupName;
        final initials = groupName
            .split(RegExp(r'\s+'))
            .where((s) => s.isNotEmpty)
            .take(2)
            .map((s) => s[0].toUpperCase())
            .join();
        final groupPeer = DiscoveredUser(
          uid: chat.chatId,
          name: groupName,
          username: '${chat.participants.length} members',
          avatarInitials: initials.isEmpty ? 'G' : initials,
          avatarColorValue: chat.groupAvatarColorValue,
        );

        String? senderName;
        if (chat.lastMessageSenderId.isNotEmpty &&
            chat.lastMessageSenderId != currentUid) {
          var sender = peerCache[chat.lastMessageSenderId];
          if (sender == null) {
            final res =
                await repo.getPeerPublicProfile(chat.lastMessageSenderId);
            if (res is AppSuccess<DiscoveredUser?> && res.data != null) {
              sender = res.data!;
              peerCache[chat.lastMessageSenderId] = sender;
            }
          }
          senderName = sender?.name;
        }

        items.add(
          ChatListItem(
            chat: chat,
            peer: groupPeer,
            unreadCountPlaceholder: chat.unreadCountFor(currentUid),
            lastMessageSenderName: senderName,
          ),
        );
        continue;
      }

      final peerUid = chat.peerUid(currentUid);
      var peer = peerCache[peerUid];
      if (peer == null) {
        final profileRes = await repo.getPeerPublicProfile(peerUid);
        if (profileRes is AppSuccess<DiscoveredUser?> &&
            profileRes.data != null) {
          peer = profileRes.data!;
          peerCache[peerUid] = peer;
        } else {
          peer = DiscoveredUser(
            uid: peerUid,
            name: 'ChatConnect User',
            username: 'user',
            avatarInitials: 'CU',
          );
        }
      }

      final unread = chat.unreadCountFor(currentUid);
      if (unread > 0 &&
          chat.lastMessageSenderId.isNotEmpty &&
          chat.lastMessageSenderId != currentUid &&
          chat.chatId != activeChatId) {
        final ackKey =
            '${chat.lastMessageAt?.millisecondsSinceEpoch ?? 0}_$unread';
        if (lastAckedByChat[chat.chatId] != ackKey) {
          lastAckedByChat[chat.chatId] = ackKey;
          // Fire-and-forget delivery acknowledgement for background/list arrival.
          repo.acknowledgeDelivery(
            chatId: chat.chatId,
            recipientUid: currentUid,
          );
        }
      }

      items.add(
        ChatListItem(
          chat: chat,
          peer: peer,
          unreadCountPlaceholder: unread,
        ),
      );
    }
    yield items;
  }
});

/// Cached public profile lookup by UID for group sender names and member lists.
final publicProfileProvider =
    FutureProvider.family<DiscoveredUser?, String>((ref, uid) async {
  if (uid.isEmpty) return null;
  final initStatus = ref.watch(firebaseInitStatusProvider);
  if (!initStatus.isInitialized) return null;
  final result =
      await ref.watch(chatRepositoryProvider).getPeerPublicProfile(uid);
  return switch (result) {
    AppSuccess<DiscoveredUser?>(:final data) => data,
    AppError<DiscoveredUser?>() => null,
  };
});

/// Real-time stream of a single chat document (`chats/{chatId}`).
final groupChatProvider =
    StreamProvider.autoDispose.family<ChatModel?, String>((ref, chatId) {
  final initStatus = ref.watch(firebaseInitStatusProvider);
  if (!initStatus.isInitialized || chatId.isEmpty) {
    return Stream<ChatModel?>.value(null);
  }
  return ref.watch(chatRepositoryProvider).watchChat(chatId);
});

/// Raw Firestore group typing map (`uid -> updatedAt`).
final _rawGroupTypingProvider = StreamProvider.autoDispose
    .family<Map<String, DateTime>, String>((ref, chatId) {
  final initStatus = ref.watch(firebaseInitStatusProvider);
  if (!initStatus.isInitialized || chatId.isEmpty) {
    return Stream<Map<String, DateTime>>.value(const <String, DateTime>{});
  }
  return ref.watch(chatRepositoryProvider).watchGroupTyping(chatId);
});

/// Returns active (non-expired, <= 6s old) typing UIDs in [chatId], excluding current user.
final groupTypingUidsProvider =
    Provider.autoDispose.family<List<String>, String>((ref, chatId) {
  final currentUid = ref.watch(authControllerProvider).user?.uid ?? '';
  final raw =
      ref.watch(_rawGroupTypingProvider(chatId)).value ?? const <String, DateTime>{};
  final cutoff = DateTime.now().subtract(const Duration(seconds: 6));
  return raw.entries
      .where((e) => e.key != currentUid && e.value.isAfter(cutoff))
      .map((e) => e.key)
      .toList();
});

/// Throttles Firestore group typing writes to avoid excessive writes per keystroke.
///
/// Writes `isTyping: true` at most once every [refreshInterval] (3s) while typing,
/// and deletes the typing doc after [inactivityDuration] (2.5s) of inactivity.
class GroupTypingDebouncer {
  GroupTypingDebouncer({
    required this._repository,
    required this.chatId,
    required this.uid,
    this.inactivityDuration = const Duration(milliseconds: 2500),
    this.refreshInterval = const Duration(seconds: 3),
  });

  final ChatRepository _repository;
  final String chatId;
  final String uid;
  final Duration inactivityDuration;
  final Duration refreshInterval;

  Timer? _inactivityTimer;
  DateTime? _lastSentAt;
  bool _isCurrentlyTyping = false;

  void onTextChanged(String text) {
    if (uid.isEmpty || chatId.isEmpty) return;

    if (text.trim().isEmpty) {
      stopTyping();
      return;
    }

    final now = DateTime.now();
    final shouldRefresh = !_isCurrentlyTyping ||
        _lastSentAt == null ||
        now.difference(_lastSentAt!) >= refreshInterval;

    if (shouldRefresh) {
      _isCurrentlyTyping = true;
      _lastSentAt = now;
      _repository.setGroupTyping(
        chatId: chatId,
        uid: uid,
        isTyping: true,
      );
    }

    _inactivityTimer?.cancel();
    _inactivityTimer = Timer(inactivityDuration, stopTyping);
  }

  void stopTyping() {
    _inactivityTimer?.cancel();
    _inactivityTimer = null;

    if (_isCurrentlyTyping) {
      _isCurrentlyTyping = false;
      _lastSentAt = null;
      _repository.setGroupTyping(
        chatId: chatId,
        uid: uid,
        isTyping: false,
      );
    }
  }

  void dispose() {
    stopTyping();
  }
}

/// Computes unread count for a group message list from the participant's `lastReadAt` timestamp.
/// Never counts the sender's own messages as unread.
int computeGroupUnreadCount({
  required List<MessageModel> messages,
  required String currentUid,
  required DateTime? lastReadAt,
}) {
  if (currentUid.isEmpty) return 0;
  var count = 0;
  for (final msg in messages) {
    if (msg.senderId == currentUid) continue;
    final createdAt = msg.createdAt;
    if (createdAt == null) continue;
    if (lastReadAt == null || createdAt.isAfter(lastReadAt)) {
      count += 1;
    }
  }
  return count;
}

/// Per-user "Clear Chat" watermark for [chatId].
final chatClearedAtProvider =
    StreamProvider.autoDispose.family<DateTime?, String>((ref, chatId) {
  final uid = ref.watch(authControllerProvider).user?.uid;
  if (uid == null || uid.isEmpty) return Stream.value(null);
  return ref
      .watch(chatRepositoryProvider)
      .watchChatClearedAt(uid: uid, chatId: chatId);
});

/// Per-user "Delete for Me" hidden message IDs for [chatId].
final chatHiddenIdsProvider =
    StreamProvider.autoDispose.family<Set<String>, String>((ref, chatId) {
  final uid = ref.watch(authControllerProvider).user?.uid;
  if (uid == null || uid.isEmpty) return Stream.value(const <String>{});
  return ref
      .watch(chatRepositoryProvider)
      .watchHiddenMessageIds(uid: uid, chatId: chatId);
});

/// Latest few messages for [chatId], only subscribed when the user has hidden
/// at least one message in that chat so the chat list preview never leaks a
/// message deleted for me.
final _chatLatestPreviewMessagesProvider = StreamProvider.autoDispose
    .family<List<MessageModel>, String>((ref, chatId) {
  return ref
      .watch(chatRepositoryProvider)
      .watchLatestMessages(chatId: chatId, limit: 15)
      .map((page) => page.messages);
});

/// Computes the per-user visible last-message preview for `ChatsScreen`.
/// Zero extra message reads when the user has not hidden/cleared messages.
final effectiveChatLastMessageProvider =
    Provider.autoDispose.family<String, ChatListItem>((ref, item) {
  final chatId = item.chat.chatId;
  final clearedAt = ref.watch(chatClearedAtProvider(chatId)).value;
  final hiddenIds =
      ref.watch(chatHiddenIdsProvider(chatId)).value ?? const <String>{};

  final lastMessageAt = item.chat.lastMessageAt ?? item.chat.updatedAt;
  final isCleared = clearedAt != null &&
      lastMessageAt != null &&
      !lastMessageAt.isAfter(clearedAt);

  if (isCleared) {
    return 'No messages yet';
  }
  if (hiddenIds.isEmpty) {
    return item.chat.lastMessage;
  }

  final recent = ref.watch(_chatLatestPreviewMessagesProvider(chatId)).value;
  if (recent == null) {
    return item.chat.lastMessage;
  }

  for (final msg in recent) {
    if (hiddenIds.contains(msg.messageId)) continue;
    if (clearedAt != null &&
        msg.createdAt != null &&
        !msg.createdAt!.isAfter(clearedAt)) {
      continue;
    }
    if (msg.isDeleted) {
      return 'This message was deleted';
    }
    if (msg.isAttachment) {
      return AttachmentUtils.previewTextFor(
        type: msg.contentType,
        fileName: msg.fileName ?? 'Attachment',
        caption: msg.text,
      );
    }
    return msg.text;
  }
  return 'No messages yet';
});
