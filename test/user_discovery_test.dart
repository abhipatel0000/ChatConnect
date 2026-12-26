import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:chat_connect/app.dart';
import 'package:chat_connect/core/services/firebase_service.dart';
import 'package:chat_connect/core/utils/app_result.dart';
import 'package:chat_connect/features/auth/presentation/auth_controller.dart';
import 'package:chat_connect/features/chats/presentation/chat_list_controller.dart';
import 'package:chat_connect/features/presence/presentation/presence_controller.dart';
import 'package:chat_connect/features/profile/domain/user_model.dart';
import 'package:chat_connect/features/profile/presentation/profile_controller.dart';
import 'package:chat_connect/features/users/domain/discovered_user.dart';
import 'package:chat_connect/features/users/domain/qr_friend_payload.dart';
import 'package:chat_connect/features/users/domain/user_discovery_repository.dart';
import 'package:chat_connect/features/users/presentation/user_discovery_controller.dart';
import 'package:chat_connect/shared/models/app_user.dart';

import 'auth_test.dart';
import 'messaging_test.dart';
import 'presence_test.dart';
import 'profile_test.dart';

class FakeUserDiscoveryRepository implements UserDiscoveryRepository {
  FakeUserDiscoveryRepository({
    Map<String, DiscoveredUser>? usersByNormalizedUsername,
  }) : _users = Map<String, DiscoveredUser>.from(
          usersByNormalizedUsername ?? {},
        );

  final Map<String, DiscoveredUser> _users;
  String? lastQueriedUsername;

  @override
  Future<AppResult<DiscoveredUser?>> findUserByUsername({
    required String normalizedUsername,
  }) async {
    lastQueriedUsername = normalizedUsername;
    return AppSuccess(_users[normalizedUsername]);
  }

  @override
  String buildDirectConversationId({
    required String currentUid,
    required String peerUid,
  }) {
    final ids = [currentUid, peerUid]..sort();
    return '${ids[0]}_${ids[1]}';
  }
}

void main() {
  testWidgets(
    'UsersScreen performs exact case-insensitive username search without exposing email',
    (WidgetTester tester) async {
      final fakeAuthRepo = FakeAuthRepository(
        initialUser: const AppUser(
          uid: 'uid_me',
          displayName: 'Aarav Mehta',
          email: 'aarav@example.com',
        ),
      );
      final fakeUserRepo = FakeUserRepository(
        seedProfiles: {
          'uid_me': const UserModel(
            uid: 'uid_me',
            name: 'Aarav Mehta',
            username: 'aarav_m',
            normalizedUsername: 'aarav_m',
            email: 'aarav@example.com',
            avatarInitials: 'AM',
          ),
        },
      );
      final fakeDiscoveryRepo = FakeUserDiscoveryRepository(
        usersByNormalizedUsername: {
          'maya_lin': const DiscoveredUser(
            uid: 'uid_maya',
            name: 'Maya Lin',
            username: 'Maya_Lin',
            avatarInitials: 'ML',
            about: 'Product Designer',
          ),
        },
      );

      final fakeChatRepo = FakeChatRepository();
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
            userDiscoveryRepositoryProvider.overrideWithValue(
              fakeDiscoveryRepo,
            ),
            chatRepositoryProvider.overrideWithValue(fakeChatRepo),
            presenceRepositoryProvider.overrideWithValue(fakePresenceRepo),
          ],
          child: const ChatConnectApp(),
        ),
      );

      await tester.pump(const Duration(milliseconds: 1000));
      await tester.pumpAndSettle();

      await tester.tap(find.text('People'));
      await tester.pumpAndSettle();
      expect(find.text('Find People'), findsOneWidget);

      // Invalid username.
      await tester.enterText(find.byType(TextFormField).first, 'ab');
      await tester.tap(find.text('Search'));
      await tester.pumpAndSettle();
      expect(
        find.text('Username must be 3–20 characters (letters, numbers, . or _).'),
        findsOneWidget,
      );

      // Self-search blocked (case-insensitive).
      await tester.enterText(find.byType(TextFormField).first, '@AARAV_M');
      await tester.tap(find.text('Search'));
      await tester.pumpAndSettle();
      expect(
        find.text('You cannot search for your own username.'),
        findsOneWidget,
      );

      // Unknown username.
      await tester.enterText(find.byType(TextFormField).first, 'unknown_user');
      await tester.tap(find.text('Search'));
      await tester.pumpAndSettle();
      expect(find.text('User not found'), findsOneWidget);

      // Exact case-insensitive match -> View Profile -> Start Chat.
      await tester.enterText(find.byType(TextFormField).first, '@MAYA_LIN');
      await tester.tap(find.text('Search'));
      await tester.pumpAndSettle();
      expect(fakeDiscoveryRepo.lastQueriedUsername, 'maya_lin');
      expect(find.text('Maya Lin'), findsOneWidget);
      expect(find.text('@Maya_Lin'), findsOneWidget);

      await tester.tap(find.text('View Profile'));
      await tester.pumpAndSettle();
      expect(find.text('Public Profile'), findsOneWidget);

      await tester.tap(find.text('Start Chat'));
      await tester.pumpAndSettle();
      expect(find.text('Maya Lin'), findsOneWidget);
    },
  );

  test('QrFriendPayload encodes and parses ChatConnect friend QR codes', () {
    expect(
      QrFriendPayload.buildPayload('@Maya_Lin'),
      'chatconnect://user/maya_lin',
    );
    expect(
      QrFriendPayload.parseUsername('chatconnect://user/Maya_Lin'),
      'maya_lin',
    );
    expect(QrFriendPayload.parseUsername('@Aarav.M'), 'aarav.m');
    expect(QrFriendPayload.parseUsername('https://example.com/user/foo'), isNull);
    expect(QrFriendPayload.parseUsername('ab'), isNull);
    expect(QrFriendPayload.parseUsername(''), isNull);
  });
}
