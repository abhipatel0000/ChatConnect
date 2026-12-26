import 'package:firebase_auth/firebase_auth.dart';

import '../../../core/utils/app_result.dart';
import '../../../core/utils/logger.dart';
import '../../../shared/models/app_user.dart';
import '../domain/auth_repository.dart';
import 'firebase_auth_data_source.dart';
import 'firebase_auth_error_mapper.dart';

/// Firebase-backed implementation of [AuthRepository].
final class FirebaseAuthRepository implements AuthRepository {
  FirebaseAuthRepository(this._dataSource);

  final FirebaseAuthDataSource _dataSource;

  @override
  Stream<AppUser?> authStateChanges() {
    return _dataSource.authStateChanges().map(_mapUser);
  }

  @override
  AppUser? get currentUser => _mapUser(_dataSource.currentUser);

  @override
  Future<AppResult<AppUser>> signInWithEmailAndPassword({
    required String email,
    required String password,
  }) async {
    try {
      final result = await _dataSource.signInWithEmailAndPassword(
        email: email.trim(),
        password: password,
      );
      final user = _mapUser(result.user);
      if (user == null) {
        return const AppError(
          AppFailure(message: 'Signed in, but user details could not be loaded.'),
        );
      }
      return AppSuccess(user);
    } catch (e, st) {
      AppLogger.error('signInWithEmailAndPassword failed', error: e, stackTrace: st);
      return AppError(FirebaseAuthErrorMapper.fromException(e));
    }
  }

  @override
  Future<AppResult<AppUser>> registerWithEmailAndPassword({
    required String email,
    required String password,
  }) async {
    try {
      final result = await _dataSource.createUserWithEmailAndPassword(
        email: email.trim(),
        password: password,
      );
      final user = _mapUser(result.user);
      if (user == null) {
        return const AppError(
          AppFailure(message: 'Account created, but user details could not be loaded.'),
        );
      }
      return AppSuccess(user);
    } catch (e, st) {
      AppLogger.error('registerWithEmailAndPassword failed', error: e, stackTrace: st);
      return AppError(FirebaseAuthErrorMapper.fromException(e));
    }
  }

  @override
  Future<AppResult<void>> sendPasswordResetEmail({
    required String email,
  }) async {
    try {
      await _dataSource.sendPasswordResetEmail(email: email.trim());
      return const AppSuccess(null);
    } catch (e, st) {
      AppLogger.error('sendPasswordResetEmail failed', error: e, stackTrace: st);
      return AppError(FirebaseAuthErrorMapper.fromException(e));
    }
  }

  @override
  Future<void> verifyPhoneNumber({
    required String phoneNumber,
    int? forceResendingToken,
    bool linkToCurrentUser = false,
    required void Function(String verificationId, int? resendToken) onCodeSent,
    required void Function(String verificationId) onCodeAutoRetrievalTimeout,
    required void Function(AppFailure failure) onVerificationFailed,
    required void Function(AppResult<AppUser> result) onAutoVerified,
  }) async {
    try {
      await _dataSource.verifyPhoneNumber(
        phoneNumber: phoneNumber.trim(),
        forceResendingToken: forceResendingToken,
        verificationCompleted: (PhoneAuthCredential credential) async {
          try {
            final userCredential = linkToCurrentUser
                ? await _dataSource.linkWithCredential(credential)
                : await _dataSource.signInWithCredential(credential);
            final mapped = _mapUser(_dataSource.currentUser ?? userCredential.user);
            if (mapped == null) {
              onAutoVerified(
                const AppError(
                  AppFailure(
                    message: 'Phone verified, but user details could not be loaded.',
                  ),
                ),
              );
              return;
            }
            onAutoVerified(AppSuccess(mapped));
          } catch (e, st) {
            AppLogger.error(
              linkToCurrentUser
                  ? 'Auto phone linking failed'
                  : 'Auto phone sign-in failed',
              error: e,
              stackTrace: st,
            );
            onAutoVerified(AppError(FirebaseAuthErrorMapper.fromException(e)));
          }
        },
        verificationFailed: (FirebaseAuthException exception) {
          AppLogger.error(
            'verifyPhoneNumber failed with code=${exception.code}',
            error: exception,
          );
          onVerificationFailed(FirebaseAuthErrorMapper.fromException(exception));
        },
        codeSent: (String verificationId, int? resendToken) {
          onCodeSent(verificationId, resendToken);
        },
        codeAutoRetrievalTimeout: (String verificationId) {
          onCodeAutoRetrievalTimeout(verificationId);
        },
      );
    } catch (e, st) {
      AppLogger.error('verifyPhoneNumber threw unexpected error', error: e, stackTrace: st);
      onVerificationFailed(FirebaseAuthErrorMapper.fromException(e));
    }
  }

  @override
  Future<AppResult<AppUser>> signInWithPhoneCode({
    required String verificationId,
    required String smsCode,
  }) async {
    try {
      final credential = PhoneAuthProvider.credential(
        verificationId: verificationId,
        smsCode: smsCode.trim(),
      );
      final result = await _dataSource.signInWithCredential(credential);
      final user = _mapUser(_dataSource.currentUser ?? result.user);
      if (user == null) {
        return const AppError(
          AppFailure(message: 'Signed in, but user details could not be loaded.'),
        );
      }
      return AppSuccess(user);
    } catch (e, st) {
      AppLogger.error('signInWithPhoneCode failed', error: e, stackTrace: st);
      return AppError(FirebaseAuthErrorMapper.fromException(e));
    }
  }

  @override
  Future<AppResult<AppUser>> linkPhoneWithCode({
    required String verificationId,
    required String smsCode,
  }) async {
    try {
      final credential = PhoneAuthProvider.credential(
        verificationId: verificationId,
        smsCode: smsCode.trim(),
      );
      final result = await _dataSource.linkWithCredential(credential);
      final user = _mapUser(_dataSource.currentUser ?? result.user);
      if (user == null) {
        return const AppError(
          AppFailure(message: 'Phone linked, but user details could not be loaded.'),
        );
      }
      return AppSuccess(user);
    } catch (e, st) {
      AppLogger.error('linkPhoneWithCode failed', error: e, stackTrace: st);
      return AppError(FirebaseAuthErrorMapper.fromException(e));
    }
  }

  @override
  Future<AppResult<AppUser>> updateDisplayName({
    required String displayName,
  }) async {
    try {
      final updated = await _dataSource.updateDisplayName(displayName.trim());
      final mapped = _mapUser(updated);
      if (mapped == null) {
        return const AppError(
          AppFailure(message: 'No authenticated user found to update.'),
        );
      }
      return AppSuccess(mapped);
    } catch (e, st) {
      AppLogger.error('updateDisplayName failed', error: e, stackTrace: st);
      return AppError(FirebaseAuthErrorMapper.fromException(e));
    }
  }

  @override
  Future<AppResult<void>> signOut() async {
    try {
      await _dataSource.signOut();
      return const AppSuccess(null);
    } catch (e, st) {
      AppLogger.error('signOut failed', error: e, stackTrace: st);
      return AppError(FirebaseAuthErrorMapper.fromException(e));
    }
  }

  AppUser? _mapUser(User? user) {
    if (user == null) return null;
    final providers = user.providerData
        .map((info) => info.providerId)
        .where((id) => id.isNotEmpty)
        .toList(growable: false);
    return AppUser(
      uid: user.uid,
      displayName: user.displayName ?? '',
      email: user.email ?? '',
      phoneNumber: user.phoneNumber,
      providerIds: providers,
    );
  }
}
