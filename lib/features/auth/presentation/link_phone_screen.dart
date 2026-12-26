import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/constants/route_constants.dart';
import '../../../core/utils/app_result.dart';
import '../../../shared/widgets/app_button.dart';
import '../domain/phone_auth_helper.dart';
import 'auth_controller.dart';
import 'widgets/phone_number_input.dart';

/// Allows an existing authenticated email user to link a verified phone number
/// to their existing Firebase UID without losing chats, profile, or username.
class LinkPhoneScreen extends ConsumerStatefulWidget {
  const LinkPhoneScreen({super.key});

  @override
  ConsumerState<LinkPhoneScreen> createState() => _LinkPhoneScreenState();
}

class _LinkPhoneScreenState extends ConsumerState<LinkPhoneScreen> {
  final _phoneController = TextEditingController();
  CountryCode _selectedCountry = PhoneAuthHelper.defaultCountry;
  String? _phoneError;

  @override
  void dispose() {
    _phoneController.dispose();
    super.dispose();
  }

  Future<void> _onSendOtp() async {
    final validation = PhoneAuthHelper.validateAndFormat(
      country: _selectedCountry,
      rawNumber: _phoneController.text,
    );

    if (validation is AppError<String>) {
      setState(() => _phoneError = validation.failure.message);
      return;
    }

    setState(() => _phoneError = null);
    final e164 = (validation as AppSuccess<String>).data;

    final ok = await ref
        .read(authControllerProvider.notifier)
        .startPhoneVerification(
          e164PhoneNumber: e164,
          linkToCurrentUser: true,
        );

    if (!mounted) return;
    if (ok) {
      final authState = ref.read(authControllerProvider);
      if (authState.verificationId != null &&
          authState.pendingPhoneNumber != null) {
        context.pushNamed(
          RouteConstants.otpVerificationName,
          extra: true,
        );
      } else {
        // Auto-verification linked immediately.
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Phone number linked to your account.'),
          ),
        );
        context.pop();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final authState = ref.watch(authControllerProvider);
    final existingPhone = authState.user?.phoneNumber;
    final hasPhone = existingPhone != null && existingPhone.isNotEmpty;

    return Scaffold(
      appBar: AppBar(title: const Text('Link Phone Number')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppConstants.spaceLg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                hasPhone ? 'Phone Number Linked' : 'Add Phone Sign-In',
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: AppConstants.spaceSm),
              Text(
                hasPhone
                    ? 'Your account is already linked with ${PhoneAuthHelper.maskPhoneNumber(existingPhone)}. You can sign in using either your phone number or your email.'
                    : 'Link a mobile number to your existing ChatConnect account. Your UID, username, profile, chats, and settings will remain unchanged.',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              if (!hasPhone) ...[
                const SizedBox(height: AppConstants.spaceXl),
                PhoneNumberInput(
                  selectedCountry: _selectedCountry,
                  onCountryChanged: (country) {
                    setState(() {
                      _selectedCountry = country;
                      _phoneError = null;
                    });
                  },
                  controller: _phoneController,
                  errorText: _phoneError,
                  enabled: !authState.isPhoneBusy,
                  onChanged: (_) {
                    if (_phoneError != null) {
                      setState(() => _phoneError = null);
                    }
                    ref.read(authControllerProvider.notifier).clearMessages();
                  },
                  onSubmitted: (_) => _onSendOtp(),
                ),
                if (authState.phoneErrorMessage != null) ...[
                  const SizedBox(height: AppConstants.spaceMd),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(AppConstants.spaceMd),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.error.withValues(alpha: 0.1),
                      borderRadius:
                          BorderRadius.circular(AppConstants.radiusMd),
                      border: Border.all(
                        color: theme.colorScheme.error.withValues(alpha: 0.35),
                      ),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          Icons.error_outline_rounded,
                          size: 18,
                          color: theme.colorScheme.error,
                        ),
                        const SizedBox(width: AppConstants.spaceSm),
                        Expanded(
                          child: Text(
                            authState.phoneErrorMessage!,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.error,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: AppConstants.spaceLg),
                AppButton(
                  label: 'Send Verification OTP',
                  isLoading: authState.isPhoneBusy,
                  onPressed: authState.isPhoneBusy ? null : _onSendOtp,
                ),
                const SizedBox(height: AppConstants.spaceMd),
                Text(
                  'Development note: On the Firebase Spark plan, use fictional test phone numbers configured in Firebase Console. Real SMS delivery requires Blaze billing.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
