import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/constants/route_constants.dart';
import '../../../core/theme/theme_provider.dart';
import '../../../shared/widgets/user_avatar.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../chats/presentation/widgets/chat_appearance_sheet.dart';
import '../../notifications/presentation/notification_settings_provider.dart';
import '../../profile/presentation/profile_controller.dart';
import '../../users/presentation/block_controller.dart';

/// Application settings screen with account, theme, notifications, privacy, and logout.
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final themeMode = ref.watch(themeModeProvider);
    final notificationsEnabled = ref.watch(notificationsEnabledProvider);
    final profile = ref.watch(profileControllerProvider).profile;
    final authState = ref.watch(authControllerProvider);
    final blockedCount = ref.watch(blockedUserIdsProvider).value?.length ?? 0;
    final displayName = (profile?.name.isNotEmpty ?? false)
        ? profile!.name
        : ((authState.user?.displayName.isNotEmpty ?? false)
            ? authState.user!.displayName
            : 'ChatConnect User');
    final about = profile?.about ??
        authState.user?.about ??
        'Available on ChatConnect';
    final avatarColorValue = profile?.avatarColorValue;
    final avatarInitials = profile?.avatarInitials;

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        padding: const EdgeInsets.all(AppConstants.spaceMd),
        children: [
          Card(
            child: ListTile(
              contentPadding: const EdgeInsets.symmetric(
                horizontal: AppConstants.spaceMd,
                vertical: AppConstants.spaceSm,
              ),
              leading: UserAvatar(
                name: displayName,
                initials: avatarInitials,
                imageUrl: profile?.avatarUrl,
                backgroundColor:
                    avatarColorValue != null ? Color(avatarColorValue) : null,
                radius: 24,
              ),
              title: Text(
                displayName,
                style: theme.textTheme.titleMedium,
              ),
              subtitle: Text(
                about,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => context.pushNamed(RouteConstants.profileName),
            ),
          ),
          const SizedBox(height: AppConstants.spaceLg),
          Text(
            'Account & Preferences',
            style: theme.textTheme.titleSmall?.copyWith(
              color: theme.colorScheme.primary,
            ),
          ),
          const SizedBox(height: AppConstants.spaceSm),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.manage_accounts_outlined),
                  title: const Text('Account'),
                  subtitle: const Text('Profile details and username'),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => context.pushNamed(RouteConstants.profileName),
                ),
                const Divider(),
                SwitchListTile(
                  secondary: const Icon(Icons.notifications_outlined),
                  title: const Text('Notifications'),
                  subtitle: const Text('Message & group push alerts'),
                  value: notificationsEnabled,
                  onChanged: (value) => ref
                      .read(notificationsEnabledProvider.notifier)
                      .setEnabled(value),
                ),
                const Divider(),
                ListTile(
                  leading: const Icon(Icons.lock_outline_rounded),
                  title: const Text('Privacy'),
                  subtitle: const Text(
                    'Online status, last seen, and read receipts',
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => context.pushNamed(RouteConstants.privacyName),
                ),
                const Divider(),
                ListTile(
                  leading: const Icon(Icons.block_rounded),
                  title: const Text('Blocked users'),
                  subtitle: Text(
                    blockedCount == 0
                        ? 'No blocked accounts'
                        : '$blockedCount blocked ${blockedCount == 1 ? 'account' : 'accounts'}',
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () =>
                      context.pushNamed(RouteConstants.blockedUsersName),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppConstants.spaceLg),
          Text(
            'Appearance',
            style: theme.textTheme.titleSmall?.copyWith(
              color: theme.colorScheme.primary,
            ),
          ),
          const SizedBox(height: AppConstants.spaceSm),
          Card(
            child: RadioGroup<ThemeMode>(
              groupValue: themeMode,
              onChanged: (mode) {
                if (mode != null) {
                  ref.read(themeModeProvider.notifier).setThemeMode(mode);
                }
              },
              child: const Column(
                children: [
                  RadioListTile<ThemeMode>(
                    value: ThemeMode.system,
                    title: Text('System default'),
                  ),
                  Divider(),
                  RadioListTile<ThemeMode>(
                    value: ThemeMode.light,
                    title: Text('Light theme'),
                  ),
                  Divider(),
                  RadioListTile<ThemeMode>(
                    value: ThemeMode.dark,
                    title: Text('Dark theme'),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: AppConstants.spaceSm),
          Card(
            child: ListTile(
              leading: const Icon(Icons.palette_outlined),
              title: const Text('Chat wallpaper & colors'),
              subtitle: const Text('Default background & bubble accent'),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => showChatAppearanceSheet(context),
            ),
          ),
          const SizedBox(height: AppConstants.spaceLg),
          Card(
            child: ListTile(
              leading: Icon(
                Icons.logout_rounded,
                color: theme.colorScheme.error,
              ),
              title: Text(
                'Log out',
                style: theme.textTheme.titleMedium?.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
              onTap: () async {
                await ref.read(authControllerProvider.notifier).signOut();
              },
            ),
          ),
        ],
      ),
    );
  }
}
