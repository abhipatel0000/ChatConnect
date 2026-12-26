import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:chat_connect/core/utils/app_result.dart';
import 'package:chat_connect/features/auth/data/firebase_auth_error_mapper.dart';
import 'package:chat_connect/features/auth/domain/auth_repository.dart';
import 'package:chat_connect/features/auth/domain/phone_auth_helper.dart';
import 'package:chat_connect/shared/models/app_user.dart';

/// In-memory fake [AuthRepository] for testing Phone OTP, Email/Password,
/// and Account Linking flows.
class FakeAuthRepository implements AuthRepository {
  FakeAuthRepository({
    AppUser? initialUser,
    this.testOtpCode = '123456',
  }) : _currentUser = initialUser {
    if (initialUser != null &&
        initialUser.phoneNumber != null &&
        initialUser.phoneNumber!.isNotEmpty) {
      _phoneToUser[initialUser.phoneNumber!] = initialUser;
    }
  }

  final String testOtpCode;
  final _controller = StreamController<AppUser?>.broadcast();
  final Map<String, ({String password, AppUser user})> _accounts = {};
  final Map<String, AppUser> _phoneToUser = {};
  final Map<String, String> _verificationIdToPhone = {};
  int _nextVerificationSeq = 1;

  AppUser? _currentUser;
  String? lastPasswordResetEmail;
  String? lastVerifiedPhoneNumber;
  int resendCalls = 0;

  @override
  Stream<AppUser?> authStateChanges() async* {
    yield _currentUser;
    yield* _controller.stream;
  }

  @override
  AppUser? get currentUser => _currentUser;

  void emitUser(AppUser? user) {
    _currentUser = user;
    _controller.add(user);
  }

  void seedPhoneAccount(AppUser user) {
    if (user.phoneNumber != null && user.phoneNumber!.isNotEmpty) {
      _phoneToUser[user.phoneNumber!] = user;
    }
  }

  @override
  Future<AppResult<AppUser>> registerWithEmailAndPassword({
    required String email,
    required String password,
  }) async {
    final cleanEmail = email.trim().toLowerCase();
    if (_accounts.containsKey(cleanEmail)) {
      return AppError(
        FirebaseAuthErrorMapper.fromException(
          FirebaseAuthException(code: 'email-already-in-use'),
        ),
      );
    }

    final user = AppUser(
      uid: 'uid_${_accounts.length + 1}',
      displayName: '',
      email: cleanEmail,
      providerIds: const ['password'],
    );
    _accounts[cleanEmail] = (password: password, user: user);
    emitUser(user);
    return AppSuccess(user);
  }

  @override
  Future<AppResult<AppUser>> signInWithEmailAndPassword({
    required String email,
    required String password,
  }) async {
    final cleanEmail = email.trim().toLowerCase();
    final record = _accounts[cleanEmail];
    if (record == null || record.password != password) {
      return AppError(
        FirebaseAuthErrorMapper.fromException(
          FirebaseAuthException(code: 'invalid-credential'),
        ),
      );
    }
    emitUser(record.user);
    return AppSuccess(record.user);
  }

  @override
  Future<AppResult<void>> sendPasswordResetEmail({required String email}) async {
    lastPasswordResetEmail = email.trim().toLowerCase();
    return const AppSuccess(null);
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
    if (forceResendingToken != null) {
      resendCalls++;
    }
    lastVerifiedPhoneNumber = phoneNumber;
    final verificationId = 'ver_${_nextVerificationSeq++}';
    _verificationIdToPhone[verificationId] = phoneNumber;
    onCodeSent(verificationId, _nextVerificationSeq);
  }

  @override
  Future<AppResult<AppUser>> signInWithPhoneCode({
    required String verificationId,
    required String smsCode,
  }) async {
    final phone = _verificationIdToPhone[verificationId];
    if (phone == null) {
      return AppError(
        FirebaseAuthErrorMapper.fromException(
          FirebaseAuthException(code: 'session-expired'),
        ),
      );
    }

    if (smsCode.trim() != testOtpCode) {
      return AppError(
        FirebaseAuthErrorMapper.fromException(
          FirebaseAuthException(code: 'invalid-verification-code'),
        ),
      );
    }

    final existing = _phoneToUser[phone];
    final user = existing ??
        AppUser(
          uid: 'uid_phone_${_phoneToUser.length + 1}',
          displayName: '',
          email: '',
          phoneNumber: phone,
          providerIds: const ['phone'],
        );
    _phoneToUser[phone] = user;
    emitUser(user);
    return AppSuccess(user);
  }

