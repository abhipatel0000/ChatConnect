import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/constants/route_constants.dart';
import '../../users/presentation/block_controller.dart';
import 'privacy_settings_provider.dart';

/// Privacy controls screen for online status, last seen, and read receipts.
class PrivacyScreen extends ConsumerWidget {
  const PrivacyScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final privacy = ref.watch(privacySettingsProvider);
    final notifier = ref.read(privacySettingsProvider.notifier);
    final blockedCount = ref.watch(blockedUserIdsProvider).value?.length ?? 0;

    return Scaffold(
      appBar: AppBar(title: const Text('Privacy')),
      body: ListView(
        padding: const EdgeInsets.all(AppConstants.spaceMd),
        children: [
          Text(
            'Who can see my activity',
            style: theme.textTheme.titleSmall?.copyWith(
              color: theme.colorScheme.primary,
            ),
          ),
          const SizedBox(height: AppConstants.spaceSm),
          Card(
            child: Column(
              children: [
                SwitchListTile(
                  secondary: const Icon(Icons.circle_outlined),
                  title: const Text('Show online status'),
                  subtitle: const Text(
                    'Share when you are active on ChatConnect',
                  ),
                  value: privacy.showOnlineStatus,
                  onChanged: notifier.setShowOnlineStatus,
                ),
                const Divider(),
                SwitchListTile(
                  secondary: const Icon(Icons.schedule_rounded),
                  title: const Text('Show last seen'),
                  subtitle: const Text(
                    'Display your last active time to others',
                  ),
                  value: privacy.showLastSeen,
                  onChanged: notifier.setShowLastSeen,
                ),
              ],
            ),
          ),
          const SizedBox(height: AppConstants.spaceLg),
          Text(
            'Messaging',
            style: theme.textTheme.titleSmall?.copyWith(
              color: theme.colorScheme.primary,
            ),
          ),
          const SizedBox(height: AppConstants.spaceSm),
          Card(
            child: SwitchListTile(
              secondary: const Icon(Icons.done_all_rounded),
              title: const Text('Read receipts'),
              subtitle: const Text(
                'Send read checkmarks when you open 1-on-1 messages',
              ),
              value: privacy.readReceipts,
              onChanged: notifier.setReadReceipts,
            ),
          ),
          const SizedBox(height: AppConstants.spaceSm),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppConstants.spaceSm),
            child: Text(
              'If you turn off online status or last seen, you will not see '
              'that information for other users either. Turning off read '
              'receipts disables them for 1-on-1 chats only.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          const SizedBox(height: AppConstants.spaceLg),
          Text(
            'Connections',
            style: theme.textTheme.titleSmall?.copyWith(
              color: theme.colorScheme.primary,
            ),
          ),
          const SizedBox(height: AppConstants.spaceSm),
          Card(
            child: ListTile(
              leading: const Icon(Icons.block_rounded),
              title: const Text('Blocked users'),
              subtitle: Text(
                blockedCount == 0
                    ? 'No blocked accounts'
                    : '$blockedCount blocked ${blockedCount == 1 ? 'account' : 'accounts'}',
              ),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => context.pushNamed(RouteConstants.blockedUsersName),
            ),
          ),
        ],
      ),
    );
  }
}
