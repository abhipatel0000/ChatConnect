import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/firebase_service.dart';
import '../../../core/utils/app_result.dart';
import '../../attachments/data/supabase_storage_service.dart';
import '../../auth/presentation/auth_controller.dart';
import '../data/firebase_user_data_source.dart';
import '../data/firebase_user_repository.dart';
import '../domain/profile_state.dart';
import '../domain/user_model.dart';
import '../domain/user_repository.dart';
import '../domain/username_helper.dart';

final firebaseUserDataSourceProvider = Provider<FirebaseUserDataSource>((ref) {
  return FirebaseUserDataSource(firestore: ref.watch(firestoreProvider));
});

final userRepositoryProvider = Provider<UserRepository>((ref) {
  return FirebaseUserRepository(ref.watch(firebaseUserDataSourceProvider));
});

/// Manages Firestore profile lookup, creation, editing, and username updates.
class ProfileController extends Notifier<ProfileState> {
  StreamSubscription<UserModel?>? _profileSub;
  String? _loadedUid;

  @override
  ProfileState build() {
    ref.onDispose(() {
      _profileSub?.cancel();
    });

    final authState = ref.watch(authControllerProvider);
    final user = authState.user;

    if (!authState.isAuthenticated || user == null) {
      _loadedUid = null;
      _profileSub?.cancel();
      return const ProfileState(status: ProfileStatus.initial);
    }

    if (_loadedUid != user.uid) {
      _loadedUid = user.uid;
      Future.microtask(() => _loadProfileForUid(user.uid));
      return const ProfileState(status: ProfileStatus.loading);
    }

    return state;
  }

  Future<void> _loadProfileForUid(String uid) async {
    state = state.copyWith(
      status: ProfileStatus.loading,
      clearError: true,
    );

    final repo = ref.read(userRepositoryProvider);
    final result = await repo.getUserProfile(uid);

    if (_loadedUid != uid) return;

    switch (result) {
      case AppSuccess<UserModel?>(:final data):
        if (data == null) {
          state = const ProfileState(status: ProfileStatus.needsSetup);
        } else {
          state = ProfileState(
            status: ProfileStatus.ready,
            profile: data,
          );
          _subscribeToProfile(uid);
        }
      case AppError<UserModel?>(:final failure):
        state = ProfileState(
          status: ProfileStatus.error,
          errorMessage: failure.message,
        );
    }
  }

  void _subscribeToProfile(String uid) {
    _profileSub?.cancel();
    _profileSub = ref.read(userRepositoryProvider).watchUserProfile(uid).listen(
      (profile) {
        if (_loadedUid != uid || profile == null) return;
        if (state.status == ProfileStatus.saving) return;
        state = state.copyWith(
          status: ProfileStatus.ready,
          profile: profile,
          clearError: true,
        );
      },
      onError: (Object error) {
        if (_loadedUid != uid) return;
        state = state.copyWith(
          status: state.profile != null
              ? ProfileStatus.ready
              : ProfileStatus.error,
          errorMessage: 'Unable to sync profile updates. Check your connection.',
        );
      },
    );
  }

  Future<void> reload() async {
    final uid = ref.read(authControllerProvider).user?.uid;
    if (uid == null) return;
    await _loadProfileForUid(uid);
  }

  Future<bool> createProfile({
    required String name,
    required String username,
    required String about,
    int? avatarColorValue,
  }) async {
    final authUser = ref.read(authControllerProvider).user;
    if (authUser == null) {
      state = state.copyWith(
        status: ProfileStatus.error,
        errorMessage: 'You must be signed in to create a profile.',
      );
      return false;
    }

    state = state.copyWith(
      status: ProfileStatus.saving,
      clearError: true,
    );

    final repo = ref.read(userRepositoryProvider);
    final result = await repo.createProfileIfAbsent(
      uid: authUser.uid,
      name: name,
      username: username,
      email: authUser.email,
      about: about,
      avatarColorValue: avatarColorValue ?? UsernameHelper.avatarPalette.first,
    );

    switch (result) {
      case AppSuccess<UserModel>(:final data):
        await ref
            .read(authControllerProvider.notifier)
            .completeProfileSetup(displayName: data.name, about: data.about);
        state = ProfileState(
          status: ProfileStatus.ready,
          profile: data,
        );
        _subscribeToProfile(data.uid);
        return true;
      case AppError<UserModel>(:final failure):
        state = state.copyWith(
          status: ProfileStatus.error,
          errorMessage: failure.message,
        );
        return false;
    }
  }

