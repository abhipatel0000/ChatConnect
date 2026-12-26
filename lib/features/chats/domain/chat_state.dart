import '../../users/domain/discovered_user.dart';
import 'chat_model.dart';
import 'message_model.dart';

/// Conversation item hydrated with peer profile (1-on-1) or group metadata.
final class ChatListItem {
  const ChatListItem({
    required this.chat,
    required this.peer,
    this.unreadCountPlaceholder = 0,
    this.lastMessageSenderName,
  });

  final ChatModel chat;
  final DiscoveredUser peer;
  final int unreadCountPlaceholder;
  final String? lastMessageSenderName;

  bool get isGroup => chat.isGroup;
}

/// Immutable state for an active 1-on-1 chat thread.
final class ChatThreadState {
  const ChatThreadState({
    this.isInitialLoading = true,
    this.isLoadingOlder = false,
    this.hasMore = false,
    this.oldestCursor,
    this.liveMessages = const [],
    this.olderMessages = const [],
    this.pendingOrFailedMessages = const [],
    this.hiddenMessageIds = const <String>{},
    this.clearedAt,
    this.errorMessage,
  });

  final bool isInitialLoading;
  final bool isLoadingOlder;
  final bool hasMore;
  final Object? oldestCursor;
  final List<MessageModel> liveMessages;
  final List<MessageModel> olderMessages;
  final List<MessageModel> pendingOrFailedMessages;
  final Set<String> hiddenMessageIds;
  final DateTime? clearedAt;
  final String? errorMessage;

  /// Combined, deduplicated, per-user visible messages sorted chronologically (oldest -> newest).
  List<MessageModel> get orderedMessages {
    final byId = <String, MessageModel>{};
    for (final msg in olderMessages) {
      byId[msg.messageId] = msg;
    }
    for (final msg in liveMessages) {
      byId[msg.messageId] = msg;
    }
    for (final msg in pendingOrFailedMessages) {
      byId.putIfAbsent(msg.messageId, () => msg);
    }

    final list = byId.values.where((m) {
      if (hiddenMessageIds.contains(m.messageId)) return false;
      if (clearedAt != null &&
          m.createdAt != null &&
          !m.createdAt!.isAfter(clearedAt!)) {
        return false;
      }
      return true;
    }).toList();
    list.sort((a, b) {
      final aTime = a.createdAt;
      final bTime = b.createdAt;
      if (aTime == null && bTime == null) return 0;
      if (aTime == null) return 1;
      if (bTime == null) return -1;
      return aTime.compareTo(bTime);
    });
    return list;
  }

  ChatThreadState copyWith({
    bool? isInitialLoading,
    bool? isLoadingOlder,
    bool? hasMore,
    Object? oldestCursor,
    bool clearCursor = false,
    List<MessageModel>? liveMessages,
    List<MessageModel>? olderMessages,
    List<MessageModel>? pendingOrFailedMessages,
    Set<String>? hiddenMessageIds,
    DateTime? clearedAt,
    String? errorMessage,
    bool clearError = false,
  }) {
    return ChatThreadState(
      isInitialLoading: isInitialLoading ?? this.isInitialLoading,
      isLoadingOlder: isLoadingOlder ?? this.isLoadingOlder,
      hasMore: hasMore ?? this.hasMore,
      oldestCursor: clearCursor ? null : (oldestCursor ?? this.oldestCursor),
      liveMessages: liveMessages ?? this.liveMessages,
      olderMessages: olderMessages ?? this.olderMessages,
      pendingOrFailedMessages:
          pendingOrFailedMessages ?? this.pendingOrFailedMessages,
      hiddenMessageIds: hiddenMessageIds ?? this.hiddenMessageIds,
      clearedAt: clearedAt ?? this.clearedAt,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}
