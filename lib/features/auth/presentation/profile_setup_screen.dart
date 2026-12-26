import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/constants/route_constants.dart';
import '../../../core/utils/app_result.dart';
import '../../../shared/widgets/app_button.dart';
import '../../../shared/widgets/app_text_field.dart';
import '../../../shared/widgets/user_avatar.dart';
import '../../profile/domain/profile_state.dart';
import '../../profile/domain/username_helper.dart';
import '../../profile/presentation/profile_controller.dart';

/// Profile setup screen for newly registered users (reserves unique username).
class ProfileSetupScreen extends ConsumerStatefulWidget {
  const ProfileSetupScreen({super.key});

  @override
  ConsumerState<ProfileSetupScreen> createState() => _ProfileSetupScreenState();
}

class _ProfileSetupScreenState extends ConsumerState<ProfileSetupScreen> {
  final _nameController = TextEditingController();
  final _usernameController = TextEditingController();
  final _aboutController = TextEditingController(
    text: 'Hey there! I am using ChatConnect.',
  );

  int _selectedColorValue = UsernameHelper.avatarPalette.first;
  String? _nameError;
  String? _usernameError;

  @override
  void dispose() {
    _nameController.dispose();
    _usernameController.dispose();
    _aboutController.dispose();
    super.dispose();
  }

  Future<void> _onContinue() async {
    final name = _nameController.text.trim();
    final usernameValidation =
        UsernameHelper.validate(_usernameController.text);

    String? nameErr;
    String? userErr;

    if (name.isEmpty) {
      nameErr = 'Please enter your full name.';
    }
    if (usernameValidation is AppError<String>) {
      userErr = usernameValidation.failure.message;
    }

    setState(() {
      _nameError = nameErr;
      _usernameError = userErr;
    });

    if (nameErr != null || userErr != null) return;

    final ok = await ref.read(profileControllerProvider.notifier).createProfile(
          name: name,
          username: (usernameValidation as AppSuccess<String>).data,
          about: _aboutController.text,
          avatarColorValue: _selectedColorValue,
        );

    if (!mounted) return;
    if (ok) {
      context.go(RouteConstants.chatsPath);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final profileState = ref.watch(profileControllerProvider);
    final isSaving = profileState.status == ProfileStatus.saving;
    final previewName = _nameController.text.trim().isEmpty
        ? 'ChatConnect'
        : _nameController.text;

    return Scaffold(
      appBar: AppBar(title: const Text('Profile Setup')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppConstants.spaceLg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Complete your profile',
                style: theme.textTheme.headlineSmall,
              ),
              const SizedBox(height: AppConstants.spaceSm),
              Text(
                'Choose your display name, unique username, and avatar color.',
                style: theme.textTheme.bodyMedium,
              ),
              const SizedBox(height: AppConstants.spaceLg),
              Center(
                child: UserAvatar(
                  name: previewName,
                  radius: 44,
                  backgroundColor: Color(_selectedColorValue),
                ),
              ),
              const SizedBox(height: AppConstants.spaceMd),
              Center(
                child: Wrap(
                  spacing: 10,
                  children: UsernameHelper.avatarPalette.map((colorValue) {
                    final isSelected = colorValue == _selectedColorValue;
                    return GestureDetector(
                      onTap: isSaving
                          ? null
                          : () => setState(
                                () => _selectedColorValue = colorValue,
                              ),
                      child: Container(
                        width: 30,
                        height: 30,
                        decoration: BoxDecoration(
                          color: Color(colorValue),
                          shape: BoxShape.circle,
                          border: isSelected
                              ? Border.all(
                                  color: theme.colorScheme.onSurface,
                                  width: 2.5,
                                )
                              : null,
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ),
              const SizedBox(height: AppConstants.spaceLg),
              AppTextField(
                controller: _nameController,
                label: 'Full Name',
                hintText: 'Aarav Mehta',
                errorText: _nameError,
                textInputAction: TextInputAction.next,
                readOnly: isSaving,
                onChanged: (_) {
                  if (_nameError != null) {
                    setState(() => _nameError = null);
                  } else {
                    setState(() {});
                  }
                  ref.read(profileControllerProvider.notifier).clearError();
                },
              ),
              const SizedBox(height: AppConstants.spaceMd),
              AppTextField(
                controller: _usernameController,
                label: 'Username',
                hintText: 'aarav_mehta',
                errorText: _usernameError,
                textInputAction: TextInputAction.next,
                readOnly: isSaving,
                prefixIcon: const Icon(Icons.alternate_email_rounded),
                onChanged: (_) {
                  if (_usernameError != null) {
                    setState(() => _usernameError = null);
                  }
                  ref.read(profileControllerProvider.notifier).clearError();
                },
              ),
              const SizedBox(height: AppConstants.spaceMd),
              AppTextField(
                controller: _aboutController,
                label: 'About',
                hintText: 'Available on ChatConnect',
                textInputAction: TextInputAction.done,
                maxLength: 80,
                readOnly: isSaving,
                onSubmitted: (_) => _onContinue(),
              ),
              if (profileState.status == ProfileStatus.error &&
                  profileState.errorMessage != null) ...[
                const SizedBox(height: AppConstants.spaceMd),
                Text(
                  profileState.errorMessage!,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.error,
                  ),
                ),
              ],
              const SizedBox(height: AppConstants.spaceXl),
              AppButton(
                label: 'Continue',
                isLoading: isSaving,
                onPressed: isSaving ? null : _onContinue,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