  @override
  Future<AppResult<AppUser>> linkPhoneWithCode({
    required String verificationId,
    required String smsCode,
  }) async {
    final current = _currentUser;
    if (current == null) {
      return AppError(
        FirebaseAuthErrorMapper.fromException(
          FirebaseAuthException(code: 'requires-recent-login'),
        ),
      );
    }

    final phone = _verificationIdToPhone[verificationId];
    if (phone == null) {
      return AppError(
        FirebaseAuthErrorMapper.fromException(
          FirebaseAuthException(code: 'session-expired'),
        ),
      );
    }

    if (smsCode.trim() != testOtpCode) {
      return AppError(
        FirebaseAuthErrorMapper.fromException(
          FirebaseAuthException(code: 'invalid-verification-code'),
        ),
      );
    }

    final existingOwner = _phoneToUser[phone];
    if (existingOwner != null && existingOwner.uid != current.uid) {
      return AppError(
        FirebaseAuthErrorMapper.fromException(
          FirebaseAuthException(code: 'credential-already-in-use'),
        ),
      );
    }

    final providers = {...current.providerIds, 'phone'}.toList(growable: false);
    final updated = current.copyWith(
      phoneNumber: phone,
      providerIds: providers,
    );
    _phoneToUser[phone] = updated;
    if (_accounts.containsKey(updated.email)) {
      final existing = _accounts[updated.email]!;
      _accounts[updated.email] = (password: existing.password, user: updated);
    }
    emitUser(updated);
    return AppSuccess(updated);
  }

  @override
  Future<AppResult<AppUser>> updateDisplayName({
    required String displayName,
  }) async {
    final updated = (_currentUser ??
            const AppUser(
              uid: 'uid_1',
              displayName: '',
              email: 'test@example.com',
            ))
        .copyWith(displayName: displayName);
    if (_accounts.containsKey(updated.email)) {
      final existing = _accounts[updated.email]!;
      _accounts[updated.email] = (password: existing.password, user: updated);
    }
    if (updated.phoneNumber != null && updated.phoneNumber!.isNotEmpty) {
      _phoneToUser[updated.phoneNumber!] = updated;
    }
    emitUser(updated);
    return AppSuccess(updated);
  }

  @override
  Future<AppResult<void>> signOut() async {
    emitUser(null);
    return const AppSuccess(null);
  }

  void dispose() {
    _controller.close();
  }
}

