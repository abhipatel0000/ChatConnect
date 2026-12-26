import '../../../core/utils/app_result.dart';

/// Contract for managing blocked users at `users/{uid}/blockedUsers/{blockedUid}`.
abstract interface class BlockRepository {
  /// Watches the set of user UIDs currently blocked by [currentUid].
  Stream<Set<String>> watchBlockedUserIds(String currentUid);

  /// Blocks [targetUid] on behalf of [currentUid].
  Future<AppResult<void>> blockUser({
    required String currentUid,
    required String targetUid,
  });

  /// Unblocks [targetUid] on behalf of [currentUid].
  Future<AppResult<void>> unblockUser({
    required String currentUid,
    required String targetUid,
  });
}
