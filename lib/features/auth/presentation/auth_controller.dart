import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/firebase_service.dart';
import '../../../core/utils/app_result.dart';
import '../../../shared/models/app_user.dart';
import '../../presence/data/rtdb_presence_providers.dart';
import '../data/firebase_auth_data_source.dart';
import '../data/firebase_auth_repository.dart';
import '../domain/auth_repository.dart';
import '../domain/auth_state.dart';

final firebaseAuthDataSourceProvider = Provider<FirebaseAuthDataSource>((ref) {
  return FirebaseAuthDataSource(ref.watch(firebaseAuthProvider));
});

final authRepositoryProvider = Provider<AuthRepository>((ref) {
  return FirebaseAuthRepository(ref.watch(firebaseAuthDataSourceProvider));
});

final authStateChangesProvider = StreamProvider<AppUser?>((ref) {
  final initStatus = ref.watch(firebaseInitStatusProvider);
  if (!initStatus.isInitialized) {
    return Stream<AppUser?>.value(null);
  }
  return ref.watch(authRepositoryProvider).authStateChanges();
});

/// Manages Phone OTP (primary), Email/Password (secondary), account linking,
/// and session restoration.
class AuthController extends Notifier<AuthState> {
  StreamSubscription<AppUser?>? _authSub;
  int _phoneRequestId = 0;

  @override
  AuthState build() {
    ref.onDispose(() {
      _authSub?.cancel();
    });

    final initStatus = ref.watch(firebaseInitStatusProvider);
    if (!initStatus.isInitialized) {
      return const AuthState(status: AuthStatus.unauthenticated);
    }

    final repo = ref.watch(authRepositoryProvider);
    _authSub?.cancel();
    _authSub = repo.authStateChanges().listen(_onAuthUserChanged);

    // Wait for the first verified authStateChanges() event before navigating,
    // so cached/stale sessions never flash Profile Setup before Login.
    return const AuthState(status: AuthStatus.initial);
  }

  AuthStatus _statusForUser(AppUser user) {
    return user.displayName.trim().isEmpty
        ? AuthStatus.authenticatedNeedsProfile
        : AuthStatus.authenticated;
  }

  void _onAuthUserChanged(AppUser? user) {
    if (user == null) {
      if (!state.isLoading) {
        state = const AuthState(status: AuthStatus.unauthenticated);
      }
      return;
    }

    final existingAbout = state.user?.about;
    final hydrated = existingAbout != null && user.about == null
        ? user.copyWith(about: existingAbout)
        : user;

    state = state.copyWith(
      status: _statusForUser(hydrated),
      user: hydrated,
      clearError: true,
    );
  }

  // ---------------------------------------------------------------------------
  // Primary: Phone Number + OTP Authentication & Account Linking
  // ---------------------------------------------------------------------------

