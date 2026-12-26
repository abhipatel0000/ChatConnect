import 'dart:async';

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
import 'package:chat_connect/features/users/domain/block_repository.dart';
import 'package:chat_connect/features/users/domain/discovered_user.dart';
import 'package:chat_connect/features/users/presentation/block_controller.dart';
import 'package:chat_connect/shared/models/app_user.dart';

import 'auth_test.dart';
import 'messaging_test.dart';
import 'presence_test.dart';
import 'profile_test.dart';

class FakeBlockRepository implements BlockRepository {
  final Map<String, Set<String>> _blockedByUid = {};
  final _controller = StreamController<void>.broadcast();

  @override
  Stream<Set<String>> watchBlockedUserIds(String currentUid) {
    Set<String> current() =>
        Set<String>.unmodifiable(_blockedByUid[currentUid] ?? const <String>{});

    return Stream.multi((ctrl) {
      ctrl.add(current());
      final sub = _controller.stream.listen((_) {
        if (!ctrl.isClosed) ctrl.add(current());
      });
      ctrl.onCancel = sub.cancel;
    });
  }

  @override
  Future<AppResult<void>> blockUser({
    required String currentUid,
    required String targetUid,
  }) async {
    if (currentUid == targetUid) {
      return const AppError(AppFailure(message: 'Cannot block yourself.'));
    }
    _blockedByUid.putIfAbsent(currentUid, () => <String>{}).add(targetUid);
    _controller.add(null);
    return const AppSuccess(null);
  }

  @override
  Future<AppResult<void>> unblockUser({
    required String currentUid,
    required String targetUid,
  }) async {
    _blockedByUid[currentUid]?.remove(targetUid);
    _controller.add(null);
    return const AppSuccess(null);
  }

  void dispose() {
    _controller.close();
  }
}

void main() {
  testWidgets(
    'ChatDetailScreen allows editing/deleting messages and blocking/unblocking a user',
    (tester) async {
      final fakeAuthRepo = FakeAuthRepository(
        initialUser: const AppUser(
          uid: 'uid_a',
          displayName: 'Alex Rivera',
          email: 'alex@example.com',
        ),
      );
      final fakeUserRepo = FakeUserRepository(
        seedProfiles: {
          'uid_a': const UserModel(
            uid: 'uid_a',
            name: 'Alex Rivera',
            username: 'alex_r',
            normalizedUsername: 'alex_r',
            email: 'alex@example.com',
            about: 'Hey there',
            avatarInitials: 'AR',
            avatarColorValue: 0xFF0F766E,
          ),
        },
      );
      final fakeChatRepo = FakeChatRepository(
        peers: {
          'uid_b': const DiscoveredUser(
            uid: 'uid_b',
            name: 'Maya Lin',
            username: 'maya_l',
            about: 'Designer',
            avatarInitials: 'ML',
            avatarColorValue: 0xFF0284C7,
          ),
        },
      );
      final fakePresenceRepo = FakePresenceRepository();
      final fakeBlockRepo = FakeBlockRepository();
      addTearDown(() {
        fakeAuthRepo.dispose();
        fakeUserRepo.dispose();
        fakeChatRepo.dispose();
        fakePresenceRepo.dispose();
        fakeBlockRepo.dispose();
      });

      await fakeChatRepo.sendTextMessage(
        chatId: 'uid_a_uid_b',
        messageId: 'm_out_1',
        senderId: 'uid_a',
        peerUid: 'uid_b',
        text: 'Hello Maya',
      );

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
            blockRepositoryProvider.overrideWithValue(fakeBlockRepo),
          ],
          child: const ChatConnectApp(),
        ),
      );
      await tester.pumpAndSettle();

      // Open chat with Maya Lin.
      await tester.tap(find.text('Maya Lin'));
      await tester.pumpAndSettle();
      expect(find.text('Hello Maya'), findsOneWidget);

      // Long-press outgoing message -> Edit -> save updated text.
      await tester.longPress(find.text('Hello Maya'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();
      expect(find.text('Editing message'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'Hello Maya updated');
      await tester.tap(find.byTooltip('Save edit'));
      await tester.pumpAndSettle();

      expect(find.text('Hello Maya updated'), findsOneWidget);
      expect(find.text('Edited • '), findsOneWidget);

      // Long-press edited message -> Delete for everyone -> confirm.
      await tester.longPress(find.text('Hello Maya updated'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete for everyone'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();

      expect(find.text('You deleted this message'), findsOneWidget);
      expect(find.text('Hello Maya updated'), findsNothing);

      // Block user from AppBar menu.
      await tester.tap(find.byTooltip('More options'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Block user'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Block'));
      await tester.pumpAndSettle();

      expect(find.text('You blocked @maya_l.'), findsOneWidget);
      expect(find.text('Unblock'), findsOneWidget);

      // Wait for the confirmation SnackBar to dismiss before tapping Unblock.
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();

      // Unblock from banner.
      await tester.tap(find.text('Unblock'));
      await tester.pumpAndSettle();
      expect(find.text('You blocked @maya_l.'), findsNothing);
    },
  );
}
