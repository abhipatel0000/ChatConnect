import 'package:cloud_firestore/cloud_firestore.dart';

import '../../users/domain/discovered_user.dart';
import '../domain/chat_model.dart';
import '../domain/chat_repository.dart';
import '../domain/message_model.dart';

/// Firestore data source for `chats/{chatId}` and `chats/{chatId}/messages/{messageId}`.
class FirebaseChatDataSource {
  FirebaseChatDataSource({required this._firestore});

  final FirebaseFirestore _firestore;
  final Set<String> _ensuredChats = <String>{};

  CollectionReference<Map<String, dynamic>> get _chatsRef =>
      _firestore.collection('chats');

  DocumentReference<Map<String, dynamic>> _chatDoc(String chatId) =>
      _chatsRef.doc(chatId);

  CollectionReference<Map<String, dynamic>> _messagesRef(String chatId) =>
      _chatDoc(chatId).collection('messages');

  Future<ChatModel> ensureConversation({
    required String currentUid,
    required String peerUid,
  }) async {
    final chatId = ChatModel.buildDeterministicId(currentUid, peerUid);
    final docRef = _chatDoc(chatId);
    final existing = await docRef.get();
    if (existing.exists) {
      _ensuredChats.add(chatId);
      return ChatModel.fromFirestore(existing);
    }

    final participants = ChatModel.sortedParticipants(currentUid, peerUid);
    await docRef.set(<String, dynamic>{
      'participants': participants,
      'unreadCounts': <String, int>{
        participants[0]: 0,
        participants[1]: 0,
      },
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
      'lastMessage': '',
      'lastMessageAt': FieldValue.serverTimestamp(),
      'lastMessageSenderId': '',
    });

    final created = await docRef.get();
    _ensuredChats.add(chatId);
    return ChatModel.fromFirestore(created);
  }

  Stream<List<ChatModel>> watchConversations(String currentUid) {
    return _chatsRef
        .where('participants', arrayContains: currentUid)
        .snapshots()
        .map((snapshot) {
      final list = snapshot.docs.map(ChatModel.fromFirestore).toList();
      list.sort((a, b) {
        final aTime = a.lastMessageAt ?? a.updatedAt ?? a.createdAt;
        final bTime = b.lastMessageAt ?? b.updatedAt ?? b.createdAt;
        if (aTime == null && bTime == null) return 0;
        if (aTime == null) return 1;
        if (bTime == null) return -1;
        return bTime.compareTo(aTime);
      });
      return list;
    });
  }

  Future<DiscoveredUser?> getPeerPublicProfile(String peerUid) async {
    final doc =
        await _firestore.collection('publicProfiles').doc(peerUid).get();
    if (!doc.exists || doc.data() == null) return null;
    return DiscoveredUser.fromMap(doc.data()!);
  }

  Stream<MessagePage> watchLatestMessages({
    required String chatId,
    int limit = 25,
  }) {
    return _messagesRef(chatId)
        .orderBy('createdAt', descending: true)
        .limit(limit)
        .snapshots(includeMetadataChanges: true)
        .map((snapshot) {
      final docs = snapshot.docs;
      final messages = docs.map(MessageModel.fromFirestore).toList();
      return MessagePage(
        messages: messages,
        hasMore: docs.length >= limit,
        cursor: docs.isNotEmpty ? docs.last : null,
      );
    });
  }

  Future<MessagePage> fetchOlderMessages({
    required String chatId,
    required DocumentSnapshot<Map<String, dynamic>> cursor,
    int limit = 25,
  }) async {
    final snapshot = await _messagesRef(chatId)
        .orderBy('createdAt', descending: true)
        .startAfterDocument(cursor)
        .limit(limit)
        .get();

    final docs = snapshot.docs;
    final messages = docs.map(MessageModel.fromFirestore).toList();
    return MessagePage(
      messages: messages,
      hasMore: docs.length >= limit,
      cursor: docs.isNotEmpty ? docs.last : null,
    );
  }

  Future<void> sendTextMessage({
    required String chatId,
    required String messageId,
    required String senderId,
    required String peerUid,
    required String text,
    MessageReply? replyTo,
  }) async {
    if (!_ensuredChats.contains(chatId)) {
      await ensureConversation(currentUid: senderId, peerUid: peerUid);
    }

    try {
      await _commitTextMessageBatch(
        chatId: chatId,
        messageId: messageId,
        senderId: senderId,
        peerUid: peerUid,
        text: text,
        replyTo: replyTo,
      );
    } on FirebaseException catch (e) {
      if (e.code == 'not-found') {
        _ensuredChats.remove(chatId);
        await ensureConversation(currentUid: senderId, peerUid: peerUid);
        await _commitTextMessageBatch(
          chatId: chatId,
          messageId: messageId,
          senderId: senderId,
          peerUid: peerUid,
          text: text,
          replyTo: replyTo,
        );
      } else {
        rethrow;
      }
    }
  }

