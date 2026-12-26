import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/constants/route_constants.dart';
import '../../../shared/widgets/app_button.dart';
import '../domain/phone_auth_helper.dart';
import 'auth_controller.dart';

/// Dedicated 6-digit OTP verification screen for both Phone Sign-In and
/// existing-account Phone Number Linking.
///
/// OTP digits live strictly in ephemeral widget controllers and are cleared
/// when the screen is disposed. They are never logged or persisted.
class OtpVerificationScreen extends ConsumerStatefulWidget {
  const OtpVerificationScreen({
    super.key,
    this.isLinkingMode = false,
  });

  final bool isLinkingMode;

  @override
  ConsumerState<OtpVerificationScreen> createState() =>
      _OtpVerificationScreenState();
}

class _OtpVerificationScreenState extends ConsumerState<OtpVerificationScreen> {
  static const int _otpLength = 6;
  static const int _initialCooldownSeconds = 60;

  late final List<TextEditingController> _digitControllers;
  late final List<FocusNode> _focusNodes;

  Timer? _countdownTimer;
  int _secondsRemaining = _initialCooldownSeconds;
  String? _localError;

  @override
  void initState() {
    super.initState();
    _digitControllers =
        List.generate(_otpLength, (_) => TextEditingController());
    _focusNodes = List.generate(_otpLength, (_) => FocusNode());
    _startCountdown();
  }

  @override
  void dispose() {
    _countdownTimer?.cancel();
    for (final c in _digitControllers) {
      c.clear();
      c.dispose();
    }
    for (final f in _focusNodes) {
      f.dispose();
    }
    super.dispose();
  }

