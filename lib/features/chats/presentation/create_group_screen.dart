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
import '../../profile/domain/username_helper.dart';
import '../../users/domain/discovered_user.dart';
import '../../users/presentation/user_discovery_controller.dart';
import 'chat_list_controller.dart';

/// Polished workflow for creating a new group chat from registered users.
///
/// Uses exact `@username` lookup (preserving `publicProfiles` / `usernames`
/// privacy rules) plus the caller's existing 1-on-1 contacts.
class CreateGroupScreen extends ConsumerStatefulWidget {
  const CreateGroupScreen({super.key});

  @override
  ConsumerState<CreateGroupScreen> createState() => _CreateGroupScreenState();
}

class _CreateGroupScreenState extends ConsumerState<CreateGroupScreen> {
  static const List<int> _avatarPalette = <int>[
    0xFF0F766E, // Teal (brand default)
    0xFF2563EB, // Royal Blue
    0xFF6D28D9, // Deep Violet
    0xFFBE185D, // Rose Berry
    0xFFD97706, // Warm Amber
    0xFF15803D, // Forest Green
    0xFF334155, // Classic Slate
  ];

  final _groupNameController = TextEditingController();
  final _usernameController = TextEditingController();
  final List<DiscoveredUser> _selectedUsers = <DiscoveredUser>[];

  int _selectedColorValue = _avatarPalette.first;
  bool _isSearching = false;
  bool _isCreating = false;
  String? _searchError;
  DiscoveredUser? _searchResult;

  @override
  void dispose() {
    _groupNameController.dispose();
    _usernameController.dispose();
    super.dispose();
  }

  String _groupInitials(String raw) {
    final parts = raw.trim().split(RegExp(r'\s+')).where((s) => s.isNotEmpty);
    final initials = parts.take(2).map((s) => s[0].toUpperCase()).join();
    return initials;
  }

  void _toggleUser(DiscoveredUser user) {
    final currentUid = ref.read(authControllerProvider).user?.uid ?? '';
    if (user.uid.isEmpty || user.uid == currentUid) return;

    setState(() {
      final exists = _selectedUsers.any((u) => u.uid == user.uid);
      if (exists) {
        _selectedUsers.removeWhere((u) => u.uid == user.uid);
      } else {
        _selectedUsers.add(user);
      }
    });
  }

  Future<void> _searchByUsername() async {
    FocusScope.of(context).unfocus();
    final raw = _usernameController.text.trim();
    final validation = UsernameHelper.validate(raw);
    if (validation is AppError<String>) {
      setState(() {
        _searchError = validation.failure.message;
        _searchResult = null;
      });
      return;
    }

    final normalized = UsernameHelper.normalize(
      (validation as AppSuccess<String>).data,
    );
    final currentUid = ref.read(authControllerProvider).user?.uid ?? '';

    setState(() {
      _isSearching = true;
      _searchError = null;
      _searchResult = null;
    });

    final result = await ref
        .read(userDiscoveryRepositoryProvider)
        .findUserByUsername(normalizedUsername: normalized);

    if (!mounted) return;

    switch (result) {
      case AppSuccess<DiscoveredUser?>(:final data):
        if (data == null) {
          setState(() {
            _isSearching = false;
            _searchError = 'No registered user found for @$normalized.';
          });
        } else if (data.uid == currentUid) {
          setState(() {
            _isSearching = false;
            _searchError = 'You are already included as the group admin.';
          });
        } else {
          setState(() {
            _isSearching = false;
            _searchResult = data;
          });
        }
      case AppError<DiscoveredUser?>(:final failure):
        setState(() {
          _isSearching = false;
          _searchError = failure.message;
        });
    }
  }

