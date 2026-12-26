import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:chat_connect/app.dart';
import 'package:chat_connect/core/services/firebase_service.dart';
import 'package:chat_connect/features/auth/presentation/auth_controller.dart';
import 'package:chat_connect/features/chats/presentation/chat_list_controller.dart';
import 'package:chat_connect/features/presence/presentation/presence_controller.dart';
import 'package:chat_connect/features/profile/domain/user_model.dart';
import 'package:chat_connect/features/profile/presentation/profile_controller.dart';
import 'package:chat_connect/shared/models/app_user.dart';

import 'auth_test.dart';
import 'messaging_test.dart';
import 'presence_test.dart';
import 'profile_test.dart';

Widget _buildTestApp(
  FakeAuthRepository fakeAuthRepo,
  FakeUserRepository fakeUserRepo,
  FakeChatRepository fakeChatRepo,
  FakePresenceRepository fakePresenceRepo,
) {
  return ProviderScope(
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
  );
}

void main() {
  testWidgets(
    'Login screen defaults to Mobile Number and toggles to Email/Password on button tap',
    (WidgetTester tester) async {
      final fakeAuthRepo = FakeAuthRepository();
      final fakeUserRepo = FakeUserRepository();
      final fakeChatRepo = FakeChatRepository();
      final fakePresenceRepo = FakePresenceRepository();
      addTearDown(() {
        fakeAuthRepo.dispose();
        fakeUserRepo.dispose();
        fakeChatRepo.dispose();
        fakePresenceRepo.dispose();
      });

      await tester.pumpWidget(
        _buildTestApp(
          fakeAuthRepo,
          fakeUserRepo,
          fakeChatRepo,
          fakePresenceRepo,
        ),
      );
      await tester.pump(const Duration(milliseconds: 1000));
      await tester.pumpAndSettle();

      // Default view: Mobile Number section only + divider + compact Email/Password button.
      expect(find.text('Welcome Back'), findsOneWidget);
      expect(find.text('Sign in to continue connecting.'), findsOneWidget);
      expect(find.text('+91'), findsOneWidget);
      expect(find.text('Sign In'), findsOneWidget);
      expect(find.text('OR USE ANOTHER SIGN-IN METHOD'), findsOneWidget);
      expect(find.byKey(const Key('switch_to_email_button')), findsOneWidget);
      expect(find.byKey(const Key('email_field')), findsNothing);

      final phoneY = tester
          .getTopLeft(find.byKey(const Key('primary_phone_login_section')))
          .dy;
      final dividerY =
          tester.getTopLeft(find.byKey(const Key('auth_method_divider'))).dy;
      final toggleBtnY = tester
          .getTopLeft(find.byKey(const Key('switch_to_email_button')))
          .dy;

      expect(phoneY, lessThan(dividerY));
      expect(dividerY, lessThan(toggleBtnY));

      // Tap Email/Password button -> replaces mobile section with email form.
      await tester.tap(find.byKey(const Key('switch_to_email_button')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('email_field')), findsOneWidget);
      expect(find.byKey(const Key('password_field')), findsOneWidget);
      expect(find.text('Forgot Password?'), findsOneWidget);
      expect(find.byKey(const Key('primary_phone_login_section')), findsNothing);
      expect(find.byKey(const Key('switch_to_phone_button')), findsOneWidget);

      // Tap Phone Number button -> switches back cleanly to mobile section.
      await tester.ensureVisible(find.byKey(const Key('switch_to_phone_button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('switch_to_phone_button')));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('primary_phone_login_section')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('email_field')), findsNothing);
    },
  );

  testWidgets(
    'Phone OTP flow: invalid OTP rejected, valid OTP accepted -> Profile Setup -> Home',
    (WidgetTester tester) async {
      final fakeAuthRepo = FakeAuthRepository(testOtpCode: '123456');
      final fakeUserRepo = FakeUserRepository();
      final fakeChatRepo = FakeChatRepository();
      final fakePresenceRepo = FakePresenceRepository();
      addTearDown(() {
        fakeAuthRepo.dispose();
        fakeUserRepo.dispose();
        fakeChatRepo.dispose();
        fakePresenceRepo.dispose();
      });

      await tester.pumpWidget(
        _buildTestApp(
          fakeAuthRepo,
          fakeUserRepo,
          fakeChatRepo,
          fakePresenceRepo,
        ),
      );
      await tester.pump(const Duration(milliseconds: 1000));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('phone_number_field')),
        '9876543210',
      );
      await tester.tap(find.byKey(const Key('continue_with_phone_button')));
      await tester.pumpAndSettle();

      // Dedicated OTP screen appears.
      expect(find.text('Verify Your Number'), findsOneWidget);
      expect(find.textContaining('+91 •••••• 3210'), findsOneWidget);

      // Enter invalid OTP -> rejected.
      for (var i = 0; i < 6; i++) {
        await tester.enterText(find.byKey(Key('otp_digit_$i')), '0');
      }
      await tester.tap(find.byKey(const Key('verify_otp_button')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Invalid OTP'), findsOneWidget);

      // Enter valid OTP -> navigates to Profile Setup for new phone-only user.
      const validCode = '123456';
      for (var i = 0; i < 6; i++) {
        await tester.enterText(find.byKey(Key('otp_digit_$i')), validCode[i]);
      }
      await tester.tap(find.byKey(const Key('verify_otp_button')));
      await tester.pumpAndSettle();

      expect(find.text('Complete your profile'), findsOneWidget);
      await tester.enterText(find.byType(TextFormField).at(0), 'Priya Sharma');
      await tester.enterText(find.byType(TextFormField).at(1), 'priya_sharma');
      await tester.ensureVisible(find.text('Continue'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();

      expect(find.text('No conversations yet'), findsOneWidget);
    },
  );

  testWidgets(
    'Email registration -> Profile Setup (username + initials) -> Home -> Logout -> Login',
    (WidgetTester tester) async {
      final fakeAuthRepo = FakeAuthRepository();
      final fakeUserRepo = FakeUserRepository();
      final fakeChatRepo = FakeChatRepository();
      final fakePresenceRepo = FakePresenceRepository();
      addTearDown(() {
        fakeAuthRepo.dispose();
        fakeUserRepo.dispose();
        fakeChatRepo.dispose();
        fakePresenceRepo.dispose();
      });

      await tester.pumpWidget(
        _buildTestApp(
          fakeAuthRepo,
          fakeUserRepo,
          fakeChatRepo,
          fakePresenceRepo,
        ),
      );

      // Splash navigates to redesigned login screen when unauthenticated.
      expect(find.text('ChatConnect'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 1000));
      await tester.pumpAndSettle();

      expect(find.text('Welcome Back'), findsOneWidget);

      // Tap Email/Password button to switch to email form.
      await tester.tap(find.byKey(const Key('switch_to_email_button')));
      await tester.pumpAndSettle();

      // Switch to Create Account mode.
      await tester.ensureVisible(
        find.text('New to ChatConnect? Create an account'),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('New to ChatConnect? Create an account'));
      await tester.pumpAndSettle();
      expect(find.text('Create account with Email'), findsOneWidget);

      await tester.enterText(
        find.byKey(const Key('email_field')),
        'aarav@example.com',
      );
      await tester.enterText(
        find.byKey(const Key('password_field')),
        'secret123',
      );
      await tester.enterText(
        find.byKey(const Key('confirm_password_field')),
        'secret123',
      );
      await tester.ensureVisible(find.byKey(const Key('email_submit_button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('email_submit_button')));
      await tester.pumpAndSettle();

      // New user -> Profile Setup.
      expect(find.text('Complete your profile'), findsOneWidget);
      await tester.enterText(find.byType(TextFormField).at(0), 'Aarav Mehta');
      await tester.enterText(find.byType(TextFormField).at(1), 'aarav_mehta');
      await tester.ensureVisible(find.text('Continue'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();

      // Home screen (empty conversations state).
      expect(find.text('No conversations yet'), findsOneWidget);

      // Settings -> Logout.
      await tester.tap(find.text('Settings'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Log out'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Log out'));
      await tester.pumpAndSettle();

      expect(find.text('Welcome Back'), findsOneWidget);

      // Switch to Email/Password and log back in -> goes directly to Home.
      await tester.tap(find.byKey(const Key('switch_to_email_button')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('email_field')),
        'aarav@example.com',
      );
      await tester.enterText(
        find.byKey(const Key('password_field')),
        'secret123',
      );
      await tester.ensureVisible(find.byKey(const Key('email_submit_button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('email_submit_button')));
      await tester.pumpAndSettle();

      expect(find.text('No conversations yet'), findsOneWidget);
    },
  );

  testWidgets(
    'App restart with existing authenticated user restores session directly to Home',
    (WidgetTester tester) async {
      final fakeAuthRepo = FakeAuthRepository(
        initialUser: const AppUser(
          uid: 'uid_existing',
          displayName: 'Maya Lin',
          email: 'maya@example.com',
        ),
      );
      final fakeUserRepo = FakeUserRepository(
        seedProfiles: {
          'uid_existing': const UserModel(
            uid: 'uid_existing',
            name: 'Maya Lin',
            username: 'maya_lin',
            normalizedUsername: 'maya_lin',
            email: 'maya@example.com',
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
        _buildTestApp(
          fakeAuthRepo,
          fakeUserRepo,
          fakeChatRepo,
          fakePresenceRepo,
        ),
      );
      await tester.pump(const Duration(milliseconds: 1000));
      await tester.pumpAndSettle();

      expect(find.text('ChatConnect'), findsOneWidget);
      expect(find.text('Welcome Back'), findsNothing);
    },
  );
}