  Future<void> _commitTextMessageBatch({
    required String chatId,
    required String messageId,
    required String senderId,
    required String peerUid,
    required String text,
    MessageReply? replyTo,
  }) async {
    final batch = _firestore.batch();
    final msgRef = _messagesRef(chatId).doc(messageId);
    final chatRef = _chatDoc(chatId);

    batch.set(msgRef, <String, dynamic>{
      'messageId': messageId,
      'senderId': senderId,
      'text': text,
      'messageType': 'text',
      'status': 'sent',
      'createdAt': FieldValue.serverTimestamp(),
      'deliveredAt': null,
      'readAt': null,
      if (replyTo != null) 'replyTo': replyTo.toMap(),
    });

    batch.update(chatRef, <String, dynamic>{
      'lastMessage': text,
      'lastMessageAt': FieldValue.serverTimestamp(),
      'lastMessageSenderId': senderId,
      'updatedAt': FieldValue.serverTimestamp(),
      'unreadCounts.$peerUid': FieldValue.increment(1),
    });

    await batch.commit();
  }

  Future<void> acknowledgeDelivery({
    required String chatId,
    required String recipientUid,
  }) async {
    final snapshot = await _messagesRef(chatId)
        .where('status', isEqualTo: 'sent')
        .limit(50)
        .get();

    final eligibleDocs = snapshot.docs.where((doc) {
      final data = doc.data();
      return data['senderId'] != recipientUid;
    }).toList();

    if (eligibleDocs.isEmpty) return;

    final batch = _firestore.batch();
    for (final doc in eligibleDocs) {
      batch.update(doc.reference, <String, dynamic>{
        'status': 'delivered',
        'deliveredAt': FieldValue.serverTimestamp(),
      });
    }
    await batch.commit();
  }

  Future<void> markMessagesAsRead({
    required String chatId,
    required String recipientUid,
    required List<MessageModel> messages,
  }) async {
    final eligible = messages
        .where(
          (m) =>
              m.senderId != recipientUid &&
              m.status != MessageReceiptStatus.read,
        )
        .toList();

    final batch = _firestore.batch();
    for (final msg in eligible) {
      final msgRef = _messagesRef(chatId).doc(msg.messageId);
      batch.update(msgRef, <String, dynamic>{
        'status': 'read',
        'readAt': FieldValue.serverTimestamp(),
        if (msg.status == MessageReceiptStatus.sent)
          'deliveredAt': FieldValue.serverTimestamp(),
      });
    }

    batch.update(_chatDoc(chatId), <String, dynamic>{
      'unreadCounts.$recipientUid': 0,
      'updatedAt': FieldValue.serverTimestamp(),
    });

    await batch.commit();
  }

  Future<void> editMessage({
    required String chatId,
    required String messageId,
    required String senderId,
    required String newText,
    bool isLatestMessage = false,
  }) async {
    final batch = _firestore.batch();
    final msgRef = _messagesRef(chatId).doc(messageId);
    batch.update(msgRef, <String, dynamic>{
      'text': newText,
      'isEdited': true,
      'editedAt': FieldValue.serverTimestamp(),
    });

    if (isLatestMessage) {
      final chatSnap = await _chatDoc(chatId).get();
      if (chatSnap.exists &&
          chatSnap.data()?['lastMessageSenderId'] == senderId) {
        batch.update(_chatDoc(chatId), <String, dynamic>{
          'lastMessage': newText,
          'updatedAt': FieldValue.serverTimestamp(),
        });
      }
    }

    await batch.commit();
  }

