import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/auth/domain/auth_state.dart';
import '../../features/auth/presentation/auth_controller.dart';
import '../../features/auth/presentation/email_auth_screen.dart';
import '../../features/auth/presentation/link_phone_screen.dart';
import '../../features/auth/presentation/otp_verification_screen.dart';
import '../../features/auth/presentation/profile_setup_screen.dart';
import '../../features/auth/presentation/splash_screen.dart';
import '../../features/chats/presentation/chat_detail_screen.dart';
import '../../features/chats/presentation/chats_screen.dart';
import '../../features/chats/presentation/create_group_screen.dart';
import '../../features/chats/presentation/group_info_screen.dart';
import '../../features/profile/domain/profile_state.dart';
import '../../features/profile/presentation/profile_controller.dart';
import '../../features/profile/presentation/profile_screen.dart';
import '../../features/settings/presentation/privacy_screen.dart';
import '../../features/settings/presentation/settings_screen.dart';
import '../../features/users/domain/discovered_user.dart';
import '../../features/users/presentation/blocked_users_screen.dart';
import '../../features/users/presentation/discovered_user_profile_screen.dart';
import '../../features/users/presentation/users_screen.dart';
import '../../shared/models/chat_models.dart';
import '../../shared/widgets/app_scaffold.dart';
import '../constants/route_constants.dart';

class _RouterRefreshNotifier extends ChangeNotifier {
  void refresh() => notifyListeners();
}

final goRouterProvider = Provider<GoRouter>((ref) {
  final refreshNotifier = _RouterRefreshNotifier();
  ref.onDispose(refreshNotifier.dispose);

  ref.listen<AuthState>(authControllerProvider, (_, _) {
    refreshNotifier.refresh();
  });
  ref.listen<ProfileState>(profileControllerProvider, (_, _) {
    refreshNotifier.refresh();
  });

  return GoRouter(
    initialLocation: RouteConstants.splashPath,
    refreshListenable: refreshNotifier,
    redirect: (context, state) {
      final authState = ref.read(authControllerProvider);
      final profileState = ref.read(profileControllerProvider);
      final location = state.matchedLocation;

      if (authState.status == AuthStatus.initial) {
        return location == RouteConstants.splashPath
            ? null
            : RouteConstants.splashPath;
      }

      if (!authState.isAuthenticated) {
        if (location == RouteConstants.loginPath ||
            location == RouteConstants.otpVerificationPath ||
            location == RouteConstants.splashPath) {
          return null;
        }
        return RouteConstants.loginPath;
      }

      if (profileState.status == ProfileStatus.initial ||
          profileState.status == ProfileStatus.loading) {
        return null;
      }

      if (profileState.status == ProfileStatus.needsSetup) {
        return location == RouteConstants.profileSetupPath
            ? null
            : RouteConstants.profileSetupPath;
      }

      if (profileState.status == ProfileStatus.ready) {
        if (location == RouteConstants.loginPath ||
            location == RouteConstants.profileSetupPath ||
            location == RouteConstants.splashPath) {
          return RouteConstants.chatsPath;
        }
      }

      return null;
    },
    routes: [
      GoRoute(
        path: RouteConstants.splashPath,
        name: RouteConstants.splashName,
        builder: (context, state) => const SplashScreen(),
      ),
      GoRoute(
        path: RouteConstants.loginPath,
        name: RouteConstants.loginName,
        builder: (context, state) => const EmailAuthScreen(),
      ),
      GoRoute(
        path: RouteConstants.otpVerificationPath,
        name: RouteConstants.otpVerificationName,
        builder: (context, state) {
          final isLinkingMode = state.extra is bool ? state.extra as bool : false;
          return OtpVerificationScreen(isLinkingMode: isLinkingMode);
        },
      ),
      GoRoute(
        path: RouteConstants.linkPhonePath,
        name: RouteConstants.linkPhoneName,
        builder: (context, state) => const LinkPhoneScreen(),
      ),
      GoRoute(
        path: RouteConstants.profileSetupPath,
        name: RouteConstants.profileSetupName,
        builder: (context, state) => const ProfileSetupScreen(),
      ),
      ShellRoute(
        builder: (context, state, child) {
          return AppShellScaffold(
            currentPath: state.uri.path,
            child: child,
          );
        },
        routes: [
          GoRoute(
            path: RouteConstants.chatsPath,
            name: RouteConstants.chatsName,
            pageBuilder: (context, state) => const NoTransitionPage(
              child: ChatsScreen(),
            ),
          ),
          GoRoute(
            path: RouteConstants.peoplePath,
            name: RouteConstants.peopleName,
            pageBuilder: (context, state) => const NoTransitionPage(
              child: UsersScreen(),
            ),
          ),
          GoRoute(
            path: RouteConstants.settingsPath,
            name: RouteConstants.settingsName,
            pageBuilder: (context, state) => const NoTransitionPage(
              child: SettingsScreen(),
            ),
          ),
        ],
      ),
      GoRoute(
        path: RouteConstants.profilePath,
        name: RouteConstants.profileName,
        builder: (context, state) => const ProfileScreen(),
      ),
      GoRoute(
        path: RouteConstants.privacyPath,
        name: RouteConstants.privacyName,
        builder: (context, state) => const PrivacyScreen(),
      ),
      GoRoute(
        path: RouteConstants.chatDetailPath,
        name: RouteConstants.chatDetailName,
        builder: (context, state) {
          final chatId = state.pathParameters['chatId'] ?? 'chat_1';
          final preview = state.extra is ChatPreview
              ? state.extra as ChatPreview
              : null;
          return ChatDetailScreen(
            chatId: chatId,
            chatPreview: preview,
          );
        },
      ),
      GoRoute(
        path: RouteConstants.discoveredUserProfilePath,
        name: RouteConstants.discoveredUserProfileName,
        builder: (context, state) {
          final user = state.extra is DiscoveredUser
              ? state.extra as DiscoveredUser
              : const DiscoveredUser(
                  uid: '',
                  name: 'ChatConnect User',
                  username: 'user',
                  avatarInitials: 'CU',
                );
          return DiscoveredUserProfileScreen(user: user);
        },
      ),
      GoRoute(
        path: RouteConstants.blockedUsersPath,
        name: RouteConstants.blockedUsersName,
        builder: (context, state) => const BlockedUsersScreen(),
      ),
      GoRoute(
        path: RouteConstants.createGroupPath,
        name: RouteConstants.createGroupName,
        builder: (context, state) => const CreateGroupScreen(),
      ),
      GoRoute(
        path: RouteConstants.groupInfoPath,
        name: RouteConstants.groupInfoName,
        builder: (context, state) {
          final chatId = state.pathParameters['chatId'] ?? '';
          return GroupInfoScreen(chatId: chatId);
        },
      ),
    ],
  );
});
