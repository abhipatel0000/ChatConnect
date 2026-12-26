import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/constants/route_constants.dart';
import '../../../core/utils/app_result.dart';
import '../../../shared/widgets/app_loading_indicator.dart';
import '../../../shared/widgets/user_avatar.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../profile/domain/username_helper.dart';
import '../../users/domain/discovered_user.dart';
import '../../users/presentation/user_discovery_controller.dart';
import '../domain/chat_model.dart';
import 'chat_list_controller.dart';

/// Displays group metadata, creator, participants, admin badges, and
/// role-gated administration actions (rename, add/remove, promote/demote, leave).
class GroupInfoScreen extends ConsumerStatefulWidget {
  const GroupInfoScreen({
    super.key,
    required this.chatId,
  });

  final String chatId;

  @override
  ConsumerState<GroupInfoScreen> createState() => _GroupInfoScreenState();
}

class _GroupInfoScreenState extends ConsumerState<GroupInfoScreen> {
  bool _isBusy = false;

  void _showSnack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  Future<void> _renameGroup(ChatModel group) async {
    final newName = await showDialog<String>(
      context: context,
      builder: (_) => _RenameGroupDialog(initialName: group.displayGroupName),
    );
    if (newName == null ||
        newName.isEmpty ||
        newName == group.displayGroupName) {
      return;
    }

    setState(() => _isBusy = true);
    final res = await ref.read(chatRepositoryProvider).updateGroupName(
          chatId: widget.chatId,
          newName: newName,
        );
    setState(() => _isBusy = false);
    if (res is AppError<void>) {
      _showSnack(res.failure.message);
    } else {
      _showSnack('Group name updated.');
    }
  }

  Future<void> _showAddParticipantSheet(ChatModel group) async {
    final selectedUid = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _AddParticipantSheet(group: group),
    );

