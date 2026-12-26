import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'package:chat_connect/core/utils/app_result.dart';
import 'package:chat_connect/features/profile/domain/user_model.dart';
import 'package:chat_connect/features/profile/domain/user_repository.dart';
import 'package:chat_connect/features/profile/domain/username_helper.dart';

/// In-memory fake [UserRepository] enforcing case-insensitive unique usernames.
class FakeUserRepository implements UserRepository {
  FakeUserRepository({Map<String, UserModel>? seedProfiles})
      : _profiles = Map<String, UserModel>.from(seedProfiles ?? {}) {
    for (final profile in _profiles.values) {
      _usernames[profile.normalizedUsername] = profile.uid;
    }
  }

  final Map<String, UserModel> _profiles;
  final Map<String, String> _usernames = {};
  final Map<String, StreamController<UserModel?>> _controllers = {};

  @override
  Future<AppResult<UserModel?>> getUserProfile(String uid) async {
    return AppSuccess(_profiles[uid]);
  }

  @override
  Stream<UserModel?> watchUserProfile(String uid) async* {
    yield _profiles[uid];
    final controller = _controllers.putIfAbsent(
      uid,
      () => StreamController<UserModel?>.broadcast(),
    );
    yield* controller.stream;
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
    if (_profiles.containsKey(uid)) {
      return AppSuccess(_profiles[uid]!);
    }

    final check = UsernameHelper.validate(username);
    if (check is AppError<String>) return AppError(check.failure);

    final cleanUsername = (check as AppSuccess<String>).data;
    final normalized = UsernameHelper.normalize(cleanUsername);

    final existingOwner = _usernames[normalized];
    if (existingOwner != null && existingOwner != uid) {
      return AppError(
        AppFailure(
          code: 'username-taken',
          message: '@$cleanUsername is already taken. Please choose another.',
        ),
      );
    }

    final created = UserModel(
      uid: uid,
      name: name.trim(),
      username: cleanUsername,
      normalizedUsername: normalized,
      email: email.trim(),
      avatarInitials: UsernameHelper.computeInitials(name),
      avatarColorValue: avatarColorValue,
      about: about.trim().isEmpty ? 'Available on ChatConnect' : about.trim(),
      createdAt: DateTime(2026, 12, 16),
      updatedAt: DateTime(2026, 12, 16),
    );
    _usernames[normalized] = uid;
    _profiles[uid] = created;
    _controllers[uid]?.add(created);
    return AppSuccess(created);
  }

  @override
  Future<AppResult<UserModel>> updateProfile({
    required String uid,
    required String name,
    required String username,
    required String about,
    required int avatarColorValue,
  }) async {
    final existing = _profiles[uid];
    if (existing == null) {
      return const AppError(AppFailure(message: 'Profile does not exist.'));
    }

    final check = UsernameHelper.validate(username);
    if (check is AppError<String>) return AppError(check.failure);

    final cleanUsername = (check as AppSuccess<String>).data;
    final normalized = UsernameHelper.normalize(cleanUsername);

    final existingOwner = _usernames[normalized];
    if (existingOwner != null && existingOwner != uid) {
      return AppError(
        AppFailure(
          code: 'username-taken',
          message: '@$cleanUsername is already taken. Please choose another.',
        ),
      );
    }

    if (existing.normalizedUsername != normalized) {
      _usernames.remove(existing.normalizedUsername);
      _usernames[normalized] = uid;
    }

    final updated = existing.copyWith(
      name: name.trim(),
      username: cleanUsername,
      normalizedUsername: normalized,
      avatarInitials: UsernameHelper.computeInitials(name),
      avatarColorValue: avatarColorValue,
      about: about.trim().isEmpty ? 'Available on ChatConnect' : about.trim(),
      updatedAt: DateTime(2026, 12, 16, 13, 15),
    );
    _profiles[uid] = updated;
    _controllers[uid]?.add(updated);
    return AppSuccess(updated);
  }

