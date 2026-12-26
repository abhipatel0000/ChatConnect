import 'package:firebase_auth/firebase_auth.dart';

import '../../../core/utils/app_result.dart';

/// Maps Firebase Auth exceptions (Phone + Email/Password + Linking) into
/// user-friendly [AppFailure]s.
abstract final class FirebaseAuthErrorMapper {
  static AppFailure fromException(Object error) {
    if (error is FirebaseAuthException) {
      return AppFailure(
        code: error.code,
        message: _mapCode(error.code),
        cause: error,
      );
    }

    return AppFailure(
      message: 'Something went wrong while authenticating. Please try again.',
      cause: error,
    );
  }

  static String _mapCode(String code) {
    return switch (code) {
      // Email/Password errors
      'invalid-email' => 'Please enter a valid email address.',
      'user-not-found' ||
      'wrong-password' ||
      'invalid-credential' =>
        'Incorrect email or password. Please check your credentials and try again.',
      'email-already-in-use' =>
        'An account already exists with this email address. Try signing in instead.',
      'weak-password' =>
        'Password is too weak. Please use at least 6 characters.',

      // Phone Authentication & OTP errors
      'invalid-phone-number' =>
        'Please enter a valid mobile number including the country code.',
      'missing-phone-number' =>
        'Please enter your mobile number to continue.',
      'invalid-verification-code' =>
        'Invalid OTP code. Please check the 6-digit code and try again.',
      'invalid-verification-id' =>
        'Verification session is invalid. Please request a new OTP.',
      'session-expired' || 'code-expired' =>
        'This OTP has expired. Please tap Resend OTP to get a new code.',
      'quota-exceeded' =>
        'OTP request limit reached for this project. Please try again later.',
      'captcha-check-failed' =>
        'Security verification failed. Please try again.',
      'missing-client-identifier' || 'app-not-authorized' =>
        'Phone authentication is not properly configured for this app. Check SHA-1/SHA-256 fingerprints and Firebase Phone Auth settings.',
      'billing-not-enabled' =>
        'Real SMS requires Firebase billing. On the Spark plan, use Firebase test phone numbers configured in the Firebase Console.',

      // Account Linking errors
      'credential-already-in-use' =>
        'This phone number is already linked to another ChatConnect account. Sign in with that phone number instead.',
      'account-exists-with-different-credential' =>
        'An account already exists with these credentials using a different sign-in method.',
      'provider-already-linked' =>
        'A phone number is already linked to this account.',

      // Shared errors
      'too-many-requests' =>
        'Too many attempts. Please wait a few minutes and try again.',
      'network-request-failed' =>
        'Network error. Please check your internet connection and try again.',
      'operation-not-allowed' =>
        'This sign-in method is not enabled in Firebase Console for this project.',
      'user-disabled' =>
        'This account has been disabled. Please contact support.',
      'requires-recent-login' =>
        'Please sign in again to complete this action.',
      _ => 'Authentication failed. Please check your details and try again.',
    };
  }
}
