import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';

/// Represents a 1-on-1 or group conversation document at `chats/{chatId}`.
final class ChatModel {
  const ChatModel({
    required this.chatId,
    required this.participants,
    required this.lastMessage,
    required this.lastMessageSenderId,
    this.isGroup = false,
    this.groupName,
    this.groupImageUrl,
    this.groupAvatarColorValue = 0xFF0F766E,
    this.admins = const <String>[],
    this.createdBy,
    this.unreadCounts = const <String, int>{},
    this.lastReadAt = const <String, DateTime>{},
    this.createdAt,
    this.updatedAt,
    this.lastMessageAt,
  });

  final String chatId;
  final List<String> participants;
  final String lastMessage;
  final String lastMessageSenderId;
  final bool isGroup;
  final String? groupName;
  final String? groupImageUrl;
  final int groupAvatarColorValue;
  final List<String> admins;
  final String? createdBy;
  final Map<String, int> unreadCounts;
  final Map<String, DateTime> lastReadAt;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final DateTime? lastMessageAt;

  /// Returns the unread message count for [uid].
  int unreadCountFor(String uid) => unreadCounts[uid] ?? 0;

  /// Returns the last read watermark timestamp for [uid] (used in group chats).
  DateTime? lastReadAtFor(String uid) => lastReadAt[uid];

  /// Returns true when [uid] is an admin of this group chat.
  bool isAdmin(String uid) => isGroup && admins.contains(uid);

  /// Display title for group chats.
  String get displayGroupName {
    final trimmed = groupName?.trim() ?? '';
    return trimmed.isEmpty ? 'Group Chat' : trimmed;
  }

  /// Returns the other participant's UID in a 1-on-1 conversation.
  String peerUid(String currentUid) {
    for (final uid in participants) {
      if (uid != currentUid) return uid;
    }
    return currentUid;
  }

  /// Deterministic conversation ID from two sorted UIDs (1-on-1 only).
  static String buildDeterministicId(String uidA, String uidB) {
    final sorted = [uidA, uidB]..sort();
    return '${sorted[0]}_${sorted[1]}';
  }

  /// Generates a unique group conversation ID that does not depend on participant UIDs.
  /// Matches Firestore rule pattern `^grp_[a-zA-Z0-9]{12,48}$`.
  static String buildGroupId() {
    const chars =
        'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';
    final random = Random.secure();
    final buffer = StringBuffer('grp_');
    for (var i = 0; i < 24; i++) {
      buffer.write(chars[random.nextInt(chars.length)]);
    }
    return buffer.toString();
  }

  static List<String> sortedParticipants(String uidA, String uidB) {
    return [uidA, uidB]..sort();
  }

  factory ChatModel.fromFirestore(DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data() ?? const <String, dynamic>{};
    return ChatModel.fromMap(doc.id, data);
  }

  factory ChatModel.fromMap(String chatId, Map<String, dynamic> data) {
    final rawParticipants = data['participants'];
    final participants = rawParticipants is List
        ? rawParticipants.whereType<String>().toList()
        : const <String>[];

    final rawAdmins = data['admins'];
    final admins = rawAdmins is List
        ? rawAdmins.whereType<String>().toList()
        : const <String>[];

    final rawUnread = data['unreadCounts'];
    final unreadCounts = <String, int>{};
    if (rawUnread is Map) {
      for (final entry in rawUnread.entries) {
        final key = entry.key;
        final val = entry.value;
        if (key is String && val is num) {
          unreadCounts[key] = val.toInt();
        }
      }
    }

    final rawLastRead = data['lastReadAt'];
    final lastReadAt = <String, DateTime>{};
    if (rawLastRead is Map) {
      for (final entry in rawLastRead.entries) {
        final key = entry.key;
        final parsed = _parseTimestamp(entry.value);
        if (key is String && parsed != null) {
          lastReadAt[key] = parsed;
        }
      }
    }

    final rawColor = data['groupAvatarColorValue'];
    final avatarColor = rawColor is num ? rawColor.toInt() : 0xFF0F766E;

    return ChatModel(
      chatId: chatId,
      participants: participants,
      lastMessage: (data['lastMessage'] as String?) ?? '',
      lastMessageSenderId: (data['lastMessageSenderId'] as String?) ?? '',
      isGroup: (data['isGroup'] as bool?) ?? false,
      groupName: data['groupName'] as String?,
      groupImageUrl: data['groupImageUrl'] as String?,
      groupAvatarColorValue: avatarColor,
      admins: admins,
      createdBy: data['createdBy'] as String?,
      unreadCounts: unreadCounts,
      lastReadAt: lastReadAt,
      createdAt: _parseTimestamp(data['createdAt']),
      updatedAt: _parseTimestamp(data['updatedAt']),
      lastMessageAt: _parseTimestamp(data['lastMessageAt']),
    );
  }

  static DateTime? _parseTimestamp(Object? value) {
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    return null;
  }
}
