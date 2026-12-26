import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:chat_connect/app.dart';
import 'package:chat_connect/core/services/firebase_service.dart';
import 'package:chat_connect/features/auth/presentation/auth_controller.dart';
import 'package:chat_connect/features/chats/presentation/chat_list_controller.dart';
import 'package:chat_connect/features/presence/domain/presence_model.dart';
import 'package:chat_connect/features/presence/domain/presence_repository.dart';
import 'package:chat_connect/features/presence/presentation/presence_controller.dart';
import 'package:chat_connect/features/profile/domain/user_model.dart';
import 'package:chat_connect/features/profile/presentation/profile_controller.dart';
import 'package:chat_connect/features/users/domain/discovered_user.dart';
import 'package:chat_connect/shared/models/app_user.dart';

import 'auth_test.dart';
import 'messaging_test.dart';
import 'profile_test.dart';

/// In-memory fake [PresenceRepository] supporting multi-device connections,
/// disconnect/lastSeen simulation, typing streams, and auth checks.
class FakePresenceRepository implements PresenceRepository {
  final Map<String, Set<String>> _connections = {};
  final Map<String, DateTime> _lastSeen = {};
  final Map<String, StreamController<UserPresence>> _presenceControllers = {};
  final Map<String, Map<String, bool>> _typing = {};
  final Map<String, StreamController<bool>> _typingControllers = {};

  final List<({String chatId, String uid, bool isTyping})> typingCalls = [];
  String? activeUid;

  void addDeviceConnection(String uid, String connectionId) {
    _connections.putIfAbsent(uid, () => <String>{}).add(connectionId);
    _emitPresence(uid);
  }

  void removeDeviceConnection(String uid, String connectionId, {DateTime? at}) {
    _connections[uid]?.remove(connectionId);
    if ((_connections[uid]?.isEmpty ?? true)) {
      _lastSeen[uid] = at ?? DateTime.now();
    }
    _emitPresence(uid);
  }

  void setPeerTypingRemote({
    required String chatId,
    required String peerUid,
    required bool isTyping,
  }) {
    _typing.putIfAbsent(chatId, () => {})[peerUid] = isTyping;
    _typingControllers['${chatId}_$peerUid']?.add(isTyping);
  }

  UserPresence currentPresence(String uid) {
    final isOnline = _connections[uid]?.isNotEmpty ?? false;
    return UserPresence(isOnline: isOnline, lastSeen: _lastSeen[uid]);
  }

  void _emitPresence(String uid) {
    _presenceControllers[uid]?.add(currentPresence(uid));
  }

  @override
  Future<void> startPresence(String uid) async {
    activeUid = uid;
    addDeviceConnection(uid, 'primary_device');
  }

  @override
  Future<void> stopPresence(String uid) async {
    removeDeviceConnection(uid, 'primary_device');
  }

  @override
  Stream<UserPresence> watchUserPresence(String uid) {
    final ctrl = _presenceControllers.putIfAbsent(
      uid,
      () => StreamController<UserPresence>.broadcast(),
    );
    return Stream.multi((controller) {
      controller.add(currentPresence(uid));
      final sub = ctrl.stream.listen((event) {
        if (!controller.isClosed) controller.add(event);
      });
      controller.onCancel = sub.cancel;
    });
  }

  @override
  Future<void> setTyping({
    required String chatId,
    required String uid,
    required bool isTyping,
  }) async {
    final isParticipant =
        chatId.startsWith('${uid}_') || chatId.endsWith('_$uid');
    if (!isParticipant) {
      throw StateError('permission-denied');
    }
    typingCalls.add((chatId: chatId, uid: uid, isTyping: isTyping));
    _typing.putIfAbsent(chatId, () => {})[uid] = isTyping;
    _typingControllers['${chatId}_$uid']?.add(isTyping);
  }

  @override
  Stream<bool> watchPeerTyping({
    required String chatId,
    required String peerUid,
  }) {
    final key = '${chatId}_$peerUid';
    final ctrl = _typingControllers.putIfAbsent(
      key,
      () => StreamController<bool>.broadcast(),
    );
    return Stream.multi((controller) {
      controller.add(_typing[chatId]?[peerUid] ?? false);
      final sub = ctrl.stream.listen((event) {
        if (!controller.isClosed) controller.add(event);
      });
      controller.onCancel = sub.cancel;
    });
  }

  void dispose() {
    for (final c in _presenceControllers.values) {
      c.close();
    }
    for (final c in _typingControllers.values) {
      c.close();
    }
  }
}