    if (selectedUid == null) return;
    setState(() => _isBusy = true);
    final res = await ref.read(chatRepositoryProvider).addGroupParticipants(
          chatId: widget.chatId,
          newUids: [selectedUid],
        );
    setState(() => _isBusy = false);
    if (res is AppError<void>) {
      _showSnack(res.failure.message);
    } else {
      _showSnack('Participant added.');
    }
  }

  Future<void> _setAdminStatus(
    ChatModel group,
    String targetUid,
    String targetName,
    bool promote,
  ) async {
    if (!promote && group.admins.length <= 1) {
      _showSnack(
        'Cannot demote the last admin. Promote another participant first.',
      );
      return;
    }

    setState(() => _isBusy = true);
    final res = await ref.read(chatRepositoryProvider).setGroupAdminStatus(
          chatId: widget.chatId,
          targetUid: targetUid,
          isAdmin: promote,
        );
    setState(() => _isBusy = false);
    if (res is AppError<void>) {
      _showSnack(res.failure.message);
    } else {
      _showSnack(
        promote
            ? '$targetName is now an admin.'
            : '$targetName is no longer an admin.',
      );
    }
  }

  Future<void> _removeMember(
    ChatModel group,
    String targetUid,
    String targetName,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Remove participant'),
        content: Text(
          'Remove $targetName from "${group.displayGroupName}"? They will lose access immediately.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    setState(() => _isBusy = true);
    final res = await ref.read(chatRepositoryProvider).removeGroupParticipant(
          chatId: widget.chatId,
          targetUid: targetUid,
        );
    setState(() => _isBusy = false);
    if (res is AppError<void>) {
      _showSnack(res.failure.message);
    } else {
      _showSnack('$targetName removed from group.');
    }
  }

  Future<void> _leaveGroup(ChatModel group, String currentUid) async {
    if (group.isAdmin(currentUid) && group.admins.length <= 1) {
      _showSnack(
        'You are the last admin. Promote another participant before leaving.',
      );
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Leave group'),
        content: Text('Leave "${group.displayGroupName}"?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Leave'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    setState(() => _isBusy = true);
    final res = await ref.read(chatRepositoryProvider).leaveGroup(
          chatId: widget.chatId,
          uid: currentUid,
        );
    setState(() => _isBusy = false);
    if (!mounted) return;
    if (res is AppError<void>) {
      _showSnack(res.failure.message);
    } else {
      context.go(RouteConstants.chatsPath);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final currentUid = ref.watch(authControllerProvider).user?.uid ?? '';
    final groupAsync = ref.watch(groupChatProvider(widget.chatId));

    return Scaffold(
      appBar: AppBar(
        title: const Text('Group Info'),
      ),
      body: groupAsync.when(
        loading: () => const AppLoadingIndicator(message: 'Loading group...'),
        error: (_, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(AppConstants.spaceLg),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('You no longer have access to this group.'),
                const SizedBox(height: AppConstants.spaceMd),
                FilledButton(
                  onPressed: () => context.go(RouteConstants.chatsPath),
                  child: const Text('Back to Chats'),
                ),
              ],
            ),
          ),
        ),
        data: (group) {
          if (group == null || !group.participants.contains(currentUid)) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(AppConstants.spaceLg),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text('Group not found or access removed.'),
                    const SizedBox(height: AppConstants.spaceMd),
                    FilledButton(
                      onPressed: () => context.go(RouteConstants.chatsPath),
                      child: const Text('Back to Chats'),
                    ),
                  ],
                ),
              ),
            );
          }

          final isCallerAdmin = group.isAdmin(currentUid);
          final creatorProfile = group.createdBy != null
              ? ref.watch(publicProfileProvider(group.createdBy!)).value
              : null;
          final creatorLabel = group.createdBy == currentUid
              ? 'You'
              : (creatorProfile?.name ?? 'Unknown');

          return ListView(
            padding: const EdgeInsets.all(AppConstants.spaceMd),
            children: [
              if (_isBusy) const LinearProgressIndicator(),
              const SizedBox(height: AppConstants.spaceSm),
              Center(
                child: UserAvatar(
                  name: group.displayGroupName,
                  radius: 40,
                  backgroundColor: Color(group.groupAvatarColorValue),
                ),
              ),
              const SizedBox(height: AppConstants.spaceMd),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Flexible(
                    child: Text(
                      group.displayGroupName,
                      style: theme.textTheme.headlineSmall,
                      textAlign: TextAlign.center,
                    ),
                  ),
                  if (isCallerAdmin)
                    IconButton(
                      tooltip: 'Rename group',
                      onPressed: _isBusy ? null : () => _renameGroup(group),
                      icon: const Icon(Icons.edit_outlined, size: 20),
                    ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                '${group.participants.length} ${group.participants.length == 1 ? 'member' : 'members'} • Your role: ${isCallerAdmin ? 'Admin' : 'Member'}',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 2),
              Text(
                'Created by $creatorLabel',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: AppConstants.spaceLg),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Participants',
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                  if (isCallerAdmin)
                    TextButton.icon(
                      onPressed: _isBusy
                          ? null
                          : () => _showAddParticipantSheet(group),
                      icon: const Icon(Icons.person_add_alt_1_rounded, size: 18),
                      label: const Text('Add'),
                    ),
                ],
              ),
              const Divider(),
              ...group.participants.map((uid) {
                final profile = ref.watch(publicProfileProvider(uid)).value;
                final displayName = uid == currentUid
                    ? (profile?.name ?? 'You')
                    : (profile?.name ?? 'ChatConnect User');
                final username = profile?.username;
                final isMemberAdmin = group.isAdmin(uid);
                final isCreator = group.createdBy == uid;
                final isSelf = uid == currentUid;

                return ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: UserAvatar(
                    name: displayName,
                    imageUrl: profile?.avatarUrl,
                    radius: 22,
                    backgroundColor:
                        Color(profile?.avatarColorValue ?? 0xFF0F766E),
                  ),
                  title: Row(
                    children: [
                      Flexible(
                        child: Text(
                          isSelf ? '$displayName (You)' : displayName,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (isMemberAdmin) ...[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: theme.colorScheme.primaryContainer,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            'Admin',
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: theme.colorScheme.onPrimaryContainer,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  subtitle: Text(
                    [
                      if (username != null) '@$username',
                      if (isCreator) 'Creator',
                    ].join(' • '),
                  ),
                  trailing: (isCallerAdmin && !isSelf)
                      ? PopupMenuButton<String>(
                          onSelected: (action) {
                            if (action == 'promote') {
                              _setAdminStatus(group, uid, displayName, true);
                            } else if (action == 'demote') {
                              _setAdminStatus(group, uid, displayName, false);
                            } else if (action == 'remove') {
                              _removeMember(group, uid, displayName);
                            }
                          },
                          itemBuilder: (context) => [
                            if (!isMemberAdmin)
                              const PopupMenuItem(
                                value: 'promote',
                                child: Text('Make admin'),
                              )
                            else
                              const PopupMenuItem(
                                value: 'demote',
                                child: Text('Remove admin'),
                              ),
                            const PopupMenuItem(
                              value: 'remove',
                              child: Text('Remove from group'),
                            ),
                          ],
                        )
                      : null,
                );
              }),
              const SizedBox(height: AppConstants.spaceLg),
              const Divider(),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  Icons.exit_to_app_rounded,
                  color: theme.colorScheme.error,
                ),
                title: Text(
                  'Leave group',
                  style: TextStyle(color: theme.colorScheme.error),
                ),
                onTap: _isBusy ? null : () => _leaveGroup(group, currentUid),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Owns and disposes its [TextEditingController] safely after dialog exit animation completes.
class _RenameGroupDialog extends StatefulWidget {
  const _RenameGroupDialog({required this.initialName});

  final String initialName;

  @override
  State<_RenameGroupDialog> createState() => _RenameGroupDialogState();
}

class _RenameGroupDialogState extends State<_RenameGroupDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialName);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Rename group'),
      content: TextField(
        controller: _controller,
        autofocus: true,
        maxLength: 80,
        textInputAction: TextInputAction.done,
        onSubmitted: (value) => Navigator.of(context).pop(value.trim()),
        decoration: const InputDecoration(
          labelText: 'Group name',
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_controller.text.trim()),
          child: const Text('Save'),
        ),
      ],
    );
  }
}

