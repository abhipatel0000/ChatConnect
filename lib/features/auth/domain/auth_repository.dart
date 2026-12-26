import '../../../core/utils/app_result.dart';
import '../../../shared/models/app_user.dart';

/// Contract for Phone OTP, Email/Password authentication, account linking,
/// and session management.
abstract interface class AuthRepository {
  Stream<AppUser?> authStateChanges();

  AppUser? get currentUser;

  Future<AppResult<AppUser>> signInWithEmailAndPassword({
    required String email,
    required String password,
  });

  Future<AppResult<AppUser>> registerWithEmailAndPassword({
    required String email,
    required String password,
  });

  Future<AppResult<void>> sendPasswordResetEmail({
    required String email,
  });

  /// Starts Firebase Phone Authentication (or linking verification when
  /// [linkToCurrentUser] is true).
  ///
  /// When the device supports automatic verification, [onAutoVerified] receives
  /// the resulting signed-in or linked [AppUser].
  Future<void> verifyPhoneNumber({
    required String phoneNumber,
    int? forceResendingToken,
    bool linkToCurrentUser = false,
    required void Function(String verificationId, int? resendToken) onCodeSent,
    required void Function(String verificationId) onCodeAutoRetrievalTimeout,
    required void Function(AppFailure failure) onVerificationFailed,
    required void Function(AppResult<AppUser> result) onAutoVerified,
  });

  /// Signs in using the Firebase verification ID and user-entered 6-digit OTP.
  Future<AppResult<AppUser>> signInWithPhoneCode({
    required String verificationId,
    required String smsCode,
  });

  /// Links a verified phone number to the currently authenticated Firebase user,
  /// preserving their existing UID and data.
  Future<AppResult<AppUser>> linkPhoneWithCode({
    required String verificationId,
    required String smsCode,
  });

  Future<AppResult<AppUser>> updateDisplayName({
    required String displayName,
  });

  Future<AppResult<void>> signOut();
}