void main() {
  group('UserPresence & multi-device presence lifecycle', () {
    test('formats online, recent, today, yesterday, and unavailable labels', () {
      final now = DateTime(2026, 12, 16, 15, 0);
      expect(const UserPresence(isOnline: true).formatLabel(now: now), 'Online');
      expect(const UserPresence().formatLabel(now: now), isNull);
      expect(
        UserPresence(lastSeen: DateTime(2026, 12, 16, 14, 59))
            .formatLabel(now: now),
        'Last seen recently',
      );
      expect(
        UserPresence(lastSeen: DateTime(2026, 12, 16, 10, 5))
            .formatLabel(now: now),
        'Last seen today at 10:05',
      );
      expect(
        UserPresence(lastSeen: DateTime(2026, 12, 15, 20, 30))
            .formatLabel(now: now),
        'Last seen yesterday at 20:30',
      );
    });

    test('supports multiple devices and rejects unauthorized typing access',
        () async {
      final repo = FakePresenceRepository();
      addTearDown(repo.dispose);

      // User A logs in on 2 devices.
      repo.addDeviceConnection('uid_a', 'device_1');
      repo.addDeviceConnection('uid_a', 'device_2');
      expect(repo.currentPresence('uid_a').isOnline, true);

      // Device 1 disconnects -> still online because Device 2 is connected.
      repo.removeDeviceConnection('uid_a', 'device_1');
      expect(repo.currentPresence('uid_a').isOnline, true);

      // Device 2 disconnects -> offline and lastSeen recorded.
      repo.removeDeviceConnection('uid_a', 'device_2');
      expect(repo.currentPresence('uid_a').isOnline, false);
      expect(repo.currentPresence('uid_a').lastSeen, isNotNull);

      // Non-participant cannot write typing state.
      await expectLater(
        repo.setTyping(
          chatId: 'uid_a_uid_b',
          uid: 'uid_intruder',
          isTyping: true,
        ),
        throwsStateError,
      );
    });

    test('TypingDebouncer batches keystrokes and clears on inactivity or send',
        () async {
      final repo = FakePresenceRepository();
      addTearDown(repo.dispose);

      final debouncer = TypingDebouncer(
        repository: repo,
        chatId: 'uid_a_uid_b',
        uid: 'uid_a',
        inactivityDuration: const Duration(milliseconds: 50),
      );

      debouncer.onTextChanged('H');
      debouncer.onTextChanged('He');
      debouncer.onTextChanged('Hello');
      // Only a single true write across multiple keystrokes!
      expect(repo.typingCalls.length, 1);
      expect(repo.typingCalls.single.isTyping, true);

      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(repo.typingCalls.length, 2);
      expect(repo.typingCalls.last.isTyping, false);

      debouncer.dispose();
    });
  });

  testWidgets(
    'ChatDetailScreen shows online status, last seen on disconnect, and typing indicator',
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
      final fakePresenceRepo = FakePresenceRepository();
      fakePresenceRepo.addDeviceConnection('uid_b', 'maya_phone');

      await fakeChatRepo.ensureConversation(
        currentUid: 'uid_a',
        peerUid: 'uid_b',
      );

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

      await tester.tap(find.text('Maya Lin'));
      await tester.pumpAndSettle();

      // Peer is online.
      expect(find.text('Online'), findsOneWidget);

      // Peer starts typing -> shows typing... and TypingIndicatorBubble.
      fakePresenceRepo.setPeerTypingRemote(
        chatId: 'uid_a_uid_b',
        peerUid: 'uid_b',
        isTyping: true,
      );
      await tester.pumpAndSettle();
      expect(find.text('typing...'), findsOneWidget);
      expect(find.text('Maya Lin is typing...'), findsOneWidget);

      // Peer stops typing and disconnects -> shows Last seen recently.
      fakePresenceRepo.setPeerTypingRemote(
        chatId: 'uid_a_uid_b',
        peerUid: 'uid_b',
        isTyping: false,
      );
      fakePresenceRepo.removeDeviceConnection('uid_b', 'maya_phone');
      await tester.pumpAndSettle();
      expect(find.text('Last seen recently'), findsOneWidget);

      // Local user types and sends -> clears typing state.
      await tester.enterText(find.byType(TextField), 'Hey Maya');
      expect(
        fakePresenceRepo.typingCalls.any((c) => c.uid == 'uid_a' && c.isTyping),
        true,
      );
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pumpAndSettle();
      expect(fakePresenceRepo.typingCalls.last.isTyping, false);
    },
  );
}