void main() {
  group('PhoneAuthHelper', () {
    test('defaults to India (+91) and formats valid 10-digit numbers to E.164', () {
      expect(PhoneAuthHelper.defaultCountry.isoCode, 'IN');
      expect(PhoneAuthHelper.defaultCountry.dialCode, '+91');

      final result = PhoneAuthHelper.validateAndFormat(
        country: PhoneAuthHelper.defaultCountry,
        rawNumber: '98765 43210',
      );
      expect(result, isA<AppSuccess<String>>());
      expect((result as AppSuccess<String>).data, '+919876543210');
    });

    test('rejects empty or invalid phone numbers', () {
      expect(
        PhoneAuthHelper.validateAndFormat(
          country: PhoneAuthHelper.defaultCountry,
          rawNumber: '',
        ),
        isA<AppError<String>>(),
      );
      expect(
        PhoneAuthHelper.validateAndFormat(
          country: PhoneAuthHelper.defaultCountry,
          rawNumber: '12345',
        ),
        isA<AppError<String>>(),
      );
    });

    test('masks phone number preserving country code and last 4 digits', () {
      expect(
        PhoneAuthHelper.maskPhoneNumber('+919876543210'),
        '+91 •••••• 3210',
      );
    });
  });

  group('FirebaseAuthErrorMapper', () {
    test('maps Email/Password Firebase exceptions to friendly messages', () {
      expect(
        FirebaseAuthErrorMapper.fromException(
          FirebaseAuthException(code: 'invalid-email'),
        ).message,
        contains('valid email'),
      );
      expect(
        FirebaseAuthErrorMapper.fromException(
          FirebaseAuthException(code: 'invalid-credential'),
        ).message,
        contains('Incorrect email or password'),
      );
      expect(
        FirebaseAuthErrorMapper.fromException(
          FirebaseAuthException(code: 'email-already-in-use'),
        ).message,
        contains('already exists'),
      );
      expect(
        FirebaseAuthErrorMapper.fromException(
          FirebaseAuthException(code: 'weak-password'),
        ).message,
        contains('at least 6 characters'),
      );
      expect(
        FirebaseAuthErrorMapper.fromException(
          FirebaseAuthException(code: 'network-request-failed'),
        ).message,
        contains('Network error'),
      );
    });

    test('maps Phone OTP and Account Linking exceptions to friendly messages', () {
      expect(
        FirebaseAuthErrorMapper.fromException(
          FirebaseAuthException(code: 'invalid-verification-code'),
        ).message,
        contains('Invalid OTP'),
      );
      expect(
        FirebaseAuthErrorMapper.fromException(
          FirebaseAuthException(code: 'session-expired'),
        ).message,
        contains('expired'),
      );
      expect(
        FirebaseAuthErrorMapper.fromException(
          FirebaseAuthException(code: 'invalid-phone-number'),
        ).message,
        contains('valid mobile number'),
      );
      expect(
        FirebaseAuthErrorMapper.fromException(
          FirebaseAuthException(code: 'credential-already-in-use'),
        ).message,
        contains('already linked to another ChatConnect account'),
      );
      expect(
        FirebaseAuthErrorMapper.fromException(
          FirebaseAuthException(code: 'billing-not-enabled'),
        ).message,
        contains('Spark plan'),
      );
    });
  });

  group('FakeAuthRepository Phone Auth & Account Linking', () {
    test('linking phone preserves existing email UID and rejects duplicate phone', () async {
      final repo = FakeAuthRepository(testOtpCode: '654321');
      addTearDown(repo.dispose);

      // Register email user first.
      final reg = await repo.registerWithEmailAndPassword(
        email: 'existing@example.com',
        password: 'password123',
      );
      final originalUid = (reg as AppSuccess<AppUser>).data.uid;

      // Seed another user who already owns +919999999999.
      repo.seedPhoneAccount(
        const AppUser(
          uid: 'uid_other',
          displayName: 'Other User',
          email: '',
          phoneNumber: '+919999999999',
          providerIds: ['phone'],
        ),
      );

      // Attempt to link the phone already owned by someone else -> rejected.
      late String conflictVerId;
      await repo.verifyPhoneNumber(
        phoneNumber: '+919999999999',
        linkToCurrentUser: true,
        onCodeSent: (id, _) => conflictVerId = id,
        onCodeAutoRetrievalTimeout: (_) {},
        onVerificationFailed: (_) {},
        onAutoVerified: (_) {},
      );
      final conflictResult = await repo.linkPhoneWithCode(
        verificationId: conflictVerId,
        smsCode: '654321',
      );
      expect(conflictResult, isA<AppError<AppUser>>());
      expect(repo.currentUser?.uid, originalUid);

      // Link a new phone number -> preserves existing UID.
      late String validVerId;
      await repo.verifyPhoneNumber(
        phoneNumber: '+919876543210',
        linkToCurrentUser: true,
        onCodeSent: (id, _) => validVerId = id,
        onCodeAutoRetrievalTimeout: (_) {},
        onVerificationFailed: (_) {},
        onAutoVerified: (_) {},
      );
      final linkedResult = await repo.linkPhoneWithCode(
        verificationId: validVerId,
        smsCode: '654321',
      );
      expect(linkedResult, isA<AppSuccess<AppUser>>());
      final linkedUser = (linkedResult as AppSuccess<AppUser>).data;
      expect(linkedUser.uid, originalUid);
      expect(linkedUser.phoneNumber, '+919876543210');
      expect(linkedUser.hasPhoneProvider, isTrue);
      expect(linkedUser.hasEmailProvider, isTrue);
    });
  });
}
