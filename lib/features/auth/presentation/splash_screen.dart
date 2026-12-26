import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/constants/route_constants.dart';
import '../../../shared/widgets/app_button.dart';
import '../../profile/domain/profile_state.dart';
import '../../profile/presentation/profile_controller.dart';
import '../domain/auth_state.dart';
import 'auth_controller.dart';

/// Initial splash screen that checks Auth + Firestore profile existence.
class SplashScreen extends ConsumerStatefulWidget {
  const SplashScreen({super.key});

  @override
  ConsumerState<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends ConsumerState<SplashScreen> {
  Timer? _timer;
  bool _minDelayElapsed = false;

  @override
  void initState() {
    super.initState();
    _timer = Timer(const Duration(milliseconds: 900), () {
      if (!mounted) return;
      _minDelayElapsed = true;
      _navigateIfReady(
        ref.read(authControllerProvider),
        ref.read(profileControllerProvider),
      );
    });
  }

  void _navigateIfReady(AuthState authState, ProfileState profileState) {
    if (!mounted || !_minDelayElapsed) return;
    if (authState.status == AuthStatus.initial) return;

    if (!authState.isAuthenticated) {
      context.go(RouteConstants.loginPath);
      return;
    }

    switch (profileState.status) {
      case ProfileStatus.ready:
        context.go(RouteConstants.chatsPath);
      case ProfileStatus.needsSetup:
        context.go(RouteConstants.profileSetupPath);
      case ProfileStatus.initial:
      case ProfileStatus.loading:
      case ProfileStatus.saving:
      case ProfileStatus.error:
        break;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final profileState = ref.watch(profileControllerProvider);

    ref.listen<AuthState>(authControllerProvider, (_, next) {
      _navigateIfReady(next, ref.read(profileControllerProvider));
    });
    ref.listen<ProfileState>(profileControllerProvider, (_, next) {
      _navigateIfReady(ref.read(authControllerProvider), next);
    });

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(AppConstants.spaceXl),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  width: 88,
                  height: 88,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(24),
                    boxShadow: [
                      BoxShadow(
                        color: theme.colorScheme.primary.withValues(alpha: 0.28),
                        blurRadius: 20,
                        offset: const Offset(0, 8),
                      ),
                    ],
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(24),
                    child: Image.asset(
                      'assets/images/app_logo.png',
                      fit: BoxFit.cover,
                    ),
                  ),
                ),
                const SizedBox(height: AppConstants.spaceLg),
                Text(
                  AppConstants.appName,
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: AppConstants.spaceSm),
                Text(
                  'Fast, private, connected messaging',
                  style: theme.textTheme.bodyMedium,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: AppConstants.spaceXl),
                if (profileState.status == ProfileStatus.error) ...[
                  Text(
                    profileState.errorMessage ?? 'Unable to load profile.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.error,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: AppConstants.spaceMd),
                  AppButton(
                    label: 'Retry',
                    fullWidth: false,
                    onPressed: () =>
                        ref.read(profileControllerProvider.notifier).reload(),
                  ),
                  const SizedBox(height: AppConstants.spaceSm),
                  TextButton(
                    onPressed: () =>
                        ref.read(authControllerProvider.notifier).signOut(),
                    child: const Text('Sign out & use another account'),
                  ),
                ] else
                  SizedBox(
                    width: 24,
                    height: 24,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.5,
                      color: theme.colorScheme.primary,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
