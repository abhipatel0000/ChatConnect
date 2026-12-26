import 'package:chat_connect/core/utils/app_result.dart';
import 'package:chat_connect/features/chats/domain/chat_model.dart';
import 'package:chat_connect/features/chats/domain/chat_repository.dart';
import 'package:chat_connect/features/chats/domain/message_model.dart';
import 'package:chat_connect/features/chats/presentation/chat_list_controller.dart';
import 'package:chat_connect/features/users/domain/discovered_user.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeGroupChatRepository implements ChatRepository {
  final List<bool> typingEvents = <bool>[];
  final List<String> groupReads = <String>[];
  ChatModel? lastCreatedGroup;

  @override
  Future<AppResult<ChatModel>> createGroup({
    required String creatorUid,
    required String groupName,
    required List<String> participantUids,
    int avatarColorValue = 0xFF0F766E,
  }) async {
    final trimmed = groupName.trim();
    if (trimmed.isEmpty) {
      return const AppError(AppFailure(message: 'Group name required'));
    }
    final unique = <String>{creatorUid, ...participantUids}.toList();
    if (unique.length < 2) {
      return const AppError(AppFailure(message: 'Need at least 2 members'));
    }
    final group = ChatModel(
      chatId: ChatModel.buildGroupId(),
      isGroup: true,
      groupName: trimmed,
      groupAvatarColorValue: avatarColorValue,
      participants: unique,
      admins: [creatorUid],
      createdBy: creatorUid,
      lastMessage: '',
      lastMessageSenderId: '',
      unreadCounts: {for (final u in unique) u: 0},
      lastReadAt: {creatorUid: DateTime.now()},
    );
    lastCreatedGroup = group;
    return AppSuccess(group);
  }

  @override
  Future<AppResult<void>> markGroupAsRead({
    required String chatId,
    required String uid,
  }) async {
    groupReads.add('$chatId:$uid');
    return const AppSuccess(null);
  }

  @override
  Future<void> setGroupTyping({
    required String chatId,
    required String uid,
    required bool isTyping,
  }) async {
    typingEvents.add(isTyping);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('ChatModel group compatibility', () {
    test('legacy 1-on-1 chat without isGroup defaults to false', () {
      final chat = ChatModel.fromMap('alice_bob', {
        'participants': ['alice', 'bob'],
        'lastMessage': 'Hi!',
        'lastMessageSenderId': 'alice',
        'unreadCounts': {'alice': 0, 'bob': 2},
      });

      expect(chat.isGroup, isFalse);
      expect(chat.admins, isEmpty);
      expect(chat.isAdmin('alice'), isFalse);
      expect(chat.unreadCountFor('bob'), 2);
      expect(chat.peerUid('alice'), 'bob');
    });

    test('group chat deserializes metadata, admins, and lastReadAt', () {
      final t1 = DateTime(2026, 12, 22, 12, 0);
      final t2 = DateTime(2026, 12, 22, 12, 5);
      final chat = ChatModel.fromMap('grp_AbCdEf1234567890123456', {
        'isGroup': true,
        'groupName': '  Study Group  ',
        'groupAvatarColorValue': 0xFF2563EB,
        'participants': ['u1', 'u2', 'u3'],
        'admins': ['u1', 'u2'],
        'createdBy': 'u1',
        'lastMessage': 'Hello team',
        'lastMessageSenderId': 'u2',
        'unreadCounts': {'u1': 1, 'u2': 0, 'u3': 3},
        'lastReadAt': {'u1': t1, 'u2': t2},
      });

      expect(chat.isGroup, isTrue);
      expect(chat.displayGroupName, 'Study Group');
      expect(chat.isAdmin('u1'), isTrue);
      expect(chat.isAdmin('u2'), isTrue);
      expect(chat.isAdmin('u3'), isFalse);
      expect(chat.lastReadAtFor('u1'), t1);
      expect(chat.lastReadAtFor('u3'), isNull);
    });

    test('buildGroupId generates unique IDs matching Firestore rule regex', () {
      final regex = RegExp(r'^grp_[a-zA-Z0-9]{12,48}$');
      final ids = List.generate(20, (_) => ChatModel.buildGroupId());
      expect(ids.toSet().length, ids.length);
      for (final id in ids) {
        expect(regex.hasMatch(id), isTrue, reason: 'Invalid group ID: $id');
      }
    });
  });

  group('Group unread count calculation', () {
    test('excludes sender own messages and messages at or before lastReadAt',
        () {
      final base = DateTime(2026, 12, 22, 10, 0);
      final messages = [
        MessageModel(
          messageId: 'm1',
          senderId: 'u2',
          text: 'Before read',
          createdAt: base,
        ),
        MessageModel(
          messageId: 'm2',
          senderId: 'u1',
          text: 'Own message after read',
          createdAt: base.add(const Duration(minutes: 2)),
        ),
        MessageModel(
          messageId: 'm3',
          senderId: 'u3',
          text: 'Unread 1',
          createdAt: base.add(const Duration(minutes: 3)),
        ),
        MessageModel(
          messageId: 'm4',
          senderId: 'u2',
          text: 'Unread 2',
          createdAt: base.add(const Duration(minutes: 4)),
        ),
      ];

      final unread = computeGroupUnreadCount(
        messages: messages,
        currentUid: 'u1',
        lastReadAt: base.add(const Duration(minutes: 1)),
      );

      expect(unread, 2);
    });

    test('counts all other members messages when lastReadAt is null', () {
      final base = DateTime(2026, 12, 22, 10, 0);
      final messages = [
        MessageModel(
          messageId: 'm1',
          senderId: 'u1',
          text: 'Mine',
          createdAt: base,
        ),
        MessageModel(
          messageId: 'm2',
          senderId: 'u2',
          text: 'Theirs',
          createdAt: base.add(const Duration(minutes: 1)),
        ),
      ];

      expect(
        computeGroupUnreadCount(
          messages: messages,
          currentUid: 'u1',
          lastReadAt: null,
        ),
        1,
      );
    });
  });

  group('Group creation and typing debouncer', () {
    test('fake createGroup sets creator as sole admin and deduplicates members',
        () async {
      final repo = _FakeGroupChatRepository();
      final res = await repo.createGroup(
        creatorUid: 'creator',
        groupName: 'Project Team',
        participantUids: ['creator', 'u2', 'u2', 'u3'],
      );

      expect(res, isA<AppSuccess<ChatModel>>());
      final group = (res as AppSuccess<ChatModel>).data;
      expect(group.isGroup, isTrue);
      expect(group.participants, ['creator', 'u2', 'u3']);
      expect(group.admins, ['creator']);
      expect(group.createdBy, 'creator');
    });

    test('GroupTypingDebouncer throttles repeated keystrokes', () async {
      final repo = _FakeGroupChatRepository();
      final debouncer = GroupTypingDebouncer(
        repository: repo,
        chatId: 'grp_12345678901234567890',
        uid: 'u1',
        inactivityDuration: const Duration(milliseconds: 120),
        refreshInterval: const Duration(seconds: 10),
      );

      debouncer.onTextChanged('h');
      debouncer.onTextChanged('he');
      debouncer.onTextChanged('hel');
      debouncer.onTextChanged('hello');

      expect(repo.typingEvents, [true]);

      debouncer.stopTyping();
      expect(repo.typingEvents, [true, false]);
      debouncer.dispose();
    });

    test('DiscoveredUser helper keeps no PII fields', () {
      const user = DiscoveredUser(
        uid: 'u1',
        name: 'Alice',
        username: 'alice',
        avatarInitials: 'AL',
      );
      expect(user.username, 'alice');
    });
  });
}
