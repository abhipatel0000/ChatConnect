import 'package:cloud_firestore/cloud_firestore.dart';

import '../../../core/utils/app_result.dart';
import '../../../core/utils/logger.dart';
import '../domain/user_model.dart';
import '../domain/user_repository.dart';
import '../domain/username_helper.dart';
import 'firebase_user_data_source.dart';

/// Firestore-backed implementation of [UserRepository].
final class FirebaseUserRepository implements UserRepository {
  FirebaseUserRepository(this._dataSource);

  final FirebaseUserDataSource _dataSource;

  @override
  Future<AppResult<UserModel?>> getUserProfile(String uid) async {
    try {
      final profile = await _dataSource.getUserProfile(uid);
      return AppSuccess(profile);
    } on FirebaseException catch (e, st) {
      AppLogger.error('getUserProfile failed', error: e, stackTrace: st);
      return AppError(_mapFirebaseError(e));
    } catch (e, st) {
      AppLogger.error('getUserProfile unexpected error', error: e, stackTrace: st);
      return const AppError(
        AppFailure(message: 'Unable to load profile. Please try again.'),
      );
    }
  }

  @override
  Stream<UserModel?> watchUserProfile(String uid) {
    return _dataSource.watchUserProfile(uid);
  }

  @override
  Future<AppResult<UserModel>> createProfileIfAbsent({
    required String uid,
    required String name,
    required String username,
    required String email,
    required String about,
    required int avatarColorValue,
  }) async {
    final usernameCheck = UsernameHelper.validate(username);
    if (usernameCheck is AppError<String>) {
      return AppError(usernameCheck.failure);
    }

    final cleanUsername = (usernameCheck as AppSuccess<String>).data;
    final normalized = UsernameHelper.normalize(cleanUsername);
    final cleanName = name.trim();

    if (cleanName.isEmpty) {
      return const AppError(
        AppFailure(
          code: 'empty-name',
          message: 'Please enter your full name.',
        ),
      );
    }

    try {
      final model = UserModel(
        uid: uid,
        name: cleanName,
        username: cleanUsername,
        normalizedUsername: normalized,
        email: email.trim(),
        avatarInitials: UsernameHelper.computeInitials(cleanName),
        avatarColorValue: avatarColorValue,
        about: about.trim().isEmpty ? 'Available on ChatConnect' : about.trim(),
      );

      final created = await _dataSource.createProfileIfAbsent(model);
      return AppSuccess(created);
    } on UsernameAlreadyTakenException catch (e) {
      return AppError(
        AppFailure(
          code: 'username-taken',
          message: '@${e.username} is already taken. Please choose another.',
        ),
      );
    } on FirebaseException catch (e, st) {
      AppLogger.error('createProfileIfAbsent failed', error: e, stackTrace: st);
      return AppError(_mapFirebaseError(e));
    } catch (e, st) {
      AppLogger.error(
        'createProfileIfAbsent unexpected error',
        error: e,
        stackTrace: st,
      );
      return const AppError(
        AppFailure(message: 'Unable to save profile. Please try again.'),
      );
    }
  }

  @override
  Future<AppResult<UserModel>> updateProfile({
    required String uid,
    required String name,
    required String username,
    required String about,
    required int avatarColorValue,
  }) async {
    final usernameCheck = UsernameHelper.validate(username);
    if (usernameCheck is AppError<String>) {
      return AppError(usernameCheck.failure);
    }

    final cleanUsername = (usernameCheck as AppSuccess<String>).data;
    final normalized = UsernameHelper.normalize(cleanUsername);
    final cleanName = name.trim();

    if (cleanName.isEmpty) {
      return const AppError(
        AppFailure(
          code: 'empty-name',
          message: 'Display name cannot be empty.',
        ),
      );
    }

    try {
      final updated = await _dataSource.updateProfile(
        uid: uid,
        name: cleanName,
        username: cleanUsername,
        normalizedUsername: normalized,
        about: about.trim().isEmpty ? 'Available on ChatConnect' : about.trim(),
        avatarInitials: UsernameHelper.computeInitials(cleanName),
        avatarColorValue: avatarColorValue,
      );
      return AppSuccess(updated);
    } on UsernameAlreadyTakenException catch (e) {
      return AppError(
        AppFailure(
          code: 'username-taken',
          message: '@${e.username} is already taken. Please choose another.',
        ),
      );
    } on FirebaseException catch (e, st) {
      AppLogger.error('updateProfile failed', error: e, stackTrace: st);
      return AppError(_mapFirebaseError(e));
    } catch (e, st) {
      AppLogger.error('updateProfile unexpected error', error: e, stackTrace: st);
      return const AppError(
        AppFailure(message: 'Unable to update profile. Please try again.'),
      );
    }
  }

  @override
  Future<AppResult<UserModel>> updateAvatarUrl({
    required String uid,
    required String avatarUrl,
  }) async {
    try {
      final updated = await _dataSource.updateAvatarUrl(
        uid: uid,
        avatarUrl: avatarUrl.trim(),
      );
      return AppSuccess(updated);
    } on FirebaseException catch (e, st) {
      AppLogger.error('updateAvatarUrl failed', error: e, stackTrace: st);
      return AppError(_mapFirebaseError(e));
    } catch (e, st) {
      AppLogger.error(
        'updateAvatarUrl unexpected error',
        error: e,
        stackTrace: st,
      );
      return const AppError(
        AppFailure(message: 'Unable to update profile photo. Please try again.'),
      );
    }
  }

  AppFailure _mapFirebaseError(FirebaseException e) {
    final message = switch (e.code) {
      'permission-denied' || 'unauthorized' =>
        'You do not have permission to perform this profile action.',
      'unavailable' || 'network-request-failed' =>
        'Network error. Please check your connection and try again.',
      _ => 'Profile operation failed (${e.code}). Please try again.',
    };
    return AppFailure(code: e.code, message: message, cause: e);
  }
}
