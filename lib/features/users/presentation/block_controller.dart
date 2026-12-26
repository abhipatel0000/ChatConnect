import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/firebase_service.dart';
import '../../../core/utils/app_result.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../chats/presentation/chat_list_controller.dart';
import '../data/firebase_block_repository.dart';
import '../domain/block_repository.dart';
import '../domain/discovered_user.dart';

final blockRepositoryProvider = Provider<BlockRepository>((ref) {
  return FirebaseBlockRepository(ref.watch(firestoreProvider));
});

/// Streams the set of user UIDs blocked by the currently signed-in user.
final blockedUserIdsProvider = StreamProvider<Set<String>>((ref) {
  final initStatus = ref.watch(firebaseInitStatusProvider);
  final authState = ref.watch(authControllerProvider);
  final currentUid = authState.user?.uid;

  if (!initStatus.isInitialized ||
      !authState.isAuthenticated ||
      currentUid == null ||
      currentUid.isEmpty) {
    return Stream.value(const <String>{});
  }

  return ref.watch(blockRepositoryProvider).watchBlockedUserIds(currentUid);
});

/// Returns true when [peerUid] is currently blocked by the signed-in user.
final isUserBlockedProvider = Provider.family<bool, String>((ref, peerUid) {
  if (peerUid.isEmpty) return false;
  final blocked = ref.watch(blockedUserIdsProvider).value ?? const <String>{};
  return blocked.contains(peerUid);
});

/// Resolves public profiles for all currently blocked user UIDs.
final blockedUsersProfilesProvider =
    FutureProvider<List<DiscoveredUser>>((ref) async {
  final blockedIds =
      ref.watch(blockedUserIdsProvider).value ?? const <String>{};
  if (blockedIds.isEmpty) return const <DiscoveredUser>[];

  final chatRepo = ref.watch(chatRepositoryProvider);
  final profiles = <DiscoveredUser>[];

  for (final uid in blockedIds) {
    final result = await chatRepo.getPeerPublicProfile(uid);
    if (result is AppSuccess<DiscoveredUser?> && result.data != null) {
      profiles.add(result.data!);
    } else {
      profiles.add(
        DiscoveredUser(
          uid: uid,
          name: 'ChatConnect User',
          username: uid.length > 8 ? uid.substring(0, 8) : uid,
          avatarInitials: 'CU',
        ),
      );
    }
  }

  profiles.sort(
    (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
  );
  return profiles;
});
