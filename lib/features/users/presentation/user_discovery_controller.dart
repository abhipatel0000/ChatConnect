import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/firebase_service.dart';
import '../../../core/utils/app_result.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../profile/domain/username_helper.dart';
import '../../profile/presentation/profile_controller.dart';
import '../data/firebase_user_discovery_repository.dart';
import '../domain/discovered_user.dart';
import '../domain/user_discovery_repository.dart';
import '../domain/user_discovery_state.dart';

final userDiscoveryRepositoryProvider =
    Provider<UserDiscoveryRepository>((ref) {
  return FirebaseUserDiscoveryRepository(ref.watch(firestoreProvider));
});

/// Manages exact case-insensitive username lookup and conversation ID generation.
class UserDiscoveryController extends Notifier<UserDiscoveryState> {
  @override
  UserDiscoveryState build() => const UserDiscoveryState();

  Future<void> searchByUsername({required String rawUsername}) async {
    if (state.isLoading) return;

    final authState = ref.read(authControllerProvider);
    final currentUser = authState.user;
    if (!authState.isAuthenticated || currentUser == null) {
      state = const UserDiscoveryState(
        status: UserDiscoveryStatus.error,
        errorMessage: 'Please sign in to search for users.',
      );
      return;
    }

    final validation = UsernameHelper.validate(rawUsername);
    if (validation is AppError<String>) {
      state = UserDiscoveryState(
        status: UserDiscoveryStatus.error,
        errorMessage: validation.failure.message,
      );
      return;
    }

    final normalized = UsernameHelper.normalize(
      (validation as AppSuccess<String>).data,
    );

    final ownNormalized =
        ref.read(profileControllerProvider).profile?.normalizedUsername;
    if (ownNormalized != null && ownNormalized == normalized) {
      state = const UserDiscoveryState(
        status: UserDiscoveryStatus.error,
        errorMessage: 'You cannot search for your own username.',
      );
      return;
    }

    state = UserDiscoveryState(
      status: UserDiscoveryStatus.loading,
      searchedUsername: normalized,
    );

    final repo = ref.read(userDiscoveryRepositoryProvider);
    final result = await repo.findUserByUsername(
      normalizedUsername: normalized,
    );

    switch (result) {
      case AppSuccess<DiscoveredUser?>(:final data):
        if (data == null) {
          state = UserDiscoveryState(
            status: UserDiscoveryStatus.notFound,
            searchedUsername: normalized,
          );
        } else if (data.uid == currentUser.uid) {
          state = const UserDiscoveryState(
            status: UserDiscoveryStatus.error,
            errorMessage: 'You cannot search for your own username.',
          );
        } else {
          state = UserDiscoveryState(
            status: UserDiscoveryStatus.found,
            user: data,
            searchedUsername: normalized,
          );
        }
      case AppError<DiscoveredUser?>(:final failure):
        state = UserDiscoveryState(
          status: UserDiscoveryStatus.error,
          searchedUsername: normalized,
          errorMessage: failure.message,
        );
    }
  }

  String buildConversationId(String peerUid) {
    final currentUid = ref.read(authControllerProvider).user?.uid ?? '';
    return ref.read(userDiscoveryRepositoryProvider).buildDirectConversationId(
          currentUid: currentUid,
          peerUid: peerUid,
        );
  }

  void clear() {
    state = const UserDiscoveryState();
  }
}

final userDiscoveryControllerProvider =
    NotifierProvider<UserDiscoveryController, UserDiscoveryState>(
  UserDiscoveryController.new,
);
