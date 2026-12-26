import '../../../shared/models/app_user.dart';

/// Lifecycle states for Firebase authentication (Phone OTP + Email/Password).
enum AuthStatus {
  initial,
  unauthenticated,
  loading,
  authenticatedNeedsProfile,
  authenticated,
  error,
}

/// Immutable state managed by [AuthController].
///
/// Note: OTP verification codes are intentionally never stored in state.
final class AuthState {
  const AuthState({
    this.status = AuthStatus.initial,
    this.user,
    this.errorMessage,
    this.infoMessage,
    this.pendingPhoneNumber,
    this.verificationId,
    this.resendToken,
    this.isLinkingPhone = false,
    this.isPhoneBusy = false,
    this.isEmailBusy = false,
    this.phoneErrorMessage,
    this.emailErrorMessage,
  });

  final AuthStatus status;
  final AppUser? user;
  final String? errorMessage;
  final String? infoMessage;

  /// E.164 phone number currently undergoing OTP verification.
  final String? pendingPhoneNumber;

  /// Firebase verification ID issued by `verifyPhoneNumber`.
  final String? verificationId;

  /// Resend token issued by Firebase for requesting a fresh OTP.
  final int? resendToken;

  /// True when an already signed-in user is linking a phone number to their account.
  final bool isLinkingPhone;

  /// Loading indicator specifically for phone auth / OTP actions.
  final bool isPhoneBusy;

  /// Loading indicator specifically for email auth actions.
  final bool isEmailBusy;

  /// Inline error message scoped to the phone login / OTP flow.
  final String? phoneErrorMessage;

  /// Inline error message scoped to the secondary email login flow.
  final String? emailErrorMessage;

  bool get isAuthenticated =>
      status == AuthStatus.authenticated ||
      status == AuthStatus.authenticatedNeedsProfile;

  bool get isLoading => status == AuthStatus.loading || isPhoneBusy || isEmailBusy;

  AuthState copyWith({
    AuthStatus? status,
    AppUser? user,
    bool clearUser = false,
    String? errorMessage,
    bool clearError = false,
    String? infoMessage,
    bool clearInfo = false,
    String? pendingPhoneNumber,
    String? verificationId,
    int? resendToken,
    bool clearPendingPhone = false,
    bool? isLinkingPhone,
    bool? isPhoneBusy,
    bool? isEmailBusy,
    String? phoneErrorMessage,
    bool clearPhoneError = false,
    String? emailErrorMessage,
    bool clearEmailError = false,
  }) {
    return AuthState(
      status: status ?? this.status,
      user: clearUser ? null : (user ?? this.user),
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      infoMessage: clearInfo ? null : (infoMessage ?? this.infoMessage),
      pendingPhoneNumber: clearPendingPhone
          ? null
          : (pendingPhoneNumber ?? this.pendingPhoneNumber),
      verificationId:
          clearPendingPhone ? null : (verificationId ?? this.verificationId),
      resendToken: clearPendingPhone ? null : (resendToken ?? this.resendToken),
      isLinkingPhone:
          clearPendingPhone ? false : (isLinkingPhone ?? this.isLinkingPhone),
      isPhoneBusy: isPhoneBusy ?? this.isPhoneBusy,
      isEmailBusy: isEmailBusy ?? this.isEmailBusy,
      phoneErrorMessage: clearPhoneError
          ? null
          : (phoneErrorMessage ?? this.phoneErrorMessage),
      emailErrorMessage: clearEmailError
          ? null
          : (emailErrorMessage ?? this.emailErrorMessage),
    );
  }
}
