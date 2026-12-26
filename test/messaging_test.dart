import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:chat_connect/app.dart';
import 'package:chat_connect/core/services/firebase_service.dart';
import 'package:chat_connect/core/utils/app_result.dart';
import 'package:chat_connect/features/auth/presentation/auth_controller.dart';
import 'package:chat_connect/features/chats/domain/chat_model.dart';
import 'package:chat_connect/features/chats/domain/chat_repository.dart';
import 'package:chat_connect/features/chats/domain/message_model.dart';
import 'package:chat_connect/features/chats/presentation/chat_drafts_provider.dart';
import 'package:chat_connect/features/chats/presentation/chat_list_controller.dart';
import 'package:chat_connect/features/presence/presentation/presence_controller.dart';
import 'package:chat_connect/features/profile/domain/user_model.dart';
import 'package:chat_connect/features/profile/presentation/profile_controller.dart';
import 'package:chat_connect/features/users/domain/discovered_user.dart';
import 'package:chat_connect/shared/models/app_user.dart';

import 'auth_test.dart';
import 'presence_test.dart';
import 'profile_test.dart';

/// In-memory fake [ChatRepository] supporting real-time streams, pagination,
/// delivery/read receipts, unread counts, and authorization checks.
class FakeChatRepository implements ChatRepository {
  FakeChatRepository({
    Map<String, DiscoveredUser>? peers,
    this.activeReaderUid,
  }) : _peers = Map<String, DiscoveredUser>.from(peers ?? {});

  final Map<String, ChatModel> _chats = {};
  final Map<String, List<MessageModel>> _messagesByChat = {};
  final Map<String, DiscoveredUser> _peers;
  final _chatsController = StreamController<void>.broadcast();
  final Map<String, StreamController<void>> _messageControllers = {};

