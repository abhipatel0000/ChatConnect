import 'package:cloud_firestore/cloud_firestore.dart';

import '../../attachments/domain/attachment_models.dart';

/// Local client-side sending lifecycle for optimistic UI updates.
enum MessageDeliveryState { sending, sent, failed }

/// Persisted Firestore receipt status acknowledged by server/recipient.
enum MessageReceiptStatus {
  sent,
  delivered,
  read;

  static MessageReceiptStatus fromString(String? value) {
    return switch (value) {
      'delivered' => MessageReceiptStatus.delivered,
      'read' => MessageReceiptStatus.read,
      _ => MessageReceiptStatus.sent,
    };
  }
}

/// Snapshot metadata of a message being replied to / quoted.
///
/// Stored inline at `replyTo` on `chats/{chatId}/messages/{messageId}` so
/// quoted previews render immediately without extra document reads.
final class MessageReply {
  const MessageReply({
    required this.messageId,
    required this.senderId,
    required this.senderName,
    required this.text,
    this.messageType = 'text',
  });

  static const int maxPreviewLength = 200;

  final String messageId;
  final String senderId;
  final String senderName;
  final String text;
  final String messageType;

  MessageContentType get contentType =>
      MessageContentType.fromString(messageType);

  /// Human-readable snippet for quoted preview bars and bubbles.
  String get previewText {
    final trimmed = text.trim();
    if (trimmed.isNotEmpty) return trimmed;
    return switch (contentType) {
      MessageContentType.image => 'Photo',
      MessageContentType.file => 'Document',
      MessageContentType.voice => 'Voice message',
      MessageContentType.text => '',
    };
  }

  /// Creates a compact [MessageReply] snapshot from an existing [message].
  factory MessageReply.fromMessage({
    required MessageModel message,
    required String senderName,
  }) {
    final raw = message.text.trim();
    final fallback = raw.isNotEmpty
        ? raw
        : switch (message.contentType) {
            MessageContentType.image =>
              message.fileName?.trim().isNotEmpty == true
                  ? message.fileName!.trim()
                  : 'Photo',
            MessageContentType.file =>
              message.fileName?.trim().isNotEmpty == true
                  ? message.fileName!.trim()
                  : 'Document',
            MessageContentType.voice => 'Voice message',
            MessageContentType.text => '',
          };
    final truncated = fallback.length > maxPreviewLength
        ? '${fallback.substring(0, maxPreviewLength)}…'
        : fallback;

    return MessageReply(
      messageId: message.messageId,
      senderId: message.senderId,
      senderName: senderName.trim().isEmpty
          ? 'User'
          : (senderName.trim().length > 100
              ? senderName.trim().substring(0, 100)
              : senderName.trim()),
      text: truncated,
      messageType: message.messageType,
    );
  }

  factory MessageReply.fromMap(Map<String, dynamic> data) {
    return MessageReply(
      messageId: (data['messageId'] as String?) ?? '',
      senderId: (data['senderId'] as String?) ?? '',
      senderName: (data['senderName'] as String?) ?? '',
      text: (data['text'] as String?) ?? '',
      messageType: (data['messageType'] as String?) ?? 'text',
    );
  }

  Map<String, dynamic> toMap() {
    return <String, dynamic>{
      'messageId': messageId,
      'senderId': senderId,
      'senderName': senderName,
      'text': text,
      'messageType': messageType,
    };
  }
}

/// Represents a message document at `chats/{chatId}/messages/{messageId}`.
///
/// Supports `text`, `image`, `file`, and `voice` message types without storing
/// binary data or Base64 contents in Firestore.
final class MessageModel {
  const MessageModel({
    required this.messageId,
    required this.senderId,
    required this.text,
    this.messageType = 'text',
    this.status = MessageReceiptStatus.sent,
    this.createdAt,
    this.deliveredAt,
    this.readAt,
    this.isEdited = false,
    this.editedAt,
    this.isDeleted = false,
    this.deletedAt,
    this.replyTo,
    this.storagePath,
    this.fileName,
    this.mimeType,
    this.fileSize,
    this.durationMs,
    this.uploadStatus,
    this.localPath,
    this.deliveryState = MessageDeliveryState.sent,
    this.hasPendingWrites = false,
  });

  final String messageId;
  final String senderId;
  final String text;
  final String messageType;
  final MessageReceiptStatus status;
  final DateTime? createdAt;
  final DateTime? deliveredAt;
  final DateTime? readAt;
  final bool isEdited;
  final DateTime? editedAt;
  final bool isDeleted;
  final DateTime? deletedAt;
  final MessageReply? replyTo;