  Future<void> _createGroup() async {
    final groupName = _groupNameController.text.trim();
    if (groupName.isEmpty) {
      _showSnackBar('Please enter a group name.');
      return;
    }
    if (_selectedUsers.isEmpty) {
      _showSnackBar('Select at least one participant to create a group.');
      return;
    }

    final currentUid = ref.read(authControllerProvider).user?.uid;
    if (currentUid == null || currentUid.isEmpty) {
      _showSnackBar('You must be signed in to create a group.');
      return;
    }

    setState(() => _isCreating = true);

    final result = await ref.read(chatRepositoryProvider).createGroup(
          creatorUid: currentUid,
          groupName: groupName,
          participantUids: _selectedUsers.map((u) => u.uid).toList(),
          avatarColorValue: _selectedColorValue,
        );

    if (!mounted) return;
    setState(() => _isCreating = false);

    switch (result) {
      case AppSuccess(:final data):
        final preview = ChatPreview(
          id: data.chatId,
          peerId: data.chatId,
          peerName: data.displayGroupName,
          peerUsername: '${data.participants.length} members',
          avatarColorValue: data.groupAvatarColorValue,
          lastMessage: '',
          timestampLabel: '',
          isGroup: true,
          participantCount: data.participants.length,
        );
        context.pushReplacementNamed(
          RouteConstants.chatDetailName,
          pathParameters: {'chatId': data.chatId},
          extra: preview,
        );
      case AppError(:final failure):
        _showSnackBar(failure.message);
    }
  }