  String? activeReaderUid;
  bool failNextSend = false;
  int _tick = 0;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);

  DateTime _nextTimestamp() {
    _tick += 1;
    return DateTime(2026, 12, 16, 14, 0, _tick);
  }

  @override
  Future<AppResult<ChatModel>> ensureConversation({
    required String currentUid,
    required String peerUid,
  }) async {
    final chatId = ChatModel.buildDeterministicId(currentUid, peerUid);
    final existing = _chats[chatId];
    if (existing != null) {
      return AppSuccess(existing);
    }

    final participants = ChatModel.sortedParticipants(currentUid, peerUid);
    final now = _nextTimestamp();
    final created = ChatModel(
      chatId: chatId,
      participants: participants,
      lastMessage: '',
      lastMessageSenderId: '',
      unreadCounts: {participants[0]: 0, participants[1]: 0},
      createdAt: now,
      updatedAt: now,
      lastMessageAt: now,
    );
    _chats[chatId] = created;
    _chatsController.add(null);
    return AppSuccess(created);
  }

  @override
  Stream<List<ChatModel>> watchConversations(String currentUid) {
    List<ChatModel> compute() {
      final list = _chats.values
          .where((c) => c.participants.contains(currentUid))
          .toList();
      list.sort((a, b) {
        final aTime = a.lastMessageAt ?? a.updatedAt ?? a.createdAt;
        final bTime = b.lastMessageAt ?? b.updatedAt ?? b.createdAt;
        if (aTime == null && bTime == null) return 0;
        if (aTime == null) return 1;
        if (bTime == null) return -1;
        return bTime.compareTo(aTime);
      });
      return list;
    }

    return Stream.multi((controller) {
      controller.add(compute());
      final sub = _chatsController.stream.listen((_) {
        if (!controller.isClosed) {
          controller.add(compute());
        }
      });
      controller.onCancel = sub.cancel;
    });
  }

  @override
  Future<AppResult<DiscoveredUser?>> getPeerPublicProfile(String peerUid) async {
    return AppSuccess(_peers[peerUid]);
  }

  @override
  Stream<MessagePage> watchLatestMessages({
    required String chatId,
    int limit = 25,
  }) {
    final chat = _chats[chatId];
    if (activeReaderUid != null &&
        chat != null &&
        !chat.participants.contains(activeReaderUid)) {
      return Stream.error(StateError('permission-denied'));
    }

    MessagePage buildPage() {
      final all = List<MessageModel>.from(_messagesByChat[chatId] ?? const [])
        ..sort((a, b) {
          final aT = a.createdAt ?? DateTime(1970);
          final bT = b.createdAt ?? DateTime(1970);
          return bT.compareTo(aT);
        });
      final slice = all.take(limit).toList();
      return MessagePage(
        messages: slice,
        hasMore: all.length > limit,
        cursor: slice.isNotEmpty ? slice.last.messageId : null,
      );
    }

    final ctrl = _messageControllers.putIfAbsent(
      chatId,
      () => StreamController<void>.broadcast(),
    );

    return Stream.multi((controller) {
      controller.add(buildPage());
      final sub = ctrl.stream.listen((_) {
        if (!controller.isClosed) {
          controller.add(buildPage());
        }
      });
      controller.onCancel = sub.cancel;
    });
  }

  @override
  Future<AppResult<MessagePage>> fetchOlderMessages({
    required String chatId,
    required Object cursor,
    int limit = 25,
  }) async {
    final all = List<MessageModel>.from(_messagesByChat[chatId] ?? const [])
      ..sort((a, b) {
        final aT = a.createdAt ?? DateTime(1970);
        final bT = b.createdAt ?? DateTime(1970);
        return bT.compareTo(aT);
      });
    final cursorId = cursor as String;
    final idx = all.indexWhere((m) => m.messageId == cursorId);
    if (idx == -1 || idx + 1 >= all.length) {
      return const AppSuccess(MessagePage(messages: [], hasMore: false));
    }
    final remaining = all.skip(idx + 1).toList();
    final slice = remaining.take(limit).toList();
    return AppSuccess(
      MessagePage(
        messages: slice,
        hasMore: remaining.length > limit,
        cursor: slice.isNotEmpty ? slice.last.messageId : null,
      ),
    );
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
    if (failNextSend) {
      failNextSend = false;
      return const AppError(
        AppFailure(
          code: 'unavailable',
          message: 'Failed to send message. Tap to retry.',
        ),
      );
    }

    await ensureConversation(currentUid: senderId, peerUid: peerUid);

    final now = _nextTimestamp();
    final list = _messagesByChat.putIfAbsent(chatId, () => []);
    if (!list.any((m) => m.messageId == messageId)) {
      list.add(
        MessageModel(
          messageId: messageId,
          senderId: senderId,
          text: text.trim(),
          status: MessageReceiptStatus.sent,
          createdAt: now,
          replyTo: replyTo,
        ),
      );
    }

    final chat = _chats[chatId]!;
    final updatedUnread = Map<String, int>.from(chat.unreadCounts);
    updatedUnread[peerUid] = (updatedUnread[peerUid] ?? 0) + 1;

    _chats[chatId] = ChatModel(
      chatId: chatId,
      participants: chat.participants,
      lastMessage: text.trim(),
      lastMessageSenderId: senderId,
      unreadCounts: updatedUnread,
      createdAt: chat.createdAt,
      updatedAt: now,
      lastMessageAt: now,
    );

    _messageControllers[chatId]?.add(null);
    _chatsController.add(null);
    return const AppSuccess(null);
  }

  @override
  Future<AppResult<void>> acknowledgeDelivery({
    required String chatId,
    required String recipientUid,
  }) async {
    final chat = _chats[chatId];
    if (chat == null || !chat.participants.contains(recipientUid)) {
      return const AppError(
        AppFailure(code: 'permission-denied', message: 'Unauthorized'),
      );
    }

    final list = _messagesByChat[chatId];
    if (list == null) return const AppSuccess(null);

    var changed = false;
    final now = _nextTimestamp();
    for (var i = 0; i < list.length; i++) {
      final m = list[i];
      if (m.senderId != recipientUid && m.status == MessageReceiptStatus.sent) {
        list[i] = m.copyWith(
          status: MessageReceiptStatus.delivered,
          deliveredAt: now,
        );
        changed = true;
      }
    }

    if (changed) {
      _messageControllers[chatId]?.add(null);
    }
    return const AppSuccess(null);
  }

  @override
  Future<AppResult<void>> markMessagesAsRead({
    required String chatId,
    required String recipientUid,
    required List<MessageModel> messages,
  }) async {
    final chat = _chats[chatId];
    if (chat == null || !chat.participants.contains(recipientUid)) {
      return const AppError(
        AppFailure(code: 'permission-denied', message: 'Unauthorized'),
      );
    }

    // Enforce recipient-only rule: reject if any message belongs to recipientUid.
    for (final m in messages) {
      if (m.senderId == recipientUid) {
        return const AppError(
          AppFailure(
            code: 'permission-denied',
            message: 'Sender cannot mark own messages as read.',
          ),
        );
      }
    }

    final list = _messagesByChat[chatId] ?? <MessageModel>[];
    final targetIds = messages.map((m) => m.messageId).toSet();
    final now = _nextTimestamp();

    for (var i = 0; i < list.length; i++) {
      final m = list[i];
      if (targetIds.contains(m.messageId) &&
          m.senderId != recipientUid &&
          m.status != MessageReceiptStatus.read) {
        list[i] = m.copyWith(
          status: MessageReceiptStatus.read,
          deliveredAt: m.deliveredAt ?? now,
          readAt: now,
        );
      }
    }

    final updatedUnread = Map<String, int>.from(chat.unreadCounts);
    updatedUnread[recipientUid] = 0;

    _chats[chatId] = ChatModel(
      chatId: chatId,
      participants: chat.participants,
      lastMessage: chat.lastMessage,
      lastMessageSenderId: chat.lastMessageSenderId,
      unreadCounts: updatedUnread,
      createdAt: chat.createdAt,
      updatedAt: now,
      lastMessageAt: chat.lastMessageAt,
    );

    _messageControllers[chatId]?.add(null);
    _chatsController.add(null);
    return const AppSuccess(null);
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
      return const AppError(AppFailure(message: 'Message cannot be empty.'));
    }
    final list = _messagesByChat[chatId] ?? <MessageModel>[];
    final idx = list.indexWhere((m) => m.messageId == messageId);
    if (idx == -1) {
      return const AppError(AppFailure(message: 'Message not found.'));
    }
    final existing = list[idx];
    if (existing.senderId != senderId || existing.isDeleted) {
      return const AppError(
        AppFailure(code: 'permission-denied', message: 'Unauthorized'),
      );
    }

    final now = _nextTimestamp();
    list[idx] = existing.copyWith(
      text: trimmed,
      isEdited: true,
      editedAt: now,
    );

    final chat = _chats[chatId];
    if (isLatestMessage && chat != null && chat.lastMessageSenderId == senderId) {
      _chats[chatId] = ChatModel(
        chatId: chat.chatId,
        participants: chat.participants,
        lastMessage: trimmed,
        lastMessageSenderId: chat.lastMessageSenderId,
        unreadCounts: chat.unreadCounts,
        createdAt: chat.createdAt,
        updatedAt: now,
        lastMessageAt: chat.lastMessageAt,
      );
      _chatsController.add(null);
    }

    _messageControllers[chatId]?.add(null);
    return const AppSuccess(null);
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
    await ensureConversation(currentUid: senderId, peerUid: peerUid);
    final now = _nextTimestamp();
    final list = _messagesByChat.putIfAbsent(chatId, () => []);
    list.add(
      MessageModel(
        messageId: messageId,
        senderId: senderId,
        text: text.trim(),
        messageType: messageType,
        status: MessageReceiptStatus.sent,
        createdAt: now,
        replyTo: replyTo,
        storagePath: storagePath,
        fileName: fileName,
        mimeType: mimeType,
        fileSize: fileSize,
        durationMs: durationMs,
        uploadStatus: 'uploaded',
      ),
    );
    final chat = _chats[chatId]!;
    final updatedUnread = Map<String, int>.from(chat.unreadCounts);
    updatedUnread[peerUid] = (updatedUnread[peerUid] ?? 0) + 1;
    _chats[chatId] = ChatModel(
      chatId: chatId,
      participants: chat.participants,
      lastMessage: previewText,
      lastMessageSenderId: senderId,
      unreadCounts: updatedUnread,
      createdAt: chat.createdAt,
      updatedAt: now,
      lastMessageAt: now,
    );
    _messageControllers[chatId]?.add(null);
    _chatsController.add(null);
    return const AppSuccess(null);
  }

  @override
  Future<AppResult<bool>> isStoragePathReferenced({
    required String chatId,
    required String storagePath,
    required String excludingMessageId,
  }) async {
    final list = _messagesByChat[chatId] ?? const <MessageModel>[];
    final referenced = list.any(
      (m) =>
          m.messageId != excludingMessageId &&
          m.storagePath == storagePath &&
          !m.isDeleted &&
          m.uploadStatus != 'deleted',
    );
    return AppSuccess(referenced);
  }

  @override
  Future<AppResult<void>> deleteMessageForEveryone({
    required String chatId,
    required String messageId,
    required String senderId,
    bool isLatestMessage = false,
    bool isAttachment = false,
  }) async {
    final list = _messagesByChat[chatId] ?? <MessageModel>[];
    final idx = list.indexWhere((m) => m.messageId == messageId);
    if (idx == -1) {
      return const AppError(AppFailure(message: 'Message not found.'));
    }
    final existing = list[idx];
    if (existing.senderId != senderId || existing.isDeleted) {
      return const AppError(
        AppFailure(code: 'permission-denied', message: 'Unauthorized'),
      );
    }

    final now = _nextTimestamp();
    list[idx] = existing.copyWith(
      text: '',
      isDeleted: true,
      deletedAt: now,
      uploadStatus: isAttachment ? 'deleted' : existing.uploadStatus,
    );

    final chat = _chats[chatId];
    if (isLatestMessage && chat != null && chat.lastMessageSenderId == senderId) {
      _chats[chatId] = ChatModel(
        chatId: chat.chatId,
        participants: chat.participants,
        lastMessage: 'This message was deleted',
        lastMessageSenderId: chat.lastMessageSenderId,
        unreadCounts: chat.unreadCounts,
        createdAt: chat.createdAt,
        updatedAt: now,
        lastMessageAt: chat.lastMessageAt,
      );
      _chatsController.add(null);
    }

    _messageControllers[chatId]?.add(null);
    return const AppSuccess(null);
  }

  final Map<String, DateTime> _clearedAtByUserChat = {};
  final Map<String, Set<String>> _hiddenIdsByUserChat = {};
  final _chatStateController = StreamController<void>.broadcast();

  String _userChatKey(String uid, String chatId) => '$uid::$chatId';

  @override
  Stream<DateTime?> watchChatClearedAt({
    required String uid,
    required String chatId,
  }) {
    final key = _userChatKey(uid, chatId);
    return Stream.multi((controller) {
      controller.add(_clearedAtByUserChat[key]);
      final sub = _chatStateController.stream.listen((_) {
        if (!controller.isClosed) {
          controller.add(_clearedAtByUserChat[key]);
        }
      });
      controller.onCancel = sub.cancel;
    });
  }

  @override
  Stream<Set<String>> watchHiddenMessageIds({
    required String uid,
    required String chatId,
  }) {
    final key = _userChatKey(uid, chatId);
    return Stream.multi((controller) {
      controller.add(Set<String>.from(_hiddenIdsByUserChat[key] ?? const {}));
      final sub = _chatStateController.stream.listen((_) {
        if (!controller.isClosed) {
          controller.add(
            Set<String>.from(_hiddenIdsByUserChat[key] ?? const {}),
          );
        }
      });
      controller.onCancel = sub.cancel;
    });
  }

  @override
  Future<AppResult<void>> deleteMessageForMe({
    required String uid,
    required String chatId,
    required String messageId,
  }) async {
    final key = _userChatKey(uid, chatId);
    _hiddenIdsByUserChat.putIfAbsent(key, () => <String>{}).add(messageId);
    _chatStateController.add(null);
    return const AppSuccess(null);
  }

  @override
  Future<AppResult<void>> clearChatForMe({
    required String uid,
    required String chatId,
  }) async {
    final key = _userChatKey(uid, chatId);
    _clearedAtByUserChat[key] = _nextTimestamp();
    _chatStateController.add(null);
    return const AppSuccess(null);
  }

  void dispose() {
    _chatStateController.close();
    _chatsController.close();
    for (final c in _messageControllers.values) {
      c.close();
    }
  }
}

