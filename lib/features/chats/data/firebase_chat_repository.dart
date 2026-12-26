import 'package:cloud_firestore/cloud_firestore.dart';

import '../../../core/utils/app_result.dart';
import '../../../core/utils/logger.dart';
import '../../users/domain/discovered_user.dart';
import '../domain/chat_model.dart';
import '../domain/chat_repository.dart';
import '../domain/message_model.dart';
import 'firebase_chat_data_source.dart';

/// Firestore-backed implementation of [ChatRepository].
final class FirebaseChatRepository implements ChatRepository {
  FirebaseChatRepository(this._dataSource);

  final FirebaseChatDataSource _dataSource;

  @override
  Future<AppResult<ChatModel>> ensureConversation({
    required String currentUid,
    required String peerUid,
  }) async {
    try {
      final chat = await _dataSource.ensureConversation(
        currentUid: currentUid,
        peerUid: peerUid,
      );
      return AppSuccess(chat);
    } on FirebaseException catch (e, st) {
      AppLogger.error('ensureConversation failed', error: e, stackTrace: st);
      return AppError(_mapError(e));
    } catch (e, st) {
      AppLogger.error(
        'ensureConversation unexpected error',
        error: e,
        stackTrace: st,
      );
      return const AppError(
        AppFailure(message: 'Unable to open conversation. Please try again.'),
      );
    }
  }

  @override
  Stream<List<ChatModel>> watchConversations(String currentUid) {
    return _dataSource.watchConversations(currentUid);
  }

  @override
  Future<AppResult<DiscoveredUser?>> getPeerPublicProfile(String peerUid) async {
    try {
      final peer = await _dataSource.getPeerPublicProfile(peerUid);
      return AppSuccess(peer);
    } on FirebaseException catch (e, st) {
      AppLogger.error('getPeerPublicProfile failed', error: e, stackTrace: st);
      return AppError(_mapError(e));
    } catch (e, st) {
      AppLogger.error(
        'getPeerPublicProfile unexpected error',
        error: e,
        stackTrace: st,
      );
      return const AppError(
        AppFailure(message: 'Unable to load contact profile.'),
      );
    }
  }

  @override
  Stream<MessagePage> watchLatestMessages({
    required String chatId,
    int limit = 25,
  }) {
    return _dataSource.watchLatestMessages(chatId: chatId, limit: limit);
  }

  @override
  Future<AppResult<MessagePage>> fetchOlderMessages({
    required String chatId,
    required Object cursor,
    int limit = 25,
  }) async {
    try {
      if (cursor is! DocumentSnapshot<Map<String, dynamic>>) {
        return const AppError(
          AppFailure(message: 'Invalid pagination cursor.'),
        );
      }
      final page = await _dataSource.fetchOlderMessages(
        chatId: chatId,
        cursor: cursor,
        limit: limit,
      );
      return AppSuccess(page);
    } on FirebaseException catch (e, st) {
      AppLogger.error('fetchOlderMessages failed', error: e, stackTrace: st);
      return AppError(_mapError(e));
    } catch (e, st) {
      AppLogger.error(
        'fetchOlderMessages unexpected error',
        error: e,
        stackTrace: st,
      );
      return const AppError(
        AppFailure(message: 'Unable to load older messages.'),
      );
    }
  }

