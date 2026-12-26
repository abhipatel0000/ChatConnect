import '../../../core/utils/app_result.dart';
import 'user_model.dart';

/// Contract for user profile persistence and transactional username reservation.
abstract interface class UserRepository {
  Future<AppResult<UserModel?>> getUserProfile(String uid);

  Stream<UserModel?> watchUserProfile(String uid);

  /// Atomically reserves `usernames/{normalizedUsername}` and creates
  /// `users/{uid}` + `publicProfiles/{uid}` if not already created.
  Future<AppResult<UserModel>> createProfileIfAbsent({
    required String uid,
    required String name,
    required String username,
    required String email,
    required String about,
    required int avatarColorValue,
  });

  /// Updates editable fields (`name`, `username`, `about`, `avatarColorValue`).
  /// `uid` and `email` remain immutable.
  Future<AppResult<UserModel>> updateProfile({
    required String uid,
    required String name,
    required String username,
    required String about,
    required int avatarColorValue,
  });

  /// Updates only the user's profile photo URL (`''` removes it) in both
  /// `users/{uid}` and `publicProfiles/{uid}` atomically.
  Future<AppResult<UserModel>> updateAvatarUrl({
    required String uid,
    required String avatarUrl,
  });
}
