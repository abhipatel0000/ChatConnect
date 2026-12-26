import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/constants/route_constants.dart';
import '../../../core/utils/app_result.dart';
import '../../../shared/widgets/app_button.dart';
import '../../../shared/widgets/app_text_field.dart';
import '../domain/phone_auth_helper.dart';
import 'auth_controller.dart';
import 'widgets/phone_number_input.dart';

enum _AuthMethod { phone, email }

/// Main ChatConnect authentication screen.
///
/// Defaults to **Mobile Number + OTP** as the primary login method.
/// Below the `"OR USE ANOTHER SIGN-IN METHOD"` divider, a compact button lets
/// the user toggle to **Email/Password** (replacing the phone form cleanly
/// instead of showing both full forms at once).
class EmailAuthScreen extends ConsumerStatefulWidget {
  const EmailAuthScreen({super.key});

  @override
  ConsumerState<EmailAuthScreen> createState() => _EmailAuthScreenState();
}

class _EmailAuthScreenState extends ConsumerState<EmailAuthScreen> {
  _AuthMethod _activeMethod = _AuthMethod.phone;

  // Primary Phone Auth state
  final _phoneController = TextEditingController();
  CountryCode _selectedCountry = PhoneAuthHelper.defaultCountry;
  String? _phoneError;

  // Secondary Email Auth state
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();

  bool _isRegisterMode = false;
  bool _obscurePassword = true;
  String? _emailError;
  String? _passwordError;
  String? _confirmError;

  static final RegExp _emailRegex = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

