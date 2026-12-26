import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/constants/route_constants.dart';
import '../../../core/utils/app_result.dart';
import '../../../shared/widgets/app_button.dart';
import '../../../shared/widgets/app_text_field.dart';
import '../../../shared/widgets/user_avatar.dart';
import '../../auth/domain/phone_auth_helper.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../users/presentation/qr_friend_sheets.dart';
import '../domain/profile_state.dart';
import '../domain/username_helper.dart';
import 'profile_controller.dart';

/// User profile screen displaying initials avatar, name, username, email, and bio.
class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key});

  void _showEditProfileSheet(
    BuildContext context, {
    required String currentName,
    required String currentUsername,
    required String currentAbout,
    required int currentColorValue,
    String? currentAvatarUrl,
  }) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _EditProfileSheet(
        initialName: currentName,
        initialUsername: currentUsername,
        initialAbout: currentAbout,
        initialColorValue: currentColorValue,
        initialAvatarUrl: currentAvatarUrl,
      ),
    );
  }

  Future<void> _showPhotoOptionsSheet(
    BuildContext context,
    WidgetRef ref, {
    required bool hasPhoto,
  }) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      builder: (sheetContext) {
        final theme = Theme.of(sheetContext);
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.only(bottom: AppConstants.spaceMd),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListTile(
                  leading: const Icon(Icons.camera_alt_outlined),
                  title: const Text('Take photo'),
                  onTap: () => Navigator.of(sheetContext).pop('camera'),
                ),
                ListTile(
                  leading: const Icon(Icons.photo_library_outlined),
                  title: const Text('Choose from gallery'),
                  onTap: () => Navigator.of(sheetContext).pop('gallery'),
                ),
                if (hasPhoto)
                  ListTile(
                    leading: Icon(
                      Icons.delete_outline_rounded,
                      color: theme.colorScheme.error,
                    ),
                    title: Text(
                      'Remove photo',
                      style: TextStyle(color: theme.colorScheme.error),
                    ),
                    onTap: () => Navigator.of(sheetContext).pop('remove'),
                  ),
              ],
            ),
          ),
        );
      },
    );

    if (!context.mounted || action == null) return;

    if (action == 'remove') {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Remove profile photo?'),
          content: const Text(
            'Your avatar will revert to your initials and selected color.',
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
              child: const Text('Remove'),
            ),
          ],
        ),
      );
      if (confirmed != true || !context.mounted) return;
      final res =
          await ref.read(profileControllerProvider.notifier).removeProfilePhoto();
      if (!context.mounted) return;
      final message = res is AppError<void>
          ? res.failure.message
          : 'Profile photo removed';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(message)),
      );
      return;
    }

    await _pickAndUploadPhoto(
      context,
      ref,
      source: action == 'camera' ? ImageSource.camera : ImageSource.gallery,
    );
  }

  Future<void> _pickAndUploadPhoto(
    BuildContext context,
    WidgetRef ref, {
    required ImageSource source,
  }) async {
    try {
      final picker = ImagePicker();
      final picked = await picker.pickImage(
        source: source,
        maxWidth: 1024,
        maxHeight: 1024,
        imageQuality: 88,
      );
      if (picked == null || !context.mounted) return;

      final res = await ref
          .read(profileControllerProvider.notifier)
          .uploadProfilePhoto(
            sourcePath: picked.path,
            originalFileName: picked.name,
          );
      if (!context.mounted) return;
      final message = res is AppError<String>
          ? res.failure.message
          : 'Profile photo updated';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(message)),
      );
    } catch (_) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Unable to access camera or gallery. Check permissions.'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final profileState = ref.watch(profileControllerProvider);
    final authState = ref.watch(authControllerProvider);
    final profile = profileState.profile;

    final displayName = (profile?.name.isNotEmpty ?? false)
        ? profile!.name
        : ((authState.user?.displayName.isNotEmpty ?? false)
            ? authState.user!.displayName
            : 'ChatConnect User');
    final username = profile?.username ?? 'user';
    final rawEmail = (profile?.email.isNotEmpty ?? false)
        ? profile!.email
        : (authState.user?.email ?? '');
    final email = rawEmail.isNotEmpty ? rawEmail : '—';
    final linkedPhone = authState.user?.phoneNumber;
    final hasLinkedPhone = linkedPhone != null && linkedPhone.isNotEmpty;
    final about = profile?.about ?? 'Available on ChatConnect';
    final colorValue =
        profile?.avatarColorValue ?? UsernameHelper.avatarPalette.first;
    final avatarUrl = profile?.avatarUrl;
    final hasPhoto = profile?.hasAvatar ?? false;
    final isBusy = profileState.status == ProfileStatus.saving;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Profile'),
        actions: [
          IconButton(
            tooltip: 'My QR Code',
            onPressed: () => showMyQrCodeSheet(
              context,
              displayName: displayName,
              username: username,
              initials: profile?.avatarInitials,
              avatarColor: Color(colorValue),
              imageUrl: avatarUrl,
            ),
            icon: const Icon(Icons.qr_code_rounded),
          ),
          IconButton(
            tooltip: 'Edit profile',
            onPressed: () => _showEditProfileSheet(
              context,
              currentName: displayName,
              currentUsername: username,
              currentAbout: about,
              currentColorValue: colorValue,
              currentAvatarUrl: avatarUrl,
            ),
            icon: const Icon(Icons.edit_outlined),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(AppConstants.spaceLg),
        children: [
          Center(
            child: GestureDetector(
              onTap: isBusy
                  ? null
                  : () => _showPhotoOptionsSheet(
                        context,
                        ref,
                        hasPhoto: hasPhoto,
                      ),
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  UserAvatar(
                    name: displayName,
                    initials: profile?.avatarInitials,
                    imageUrl: avatarUrl,
                    backgroundColor: Color(colorValue),
                    radius: 52,
                  ),
                  if (isBusy)
                    Positioned.fill(
                      child: Container(
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.45),
                          shape: BoxShape.circle,
                        ),
                        child: const Center(
                          child: SizedBox(
                            width: 28,
                            height: 28,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.5,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                    ),
                  Positioned(
                    right: 0,
                    bottom: 0,
                    child: Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: theme.colorScheme.primary,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: theme.colorScheme.surface,
                          width: 2.5,
                        ),
                      ),
                      child: Icon(
                        Icons.camera_alt_rounded,
                        size: 17,
                        color: theme.colorScheme.onPrimary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: AppConstants.spaceXs),
          Center(
            child: TextButton(
              onPressed: isBusy
                  ? null
                  : () => _showPhotoOptionsSheet(
                        context,
                        ref,
                        hasPhoto: hasPhoto,
                      ),
              child: Text(
                hasPhoto ? 'Change photo' : 'Add profile photo',
              ),
            ),
          ),
          const SizedBox(height: AppConstants.spaceMd),
          Center(
            child: Text(
              displayName,
              style: theme.textTheme.headlineSmall,
              textAlign: TextAlign.center,
            ),
          ),
          const SizedBox(height: AppConstants.spaceXs),
          Center(
            child: Text(
              '@$username',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.primary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(height: AppConstants.spaceXl),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.person_outline_rounded),
                  title: const Text('Full Name'),
                  subtitle: Text(displayName),
                ),
                const Divider(),
                ListTile(
                  leading: const Icon(Icons.alternate_email_rounded),
                  title: const Text('Username'),
                  subtitle: Text('@$username'),
                ),
                const Divider(),
                ListTile(
                  leading: const Icon(Icons.info_outline_rounded),
                  title: const Text('About'),
                  subtitle: Text(about),
                ),
                const Divider(),
                ListTile(
                  leading: const Icon(Icons.email_outlined),
                  title: const Text('Private Email'),
                  subtitle: Text(email),
                ),
                const Divider(),
                ListTile(
                  key: const Key('profile_phone_tile'),
                  leading: const Icon(Icons.phone_android_rounded),
                  title: Text(
                    hasLinkedPhone ? 'Linked Phone Number' : 'Link Phone Number',
                  ),
                  subtitle: Text(
                    hasLinkedPhone
                        ? PhoneAuthHelper.maskPhoneNumber(linkedPhone)
                        : 'Add mobile number sign-in to this account',
                  ),
                  trailing: hasLinkedPhone
                      ? Icon(
                          Icons.verified_rounded,
                          color: theme.colorScheme.primary,
                          size: 20,
                        )
                      : const Icon(Icons.chevron_right_rounded),
                  onTap: hasLinkedPhone
                      ? null
                      : () => context.pushNamed(RouteConstants.linkPhoneName),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppConstants.spaceLg),
          AppButton(
            label: 'Edit Profile',
            variant: AppButtonVariant.secondary,
            icon: Icons.edit_outlined,
            onPressed: () => _showEditProfileSheet(
              context,
              currentName: displayName,
              currentUsername: username,
              currentAbout: about,
              currentColorValue: colorValue,
              currentAvatarUrl: avatarUrl,
            ),
          ),
          const SizedBox(height: AppConstants.spaceSm),
          AppButton(
            label: 'My QR Code',
            variant: AppButtonVariant.secondary,
            icon: Icons.qr_code_rounded,
            onPressed: () => showMyQrCodeSheet(
              context,
              displayName: displayName,
              username: username,
              initials: profile?.avatarInitials,
              avatarColor: Color(colorValue),
              imageUrl: avatarUrl,
            ),
          ),
        ],
      ),
    );
  }
}