  @override
  Future<AppResult<void>> sendTextMessage({
    required String chatId,
    required String messageId,
    required String senderId,
    required String peerUid,
    required String text,
    MessageReply? replyTo,
  }) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty) {
      return const AppError(
        AppFailure(message: 'Message cannot be empty.'),
      );
    }
    if (trimmed.length > 4000) {
      return const AppError(
        AppFailure(message: 'Message is too long (maximum 4000 characters).'),
      );
    }

    try {
      await _dataSource.sendTextMessage(
        chatId: chatId,
        messageId: messageId,
        senderId: senderId,
        peerUid: peerUid,
        text: trimmed,
        replyTo: replyTo,
      );
      return const AppSuccess(null);
    } on FirebaseException catch (e, st) {
      AppLogger.error('sendTextMessage failed', error: e, stackTrace: st);
      return AppError(_mapError(e));
    } catch (e, st) {
      AppLogger.error(
        'sendTextMessage unexpected error',
        error: e,
        stackTrace: st,
      );
      return const AppError(
        AppFailure(message: 'Failed to send message. Tap to retry.'),
      );
    }
  }

  @override
  Future<AppResult<void>> acknowledgeDelivery({
    required String chatId,
    required String recipientUid,
  }) async {
    try {
      await _dataSource.acknowledgeDelivery(
        chatId: chatId,
        recipientUid: recipientUid,
      );
      return const AppSuccess(null);
    } on FirebaseException catch (e, st) {
      AppLogger.error('acknowledgeDelivery failed', error: e, stackTrace: st);
      return AppError(_mapError(e));
    } catch (e, st) {
      AppLogger.error(
        'acknowledgeDelivery unexpected error',
        error: e,
        stackTrace: st,
      );
      return const AppError(
        AppFailure(message: 'Unable to acknowledge delivery.'),
      );
    }
  }

  @override
  Future<AppResult<void>> markMessagesAsRead({
    required String chatId,
    required String recipientUid,
    required List<MessageModel> messages,
  }) async {
    try {
      await _dataSource.markMessagesAsRead(
        chatId: chatId,
        recipientUid: recipientUid,
        messages: messages,
      );
      return const AppSuccess(null);
    } on FirebaseException catch (e, st) {
      AppLogger.error('markMessagesAsRead failed', error: e, stackTrace: st);
      return AppError(_mapError(e));
    } catch (e, st) {
      AppLogger.error(
        'markMessagesAsRead unexpected error',
        error: e,
        stackTrace: st,
      );
      return const AppError(
        AppFailure(message: 'Unable to update read status.'),
      );
    }
  }

  @override
  Future<AppResult<void>> editMessage({
    required String chatId,
    required String messageId,
    required String senderId,
    required String newText,
    bool isLatestMessage = false,
  }) async {
    final trimmed = newText.trim();
    if (trimmed.isEmpty) {
      return const AppError(
        AppFailure(message: 'Message cannot be empty.'),
      );
    }
    if (trimmed.length > 4000) {
      return const AppError(
        AppFailure(message: 'Message is too long (maximum 4000 characters).'),
      );
    }

    try {
      await _dataSource.editMessage(
        chatId: chatId,
        messageId: messageId,
        senderId: senderId,
        newText: trimmed,
        isLatestMessage: isLatestMessage,
      );
      return const AppSuccess(null);
    } on FirebaseException catch (e, st) {
      AppLogger.error('editMessage failed', error: e, stackTrace: st);
      return AppError(_mapError(e));
    } catch (e, st) {
      AppLogger.error(
        'editMessage unexpected error',
        error: e,
        stackTrace: st,
      );
      return const AppError(
        AppFailure(message: 'Unable to edit message. Please try again.'),
      );
    }
  }

  @override
  Future<AppResult<void>> sendAttachmentMessage({
    required String chatId,
    required String messageId,
    required String senderId,
    required String peerUid,
    required String messageType,
    required String text,
    required String previewText,
    required String storagePath,
    required String fileName,
    required String mimeType,
    required int fileSize,
    int? durationMs,
    MessageReply? replyTo,
  }) async {
    try {
      await _dataSource.sendAttachmentMessage(
        chatId: chatId,
        messageId: messageId,
        senderId: senderId,
        peerUid: peerUid,
        messageType: messageType,
        text: text.trim(),
        previewText: previewText,
        storagePath: storagePath,
        fileName: fileName,
        mimeType: mimeType,
        fileSize: fileSize,
        durationMs: durationMs,
        replyTo: replyTo,
      );
      return const AppSuccess(null);
    } on FirebaseException catch (e, st) {
      AppLogger.error('sendAttachmentMessage failed', error: e, stackTrace: st);
      return AppError(_mapError(e));
    } catch (e, st) {
      AppLogger.error(
        'sendAttachmentMessage unexpected error',
        error: e,
        stackTrace: st,
      );
      return const AppError(
        AppFailure(message: 'Failed to send attachment. Tap to retry.'),
      );
    }
  }

  @override
  Future<AppResult<void>> deleteMessageForEveryone({
    required String chatId,
    required String messageId,
    required String senderId,
    bool isLatestMessage = false,
    bool isAttachment = false,
  }) async {
    try {
      await _dataSource.deleteMessageForEveryone(
        chatId: chatId,
        messageId: messageId,
        senderId: senderId,
        isLatestMessage: isLatestMessage,
        isAttachment: isAttachment,
      );
      return const AppSuccess(null);
    } on FirebaseException catch (e, st) {
      AppLogger.error(
        'deleteMessageForEveryone failed',
        error: e,
        stackTrace: st,
      );
      return AppError(_mapError(e));
    } catch (e, st) {
      AppLogger.error(
        'deleteMessageForEveryone unexpected error',
        error: e,
        stackTrace: st,
      );
      return const AppError(
        AppFailure(message: 'Unable to delete message. Please try again.'),
      );
    }
  }

  @override
  Stream<DateTime?> watchChatClearedAt({
    required String uid,
    required String chatId,
  }) {
    return _dataSource.watchChatClearedAt(uid: uid, chatId: chatId);
  }

  @override
  Stream<Set<String>> watchHiddenMessageIds({
    required String uid,
    required String chatId,
  }) {
    return _dataSource.watchHiddenMessageIds(uid: uid, chatId: chatId);
  }

  @override
  Future<AppResult<void>> deleteMessageForMe({
    required String uid,
    required String chatId,
    required String messageId,
  }) async {
    try {
      await _dataSource.deleteMessageForMe(
        uid: uid,
        chatId: chatId,
        messageId: messageId,
      );
      return const AppSuccess(null);
    } on FirebaseException catch (e, st) {
      AppLogger.error('deleteMessageForMe failed', error: e, stackTrace: st);
      return AppError(_mapError(e));
    } catch (e, st) {
      AppLogger.error(
        'deleteMessageForMe unexpected error',
        error: e,
        stackTrace: st,
      );
      return const AppError(
        AppFailure(message: 'Unable to delete message for you.'),
      );
    }
  }

  @override
  Future<AppResult<void>> clearChatForMe({
    required String uid,
    required String chatId,
  }) async {
    try {
      await _dataSource.clearChatForMe(uid: uid, chatId: chatId);
      return const AppSuccess(null);
    } on FirebaseException catch (e, st) {
      AppLogger.error('clearChatForMe failed', error: e, stackTrace: st);
      return AppError(_mapError(e));
    } catch (e, st) {
      AppLogger.error(
        'clearChatForMe unexpected error',
        error: e,
        stackTrace: st,
      );
      return const AppError(
        AppFailure(message: 'Unable to clear chat. Please try again.'),
      );
    }
  }

  @override
  Future<AppResult<bool>> isStoragePathReferenced({
    required String chatId,
    required String storagePath,
    required String excludingMessageId,
  }) async {
    try {
      final referenced = await _dataSource.isStoragePathReferenced(
        chatId: chatId,
        storagePath: storagePath,
        excludingMessageId: excludingMessageId,
      );
      return AppSuccess(referenced);
    } on FirebaseException catch (e, st) {
      AppLogger.error(
        'isStoragePathReferenced failed',
        error: e,
        stackTrace: st,
      );
      return AppError(_mapError(e));
    } catch (e, st) {
      AppLogger.error(
        'isStoragePathReferenced unexpected error',
        error: e,
        stackTrace: st,
      );
      return const AppError(
        AppFailure(message: 'Unable to verify attachment references.'),
      );
    }
  }

  // =========================================================================
  // Group Chat Operations (Phase 12)
  // =========================================================================

  @override
  Stream<ChatModel?> watchChat(String chatId) {
    return _dataSource.watchChat(chatId);
  }

  @override
  Future<AppResult<ChatModel>> createGroup({
    required String creatorUid,
    required String groupName,
    required List<String> participantUids,
    int avatarColorValue = 0xFF0F766E,
  }) async {
    final trimmedName = groupName.trim();
    if (trimmedName.isEmpty) {
      return const AppError(
        AppFailure(message: 'Please enter a group name.'),
      );
    }
    if (trimmedName.length > 80) {
      return const AppError(
        AppFailure(message: 'Group name must be 80 characters or fewer.'),
      );
    }

    final uniqueParticipants = <String>{
      creatorUid,
      ...participantUids.where((u) => u.trim().isNotEmpty),
    };
    if (uniqueParticipants.length < 2) {
      return const AppError(
        AppFailure(message: 'Select at least one other member for the group.'),
      );
    }
    if (uniqueParticipants.length > 100) {
      return const AppError(
        AppFailure(message: 'Groups can have at most 100 participants.'),
      );
    }

    try {
      final group = await _dataSource.createGroup(
        creatorUid: creatorUid,
        groupName: trimmedName,
        participantUids: uniqueParticipants.toList(),
        avatarColorValue: avatarColorValue,
      );
      return AppSuccess(group);
    } on FirebaseException catch (e, st) {
      AppLogger.error('createGroup failed', error: e, stackTrace: st);
      return AppError(_mapError(e));
    } catch (e, st) {
      AppLogger.error('createGroup unexpected error', error: e, stackTrace: st);
      return const AppError(
        AppFailure(message: 'Unable to create group. Please try again.'),
      );
    }
  }

  @override
  Future<AppResult<void>> sendGroupTextMessage({
    required String chatId,
    required String messageId,
    required String senderId,
    required List<String> participantUids,
    required String text,
    MessageReply? replyTo,
  }) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty) {
      return const AppError(
        AppFailure(message: 'Message cannot be empty.'),
      );
    }
    if (trimmed.length > 4000) {
      return const AppError(
        AppFailure(message: 'Message is too long (maximum 4000 characters).'),
      );
    }

    try {
      await _dataSource.sendGroupTextMessage(
        chatId: chatId,
        messageId: messageId,
        senderId: senderId,
        participantUids: participantUids,
        text: trimmed,
        replyTo: replyTo,
      );
      return const AppSuccess(null);
    } on FirebaseException catch (e, st) {
      AppLogger.error('sendGroupTextMessage failed', error: e, stackTrace: st);
      return AppError(_mapError(e));
    } catch (e, st) {
      AppLogger.error(
        'sendGroupTextMessage unexpected error',
        error: e,
        stackTrace: st,
      );
      return const AppError(
        AppFailure(message: 'Failed to send message. Tap to retry.'),
      );
    }
  }

  @override
  Future<AppResult<void>> sendGroupAttachmentMessage({
    required String chatId,
    required String messageId,
    required String senderId,
    required List<String> participantUids,
    required String messageType,
    required String text,
    required String previewText,
    required String storagePath,
    required String fileName,
    required String mimeType,
    required int fileSize,
    int? durationMs,
    MessageReply? replyTo,
  }) async {
    try {
      await _dataSource.sendGroupAttachmentMessage(
        chatId: chatId,
        messageId: messageId,
        senderId: senderId,
        participantUids: participantUids,
        messageType: messageType,
        text: text.trim(),
        previewText: previewText,
        storagePath: storagePath,
        fileName: fileName,
        mimeType: mimeType,
        fileSize: fileSize,
        durationMs: durationMs,
        replyTo: replyTo,
      );
      return const AppSuccess(null);
    } on FirebaseException catch (e, st) {
      AppLogger.error(
        'sendGroupAttachmentMessage failed',
        error: e,
        stackTrace: st,
      );
      return AppError(_mapError(e));
    } catch (e, st) {
      AppLogger.error(
        'sendGroupAttachmentMessage unexpected error',
        error: e,
        stackTrace: st,
      );
      return const AppError(
        AppFailure(message: 'Failed to send attachment. Tap to retry.'),
      );
    }
  }

  @override
  Future<AppResult<void>> markGroupAsRead({
    required String chatId,
    required String uid,
  }) async {
    try {
      await _dataSource.markGroupAsRead(chatId: chatId, uid: uid);
      return const AppSuccess(null);
    } on FirebaseException catch (e, st) {
      AppLogger.error('markGroupAsRead failed', error: e, stackTrace: st);
      return AppError(_mapError(e));
    } catch (e, st) {
      AppLogger.error(
        'markGroupAsRead unexpected error',
        error: e,
        stackTrace: st,
      );
      return const AppError(
        AppFailure(message: 'Unable to update read status.'),
      );
    }
  }

  @override
  Future<AppResult<void>> updateGroupName({
    required String chatId,
    required String newName,
  }) async {
    final trimmed = newName.trim();
    if (trimmed.isEmpty) {
      return const AppError(
        AppFailure(message: 'Group name cannot be empty.'),
      );
    }
    if (trimmed.length > 80) {
      return const AppError(
        AppFailure(message: 'Group name must be 80 characters or fewer.'),
      );
    }

    try {
      await _dataSource.updateGroupName(chatId: chatId, newName: trimmed);
      return const AppSuccess(null);
    } on FirebaseException catch (e, st) {
      AppLogger.error('updateGroupName failed', error: e, stackTrace: st);
      return AppError(_mapError(e));
    } catch (e, st) {
      AppLogger.error(
        'updateGroupName unexpected error',
        error: e,
        stackTrace: st,
      );
      return const AppError(
        AppFailure(message: 'Unable to update group name.'),
      );
    }
  }

  @override
  Future<AppResult<void>> addGroupParticipants({
    required String chatId,
    required List<String> newUids,
  }) async {
    final cleaned = newUids.where((u) => u.trim().isNotEmpty).toSet().toList();
    if (cleaned.isEmpty) {
      return const AppSuccess(null);
    }
    try {
      await _dataSource.addGroupParticipants(
        chatId: chatId,
        newUids: cleaned,
      );
      return const AppSuccess(null);
    } on FirebaseException catch (e, st) {
      AppLogger.error('addGroupParticipants failed', error: e, stackTrace: st);
      return AppError(_mapError(e));
    } on StateError catch (e) {
      return AppError(AppFailure(message: e.message));
    } catch (e, st) {
      AppLogger.error(
        'addGroupParticipants unexpected error',
        error: e,
        stackTrace: st,
      );
      return const AppError(
        AppFailure(message: 'Unable to add participants.'),
      );
    }
  }

  @override
  Future<AppResult<void>> removeGroupParticipant({
    required String chatId,
    required String targetUid,
  }) async {
    try {
      await _dataSource.removeGroupParticipant(
        chatId: chatId,
        targetUid: targetUid,
      );
      return const AppSuccess(null);
    } on FirebaseException catch (e, st) {
      AppLogger.error(
        'removeGroupParticipant failed',
        error: e,
        stackTrace: st,
      );
      return AppError(_mapError(e));
    } on StateError catch (e) {
      return AppError(AppFailure(message: e.message));
    } catch (e, st) {
      AppLogger.error(
        'removeGroupParticipant unexpected error',
        error: e,
        stackTrace: st,
      );
      return const AppError(
        AppFailure(message: 'Unable to remove participant.'),
      );
    }
  }

  @override
  Future<AppResult<void>> setGroupAdminStatus({
    required String chatId,
    required String targetUid,
    required bool isAdmin,
  }) async {
    try {
      await _dataSource.setGroupAdminStatus(
        chatId: chatId,
        targetUid: targetUid,
        isAdmin: isAdmin,
      );
      return const AppSuccess(null);
    } on FirebaseException catch (e, st) {
      AppLogger.error('setGroupAdminStatus failed', error: e, stackTrace: st);
      return AppError(_mapError(e));
    } on StateError catch (e) {
      return AppError(AppFailure(message: e.message));
    } catch (e, st) {
      AppLogger.error(
        'setGroupAdminStatus unexpected error',
        error: e,
        stackTrace: st,
      );
      return const AppError(
        AppFailure(message: 'Unable to update admin role.'),
      );
    }
  }

  @override
  Future<AppResult<void>> leaveGroup({
    required String chatId,
    required String uid,
  }) async {
    try {
      await _dataSource.leaveGroup(chatId: chatId, uid: uid);
      return const AppSuccess(null);
    } on FirebaseException catch (e, st) {
      AppLogger.error('leaveGroup failed', error: e, stackTrace: st);
      return AppError(_mapError(e));
    } on StateError catch (e) {
      return AppError(AppFailure(message: e.message));
    } catch (e, st) {
      AppLogger.error('leaveGroup unexpected error', error: e, stackTrace: st);
      return const AppError(
        AppFailure(message: 'Unable to leave group.'),
      );
    }
  }

  @override
  Future<void> setGroupTyping({
    required String chatId,
    required String uid,
    required bool isTyping,
  }) async {
    try {
      await _dataSource.setGroupTyping(
        chatId: chatId,
        uid: uid,
        isTyping: isTyping,
      );
    } catch (e, st) {
      AppLogger.error('setGroupTyping failed', error: e, stackTrace: st);
    }
  }

  @override
  Stream<Map<String, DateTime>> watchGroupTyping(String chatId) {
    return _dataSource.watchGroupTyping(chatId);
  }

  AppFailure _mapError(FirebaseException e) {
    final message = switch (e.code) {
      'permission-denied' =>
        'You do not have permission to access this conversation.',
      'unavailable' || 'network-request-failed' =>
        'Network error. Check your internet connection and try again.',
      _ => 'Messaging error (${e.code}). Please try again.',
    };
    return AppFailure(code: e.code, message: message, cause: e);
  }
}