  /// Starts Firebase Phone verification. Returns `true` when the OTP code was
  /// sent (or auto-verification succeeded immediately).
  Future<bool> startPhoneVerification({
    required String e164PhoneNumber,
    bool isResend = false,
    bool linkToCurrentUser = false,
  }) async {
    if (state.isPhoneBusy || state.isEmailBusy) return false;

    final initStatus = ref.read(firebaseInitStatusProvider);
    if (!initStatus.isInitialized) {
      state = state.copyWith(
        status: linkToCurrentUser ? state.status : AuthStatus.error,
        phoneErrorMessage: 'Firebase is not initialized yet.',
        errorMessage: 'Firebase is not initialized yet.',
        isPhoneBusy: false,
      );
      return false;
    }

    if (linkToCurrentUser && !state.isAuthenticated) {
      state = state.copyWith(
        phoneErrorMessage: 'Please sign in first to link a phone number.',
        isPhoneBusy: false,
      );
      return false;
    }

    final requestId = ++_phoneRequestId;
    final previousResendToken = isResend ? state.resendToken : null;

    state = state.copyWith(
      isPhoneBusy: true,
      pendingPhoneNumber: e164PhoneNumber,
      isLinkingPhone: linkToCurrentUser,
      // Clear stale verificationId on a new (non-resend) attempt.
      clearPendingPhone: !isResend,
      clearPhoneError: true,
      clearEmailError: true,
      clearError: true,
      clearInfo: true,
    );
    if (!isResend) {
      state = state.copyWith(
        pendingPhoneNumber: e164PhoneNumber,
        isLinkingPhone: linkToCurrentUser,
      );
    }

    final completer = Completer<bool>();
    final repo = ref.read(authRepositoryProvider);

    unawaited(
      repo.verifyPhoneNumber(
        phoneNumber: e164PhoneNumber,
        forceResendingToken: previousResendToken,
        linkToCurrentUser: linkToCurrentUser,
        onCodeSent: (String verificationId, int? resendToken) {
          if (requestId != _phoneRequestId) return;
          state = state.copyWith(
            isPhoneBusy: false,
            pendingPhoneNumber: e164PhoneNumber,
            verificationId: verificationId,
            resendToken: resendToken,
            isLinkingPhone: linkToCurrentUser,
            clearPhoneError: true,
            clearError: true,
            infoMessage: isResend ? 'A new OTP has been sent.' : null,
          );
          if (!completer.isCompleted) completer.complete(true);
        },
        onCodeAutoRetrievalTimeout: (String verificationId) {
          if (requestId != _phoneRequestId) return;
          state = state.copyWith(
            verificationId: verificationId,
            isPhoneBusy: false,
          );
          if (!completer.isCompleted) completer.complete(true);
        },
        onVerificationFailed: (AppFailure failure) {
          if (requestId != _phoneRequestId) return;
          state = state.copyWith(
            status:
                linkToCurrentUser ? state.status : AuthStatus.unauthenticated,
            isPhoneBusy: false,
            phoneErrorMessage: failure.message,
            errorMessage: failure.message,
          );
          if (!completer.isCompleted) completer.complete(false);
        },
        onAutoVerified: (AppResult<AppUser> result) {
          if (requestId != _phoneRequestId) return;
          switch (result) {
            case AppSuccess<AppUser>(:final data):
              state = AuthState(
                status: _statusForUser(data),
                user: data,
                infoMessage: linkToCurrentUser
                    ? 'Phone number linked to your account.'
                    : null,
              );
              if (!completer.isCompleted) completer.complete(true);
            case AppError<AppUser>(:final failure):
              state = state.copyWith(
                status: linkToCurrentUser
                    ? state.status
                    : AuthStatus.unauthenticated,
                isPhoneBusy: false,
                phoneErrorMessage: failure.message,
                errorMessage: failure.message,
              );
              if (!completer.isCompleted) completer.complete(false);
          }
        },
      ),
    );

    return completer.future.timeout(
      const Duration(seconds: 65),
      onTimeout: () {
        if (requestId == _phoneRequestId && state.isPhoneBusy) {
          state = state.copyWith(
            isPhoneBusy: false,
            phoneErrorMessage:
                'Verification timed out. Please check your connection and try again.',
          );
        }
        return false;
      },
    );
  }

  /// Verifies the user-entered 6-digit OTP using Firebase's official API.
  ///
  /// The OTP code is never stored in state, logs, Firestore, RTDB, or prefs.
  Future<bool> verifyOtpCode({required String smsCode}) async {
    if (state.isPhoneBusy) return false;

    final verificationId = state.verificationId;
    if (verificationId == null || verificationId.isEmpty) {
      state = state.copyWith(
        phoneErrorMessage:
            'Verification session expired. Please request a new OTP.',
        errorMessage:
            'Verification session expired. Please request a new OTP.',
      );
      return false;
    }

    final cleanCode = smsCode.trim();
    if (cleanCode.length != 6 || !RegExp(r'^\d{6}$').hasMatch(cleanCode)) {
      state = state.copyWith(
        phoneErrorMessage: 'Please enter the 6-digit OTP code.',
      );
      return false;
    }

    final linking = state.isLinkingPhone;
    state = state.copyWith(
      isPhoneBusy: true,
      clearPhoneError: true,
      clearError: true,
      clearInfo: true,
    );

    final repo = ref.read(authRepositoryProvider);
    final result = linking
        ? await repo.linkPhoneWithCode(
            verificationId: verificationId,
            smsCode: cleanCode,
          )
        : await repo.signInWithPhoneCode(
            verificationId: verificationId,
            smsCode: cleanCode,
          );

    switch (result) {
      case AppSuccess<AppUser>(:final data):
        state = AuthState(
          status: _statusForUser(data),
          user: data,
          infoMessage: linking ? 'Phone number linked successfully.' : null,
        );
        return true;
      case AppError<AppUser>(:final failure):
        state = state.copyWith(
          isPhoneBusy: false,
          phoneErrorMessage: failure.message,
          errorMessage: failure.message,
        );
        return false;
    }
  }

  /// Clears pending phone verification so the user can change their number.
  void clearPendingPhoneVerification() {
    _phoneRequestId++;
    state = state.copyWith(
      clearPendingPhone: true,
      isPhoneBusy: false,
      clearPhoneError: true,
      clearError: true,
      clearInfo: true,
    );
  }

