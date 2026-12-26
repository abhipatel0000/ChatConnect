import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/utils/app_result.dart';
import '../../../shared/widgets/app_empty_state.dart';
import '../../../shared/widgets/app_error_view.dart';
import '../../../shared/widgets/app_loading_indicator.dart';
import '../../../shared/widgets/user_avatar.dart';
import '../../auth/presentation/auth_controller.dart';
import 'block_controller.dart';

/// Displays the signed-in user's blocked users list with one-tap unblock.
class BlockedUsersScreen extends ConsumerWidget {
  const BlockedUsersScreen({super.key});

  Future<void> _unblock(
    BuildContext context,
    WidgetRef ref, {
    required String targetUid,
    required String username,
  }) async {
    final currentUid = ref.read(authControllerProvider).user?.uid ?? '';
    if (currentUid.isEmpty) return;

    final result = await ref.read(blockRepositoryProvider).unblockUser(
          currentUid: currentUid,
          targetUid: targetUid,
        );
    if (!context.mounted) return;
    final message = result is AppError<void>
        ? result.failure.message
        : 'Unblocked @$username';
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final blockedAsync = ref.watch(blockedUsersProfilesProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Blocked Users')),
      body: blockedAsync.when(
        loading: () =>
            const AppLoadingIndicator(message: 'Loading blocked users...'),
        error: (_, _) => AppErrorView(
          title: 'Unable to load blocked users',
          message: 'Check your connection and try again.',
          onRetry: () => ref.invalidate(blockedUsersProfilesProvider),
        ),
        data: (users) {
          if (users.isEmpty) {
            return const AppEmptyState(
              icon: Icons.block_rounded,
              title: 'No blocked users',
              message:
                  'Users you block will appear here. They cannot message you while blocked.',
            );
          }

          return ListView.separated(
            padding: const EdgeInsets.all(AppConstants.spaceMd),
            itemCount: users.length,
            separatorBuilder: (_, _) => const SizedBox(height: 8),
            itemBuilder: (context, index) {
              final user = users[index];
              return Card(
                child: ListTile(
                  leading: UserAvatar(
                    name: user.name,
                    initials: user.avatarInitials,
                    imageUrl: user.avatarUrl,
                    backgroundColor: Color(user.avatarColorValue),
                    radius: 22,
                  ),
                  title: Text(user.name),
                  subtitle: Text('@${user.username}'),
                  trailing: OutlinedButton(
                    onPressed: () => _unblock(
                      context,
                      ref,
                      targetUid: user.uid,
                      username: user.username,
                    ),
                    child: const Text('Unblock'),
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}