void main() {
  group('FakeChatRepository receipts, unread counts, and pagination', () {
    test(
      'handles sent -> delivered -> read, unread increments/resets, multi-device sync, and unauthorized rejection',
      () async {
        final repo = FakeChatRepository(
          peers: {
            'uid_b': const DiscoveredUser(
              uid: 'uid_b',
              name: 'Maya Lin',
              username: 'maya_lin',
              avatarInitials: 'ML',
            ),
          },
        );
        addTearDown(repo.dispose);

        final chat = (await repo.ensureConversation(
          currentUid: 'uid_a',
          peerUid: 'uid_b',
        ) as AppSuccess<ChatModel>)
            .data;

        // User A sends 2 messages -> status is 'sent', User B unread = 2, User A unread = 0.
        await repo.sendTextMessage(
          chatId: chat.chatId,
          messageId: 'm1',
          senderId: 'uid_a',
          peerUid: 'uid_b',
          text: 'Hey Maya!',
        );
        await repo.sendTextMessage(
          chatId: chat.chatId,
          messageId: 'm2',
          senderId: 'uid_a',
          peerUid: 'uid_b',
          text: 'Are you free?',
        );

        final afterSend = await repo.watchConversations('uid_b').first;
        expect(afterSend.single.unreadCountFor('uid_b'), 2);
        expect(afterSend.single.unreadCountFor('uid_a'), 0);

        final sentPage =
            await repo.watchLatestMessages(chatId: chat.chatId).first;
        expect(
          sentPage.messages.every((m) => m.status == MessageReceiptStatus.sent),
          true,
        );

        // Sender cannot mark own messages as read or unauthorized user cannot ack.
        final senderCheat = await repo.markMessagesAsRead(
          chatId: chat.chatId,
          recipientUid: 'uid_a',
          messages: sentPage.messages,
        );
        expect(senderCheat, isA<AppError<void>>());

        final intruderAck = await repo.acknowledgeDelivery(
          chatId: chat.chatId,
          recipientUid: 'uid_intruder',
        );
        expect(intruderAck, isA<AppError<void>>());

        // Recipient B acknowledges delivery -> messages become 'delivered'.
        await repo.acknowledgeDelivery(
          chatId: chat.chatId,
          recipientUid: 'uid_b',
        );
        final deliveredPage =
            await repo.watchLatestMessages(chatId: chat.chatId).first;
        expect(
          deliveredPage.messages
              .every((m) => m.status == MessageReceiptStatus.delivered),
          true,
        );
        expect(
          deliveredPage.messages.every((m) => m.deliveredAt != null),
          true,
        );

        // Recipient B opens conversation -> marks as 'read' and resets unread to 0.
        await repo.markMessagesAsRead(
          chatId: chat.chatId,
          recipientUid: 'uid_b',
          messages: deliveredPage.messages,
        );
        final readPage =
            await repo.watchLatestMessages(chatId: chat.chatId).first;
        expect(
          readPage.messages.every((m) => m.status == MessageReceiptStatus.read),
          true,
        );
        expect(readPage.messages.every((m) => m.readAt != null), true);

        // Another device logged in as User B also sees unread == 0.
        final secondDeviceChats = await repo.watchConversations('uid_b').first;
        expect(secondDeviceChats.single.unreadCountFor('uid_b'), 0);
      },
    );
  });

  testWidgets(
    'ChatDetailScreen displays sent/delivered/read indicators and resets unread badge on ChatsScreen',
    (WidgetTester tester) async {
      final fakeAuthRepo = FakeAuthRepository(
        initialUser: const AppUser(
          uid: 'uid_a',
          displayName: 'Aarav Mehta',
          email: 'aarav@example.com',
        ),
      );
      final fakeUserRepo = FakeUserRepository(
        seedProfiles: {
          'uid_a': const UserModel(
            uid: 'uid_a',
            name: 'Aarav Mehta',
            username: 'aarav_m',
            normalizedUsername: 'aarav_m',
            email: 'aarav@example.com',
            avatarInitials: 'AM',
          ),
        },
      );
      final fakeChatRepo = FakeChatRepository(
        peers: {
          'uid_b': const DiscoveredUser(
            uid: 'uid_b',
            name: 'Maya Lin',
            username: 'maya_lin',
            avatarInitials: 'ML',
          ),
        },
      );
      await fakeChatRepo.ensureConversation(
        currentUid: 'uid_a',
        peerUid: 'uid_b',
      );
      // Incoming unread message from Maya Lin to User A.
      await fakeChatRepo.sendTextMessage(
        chatId: 'uid_a_uid_b',
        messageId: 'incoming_1',
        senderId: 'uid_b',
        peerUid: 'uid_a',
        text: 'Hi Aarav!',
      );

      final fakePresenceRepo = FakePresenceRepository();
      addTearDown(() {
        fakeAuthRepo.dispose();
        fakeUserRepo.dispose();
        fakeChatRepo.dispose();
        fakePresenceRepo.dispose();
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            firebaseInitStatusProvider.overrideWithValue(
              const FirebaseInitStatus(isInitialized: true),
            ),
            authRepositoryProvider.overrideWithValue(fakeAuthRepo),
            userRepositoryProvider.overrideWithValue(fakeUserRepo),
            chatRepositoryProvider.overrideWithValue(fakeChatRepo),
            presenceRepositoryProvider.overrideWithValue(fakePresenceRepo),
          ],
          child: const ChatConnectApp(),
        ),
      );

      await tester.pump(const Duration(milliseconds: 1000));
      await tester.pumpAndSettle();

      // Home shows unread count badge "1" for Maya Lin.
      expect(find.text('1'), findsOneWidget);

      // Open chat -> marks incoming_1 as read & resets unread count to 0.
      await tester.tap(find.text('Maya Lin'));
      await tester.pumpAndSettle();

      // User A sends a message -> shows single check (sent), then double check on delivery/read.
      await tester.enterText(find.byType(TextField), 'Hello Maya!');
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.check_rounded), findsOneWidget);

      await fakeChatRepo.acknowledgeDelivery(
        chatId: 'uid_a_uid_b',
        recipientUid: 'uid_b',
      );
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.done_all_rounded), findsOneWidget);

      // Go back to Home -> unread badge "1" is gone.
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('1'), findsNothing);
    },
  );

  test(
    'FakeChatRepository editMessage and deleteMessageForEveryone enforce sender ownership and sync lastMessage',
    () async {
      final repo = FakeChatRepository();
      addTearDown(repo.dispose);

      await repo.sendTextMessage(
        chatId: 'uid_a_uid_b',
        messageId: 'm1',
        senderId: 'uid_a',
        peerUid: 'uid_b',
        text: 'Original text',
      );

      // Non-sender cannot edit or delete.
      final badEdit = await repo.editMessage(
        chatId: 'uid_a_uid_b',
        messageId: 'm1',
        senderId: 'uid_b',
        newText: 'Hacked',
        isLatestMessage: true,
      );
      expect(badEdit, isA<AppError<void>>());

      // Sender can edit.
      final goodEdit = await repo.editMessage(
        chatId: 'uid_a_uid_b',
        messageId: 'm1',
        senderId: 'uid_a',
        newText: 'Edited text',
        isLatestMessage: true,
      );
      expect(goodEdit, isA<AppSuccess<void>>());

      final chatsAfterEdit = await repo.watchConversations('uid_a').first;
      expect(chatsAfterEdit.first.lastMessage, 'Edited text');

      // Sender can delete for everyone.
      final delRes = await repo.deleteMessageForEveryone(
        chatId: 'uid_a_uid_b',
        messageId: 'm1',
        senderId: 'uid_a',
        isLatestMessage: true,
      );
      expect(delRes, isA<AppSuccess<void>>());

      final page = await repo.watchLatestMessages(chatId: 'uid_a_uid_b').first;
      expect(page.messages.first.isDeleted, isTrue);
      expect(page.messages.first.text, isEmpty);

      final chatsAfterDel = await repo.watchConversations('uid_a').first;
      expect(chatsAfterDel.first.lastMessage, 'This message was deleted');

      // Cannot edit an already-deleted message.
      final editAfterDel = await repo.editMessage(
        chatId: 'uid_a_uid_b',
        messageId: 'm1',
        senderId: 'uid_a',
        newText: 'Revive',
      );
      expect(editAfterDel, isA<AppError<void>>());
    },
  );

  test('chatDraftsProvider saves, trims-clears, and clears drafts per chatId', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    final notifier = container.read(chatDraftsProvider.notifier);
    expect(container.read(chatDraftsProvider), isEmpty);

    notifier.setDraft('chat_1', 'Half typed ');
    expect(container.read(chatDraftsProvider)['chat_1'], 'Half typed ');

    notifier.setDraft('chat_2', 'Another draft');
    expect(container.read(chatDraftsProvider)['chat_2'], 'Another draft');

    // Whitespace-only draft removes entry.
    notifier.setDraft('chat_1', '   ');
    expect(container.read(chatDraftsProvider).containsKey('chat_1'), isFalse);

    notifier.clearDraft('chat_2');
    expect(container.read(chatDraftsProvider), isEmpty);
  });
}
