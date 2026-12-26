import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/constants/route_constants.dart';
import '../../../core/utils/app_result.dart';
import '../../../shared/models/chat_models.dart';
import '../../../shared/widgets/app_button.dart';
import '../../../shared/widgets/app_empty_state.dart';
import '../../../shared/widgets/app_error_view.dart';
import '../../../shared/widgets/app_loading_indicator.dart';
import '../../../shared/widgets/app_text_field.dart';
import '../../../shared/widgets/user_avatar.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../chats/presentation/chat_list_controller.dart';
import '../../profile/domain/username_helper.dart';
import '../../profile/presentation/profile_controller.dart';
import '../domain/discovered_user.dart';
import '../domain/user_discovery_state.dart';
import 'qr_friend_sheets.dart';
import 'user_discovery_controller.dart';

/// Find People screen using exact case-insensitive username lookup.
class UsersScreen extends ConsumerStatefulWidget {
  const UsersScreen({super.key});

  @override
  ConsumerState<UsersScreen> createState() => _UsersScreenState();
}

class _UsersScreenState extends ConsumerState<UsersScreen> {
  final _usernameController = TextEditingController();

  @override
  void dispose() {
    _usernameController.dispose();
    super.dispose();
  }

  Future<void> _onSearch() async {
    await ref
        .read(userDiscoveryControllerProvider.notifier)
        .searchByUsername(rawUsername: _usernameController.text);
  }

  void _openMyQrCode() {
    final profile = ref.read(profileControllerProvider).profile;
    final authUser = ref.read(authControllerProvider).user;
    final displayName = (profile?.name.isNotEmpty ?? false)
        ? profile!.name
        : ((authUser?.displayName.isNotEmpty ?? false)
            ? authUser!.displayName
            : 'ChatConnect User');
    final username = profile?.username ?? '';
    if (username.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Set up your profile username first to share a QR code.'),
        ),
      );
      return;
    }
    showMyQrCodeSheet(
      context,
      displayName: displayName,
      username: username,
      initials: profile?.avatarInitials,
      imageUrl: profile?.avatarUrl,
      avatarColor: Color(
        profile?.avatarColorValue ?? UsernameHelper.avatarPalette.first,
      ),
    );
  }

  Future<void> _scanQrCode() async {
    final scannedUsername = await Navigator.of(context).push<String>(
      MaterialPageRoute<String>(
        builder: (_) => const QrFriendScannerScreen(),
      ),
    );
    if (!mounted || scannedUsername == null || scannedUsername.isEmpty) {
      return;
    }
    _usernameController.text = scannedUsername;
    _usernameController.selection = TextSelection.collapsed(
      offset: scannedUsername.length,
    );
    setState(() {});
    await _onSearch();
  }

  void _openUserProfile(DiscoveredUser user) {
    context.pushNamed(
      RouteConstants.discoveredUserProfileName,
      extra: user,
    );
  }

  Future<void> _startConversation(DiscoveredUser user) async {
    final currentUid = ref.read(authControllerProvider).user?.uid ?? '';
    final result = await ref.read(chatRepositoryProvider).ensureConversation(
          currentUid: currentUid,
          peerUid: user.uid,
        );
    if (!mounted) return;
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

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(userDiscoveryControllerProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Find People'),
        actions: [
          IconButton(
            tooltip: 'My QR Code',
            onPressed: _openMyQrCode,
            icon: const Icon(Icons.qr_code_rounded),
          ),
          IconButton(
            tooltip: 'Scan QR Code',
            onPressed: _scanQrCode,
            icon: const Icon(Icons.qr_code_scanner_rounded),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(AppConstants.spaceMd),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: AppTextField(
                    controller: _usernameController,
                    hintText: 'Enter exact username (e.g. maya_lin)',
                    textInputAction: TextInputAction.search,
                    prefixIcon: const Icon(Icons.alternate_email_rounded),
                    suffixIcon: _usernameController.text.isNotEmpty
                        ? IconButton(
                            onPressed: state.isLoading
                                ? null
                                : () {
                                    _usernameController.clear();
                                    ref
                                        .read(
                                          userDiscoveryControllerProvider
                                              .notifier,
                                        )
                                        .clear();
                                    setState(() {});
                                  },
                            icon: const Icon(Icons.close_rounded),
                          )
                        : null,
                    onChanged: (_) => setState(() {}),
                    onSubmitted: (_) => _onSearch(),
                  ),
                ),
                const SizedBox(width: AppConstants.spaceSm),
                SizedBox(
                  height: 52,
                  child: AppButton(
                    label: 'Search',
                    isLoading: state.isLoading,
                    onPressed: state.isLoading ? null : _onSearch,
                    fullWidth: false,
                  ),
                ),
              ],
            ),
          ),
          const Divider(),
          Expanded(
            child: switch (state.status) {
              UserDiscoveryStatus.initial => AppEmptyState(
                  icon: Icons.person_search_rounded,
                  title: 'Find people by username or QR',
                  message:
                      'Enter a ChatConnect username or scan a friend\'s QR code to start a conversation.',
                  actionLabel: 'Scan QR Code',
                  onAction: _scanQrCode,
                ),
              UserDiscoveryStatus.loading => const AppLoadingIndicator(
                  message: 'Searching username...',
                ),
              UserDiscoveryStatus.notFound => AppEmptyState(
                  icon: Icons.person_off_outlined,
                  title: 'User not found',
                  message:
                      'No registered ChatConnect account matched @${state.searchedUsername ?? ''}.',
                  actionLabel: 'Clear',
                  onAction: () {
                    _usernameController.clear();
                    ref.read(userDiscoveryControllerProvider.notifier).clear();
                    setState(() {});
                  },
                ),
              UserDiscoveryStatus.error => AppErrorView(
                  title: 'Search unavailable',
                  message: state.errorMessage ?? 'Unable to complete search.',
                  onRetry: _onSearch,
                ),
              UserDiscoveryStatus.found => SingleChildScrollView(
                  padding: const EdgeInsets.all(AppConstants.spaceMd),
                  child: _DiscoveredUserCard(
                    user: state.user!,
                    onOpenProfile: () => _openUserProfile(state.user!),
                    onStartChat: () => _startConversation(state.user!),
                  ),
                ),
            },
          ),
        ],
      ),
    );
  }
}

class _DiscoveredUserCard extends StatelessWidget {
  const _DiscoveredUserCard({
    required this.user,
    required this.onOpenProfile,
    required this.onStartChat,
  });

  final DiscoveredUser user;
  final VoidCallback onOpenProfile;
  final VoidCallback onStartChat;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: InkWell(
        onTap: onOpenProfile,
        borderRadius: BorderRadius.circular(AppConstants.radiusMd),
        child: Padding(
          padding: const EdgeInsets.all(AppConstants.spaceMd),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  UserAvatar(
                    name: user.name,
                    initials: user.avatarInitials,
                    imageUrl: user.avatarUrl,
                    backgroundColor: Color(user.avatarColorValue),
                    radius: 28,
                  ),
                  const SizedBox(width: AppConstants.spaceMd),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          user.name,
                          style: theme.textTheme.titleMedium,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '@${user.username}',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.primary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          user.about,
                          style: theme.textTheme.bodySmall,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppConstants.spaceMd),
              Row(
                children: [
                  Expanded(
                    child: AppButton(
                      label: 'View Profile',
                      variant: AppButtonVariant.secondary,
                      onPressed: onOpenProfile,
                    ),
                  ),
                  const SizedBox(width: AppConstants.spaceSm),
                  Expanded(
                    child: AppButton(
                      label: 'Start Chat',
                      onPressed: onStartChat,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