  @override
  void dispose() {
    _phoneController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  void _switchMethod(_AuthMethod method) {
    if (_activeMethod == method) return;
    FocusScope.of(context).unfocus();
    ref.read(authControllerProvider.notifier).clearMessages();
    setState(() {
      _activeMethod = method;
      _phoneError = null;
      _emailError = null;
      _passwordError = null;
      _confirmError = null;
      if (method == _AuthMethod.phone) {
        _isRegisterMode = false;
      }
    });
  }

  Future<void> _onContinueWithPhone() async {
    final validation = PhoneAuthHelper.validateAndFormat(
      country: _selectedCountry,
      rawNumber: _phoneController.text,
    );

    if (validation is AppError<String>) {
      setState(() => _phoneError = validation.failure.message);
      return;
    }

    setState(() => _phoneError = null);
    FocusScope.of(context).unfocus();

    final e164 = (validation as AppSuccess<String>).data;
    final ok = await ref
        .read(authControllerProvider.notifier)
        .startPhoneVerification(
          e164PhoneNumber: e164,
        );

    if (!mounted) return;
    if (ok) {
      final authState = ref.read(authControllerProvider);
      if (authState.verificationId != null &&
          authState.pendingPhoneNumber != null &&
          !authState.isAuthenticated) {
        context.pushNamed(RouteConstants.otpVerificationName);
      }
    }
  }

  bool _validateEmailForm() {
    final email = _emailController.text.trim();
    final password = _passwordController.text;
    final confirm = _confirmPasswordController.text;

    String? emailErr;
    String? passErr;
    String? confErr;

    if (email.isEmpty || !_emailRegex.hasMatch(email)) {
      emailErr = 'Please enter a valid email address.';
    }

    if (password.isEmpty) {
      passErr = 'Please enter your password.';
    } else if (_isRegisterMode && password.length < 6) {
      passErr = 'Password must be at least 6 characters.';
    }

    if (_isRegisterMode && confirm != password) {
      confErr = 'Passwords do not match.';
    }

    setState(() {
      _emailError = emailErr;
      _passwordError = passErr;
      _confirmError = confErr;
    });

    return emailErr == null && passErr == null && confErr == null;
  }

  Future<void> _onEmailSubmit() async {
    if (!_validateEmailForm()) return;

    FocusScope.of(context).unfocus();
    final controller = ref.read(authControllerProvider.notifier);
    if (_isRegisterMode) {
      await controller.register(
        email: _emailController.text.trim(),
        password: _passwordController.text,
      );
    } else {
      await controller.signIn(
        email: _emailController.text.trim(),
        password: _passwordController.text,
      );
    }
  }

  Future<void> _showForgotPasswordDialog() async {
    final resetController = TextEditingController(
      text: _emailController.text.trim(),
    );
    String? dialogError;

    await showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: const Text('Reset Password'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'Enter your registered email address to receive a password reset link.',
                ),
                const SizedBox(height: AppConstants.spaceMd),
                AppTextField(
                  controller: resetController,
                  hintText: 'you@example.com',
                  errorText: dialogError,
                  keyboardType: TextInputType.emailAddress,
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: const Text('Cancel'),
              ),
              ElevatedButton(
                onPressed: () async {
                  final email = resetController.text.trim();
                  if (!_emailRegex.hasMatch(email)) {
                    setDialogState(
                      () => dialogError = 'Enter a valid email address.',
                    );
                    return;
                  }
                  Navigator.of(dialogContext).pop();
                  await ref
                      .read(authControllerProvider.notifier)
                      .sendPasswordReset(email: email);
                },
                child: const Text('Send Link'),
              ),
            ],
          ),
        );
      },
    );

    resetController.dispose();
  }

  BoxDecoration _cardDecoration(BuildContext context, {bool primary = true}) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    return BoxDecoration(
      color: theme.colorScheme.surface,
      borderRadius: BorderRadius.circular(20),
      border: Border.all(
        color: primary
            ? theme.colorScheme.primary.withValues(alpha: isDark ? 0.35 : 0.16)
            : theme.colorScheme.outlineVariant.withValues(alpha: 0.7),
      ),
      boxShadow: [
        BoxShadow(
          color: (primary ? theme.colorScheme.primary : Colors.black)
              .withValues(alpha: isDark ? 0.18 : 0.06),
          blurRadius: 24,
          offset: const Offset(0, 10),
        ),
      ],
    );
  }

  Widget _buildPhoneSection(
    BuildContext context,
    bool anyBusy,
    bool isPhoneBusy,
    String? phoneErrorMessage,
  ) {
    final theme = Theme.of(context);
    return Container(
      key: const Key('primary_phone_login_section'),
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: _cardDecoration(context, primary: true),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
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
            enabled: !anyBusy,
            onChanged: (_) {
              if (_phoneError != null) {
                setState(() => _phoneError = null);
              }
              ref.read(authControllerProvider.notifier).clearMessages();
            },
            onSubmitted: (_) => _onContinueWithPhone(),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Icon(
                Icons.verified_user_outlined,
                size: 14,
                color: theme.colorScheme.primary.withValues(alpha: 0.8),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'We\'ll send a 6-digit OTP to verify your number.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
          if (phoneErrorMessage != null) ...[
            const SizedBox(height: AppConstants.spaceMd),
            _FeedbackBanner(
              message: phoneErrorMessage,
              isError: true,
            ),
          ],
          const SizedBox(height: 20),
          AppButton(
            key: const Key('continue_with_phone_button'),
            label: 'Sign In',
            isLoading: isPhoneBusy,
            onPressed: anyBusy ? null : _onContinueWithPhone,
          ),
        ],
      ),
    );
  }

  Widget _buildEmailSection(
    BuildContext context,
    bool anyBusy,
    bool isEmailBusy,
    String? emailErrorMessage,
    String? infoMessage,
  ) {
    final theme = Theme.of(context);
    return Container(
      key: const Key('secondary_email_login_section'),
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: _cardDecoration(context, primary: false),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _isRegisterMode ? 'Create account with Email' : 'Email / Password',
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: AppConstants.spaceMd),
          AppTextField(
            key: const Key('email_field'),
            controller: _emailController,
            label: 'Email',
            hintText: 'you@example.com',
            errorText: _emailError,
            keyboardType: TextInputType.emailAddress,
            textInputAction: TextInputAction.next,
            readOnly: anyBusy,
            prefixIcon: const Icon(Icons.email_outlined),
            onChanged: (_) {
              if (_emailError != null) {
                setState(() => _emailError = null);
              }
              ref.read(authControllerProvider.notifier).clearMessages();
            },
          ),
          const SizedBox(height: AppConstants.spaceMd),
          AppTextField(
            key: const Key('password_field'),
            controller: _passwordController,
            label: 'Password',
            hintText: 'Enter your password',
            errorText: _passwordError,
            obscureText: _obscurePassword,
            textInputAction:
                _isRegisterMode ? TextInputAction.next : TextInputAction.done,
            readOnly: anyBusy,
            prefixIcon: const Icon(Icons.lock_outline_rounded),
            suffixIcon: IconButton(
              tooltip: _obscurePassword ? 'Show password' : 'Hide password',
              onPressed: () =>
                  setState(() => _obscurePassword = !_obscurePassword),
              icon: Icon(
                _obscurePassword
                    ? Icons.visibility_outlined
                    : Icons.visibility_off_outlined,
              ),
            ),
            onChanged: (_) {
              if (_passwordError != null) {
                setState(() => _passwordError = null);
              }
              ref.read(authControllerProvider.notifier).clearMessages();
            },
            onSubmitted: _isRegisterMode ? null : (_) => _onEmailSubmit(),
          ),
          if (_isRegisterMode) ...[
            const SizedBox(height: AppConstants.spaceMd),
            AppTextField(
              key: const Key('confirm_password_field'),
              controller: _confirmPasswordController,
              label: 'Confirm Password',
              hintText: 'Re-enter your password',
              errorText: _confirmError,
              obscureText: _obscurePassword,
              textInputAction: TextInputAction.done,
              readOnly: anyBusy,
              prefixIcon: const Icon(Icons.lock_outline_rounded),
              onChanged: (_) {
                if (_confirmError != null) {
                  setState(() => _confirmError = null);
                }
              },
              onSubmitted: (_) => _onEmailSubmit(),
            ),
          ] else ...[
            const SizedBox(height: AppConstants.spaceXs),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: anyBusy ? null : _showForgotPasswordDialog,
                child: const Text('Forgot Password?'),
              ),
            ),
          ],
          if (emailErrorMessage != null) ...[
            const SizedBox(height: AppConstants.spaceSm),
            _FeedbackBanner(
              message: emailErrorMessage,
              isError: true,
            ),
          ] else if (infoMessage != null) ...[
            const SizedBox(height: AppConstants.spaceSm),
            _FeedbackBanner(
              message: infoMessage,
              isError: false,
            ),
          ],
          const SizedBox(height: AppConstants.spaceMd),
          AppButton(
            key: const Key('email_submit_button'),
            label: _isRegisterMode ? 'Create Account' : 'Sign In',
            isLoading: isEmailBusy,
            onPressed: anyBusy ? null : _onEmailSubmit,
          ),
          const SizedBox(height: AppConstants.spaceXs),
          Center(
            child: TextButton(
              onPressed: anyBusy
                  ? null
                  : () {
                      ref.read(authControllerProvider.notifier).clearMessages();
                      setState(() {
                        _isRegisterMode = !_isRegisterMode;
                        _emailError = null;
                        _passwordError = null;
                        _confirmError = null;
                      });
                    },
              child: Text(
                _isRegisterMode
                    ? 'Already have an account? Sign in'
                    : 'New to ${AppConstants.appName}? Create an account',
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final authState = ref.watch(authControllerProvider);
    final anyBusy = authState.isPhoneBusy || authState.isEmailBusy;
    final isPhone = _activeMethod == _AuthMethod.phone;
    final isDark = theme.brightness == Brightness.dark;

    return Scaffold(
      body: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            stops: const [0.0, 0.42, 1.0],
            colors: [
              theme.colorScheme.primaryContainer
                  .withValues(alpha: isDark ? 0.25 : 0.42),
              theme.scaffoldBackgroundColor,
              theme.scaffoldBackgroundColor,
            ],
          ),
        ),
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(
                horizontal: AppConstants.spaceLg,
                vertical: AppConstants.spaceLg,
              ),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    // Centered, polished branding logo
                    Container(
                      width: 72,
                      height: 72,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(20),
                        boxShadow: [
                          BoxShadow(
                            color: theme.colorScheme.primary
                                .withValues(alpha: 0.28),
                            blurRadius: 18,
                            offset: const Offset(0, 8),
                          ),
                        ],
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(20),
                        child: Image.asset(
                          'assets/images/app_logo.png',
                          fit: BoxFit.cover,
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      AppConstants.appName,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: theme.colorScheme.primary,
                        letterSpacing: 0.4,
                      ),
                    ),
                    const SizedBox(height: 20),
                    Text(
                      'Welcome Back',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.headlineMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.4,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Sign in to continue connecting.',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 28),

                    // Active login form (Mobile by default, swaps to Email on tap)
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 220),
                      switchInCurve: Curves.easeOutCubic,
                      switchOutCurve: Curves.easeInCubic,
                      child: isPhone
                          ? _buildPhoneSection(
                              context,
                              anyBusy,
                              authState.isPhoneBusy,
                              authState.phoneErrorMessage,
                            )
                          : _buildEmailSection(
                              context,
                              anyBusy,
                              authState.isEmailBusy,
                              authState.emailErrorMessage,
                              authState.infoMessage,
                            ),
                    ),

                    const SizedBox(height: 28),

                    // Subtle divider
                    Row(
                      key: const Key('auth_method_divider'),
                      children: [
                        Expanded(
                          child: Divider(
                            color: theme.colorScheme.outlineVariant
                                .withValues(alpha: 0.8),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppConstants.spaceSm + 4,
                          ),
                          child: Text(
                            'OR USE ANOTHER SIGN-IN METHOD',
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                              letterSpacing: 0.7,
                              fontWeight: FontWeight.w600,
                              fontSize: 10.5,
                            ),
                          ),
                        ),
                        Expanded(
                          child: Divider(
                            color: theme.colorScheme.outlineVariant
                                .withValues(alpha: 0.8),
                          ),
                        ),
                      ],
                    ),

                    const SizedBox(height: 16),

                    // Clean, secondary toggle button to switch sign-in method
                    SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: OutlinedButton.icon(
                        key: Key(
                          isPhone
                              ? 'switch_to_email_button'
                              : 'switch_to_phone_button',
                        ),
                        onPressed: anyBusy
                            ? null
                            : () => _switchMethod(
                                  isPhone
                                      ? _AuthMethod.email
                                      : _AuthMethod.phone,
                                ),
                        icon: Icon(
                          isPhone
                              ? Icons.email_outlined
                              : Icons.phone_android_rounded,
                          size: 18,
                        ),
                        label: Text(
                          isPhone ? 'Email/Password' : 'Phone Number',
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        style: OutlinedButton.styleFrom(
                          backgroundColor: theme.colorScheme.surface
                              .withValues(alpha: 0.8),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                          side: BorderSide(
                            color: theme.colorScheme.outlineVariant,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _FeedbackBanner extends StatelessWidget {
  const _FeedbackBanner({
    required this.message,
    required this.isError,
  });

  final String message;
  final bool isError;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = isError ? theme.colorScheme.error : theme.colorScheme.primary;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppConstants.spaceMd),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(AppConstants.radiusMd),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            isError ? Icons.error_outline_rounded : Icons.check_circle_outline,
            size: 18,
            color: color,
          ),
          const SizedBox(width: AppConstants.spaceSm),
          Expanded(
            child: Text(
              message,
              style: theme.textTheme.bodySmall?.copyWith(color: color),
            ),
          ),
        ],
      ),
    );
  }
}