  // Phase 11 attachment metadata (null for text messages)
  final String? storagePath;
  final String? fileName;
  final String? mimeType;
  final int? fileSize;
  final int? durationMs;
  final String? uploadStatus;

  /// Local-only path for optimistic preview before upload completes.
  final String? localPath;

  final MessageDeliveryState deliveryState;
  final bool hasPendingWrites;

  MessageContentType get contentType =>
      MessageContentType.fromString(messageType);

  bool get isAttachment => contentType.isAttachment;

  bool get isAttachmentDeleted => isDeleted || uploadStatus == 'deleted';

  factory MessageModel.fromFirestore(
    DocumentSnapshot<Map<String, dynamic>> doc,
  ) {
    final data = doc.data() ?? const <String, dynamic>{};
    return MessageModel.fromMap(
      doc.id,
      data,
      hasPendingWrites: doc.metadata.hasPendingWrites,
    );
  }

  factory MessageModel.fromMap(
    String docId,
    Map<String, dynamic> data, {
    bool hasPendingWrites = false,
  }) {
    final rawReply = data['replyTo'];
    final replyTo = rawReply is Map
        ? MessageReply.fromMap(Map<String, dynamic>.from(rawReply))
        : null;

    return MessageModel(
      messageId: (data['messageId'] as String?) ?? docId,
      senderId: (data['senderId'] as String?) ?? '',
      text: (data['text'] as String?) ?? '',
      messageType: (data['messageType'] as String?) ?? 'text',
      status: MessageReceiptStatus.fromString(data['status'] as String?),
      createdAt: _parseTimestamp(data['createdAt']),
      deliveredAt: _parseTimestamp(data['deliveredAt']),
      readAt: _parseTimestamp(data['readAt']),
      isEdited: (data['isEdited'] as bool?) ?? false,
      editedAt: _parseTimestamp(data['editedAt']),
      isDeleted: (data['isDeleted'] as bool?) ?? false,
      deletedAt: _parseTimestamp(data['deletedAt']),
      replyTo: replyTo,
      storagePath: data['storagePath'] as String?,
      fileName: data['fileName'] as String?,
      mimeType: data['mimeType'] as String?,
      fileSize: (data['fileSize'] as num?)?.toInt(),
      durationMs: (data['durationMs'] as num?)?.toInt(),
      uploadStatus: data['uploadStatus'] as String?,
      deliveryState: MessageDeliveryState.sent,
      hasPendingWrites: hasPendingWrites,
    );
  }

  MessageModel copyWith({
    String? messageId,
    String? senderId,
    String? text,
    String? messageType,
    MessageReceiptStatus? status,
    DateTime? createdAt,
    DateTime? deliveredAt,
    DateTime? readAt,
    bool? isEdited,
    DateTime? editedAt,
    bool? isDeleted,
    DateTime? deletedAt,
    MessageReply? replyTo,
    String? storagePath,
    String? fileName,
    String? mimeType,
    int? fileSize,
    int? durationMs,
    String? uploadStatus,
    String? localPath,
    MessageDeliveryState? deliveryState,
    bool? hasPendingWrites,
  }) {
    return MessageModel(
      messageId: messageId ?? this.messageId,
      senderId: senderId ?? this.senderId,
      text: text ?? this.text,
      messageType: messageType ?? this.messageType,
      status: status ?? this.status,
      createdAt: createdAt ?? this.createdAt,
      deliveredAt: deliveredAt ?? this.deliveredAt,
      readAt: readAt ?? this.readAt,
      isEdited: isEdited ?? this.isEdited,
      editedAt: editedAt ?? this.editedAt,
      isDeleted: isDeleted ?? this.isDeleted,
      deletedAt: deletedAt ?? this.deletedAt,
      replyTo: replyTo ?? this.replyTo,
      storagePath: storagePath ?? this.storagePath,
      fileName: fileName ?? this.fileName,
      mimeType: mimeType ?? this.mimeType,
      fileSize: fileSize ?? this.fileSize,
      durationMs: durationMs ?? this.durationMs,
      uploadStatus: uploadStatus ?? this.uploadStatus,
      localPath: localPath ?? this.localPath,
      deliveryState: deliveryState ?? this.deliveryState,
      hasPendingWrites: hasPendingWrites ?? this.hasPendingWrites,
    );
  }

  static DateTime? _parseTimestamp(Object? value) {
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    return null;
  }
}
