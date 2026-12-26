import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/constants/route_constants.dart';
import '../../../core/utils/app_result.dart';
import '../../../shared/models/chat_models.dart';
import '../../../shared/widgets/app_button.dart';
import '../../../shared/widgets/user_avatar.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../chats/presentation/chat_list_controller.dart';
import '../../presence/domain/presence_model.dart';
import '../../presence/presentation/presence_controller.dart';
import '../domain/discovered_user.dart';
import 'block_controller.dart';
import 'user_discovery_controller.dart';

/// Displays public profile details for a discovered ChatConnect user (no email).
class DiscoveredUserProfileScreen extends ConsumerWidget {
  const DiscoveredUserProfileScreen({
    super.key,
    required this.user,
  });

  final DiscoveredUser user;

  Future<void> _startChat(BuildContext context, WidgetRef ref) async {
    final currentUid = ref.read(authControllerProvider).user?.uid ?? '';
    final result = await ref.read(chatRepositoryProvider).ensureConversation(
          currentUid: currentUid,
          peerUid: user.uid,
        );
    if (!context.mounted) return;
    if (result is AppError) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text((result as AppError).failure.message)),
      );
      return;
    }

    final chatId = ref
        .read(userDiscoveryControllerProvider.notifier)
        .buildConversationId(user.uid);
    final preview = ChatPreview(
      id: chatId,
      peerId: user.uid,
      peerName: user.name,
      peerUsername: user.username,
      avatarColorValue: user.avatarColorValue,
      avatarUrl: user.avatarUrl,
      lastMessage: '',
      timestampLabel: 'Now',
      lastSeenLabel: '@${user.username}',
    );
    context.pushNamed(
      RouteConstants.chatDetailName,
      pathParameters: {'chatId': chatId},
      extra: preview,
    );
  }

  Future<void> _toggleBlock(
    BuildContext context,
    WidgetRef ref, {
    required bool isCurrentlyBlocked,
  }) async {
    final currentUid = ref.read(authControllerProvider).user?.uid ?? '';
    if (currentUid.isEmpty) return;

    if (isCurrentlyBlocked) {
      final result = await ref.read(blockRepositoryProvider).unblockUser(
            currentUid: currentUid,
            targetUid: user.uid,
          );
      if (!context.mounted) return;
      final msg = result is AppError<void>
          ? result.failure.message
          : 'Unblocked @${user.username}';
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Block ${user.name}?'),
        content: Text(
          '@${user.username} will no longer be able to send you messages.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(dialogContext).colorScheme.error,
              foregroundColor: Theme.of(dialogContext).colorScheme.onError,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Block'),
          ),
        ],
      ),
    );

    if (confirmed == true && context.mounted) {
      final result = await ref.read(blockRepositoryProvider).blockUser(
            currentUid: currentUid,
            targetUid: user.uid,
          );
      if (!context.mounted) return;
      final msg = result is AppError<void>
          ? result.failure.message
          : 'Blocked @${user.username}';
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final isBlocked = ref.watch(isUserBlockedProvider(user.uid));
    final presence = ref
            .watch(userPresenceProvider(user.uid))
            .value ??
        const UserPresence();
    final presenceLabel = presence.formatLabel();

    return Scaffold(
      appBar: AppBar(title: const Text('Public Profile')),
      body: ListView(
        padding: const EdgeInsets.all(AppConstants.spaceLg),
        children: [
          Center(
            child: UserAvatar(
              name: user.name,
              initials: user.avatarInitials,
              imageUrl: user.avatarUrl,
              backgroundColor: Color(user.avatarColorValue),
              radius: 48,
              isOnline: presence.isOnline,
              showOnlineIndicator: true,
            ),
          ),
          const SizedBox(height: AppConstants.spaceMd),
          Center(
            child: Text(
              user.name,
              style: theme.textTheme.headlineSmall,
              textAlign: TextAlign.center,
            ),
          ),
          const SizedBox(height: AppConstants.spaceXs),
          Center(
            child: Text(
              '@${user.username}',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.primary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          if (presenceLabel != null) ...[
            const SizedBox(height: AppConstants.spaceXs),
            Center(
              child: Text(
                presenceLabel,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: presence.isOnline
                      ? theme.colorScheme.primary
                      : theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
          const SizedBox(height: AppConstants.spaceXl),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.alternate_email_rounded),
                  title: const Text('Username'),
                  subtitle: Text('@${user.username}'),
                ),
                const Divider(),
                ListTile(
                  leading: const Icon(Icons.info_outline_rounded),
                  title: const Text('About'),
                  subtitle: Text(user.about),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppConstants.spaceLg),
          if (!isBlocked) ...[
            AppButton(
              label: 'Start Chat',
              icon: Icons.chat_bubble_outline_rounded,
              onPressed: () => _startChat(context, ref),
            ),
            const SizedBox(height: AppConstants.spaceSm),
          ],
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: isBlocked
                  ? theme.colorScheme.primary
                  : theme.colorScheme.error,
              side: BorderSide(
                color: isBlocked
                    ? theme.colorScheme.primary
                    : theme.colorScheme.error,
              ),
              minimumSize: const Size.fromHeight(48),
            ),
            onPressed: () => _toggleBlock(
              context,
              ref,
              isCurrentlyBlocked: isBlocked,
            ),
            icon: Icon(
              isBlocked ? Icons.lock_open_rounded : Icons.block_rounded,
            ),
            label: Text(isBlocked ? 'Unblock User' : 'Block User'),
          ),
        ],
      ),
    );
  }
}