  // ---------------------------------------------------------------------------
  // Secondary: Email & Password Authentication
  // ---------------------------------------------------------------------------

  Future<bool> signIn({
    required String email,
    required String password,
  }) async {
    if (state.isEmailBusy || state.isPhoneBusy) return false;

    final initStatus = ref.read(firebaseInitStatusProvider);
    if (!initStatus.isInitialized) {
      state = const AuthState(
        status: AuthStatus.error,
        errorMessage: 'Firebase is not initialized yet.',
        emailErrorMessage: 'Firebase is not initialized yet.',
      );
      return false;
    }

    state = const AuthState(
      status: AuthStatus.loading,
      isEmailBusy: true,
    );
    final result =
        await ref.read(authRepositoryProvider).signInWithEmailAndPassword(
              email: email,
              password: password,
            );

    switch (result) {
      case AppSuccess<AppUser>(:final data):
        state = AuthState(
          status: _statusForUser(data),
          user: data,
        );
        return true;
      case AppError<AppUser>(:final failure):
        state = AuthState(
          status: AuthStatus.error,
          errorMessage: failure.message,
          emailErrorMessage: failure.message,
        );
        return false;
    }
  }

  Future<bool> register({
    required String email,
    required String password,
  }) async {
    if (state.isEmailBusy || state.isPhoneBusy) return false;

    final initStatus = ref.read(firebaseInitStatusProvider);
    if (!initStatus.isInitialized) {
      state = const AuthState(
        status: AuthStatus.error,
        errorMessage: 'Firebase is not initialized yet.',
        emailErrorMessage: 'Firebase is not initialized yet.',
      );
      return false;
    }

    state = const AuthState(
      status: AuthStatus.loading,
      isEmailBusy: true,
    );
    final result =
        await ref.read(authRepositoryProvider).registerWithEmailAndPassword(
              email: email,
              password: password,
            );

    switch (result) {
      case AppSuccess<AppUser>(:final data):
        state = AuthState(
          status: _statusForUser(data),
          user: data,
        );
        return true;
      case AppError<AppUser>(:final failure):
        state = AuthState(
          status: AuthStatus.error,
          errorMessage: failure.message,
          emailErrorMessage: failure.message,
        );
        return false;
    }
  }

  Future<bool> sendPasswordReset({required String email}) async {
    final result =
        await ref.read(authRepositoryProvider).sendPasswordResetEmail(
              email: email,
            );
    switch (result) {
      case AppSuccess<void>():
        state = state.copyWith(
          status: AuthStatus.unauthenticated,
          infoMessage: 'Password reset link sent to ${email.trim()}.',
          clearError: true,
          clearEmailError: true,
        );
        return true;
      case AppError<void>(:final failure):
        state = state.copyWith(
          status: AuthStatus.error,
          errorMessage: failure.message,
          emailErrorMessage: failure.message,
          clearInfo: true,
        );
        return false;
    }
  }

  Future<bool> completeProfileSetup({
    required String displayName,
    String? about,
  }) async {
    final result = await ref
        .read(authRepositoryProvider)
        .updateDisplayName(displayName: displayName);

    switch (result) {
      case AppSuccess<AppUser>(:final data):
        final updated = data.copyWith(
          about: (about != null && about.trim().isNotEmpty)
              ? about.trim()
              : 'Available on ChatConnect',
        );
        state = AuthState(
          status: AuthStatus.authenticated,
          user: updated,
        );
        return true;
      case AppError<AppUser>(:final failure):
        state = state.copyWith(
          status: AuthStatus.error,
          errorMessage: failure.message,
        );
        return false;
    }
  }

  void clearMessages() {
    if (state.errorMessage != null ||
        state.infoMessage != null ||
        state.phoneErrorMessage != null ||
        state.emailErrorMessage != null) {
      state = state.copyWith(
        clearError: true,
        clearInfo: true,
        clearPhoneError: true,
        clearEmailError: true,
      );
    }
  }

  Future<void> signOut() async {
    final uid = state.user?.uid;
    final initStatus = ref.read(firebaseInitStatusProvider);
    if (initStatus.isInitialized && uid != null && uid.isNotEmpty) {
      try {
        await ref.read(presenceRepositoryProvider).stopPresence(uid);
      } catch (_) {
        // Best-effort presence cleanup while auth credentials are still valid.
      }
    }
    await ref.read(authRepositoryProvider).signOut();
    state = const AuthState(status: AuthStatus.unauthenticated);
  }
}

final authControllerProvider = NotifierProvider<AuthController, AuthState>(
  AuthController.new,
);