  Future<void> sendAttachmentMessage({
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
    if (!_ensuredChats.contains(chatId)) {
      await ensureConversation(currentUid: senderId, peerUid: peerUid);
    }

    Future<void> commit() async {
      final batch = _firestore.batch();
      final msgRef = _messagesRef(chatId).doc(messageId);
      final chatRef = _chatDoc(chatId);

      batch.set(msgRef, <String, dynamic>{
        'messageId': messageId,
        'senderId': senderId,
        'text': text,
        'messageType': messageType,
        'status': 'sent',
        'createdAt': FieldValue.serverTimestamp(),
        'deliveredAt': null,
        'readAt': null,
        if (replyTo != null) 'replyTo': replyTo.toMap(),
        'storagePath': storagePath,
        'fileName': fileName,
        'mimeType': mimeType,
        'fileSize': fileSize,
        'durationMs': ?durationMs,
        'uploadStatus': 'uploaded',
      });

      batch.update(chatRef, <String, dynamic>{
        'lastMessage': previewText,
        'lastMessageAt': FieldValue.serverTimestamp(),
        'lastMessageSenderId': senderId,
        'updatedAt': FieldValue.serverTimestamp(),
        'unreadCounts.$peerUid': FieldValue.increment(1),
      });

      await batch.commit();
    }

    try {
      await commit();
    } on FirebaseException catch (e) {
      if (e.code == 'not-found') {
        _ensuredChats.remove(chatId);
        await ensureConversation(currentUid: senderId, peerUid: peerUid);
        await commit();
      } else {
        rethrow;
      }
    }
  }

  Future<void> deleteMessageForEveryone({
    required String chatId,
    required String messageId,
    required String senderId,
    bool isLatestMessage = false,
    bool isAttachment = false,
  }) async {
    final batch = _firestore.batch();
    final msgRef = _messagesRef(chatId).doc(messageId);
    batch.update(msgRef, <String, dynamic>{
      'text': '',
      'isDeleted': true,
      'deletedAt': FieldValue.serverTimestamp(),
      if (isAttachment) 'uploadStatus': 'deleted',
    });

    if (isLatestMessage) {
      final chatSnap = await _chatDoc(chatId).get();
      if (chatSnap.exists &&
          chatSnap.data()?['lastMessageSenderId'] == senderId) {
        batch.update(_chatDoc(chatId), <String, dynamic>{
          'lastMessage': 'This message was deleted',
          'updatedAt': FieldValue.serverTimestamp(),
        });
      }
    }

    await batch.commit();
  }

  DocumentReference<Map<String, dynamic>> _chatStateDoc(
    String uid,
    String chatId,
  ) =>
      _firestore
          .collection('users')
          .doc(uid)
          .collection('chatStates')
          .doc(chatId);

  Stream<DateTime?> watchChatClearedAt({
    required String uid,
    required String chatId,
  }) {
    return _chatStateDoc(uid, chatId).snapshots().map((doc) {
      if (!doc.exists) return null;
      final value = doc.data()?['clearedAt'];
      if (value is Timestamp) return value.toDate();
      if (value is DateTime) return value;
      return null;
    });
  }

  Stream<Set<String>> watchHiddenMessageIds({
    required String uid,
    required String chatId,
  }) {
    return _chatStateDoc(uid, chatId)
        .collection('hiddenMessages')
        .snapshots()
        .map((snap) => snap.docs.map((d) => d.id).toSet());
  }

  Future<void> deleteMessageForMe({
    required String uid,
    required String chatId,
    required String messageId,
  }) async {
    await _chatStateDoc(uid, chatId)
        .collection('hiddenMessages')
        .doc(messageId)
        .set(<String, dynamic>{
      'messageId': messageId,
      'hiddenAt': FieldValue.serverTimestamp(),
    });
  }

  Future<void> clearChatForMe({
    required String uid,
    required String chatId,
  }) async {
    await _chatStateDoc(uid, chatId).set(<String, dynamic>{
      'chatId': chatId,
      'clearedAt': FieldValue.serverTimestamp(),
    });
  }

  Future<bool> isStoragePathReferenced({
    required String chatId,
    required String storagePath,
    required String excludingMessageId,
  }) async {
    final snapshot = await _messagesRef(chatId)
        .where('storagePath', isEqualTo: storagePath)
        .get();
    return snapshot.docs.any((doc) {
      if (doc.id == excludingMessageId) return false;
      final data = doc.data();
      return data['isDeleted'] != true && data['uploadStatus'] != 'deleted';
    });
  }

  // =========================================================================
  // Group Chat Operations (Phase 12)
  // =========================================================================

  CollectionReference<Map<String, dynamic>> _typingRef(String chatId) =>
      _chatDoc(chatId).collection('typing');

  Stream<ChatModel?> watchChat(String chatId) {
    return _chatDoc(chatId).snapshots().map((doc) {
      if (!doc.exists) return null;
      return ChatModel.fromFirestore(doc);
    });
  }

  Future<ChatModel> createGroup({
    required String creatorUid,
    required String groupName,
    required List<String> participantUids,
    int avatarColorValue = 0xFF0F766E,
  }) async {
    final uniqueParticipants = <String>{
      creatorUid,
      ...participantUids.where((u) => u.trim().isNotEmpty),
    }.toList();

    final chatId = ChatModel.buildGroupId();
    final docRef = _chatDoc(chatId);
    final unreadCounts = <String, int>{
      for (final uid in uniqueParticipants) uid: 0,
    };

    await docRef.set(<String, dynamic>{
      'isGroup': true,
      'groupName': groupName.trim(),
      'groupAvatarColorValue': avatarColorValue,
      'participants': uniqueParticipants,
      'admins': <String>[creatorUid],
      'createdBy': creatorUid,
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
      'lastMessage': '',
      'lastMessageAt': FieldValue.serverTimestamp(),
      'lastMessageSenderId': '',
      'unreadCounts': unreadCounts,
      'lastReadAt': <String, dynamic>{
        creatorUid: FieldValue.serverTimestamp(),
      },
    });

    final created = await docRef.get();
    _ensuredChats.add(chatId);
    return ChatModel.fromFirestore(created);
  }

  Future<void> sendGroupTextMessage({
    required String chatId,
    required String messageId,
    required String senderId,
    required List<String> participantUids,
    required String text,
    MessageReply? replyTo,
  }) async {
    final batch = _firestore.batch();
    final msgRef = _messagesRef(chatId).doc(messageId);
    final chatRef = _chatDoc(chatId);

    batch.set(msgRef, <String, dynamic>{
      'messageId': messageId,
      'senderId': senderId,
      'text': text,
      'messageType': 'text',
      'status': 'sent',
      'createdAt': FieldValue.serverTimestamp(),
      'deliveredAt': null,
      'readAt': null,
      if (replyTo != null) 'replyTo': replyTo.toMap(),
    });

    final chatUpdate = <String, dynamic>{
      'lastMessage': text,
      'lastMessageAt': FieldValue.serverTimestamp(),
      'lastMessageSenderId': senderId,
      'updatedAt': FieldValue.serverTimestamp(),
      'lastReadAt.$senderId': FieldValue.serverTimestamp(),
    };
    for (final uid in participantUids.toSet()) {
      if (uid != senderId) {
        chatUpdate['unreadCounts.$uid'] = FieldValue.increment(1);
      }
    }
    batch.update(chatRef, chatUpdate);

    await batch.commit();
  }

  Future<void> sendGroupAttachmentMessage({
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
    final batch = _firestore.batch();
    final msgRef = _messagesRef(chatId).doc(messageId);
    final chatRef = _chatDoc(chatId);

    batch.set(msgRef, <String, dynamic>{
      'messageId': messageId,
      'senderId': senderId,
      'text': text,
      'messageType': messageType,
      'status': 'sent',
      'createdAt': FieldValue.serverTimestamp(),
      'deliveredAt': null,
      'readAt': null,
      if (replyTo != null) 'replyTo': replyTo.toMap(),
      'storagePath': storagePath,
      'fileName': fileName,
      'mimeType': mimeType,
      'fileSize': fileSize,
      'durationMs': ?durationMs,
      'uploadStatus': 'uploaded',
    });

    final chatUpdate = <String, dynamic>{
      'lastMessage': previewText,
      'lastMessageAt': FieldValue.serverTimestamp(),
      'lastMessageSenderId': senderId,
      'updatedAt': FieldValue.serverTimestamp(),
      'lastReadAt.$senderId': FieldValue.serverTimestamp(),
    };
    for (final uid in participantUids.toSet()) {
      if (uid != senderId) {
        chatUpdate['unreadCounts.$uid'] = FieldValue.increment(1);
      }
    }
    batch.update(chatRef, chatUpdate);

    await batch.commit();
  }

  Future<void> markGroupAsRead({
    required String chatId,
    required String uid,
  }) async {
    await _chatDoc(chatId).update(<String, dynamic>{
      'lastReadAt.$uid': FieldValue.serverTimestamp(),
      'unreadCounts.$uid': 0,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  Future<void> updateGroupName({
    required String chatId,
    required String newName,
  }) async {
    await _chatDoc(chatId).update(<String, dynamic>{
      'groupName': newName.trim(),
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  Future<void> addGroupParticipants({
    required String chatId,
    required List<String> newUids,
  }) async {
    final docRef = _chatDoc(chatId);
    await _firestore.runTransaction((tx) async {
      final snap = await tx.get(docRef);
      if (!snap.exists || snap.data() == null) {
        throw StateError('Group conversation not found.');
      }
      final data = snap.data()!;
      final participants =
          (data['participants'] as List?)?.whereType<String>().toList() ?? [];
      final existingSet = participants.toSet();
      final toAdd = newUids
          .where((u) => u.trim().isNotEmpty && !existingSet.contains(u))
          .toSet()
          .toList();
      if (toAdd.isEmpty) return;

      final nextParticipants = [...participants, ...toAdd];
      final unreadRaw = data['unreadCounts'];
      final nextUnread = <String, int>{};
      if (unreadRaw is Map) {
        for (final entry in unreadRaw.entries) {
          if (entry.key is String && entry.value is num) {
            nextUnread[entry.key as String] = (entry.value as num).toInt();
          }
        }
      }
      for (final uid in toAdd) {
        nextUnread[uid] = 0;
      }

      tx.update(docRef, <String, dynamic>{
        'participants': nextParticipants,
        'unreadCounts': nextUnread,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    });
  }

  Future<void> removeGroupParticipant({
    required String chatId,
    required String targetUid,
  }) async {
    final docRef = _chatDoc(chatId);
    await _firestore.runTransaction((tx) async {
      final snap = await tx.get(docRef);
      if (!snap.exists || snap.data() == null) {
        throw StateError('Group conversation not found.');
      }
      final data = snap.data()!;
      final participants =
          (data['participants'] as List?)?.whereType<String>().toList() ?? [];
      if (!participants.contains(targetUid)) return;

      final admins =
          (data['admins'] as List?)?.whereType<String>().toList() ?? [];
      final nextAdmins = admins.where((u) => u != targetUid).toList();
      if (nextAdmins.isEmpty) {
        throw StateError(
          'Cannot remove the last admin. Assign another admin first.',
        );
      }

      final nextParticipants =
          participants.where((u) => u != targetUid).toList();

      final unreadRaw = data['unreadCounts'];
      final nextUnread = <String, int>{};
      if (unreadRaw is Map) {
        for (final entry in unreadRaw.entries) {
          final k = entry.key;
          if (k is String && k != targetUid && entry.value is num) {
            nextUnread[k] = (entry.value as num).toInt();
          }
        }
      }

      final readRaw = data['lastReadAt'];
      final nextRead = <String, dynamic>{};
      if (readRaw is Map) {
        for (final entry in readRaw.entries) {
          final k = entry.key;
          if (k is String && k != targetUid) {
            nextRead[k] = entry.value;
          }
        }
      }

      tx.update(docRef, <String, dynamic>{
        'participants': nextParticipants,
        'admins': nextAdmins,
        'unreadCounts': nextUnread,
        'lastReadAt': nextRead,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    });
  }

  Future<void> setGroupAdminStatus({
    required String chatId,
    required String targetUid,
    required bool isAdmin,
  }) async {
    final docRef = _chatDoc(chatId);
    await _firestore.runTransaction((tx) async {
      final snap = await tx.get(docRef);
      if (!snap.exists || snap.data() == null) {
        throw StateError('Group conversation not found.');
      }
      final data = snap.data()!;
      final participants =
          (data['participants'] as List?)?.whereType<String>().toList() ?? [];
      if (!participants.contains(targetUid)) {
        throw StateError('User is not a member of this group.');
      }

      final admins =
          (data['admins'] as List?)?.whereType<String>().toSet() ?? <String>{};
      if (isAdmin) {
        admins.add(targetUid);
      } else {
        admins.remove(targetUid);
        if (admins.isEmpty) {
          throw StateError(
            'Cannot demote the last admin. Promote another member first.',
          );
        }
      }

      tx.update(docRef, <String, dynamic>{
        'admins': admins.toList(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
    });
  }

  Future<void> leaveGroup({
    required String chatId,
    required String uid,
  }) async {
    await removeGroupParticipant(chatId: chatId, targetUid: uid);
  }

  Future<void> setGroupTyping({
    required String chatId,
    required String uid,
    required bool isTyping,
  }) async {
    final ref = _typingRef(chatId).doc(uid);
    if (isTyping) {
      await ref.set(<String, dynamic>{
        'isTyping': true,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    } else {
      await ref.delete();
    }
  }

  Stream<Map<String, DateTime>> watchGroupTyping(String chatId) {
    return _typingRef(chatId).snapshots().map((snapshot) {
      final map = <String, DateTime>{};
      for (final doc in snapshot.docs) {
        final data = doc.data();
        if (data['isTyping'] != true) continue;
        final rawTs = data['updatedAt'];
        if (rawTs is Timestamp) {
          map[doc.id] = rawTs.toDate();
        }
      }
      return map;
    });
  }
}