  void _showSnackBar(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final groupName = _groupNameController.text.trim();
    final initials = _groupInitials(groupName);
    final accentColor = Color(_selectedColorValue);

    final chatListAsync = ref.watch(chatListProvider);
    final existingContacts = chatListAsync.maybeWhen(
      data: (items) =>
          items.where((i) => !i.isGroup).map((i) => i.peer).toList(),
      orElse: () => const <DiscoveredUser>[],
    );
    final selectedIds = _selectedUsers.map((u) => u.uid).toSet();
    final canCreate = groupName.isNotEmpty && _selectedUsers.isNotEmpty;

    final cardColor = isDark
        ? theme.colorScheme.surfaceContainerLow
        : theme.colorScheme.surface;
    final borderColor =
        theme.colorScheme.outlineVariant.withValues(alpha: isDark ? 0.45 : 0.7);
    final scaffoldBg = isDark
        ? theme.scaffoldBackgroundColor
        : theme.colorScheme.surfaceContainerLowest;

    return Scaffold(
      backgroundColor: scaffoldBg,
      appBar: AppBar(
        backgroundColor: scaffoldBg,
        surfaceTintColor: Colors.transparent,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('New Group'),
            Text(
              'Customize your group & add members',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                fontWeight: FontWeight.w400,
              ),
            ),
          ],
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          AppConstants.spaceMd,
          AppConstants.spaceSm,
          AppConstants.spaceMd,
          AppConstants.spaceXl,
        ),
        children: [
          // --- Group Identity Card ---
          _SectionCard(
            color: cardColor,
            borderColor: borderColor,
            padding: const EdgeInsets.all(AppConstants.spaceLg),
            child: Column(
              children: [
                // Avatar Preview with subtle tinted halo
                AnimatedContainer(
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOut,
                  padding: const EdgeInsets.all(5),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: accentColor.withValues(alpha: 0.28),
                      width: 2.5,
                    ),
                  ),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 220),
                    width: 72,
                    height: 72,
                    decoration: BoxDecoration(
                      color: accentColor,
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(
                          color: accentColor.withValues(alpha: 0.28),
                          blurRadius: 14,
                          offset: const Offset(0, 6),
                        ),
                      ],
                    ),
                    alignment: Alignment.center,
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 180),
                      child: initials.isEmpty
                          ? const Icon(
                              Icons.groups_rounded,
                              key: ValueKey('empty_group_icon'),
                              size: 34,
                              color: Colors.white,
                            )
                          : Text(
                              initials,
                              key: ValueKey('initials_$initials'),
                              style: theme.textTheme.headlineSmall?.copyWith(
                                color: Colors.white,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.5,
                              ),
                            ),
                    ),
                  ),
                ),
                const SizedBox(height: AppConstants.spaceMd),
                TextField(
                  controller: _groupNameController,
                  maxLength: 80,
                  textCapitalization: TextCapitalization.words,
                  textInputAction: TextInputAction.next,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                  decoration: InputDecoration(
                    hintText: 'Enter group name',
                    hintStyle: theme.textTheme.titleMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant
                          .withValues(alpha: 0.65),
                      fontWeight: FontWeight.w400,
                    ),
                    filled: true,
                    fillColor: theme.colorScheme.surfaceContainerHighest
                        .withValues(alpha: isDark ? 0.5 : 0.45),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 14,
                    ),
                    counterStyle: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide.none,
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide(color: borderColor, width: 0.8),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide(color: accentColor, width: 1.6),
                    ),
                  ),
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(height: AppConstants.spaceSm),
                Text(
                  'Group color',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 12,
                  runSpacing: 10,
                  children: _avatarPalette.map((colorValue) {
                    final selected = colorValue == _selectedColorValue;
                    final swatch = Color(colorValue);
                    return GestureDetector(
                      onTap: () =>
                          setState(() => _selectedColorValue = colorValue),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 180),
                        padding: const EdgeInsets.all(3),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: selected ? swatch : Colors.transparent,
                            width: 2,
                          ),
                        ),
                        child: Container(
                          width: 28,
                          height: 28,
                          decoration: BoxDecoration(
                            color: swatch,
                            shape: BoxShape.circle,
                          ),
                          child: selected
                              ? const Icon(
                                  Icons.check_rounded,
                                  size: 16,
                                  color: Colors.white,
                                )
                              : null,
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ],
            ),
          ),

          // --- Selected Members Strip ---
          AnimatedSize(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOut,
            child: _selectedUsers.isEmpty
                ? Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 12,
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.verified_user_outlined,
                          size: 15,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            'You will be added automatically as the group Admin.',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ],
                    ),
                  )
                : Padding(
                    padding: const EdgeInsets.only(top: AppConstants.spaceMd),
                    child: _SectionCard(
                      color: cardColor,
                      borderColor: borderColor,
                      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Text(
                                'Selected members',
                                style: theme.textTheme.titleSmall?.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: accentColor.withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Text(
                                  '${_selectedUsers.length}',
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: accentColor,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              const Spacer(),
                              Text(
                                '+ You (Admin)',
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          SizedBox(
                            height: 76,
                            child: ListView.separated(
                              scrollDirection: Axis.horizontal,
                              itemCount: _selectedUsers.length,
                              separatorBuilder: (_, _) =>
                                  const SizedBox(width: 14),
                              itemBuilder: (context, index) {
                                final user = _selectedUsers[index];
                                return SizedBox(
                                  width: 60,
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Stack(
                                        clipBehavior: Clip.none,
                                        children: [
                                          UserAvatar(
                                            name: user.name,
                                            imageUrl: user.avatarUrl,
                                            radius: 23,
                                            backgroundColor:
                                                Color(user.avatarColorValue),
                                          ),
                                          Positioned(
                                            top: -2,
                                            right: -2,
                                            child: GestureDetector(
                                              onTap: () => _toggleUser(user),
                                              child: Container(
                                                width: 20,
                                                height: 20,
                                                decoration: BoxDecoration(
                                                  color: theme
                                                      .colorScheme.onSurface,
                                                  shape: BoxShape.circle,
                                                  border: Border.all(
                                                    color: cardColor,
                                                    width: 1.5,
                                                  ),
                                                ),
                                                child: Icon(
                                                  Icons.close_rounded,
                                                  size: 12,
                                                  color: cardColor,
                                                ),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 6),
                                      Text(
                                        user.name.split(' ').first,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style:
                                            theme.textTheme.labelSmall?.copyWith(
                                          fontWeight: FontWeight.w500,
                                        ),
                                      ),
                                    ],
                                  ),
                                );
                              },
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
          ),

          const SizedBox(height: AppConstants.spaceMd),

          // --- Add by Username Card ---
          _SectionCard(
            color: cardColor,
            borderColor: borderColor,
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.person_search_rounded,
                      size: 19,
                      color: accentColor,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'Add by @username',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  'Exact username search • phone & email stay private',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _usernameController,
                        textInputAction: TextInputAction.search,
                        decoration: InputDecoration(
                          hintText: 'username',
                          prefixIcon: Icon(
                            Icons.alternate_email_rounded,
                            size: 18,
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                          filled: true,
                          fillColor: theme.colorScheme.surfaceContainerHighest
                              .withValues(alpha: isDark ? 0.5 : 0.45),
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 12,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide.none,
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide:
                                BorderSide(color: borderColor, width: 0.8),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide:
                                BorderSide(color: accentColor, width: 1.5),
                          ),
                        ),
                        onSubmitted: (_) => _searchByUsername(),
                      ),
                    ),
                    const SizedBox(width: 10),
                    SizedBox(
                      height: 48,
                      child: FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: accentColor,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(horizontal: 18),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        onPressed: _isSearching ? null : _searchByUsername,
                        child: _isSearching
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Text('Find'),
                      ),
                    ),
                  ],
                ),
                if (_searchError != null) ...[
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Icon(
                        Icons.error_outline_rounded,
                        size: 16,
                        color: theme.colorScheme.error,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          _searchError!,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.error,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
                if (_searchResult != null) ...[
                  const SizedBox(height: 12),
                  Container(
                    decoration: BoxDecoration(
                      color: theme.colorScheme.surfaceContainerHighest
                          .withValues(alpha: isDark ? 0.45 : 0.4),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: selectedIds.contains(_searchResult!.uid)
                            ? accentColor.withValues(alpha: 0.6)
                            : borderColor,
                      ),
                    ),
                    child: _SelectableUserTile(
                      user: _searchResult!,
                      selected: selectedIds.contains(_searchResult!.uid),
                      accentColor: accentColor,
                      onTap: () => _toggleUser(_searchResult!),
                    ),
                  ),
                ],
              ],
            ),
          ),

          const SizedBox(height: AppConstants.spaceMd),

          // --- Recent Contacts Card ---
          _SectionCard(
            color: cardColor,
            borderColor: borderColor,
            padding: const EdgeInsets.fromLTRB(0, 14, 0, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    children: [
                      Icon(
                        Icons.people_outline_rounded,
                        size: 19,
                        color: accentColor,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        'Recent contacts',
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const Spacer(),
                      if (existingContacts.isNotEmpty)
                        Text(
                          '${existingContacts.length}',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                if (existingContacts.isEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 18),
                    child: Row(
                      children: [
                        Icon(
                          Icons.info_outline_rounded,
                          size: 18,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'No recent chats yet. Use @username above to find and add people.',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ],
                    ),
                  )
                else
                  ListView.separated(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: existingContacts.length,
                    separatorBuilder: (_, _) => Divider(
                      height: 1,
                      indent: 72,
                      endIndent: 16,
                      color: borderColor.withValues(alpha: 0.6),
                    ),
                    itemBuilder: (context, index) {
                      final user = existingContacts[index];
                      return _SelectableUserTile(
                        user: user,
                        selected: selectedIds.contains(user.uid),
                        accentColor: accentColor,
                        onTap: () => _toggleUser(user),
                      );
                    },
                  ),
              ],
            ),
          ),
        ],
      ),
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          color: cardColor,
          border: Border(top: BorderSide(color: borderColor, width: 0.8)),
        ),
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              AppConstants.spaceMd,
              12,
              AppConstants.spaceMd,
              12,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (!canCreate)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                      groupName.isEmpty
                          ? 'Enter a group name to continue'
                          : 'Select at least 1 member to create the group',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                AppButton(
                  label: _selectedUsers.isEmpty
                      ? 'Create Group'
                      : 'Create Group (${_selectedUsers.length + 1} members)',
                  icon: Icons.group_add_rounded,
                  isLoading: _isCreating,
                  onPressed: (_isCreating || !canCreate) ? null : _createGroup,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({
    required this.color,
    required this.borderColor,
    required this.padding,
    required this.child,
  });

  final Color color;
  final Color borderColor;
  final EdgeInsetsGeometry padding;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: borderColor, width: 0.9),
      ),
      padding: padding,
      child: child,
    );
  }
}

class _SelectableUserTile extends StatelessWidget {
  const _SelectableUserTile({
    required this.user,
    required this.selected,
    required this.accentColor,
    required this.onTap,
  });

  final DiscoveredUser user;
  final bool selected;
  final Color accentColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          children: [
            UserAvatar(
              name: user.name,
              imageUrl: user.avatarUrl,
              radius: 22,
              backgroundColor: Color(user.avatarColorValue),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    user.name,
                    style: theme.textTheme.bodyLarge?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 1),
                  Text(
                    '@${user.username}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              width: 24,
              height: 24,
              decoration: BoxDecoration(
                color: selected ? accentColor : Colors.transparent,
                shape: BoxShape.circle,
                border: Border.all(
                  color: selected
                      ? accentColor
                      : theme.colorScheme.outline.withValues(alpha: 0.7),
                  width: 1.8,
                ),
              ),
              child: selected
                  ? const Icon(
                      Icons.check_rounded,
                      size: 15,
                      color: Colors.white,
                    )
                  : null,
            ),
          ],
        ),
      ),
    );
  }
}