/// Owns and disposes its search [TextEditingController] safely after sheet exit animation completes.
class _AddParticipantSheet extends ConsumerStatefulWidget {
  const _AddParticipantSheet({required this.group});

  final ChatModel group;

  @override
  ConsumerState<_AddParticipantSheet> createState() =>
      _AddParticipantSheetState();
}

class _AddParticipantSheetState extends ConsumerState<_AddParticipantSheet> {
  final _usernameController = TextEditingController();
  String? _error;
  bool _searching = false;
  DiscoveredUser? _found;

  @override
  void dispose() {
    _usernameController.dispose();
    super.dispose();
  }

  Future<void> _doSearch() async {
    final validation =
        UsernameHelper.validate(_usernameController.text.trim());
    if (validation is AppError<String>) {
      setState(() {
        _error = validation.failure.message;
        _found = null;
      });
      return;
    }

    final normalized = UsernameHelper.normalize(
      (validation as AppSuccess<String>).data,
    );
    setState(() {
      _searching = true;
      _error = null;
      _found = null;
    });

    final res = await ref
        .read(userDiscoveryRepositoryProvider)
        .findUserByUsername(normalizedUsername: normalized);
    if (!mounted) return;

    switch (res) {
      case AppSuccess<DiscoveredUser?>(:final data):
        if (data == null) {
          setState(() {
            _searching = false;
            _error = 'No registered user found for @$normalized.';
          });
        } else if (widget.group.participants.contains(data.uid)) {
          setState(() {
            _searching = false;
            _error = '${data.name} is already in this group.';
          });
        } else {
          setState(() {
            _searching = false;
            _found = data;
          });
        }
      case AppError<DiscoveredUser?>(:final failure):
        setState(() {
          _searching = false;
          _error = failure.message;
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    final existingContacts = ref.watch(chatListProvider).maybeWhen(
          data: (items) => items
              .where(
                (i) =>
                    !i.isGroup &&
                    !widget.group.participants.contains(i.peer.uid),
              )
              .map((i) => i.peer)
              .toList(),
          orElse: () => const <DiscoveredUser>[],
        );

    return Padding(
      padding: EdgeInsets.fromLTRB(
        AppConstants.spaceMd,
        0,
        AppConstants.spaceMd,
        MediaQuery.viewInsetsOf(context).bottom + AppConstants.spaceMd,
      ),
      child: SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Add participant',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: AppConstants.spaceSm),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _usernameController,
                    textInputAction: TextInputAction.search,
                    decoration: const InputDecoration(
                      hintText: 'username',
                      prefixText: '@',
                    ),
                    onSubmitted: (_) => _doSearch(),
                  ),
                ),
                const SizedBox(width: AppConstants.spaceSm),
                FilledButton.tonal(
                  onPressed: _searching ? null : _doSearch,
                  child: _searching
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Find'),
                ),
              ],
            ),
            if (_error != null) ...[
              const SizedBox(height: AppConstants.spaceXs),
              Text(
                _error!,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.error,
                    ),
              ),
            ],
            if (_found != null) ...[
              const SizedBox(height: AppConstants.spaceSm),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: UserAvatar(
                  name: _found!.name,
                  imageUrl: _found!.avatarUrl,
                  radius: 20,
                  backgroundColor: Color(_found!.avatarColorValue),
                ),
                title: Text(_found!.name),
                subtitle: Text('@${_found!.username}'),
                trailing: FilledButton(
                  onPressed: () => Navigator.of(context).pop(_found!.uid),
                  child: const Text('Add'),
                ),
              ),
            ],
            if (existingContacts.isNotEmpty) ...[
              const SizedBox(height: AppConstants.spaceMd),
              Text(
                'Recent contacts',
                style: Theme.of(context).textTheme.labelLarge,
              ),
              ...existingContacts.take(5).map(
                    (user) => ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: UserAvatar(
                        name: user.name,
                        imageUrl: user.avatarUrl,
                        radius: 18,
                        backgroundColor: Color(user.avatarColorValue),
                      ),
                      title: Text(user.name),
                      subtitle: Text('@${user.username}'),
                      trailing: const Icon(Icons.person_add_alt_1),
                      onTap: () => Navigator.of(context).pop(user.uid),
                    ),
                  ),
            ],
          ],
        ),
      ),
    );
  }
}