  void _startCountdown() {
    _countdownTimer?.cancel();
    setState(() => _secondsRemaining = _initialCooldownSeconds);
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_secondsRemaining <= 1) {
        timer.cancel();
        setState(() => _secondsRemaining = 0);
      } else {
        setState(() => _secondsRemaining--);
      }
    });
  }

  String get _currentCode =>
      _digitControllers.map((c) => c.text.trim()).join();

  void _clearOtpFields() {
    for (final c in _digitControllers) {
      c.clear();
    }
    if (_focusNodes.isNotEmpty) {
      _focusNodes.first.requestFocus();
    }
  }

  void _onDigitChanged(int index, String value) {
    if (_localError != null) {
      setState(() => _localError = null);
    }
    ref.read(authControllerProvider.notifier).clearMessages();

    final digits = value.replaceAll(RegExp(r'\D'), '');

    // Handle pasting a full or multi-digit OTP into any box.
    if (digits.length > 1) {
      for (var i = 0; i < _otpLength; i++) {
        _digitControllers[i].text = i < digits.length ? digits[i] : '';
      }
      final nextIndex =
          digits.length >= _otpLength ? _otpLength - 1 : digits.length;
      _focusNodes[nextIndex].requestFocus();
      if (_currentCode.length == _otpLength) {
        _onVerify();
      }
      return;
    }

    if (digits.isNotEmpty) {
      _digitControllers[index].text = digits;
      _digitControllers[index].selection = const TextSelection.collapsed(offset: 1);
      if (index < _otpLength - 1) {
        _focusNodes[index + 1].requestFocus();
      } else {
        _focusNodes[index].unfocus();
      }
    }
  }

  void _onKeyEvent(int index, KeyEvent event) {
    if (event is KeyDownEvent &&
        event.logicalKey == LogicalKeyboardKey.backspace &&
        _digitControllers[index].text.isEmpty &&
        index > 0) {
      _digitControllers[index - 1].clear();
      _focusNodes[index - 1].requestFocus();
    }
  }

  Future<void> _onVerify() async {
    final code = _currentCode;
    if (code.length != _otpLength) {
      setState(() => _localError = 'Please enter all 6 digits of the OTP.');
      return;
    }

    FocusScope.of(context).unfocus();
    final ok = await ref
        .read(authControllerProvider.notifier)
        .verifyOtpCode(smsCode: code);

    if (!mounted) return;
    if (ok && widget.isLinkingMode) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Phone number linked to your ChatConnect account.'),
        ),
      );
      context.go(RouteConstants.profilePath);
    }
  }

  Future<void> _onResend() async {
    final authState = ref.read(authControllerProvider);
    final phone = authState.pendingPhoneNumber;
    if (phone == null || phone.isEmpty || _secondsRemaining > 0) return;

    _clearOtpFields();
    setState(() => _localError = null);

    final ok = await ref
        .read(authControllerProvider.notifier)
        .startPhoneVerification(
          e164PhoneNumber: phone,
          isResend: true,
          linkToCurrentUser: widget.isLinkingMode || authState.isLinkingPhone,
        );

    if (!mounted) return;
    if (ok) {
      _startCountdown();
    }
  }

  void _onChangePhoneNumber() {
    ref.read(authControllerProvider.notifier).clearPendingPhoneVerification();
    if (context.canPop()) {
      context.pop();
    } else if (widget.isLinkingMode) {
      context.go(RouteConstants.profilePath);
    } else {
      context.go(RouteConstants.loginPath);
    }
  }

  String _formatTimer(int totalSeconds) {
    final minutes = totalSeconds ~/ 60;
    final seconds = totalSeconds % 60;
    return '$minutes:${seconds.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final authState = ref.watch(authControllerProvider);
    final isBusy = authState.isPhoneBusy;
    final maskedPhone = PhoneAuthHelper.maskPhoneNumber(
      authState.pendingPhoneNumber ?? '',
    );
    final errorText = _localError ?? authState.phoneErrorMessage;
    final canResend = _secondsRemaining == 0 && !isBusy;

    return PopScope(
      canPop: !isBusy,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) {
          ref
              .read(authControllerProvider.notifier)
              .clearPendingPhoneVerification();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            tooltip: 'Back',
            onPressed: isBusy ? null : _onChangePhoneNumber,
            icon: const Icon(Icons.arrow_back_rounded),
          ),
        ),
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(AppConstants.spaceLg),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 60,
                      height: 60,
                      decoration: BoxDecoration(
                        borderRadius:
                            BorderRadius.circular(AppConstants.radiusLg),
                        boxShadow: [
                          BoxShadow(
                            color: theme.colorScheme.primary
                                .withValues(alpha: 0.22),
                            blurRadius: 14,
                            offset: const Offset(0, 6),
                          ),
                        ],
                      ),
                      child: ClipRRect(
                        borderRadius:
                            BorderRadius.circular(AppConstants.radiusLg),
                        child: Image.asset(
                          'assets/images/app_logo.png',
                          fit: BoxFit.cover,
                        ),
                      ),
                    ),
                    const SizedBox(height: AppConstants.spaceLg),
                    Text(
                      'Verify Your Number',
                      style: theme.textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: AppConstants.spaceSm),
                    Text(
                      maskedPhone.isEmpty
                          ? 'Enter the 6-digit verification code sent to your mobile number.'
                          : 'Enter the 6-digit code sent to $maskedPhone',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: AppConstants.spaceXl),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: List.generate(_otpLength, (index) {
                        return Expanded(
                          child: Padding(
                            padding: EdgeInsets.only(
                              left: index == 0 ? 0 : 4,
                              right: index == _otpLength - 1 ? 0 : 4,
                            ),
                            child: KeyboardListener(
                              focusNode: FocusNode(),
                              onKeyEvent: (event) => _onKeyEvent(index, event),
                              child: TextField(
                                key: Key('otp_digit_$index'),
                                controller: _digitControllers[index],
                                focusNode: _focusNodes[index],
                                enabled: !isBusy,
                                autofocus: index == 0,
                                textAlign: TextAlign.center,
                                keyboardType: TextInputType.number,
                                textInputAction: index == _otpLength - 1
                                    ? TextInputAction.done
                                    : TextInputAction.next,
                                autofillHints: index == 0
                                    ? const [AutofillHints.oneTimeCode]
                                    : null,
                                inputFormatters: [
                                  FilteringTextInputFormatter.digitsOnly,
                                  LengthLimitingTextInputFormatter(_otpLength),
                                ],
                                style: theme.textTheme.titleLarge?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                                decoration: InputDecoration(
                                  contentPadding: const EdgeInsets.symmetric(
                                    vertical: 14,
                                  ),
                                  counterText: '',
                                  errorText: errorText != null ? '' : null,
                                  errorStyle:
                                      const TextStyle(height: 0, fontSize: 0),
                                ),
                                onChanged: (value) =>
                                    _onDigitChanged(index, value),
                                onSubmitted: (_) {
                                  if (index == _otpLength - 1) _onVerify();
                                },
                              ),
                            ),
                          ),
                        );
                      }),
                    ),
                    if (errorText != null) ...[
                      const SizedBox(height: AppConstants.spaceMd),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(AppConstants.spaceMd),
                        decoration: BoxDecoration(
                          color: theme.colorScheme.error.withValues(alpha: 0.1),
                          borderRadius:
                              BorderRadius.circular(AppConstants.radiusMd),
                          border: Border.all(
                            color:
                                theme.colorScheme.error.withValues(alpha: 0.35),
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
                                errorText,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: theme.colorScheme.error,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ] else if (authState.infoMessage != null) ...[
                      const SizedBox(height: AppConstants.spaceMd),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(AppConstants.spaceMd),
                        decoration: BoxDecoration(
                          color:
                              theme.colorScheme.primary.withValues(alpha: 0.08),
                          borderRadius:
                              BorderRadius.circular(AppConstants.radiusMd),
                          border: Border.all(
                            color: theme.colorScheme.primary
                                .withValues(alpha: 0.3),
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.check_circle_outline_rounded,
                              size: 18,
                              color: theme.colorScheme.primary,
                            ),
                            const SizedBox(width: AppConstants.spaceSm),
                            Expanded(
                              child: Text(
                                authState.infoMessage!,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: theme.colorScheme.primary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: AppConstants.spaceLg),
                    AppButton(
                      key: const Key('verify_otp_button'),
                      label: widget.isLinkingMode ? 'Verify & Link' : 'Verify',
                      isLoading: isBusy,
                      onPressed: isBusy ? null : _onVerify,
                    ),
                    const SizedBox(height: AppConstants.spaceLg),
                    Center(
                      child: canResend
                          ? TextButton.icon(
                              key: const Key('resend_otp_button'),
                              onPressed: _onResend,
                              icon: const Icon(Icons.refresh_rounded, size: 18),
                              label: const Text('Resend OTP'),
                            )
                          : Text(
                              'Resend OTP in ${_formatTimer(_secondsRemaining)}',
                              key: const Key('resend_countdown_text'),
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                    ),
                    const SizedBox(height: AppConstants.spaceXs),
                    Center(
                      child: TextButton(
                        key: const Key('change_phone_button'),
                        onPressed: isBusy ? null : _onChangePhoneNumber,
                        child: const Text('Change phone number'),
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