  @override
  Future<AppResult<UserModel>> updateAvatarUrl({
    required String uid,
    required String avatarUrl,
  }) async {
    final existing = _profiles[uid];
    if (existing == null) {
      return const AppError(AppFailure(message: 'Profile does not exist.'));
    }
    final trimmed = avatarUrl.trim();
    final updated = trimmed.isEmpty
        ? existing.copyWith(
            clearAvatarUrl: true,
            updatedAt: DateTime(2026, 12, 16, 13, 20),
          )
        : existing.copyWith(
            avatarUrl: trimmed,
            updatedAt: DateTime(2026, 12, 16, 13, 20),
          );
    _profiles[uid] = updated;
    _controllers[uid]?.add(updated);
    return AppSuccess(updated);
  }

  void dispose() {
    for (final c in _controllers.values) {
      c.close();
    }
  }
}

void main() {
  group('UsernameHelper', () {
    test('normalizes case-insensitively and computes initials', () {
      expect(UsernameHelper.normalize(' @Aarav_Mehta '), 'aarav_mehta');
      expect(UsernameHelper.computeInitials('Aarav Mehta'), 'AM');
      expect(UsernameHelper.computeInitials('Maya'), 'M');
      expect(UsernameHelper.validate('ab'), isA<AppError<String>>());
      expect(UsernameHelper.validate('bad..name'), isA<AppError<String>>());
      expect(UsernameHelper.validate('maya_lin.1'), isA<AppSuccess<String>>());
    });
  });

  group('FakeUserRepository username uniqueness & profile lifecycle', () {
    test('enforces case-insensitive username uniqueness and immutable email',
        () async {
      final repo = FakeUserRepository();
      addTearDown(repo.dispose);

      final res1 = await repo.createProfileIfAbsent(
        uid: 'uid_1',
        name: 'Aarav Mehta',
        username: 'Aarav_M',
        email: 'aarav@example.com',
        about: 'Hello!',
        avatarColorValue: 0xFF0F766E,
      );
      expect(res1, isA<AppSuccess<UserModel>>());
      final p1 = (res1 as AppSuccess<UserModel>).data;
      expect(p1.avatarInitials, 'AM');
      expect(p1.normalizedUsername, 'aarav_m');

      // Second user trying `aarav_m` (different case) is rejected.
      final res2 = await repo.createProfileIfAbsent(
        uid: 'uid_2',
        name: 'Another User',
        username: 'aarav_m',
        email: 'other@example.com',
        about: 'Hi',
        avatarColorValue: 0xFF0369A1,
      );
      expect(res2, isA<AppError<UserModel>>());
      expect((res2 as AppError<UserModel>).failure.code, 'username-taken');

      // Updating profile keeps uid and email immutable.
      final updated = await repo.updateProfile(
        uid: 'uid_1',
        name: 'Aarav Kumar',
        username: 'aarav_k',
        about: 'Updated bio',
        avatarColorValue: 0xFF7C3AED,
      );
      final p1Updated = (updated as AppSuccess<UserModel>).data;
      expect(p1Updated.email, 'aarav@example.com');
      expect(p1Updated.avatarInitials, 'AK');
      expect(p1Updated.normalizedUsername, 'aarav_k');

      // Updating and clearing profile photo URL works cleanly.
      const photoUrl = 'https://example.supabase.co/storage/v1/object/public/profile-photos/avatars/uid_1/p.jpg';
      final withPhoto = await repo.updateAvatarUrl(
        uid: 'uid_1',
        avatarUrl: photoUrl,
      );
      expect(withPhoto, isA<AppSuccess<UserModel>>());
      expect((withPhoto as AppSuccess<UserModel>).data.avatarUrl, photoUrl);
      expect(withPhoto.data.hasAvatar, isTrue);

      final clearedPhoto = await repo.updateAvatarUrl(
        uid: 'uid_1',
        avatarUrl: '',
      );
      expect(clearedPhoto, isA<AppSuccess<UserModel>>());
      expect((clearedPhoto as AppSuccess<UserModel>).data.avatarUrl, isNull);
      expect(clearedPhoto.data.hasAvatar, isFalse);
    });
  });
}
