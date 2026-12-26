/// Delivery status for a chat message.
enum MessageStatus { sent, delivered, read }

/// Represents a conversation summary shown on the Home screen.
final class ChatPreview {
  const ChatPreview({
    required this.id,
    required this.peerId,
    required this.peerName,
    required this.peerUsername,
    required this.lastMessage,
    required this.timestampLabel,
    this.unreadCount = 0,
    this.isOnline = false,
    this.lastSeenLabel = 'last seen recently',
    this.avatarColorValue = 0xFF0F766E,
    this.avatarUrl,
    this.isGroup = false,
    this.participantCount = 2,
  });

  final String id;
  final String peerId;
  final String peerName;
  final String peerUsername;
  final String lastMessage;
  final String timestampLabel;
  final int unreadCount;
  final bool isOnline;
  final String lastSeenLabel;
  final int avatarColorValue;
  final String? avatarUrl;
  final bool isGroup;
  final int participantCount;
}

/// Represents a single message inside an individual chat thread.
final class ChatMessage {
  const ChatMessage({
    required this.id,
    required this.text,
    required this.timestampLabel,
    required this.isOutgoing,
    this.status = MessageStatus.read,
  });

  final String id;
  final String text;
  final String timestampLabel;
  final bool isOutgoing;
  final MessageStatus status;
}