class _EditProfileSheet extends ConsumerStatefulWidget {
  const _EditProfileSheet({
    required this.initialName,
    required this.initialUsername,
    required this.initialAbout,
    required this.initialColorValue,
    this.initialAvatarUrl,
  });

  final String initialName;
  final String initialUsername;
  final String initialAbout;
  final int initialColorValue;
  final String? initialAvatarUrl;

  @override
  ConsumerState<_EditProfileSheet> createState() => _EditProfileSheetState();
}

class _EditProfileSheetState extends ConsumerState<_EditProfileSheet> {
  late final TextEditingController _nameController;
  late final TextEditingController _usernameController;
  late final TextEditingController _aboutController;
  late int _selectedColorValue;

  String? _nameError;
  String? _usernameError;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.initialName);
    _usernameController = TextEditingController(text: widget.initialUsername);
    _aboutController = TextEditingController(text: widget.initialAbout);
    _selectedColorValue = widget.initialColorValue;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _usernameController.dispose();
    _aboutController.dispose();
    super.dispose();
  }

  Future<void> _onSave() async {
    final name = _nameController.text.trim();
    final usernameValidation =
        UsernameHelper.validate(_usernameController.text);

    String? nameErr;
    String? userErr;

    if (name.isEmpty) {
      nameErr = 'Display name cannot be empty.';
    }
    if (usernameValidation is AppError<String>) {
      userErr = usernameValidation.failure.message;
    }

    setState(() {
      _nameError = nameErr;
      _usernameError = userErr;
    });

    if (nameErr != null || userErr != null) return;

    final ok = await ref.read(profileControllerProvider.notifier).updateProfile(
          name: name,
          username: (usernameValidation as AppSuccess<String>).data,
          about: _aboutController.text,
          avatarColorValue: _selectedColorValue,
        );

    if (ok && mounted) {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final profileState = ref.watch(profileControllerProvider);
    final isSaving = profileState.status == ProfileStatus.saving;

    return Padding(
      padding: EdgeInsets.fromLTRB(
        AppConstants.spaceLg,
        AppConstants.spaceLg,
        AppConstants.spaceLg,
        MediaQuery.viewInsetsOf(context).bottom + AppConstants.spaceLg,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Edit Profile', style: theme.textTheme.titleLarge),
            const SizedBox(height: AppConstants.spaceMd),
            Center(
              child: UserAvatar(
                name: _nameController.text.trim().isEmpty
                    ? widget.initialName
                    : _nameController.text,
                imageUrl: profileState.profile?.avatarUrl ??
                    widget.initialAvatarUrl,
                backgroundColor: Color(_selectedColorValue),
                radius: 36,
              ),
            ),
            const SizedBox(height: AppConstants.spaceSm),
            Center(
              child: Wrap(
                spacing: 8,
                children: UsernameHelper.avatarPalette.map((colorValue) {
                  final isSelected = colorValue == _selectedColorValue;
                  return GestureDetector(
                    onTap: isSaving
                        ? null
                        : () =>
                            setState(() => _selectedColorValue = colorValue),
                    child: Container(
                      width: 26,
                      height: 26,
                      decoration: BoxDecoration(
                        color: Color(colorValue),
                        shape: BoxShape.circle,
                        border: isSelected
                            ? Border.all(
                                color: theme.colorScheme.onSurface,
                                width: 2,
                              )
                            : null,
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),
            const SizedBox(height: AppConstants.spaceMd),
            AppTextField(
              controller: _nameController,
              label: 'Full Name',
              hintText: 'Your name',
              errorText: _nameError,
              readOnly: isSaving,
              onChanged: (_) {
                if (_nameError != null) {
                  setState(() => _nameError = null);
                } else {
                  setState(() {});
                }
              },
            ),
            const SizedBox(height: AppConstants.spaceMd),
            AppTextField(
              controller: _usernameController,
              label: 'Username',
              hintText: 'username',
              errorText: _usernameError,
              readOnly: isSaving,
              prefixIcon: const Icon(Icons.alternate_email_rounded),
              onChanged: (_) {
                if (_usernameError != null) {
                  setState(() => _usernameError = null);
                }
              },
            ),
            const SizedBox(height: AppConstants.spaceMd),
            AppTextField(
              controller: _aboutController,
              label: 'About',
              hintText: 'Available on ChatConnect',
              maxLength: 80,
              readOnly: isSaving,
            ),
            if (profileState.errorMessage != null) ...[
              const SizedBox(height: AppConstants.spaceMd),
              Text(
                profileState.errorMessage!,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
            ],
            const SizedBox(height: AppConstants.spaceLg),
            AppButton(
              label: 'Save Changes',
              isLoading: isSaving,
              onPressed: isSaving ? null : _onSave,
            ),
          ],
        ),
      ),
    );
  }
}