  Future<bool> updateProfile({
    required String name,
    required String username,
    required String about,
    required int avatarColorValue,
  }) async {
    final uid =
        state.profile?.uid ?? ref.read(authControllerProvider).user?.uid;
    if (uid == null) {
      state = state.copyWith(
        status: ProfileStatus.error,
        errorMessage: 'No authenticated user found.',
      );
      return false;
    }

    state = state.copyWith(
      status: ProfileStatus.saving,
      clearError: true,
    );

    final repo = ref.read(userRepositoryProvider);
    final result = await repo.updateProfile(
      uid: uid,
      name: name,
      username: username,
      about: about,
      avatarColorValue: avatarColorValue,
    );

    switch (result) {
      case AppSuccess<UserModel>(:final data):
        await ref
            .read(authControllerProvider.notifier)
            .completeProfileSetup(displayName: data.name, about: data.about);
        state = ProfileState(
          status: ProfileStatus.ready,
          profile: data,
        );
        return true;
      case AppError<UserModel>(:final failure):
        state = state.copyWith(
          status: state.profile != null
              ? ProfileStatus.ready
              : ProfileStatus.error,
          errorMessage: failure.message,
        );
        return false;
    }
  }

  /// Compresses and uploads a new profile photo, saves its public URL to
  /// Firestore (`users/{uid}` and `publicProfiles/{uid}`), and then cleans up
  /// the previous photo best-effort so a failed upload never loses the old one.
  Future<AppResult<String>> uploadProfilePhoto({
    required String sourcePath,
    required String originalFileName,
  }) async {
    final currentProfile = state.profile;
    final uid =
        currentProfile?.uid ?? ref.read(authControllerProvider).user?.uid;
    if (uid == null) {
      return const AppError(
        AppFailure(
          code: 'unauthenticated',
          message: 'You must be signed in to update your profile photo.',
        ),
      );
    }

    final previousUrl = currentProfile?.avatarUrl;

    state = state.copyWith(
      status: ProfileStatus.saving,
      clearError: true,
    );

    final storage = ref.read(supabaseStorageServiceProvider);
    final optimized = await storage.optimizeAvatarForUpload(
      sourcePath: sourcePath,
      originalFileName: originalFileName,
    );

    final uploadResult = await storage.uploadProfilePhoto(
      localPath: optimized.path,
      mimeType: optimized.mimeType,
      fileSize: optimized.fileSize,
    );

    if (uploadResult is AppError<String>) {
      state = state.copyWith(
        status: state.profile != null
            ? ProfileStatus.ready
            : ProfileStatus.error,
        errorMessage: uploadResult.failure.message,
      );
      return AppError(uploadResult.failure);
    }

    final newUrl = (uploadResult as AppSuccess<String>).data;
    final saveResult = await ref.read(userRepositoryProvider).updateAvatarUrl(
          uid: uid,
          avatarUrl: newUrl,
        );

    switch (saveResult) {
      case AppSuccess<UserModel>(:final data):
        state = ProfileState(
          status: ProfileStatus.ready,
          profile: data,
        );
        if (previousUrl != null &&
            previousUrl.isNotEmpty &&
            previousUrl != newUrl) {
          unawaited(storage.deleteProfilePhoto(previousUrl));
        }
        return AppSuccess(newUrl);
      case AppError<UserModel>(:final failure):
        // Roll back newly uploaded orphan photo best-effort.
        unawaited(storage.deleteProfilePhoto(newUrl));
        state = state.copyWith(
          status: state.profile != null
              ? ProfileStatus.ready
              : ProfileStatus.error,
          errorMessage: failure.message,
        );
        return AppError(failure);
    }
  }

  /// Removes the current user's profile photo from Firestore and best-effort
  /// deletes the object from Supabase Storage.
  Future<AppResult<void>> removeProfilePhoto() async {
    final currentProfile = state.profile;
    final uid =
        currentProfile?.uid ?? ref.read(authControllerProvider).user?.uid;
    if (uid == null) {
      return const AppError(
        AppFailure(
          code: 'unauthenticated',
          message: 'You must be signed in to remove your profile photo.',
        ),
      );
    }

    final previousUrl = currentProfile?.avatarUrl;
    if (previousUrl == null || previousUrl.isEmpty) {
      return const AppSuccess(null);
    }

    state = state.copyWith(
      status: ProfileStatus.saving,
      clearError: true,
    );

    final saveResult = await ref.read(userRepositoryProvider).updateAvatarUrl(
          uid: uid,
          avatarUrl: '',
        );

    switch (saveResult) {
      case AppSuccess<UserModel>(:final data):
        state = ProfileState(
          status: ProfileStatus.ready,
          profile: data,
        );
        unawaited(
          ref
              .read(supabaseStorageServiceProvider)
              .deleteProfilePhoto(previousUrl),
        );
        return const AppSuccess(null);
      case AppError<UserModel>(:final failure):
        state = state.copyWith(
          status: state.profile != null
              ? ProfileStatus.ready
              : ProfileStatus.error,
          errorMessage: failure.message,
        );
        return AppError(failure);
    }
  }

  void clearError() {
    if (state.errorMessage != null) {
      state = state.copyWith(clearError: true);
    }
  }
}

final profileControllerProvider =
    NotifierProvider<ProfileController, ProfileState>(
  ProfileController.new,
);
