import '../../../core/utils/app_result.dart';
import '../../users/domain/discovered_user.dart';
import 'chat_model.dart';
import 'message_model.dart';

/// Page of paginated older messages returned from Firestore.
final class MessagePage {
  const MessagePage({
    required this.messages,
    required this.hasMore,
    this.cursor,
  });

  final List<MessageModel> messages;
  final bool hasMore;
  final Object? cursor;
}

/// Contract for real-time 1-on-1 conversations, receipts, and unread counts.
abstract interface class ChatRepository {
  /// Ensures `chats/{chatId}` exists without overwriting an existing chat.
  Future<AppResult<ChatModel>> ensureConversation({
    required String currentUid,
    required String peerUid,
  });

  /// Watches all conversations for [currentUid], sorted by latest message.
  Stream<List<ChatModel>> watchConversations(String currentUid);

  /// Fetches a peer's public profile (`publicProfiles/{peerUid}`).
  Future<AppResult<DiscoveredUser?>> getPeerPublicProfile(String peerUid);

  /// Watches the latest [limit] messages for [chatId] in real time.
  Stream<MessagePage> watchLatestMessages({
    required String chatId,
    int limit = 25,
  });

  /// Loads older messages before [cursor] for pagination.
  Future<AppResult<MessagePage>> fetchOlderMessages({
    required String chatId,
    required Object cursor,
    int limit = 25,
  });

  /// Sends a text message with initial `sent` status and increments peer unread count.
  Future<AppResult<void>> sendTextMessage({
    required String chatId,
    required String messageId,
    required String senderId,
    required String peerUid,
    required String text,
    MessageReply? replyTo,
  });

  /// Acknowledges delivery (`sent` -> `delivered`) for incoming messages in [chatId].
  Future<AppResult<void>> acknowledgeDelivery({
    required String chatId,
    required String recipientUid,
  });

  /// Marks specific incoming [messages] as `read` and resets [recipientUid]'s unread count.
  Future<AppResult<void>> markMessagesAsRead({
    required String chatId,
    required String recipientUid,
    required List<MessageModel> messages,
  });

  /// Edits an existing text message sent by [senderId] and syncs chat preview if latest.
  Future<AppResult<void>> editMessage({
    required String chatId,
    required String messageId,
    required String senderId,
    required String newText,
    bool isLatestMessage = false,
  });

  /// Sends an attachment message (`image`, `file`, or `voice`) after the
  /// binary has been uploaded to private Supabase Storage.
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
  });

  /// Soft-deletes a message for everyone (`isDeleted: true`, `text: ''`) and syncs chat preview if latest.
  Future<AppResult<void>> deleteMessageForEveryone({
    required String chatId,
    required String messageId,
    required String senderId,
    bool isLatestMessage = false,
    bool isAttachment = false,
  });

  /// Checks whether any non-deleted message in [chatId] still references [storagePath].
  Future<AppResult<bool>> isStoragePathReferenced({
    required String chatId,
    required String storagePath,
    required String excludingMessageId,
  });

  /// Watches the per-user "Clear Chat" watermark for [uid] in [chatId].
  Stream<DateTime?> watchChatClearedAt({
    required String uid,
    required String chatId,
  });

  /// Watches message IDs hidden via "Delete for me" for [uid] in [chatId].
  Stream<Set<String>> watchHiddenMessageIds({
    required String uid,
    required String chatId,
  });

  /// Hides [messageId] only for [uid] without affecting the other participant.
  Future<AppResult<void>> deleteMessageForMe({
    required String uid,
    required String chatId,
    required String messageId,
  });

  /// Clears all messages up to now only for [uid] without affecting the other participant.
  Future<AppResult<void>> clearChatForMe({
    required String uid,
    required String chatId,
  });

  /// Watches a single chat document at `chats/{chatId}` in real time.
  Stream<ChatModel?> watchChat(String chatId);

  /// Creates a new group chat with a generated `grp_*` ID and sets [creatorUid]
  /// as the sole initial admin.
  Future<AppResult<ChatModel>> createGroup({
    required String creatorUid,
    required String groupName,
    required List<String> participantUids,
    int avatarColorValue = 0xFF0F766E,
  });

  /// Sends a text message to a group chat and increments unread counts for other members.
  Future<AppResult<void>> sendGroupTextMessage({
    required String chatId,
    required String messageId,
    required String senderId,
    required List<String> participantUids,
    required String text,
    MessageReply? replyTo,
  });

  /// Sends an attachment message to a group chat after private Supabase upload.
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
  });

  /// Updates [uid]'s own `lastReadAt` timestamp and resets `unreadCounts.{uid}` to 0.
  Future<AppResult<void>> markGroupAsRead({
    required String chatId,
    required String uid,
  });

  /// Admin-only: renames a group chat.
  Future<AppResult<void>> updateGroupName({
    required String chatId,
    required String newName,
  });

  /// Admin-only: adds one or more participants to a group chat (deduplicated).
  Future<AppResult<void>> addGroupParticipants({
    required String chatId,
    required List<String> newUids,
  });

  /// Admin-only: removes [targetUid] from a group chat (respects last-admin protection).
  Future<AppResult<void>> removeGroupParticipant({
    required String chatId,
    required String targetUid,
  });

  /// Admin-only: promotes or demotes [targetUid] (respects last-admin protection).
  Future<AppResult<void>> setGroupAdminStatus({
    required String chatId,
    required String targetUid,
    required bool isAdmin,
  });

  /// Removes the calling [uid] from a group chat (blocked if sole remaining admin).
  Future<AppResult<void>> leaveGroup({
    required String chatId,
    required String uid,
  });

  /// Updates or clears the caller's Firestore group typing indicator (`chats/{chatId}/typing/{uid}`).
  Future<void> setGroupTyping({
    required String chatId,
    required String uid,
    required bool isTyping,
  });

  /// Watches active typing user IDs and their `updatedAt` timestamps in a group chat.
  Stream<Map<String, DateTime>> watchGroupTyping(String chatId);
}
