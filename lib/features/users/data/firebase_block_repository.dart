import 'package:cloud_firestore/cloud_firestore.dart';

import '../../../core/utils/app_result.dart';
import '../../../core/utils/logger.dart';
import '../domain/block_repository.dart';

/// Firestore-backed implementation of [BlockRepository].
final class FirebaseBlockRepository implements BlockRepository {
  FirebaseBlockRepository(this._firestore);

  final FirebaseFirestore _firestore;

  CollectionReference<Map<String, dynamic>> _blockedRef(String uid) =>
      _firestore.collection('users').doc(uid).collection('blockedUsers');

  @override
  Stream<Set<String>> watchBlockedUserIds(String currentUid) {
    return _blockedRef(currentUid).snapshots().map((snapshot) {
      return snapshot.docs.map((doc) => doc.id).toSet();
    });
  }

  @override
  Future<AppResult<void>> blockUser({
    required String currentUid,
    required String targetUid,
  }) async {
    if (currentUid.isEmpty || targetUid.isEmpty || currentUid == targetUid) {
      return const AppError(
        AppFailure(message: 'Invalid user selected to block.'),
      );
    }

    try {
      await _blockedRef(currentUid).doc(targetUid).set(<String, dynamic>{
        'blockedUid': targetUid,
        'createdAt': FieldValue.serverTimestamp(),
      });
      return const AppSuccess(null);
    } on FirebaseException catch (e, st) {
      AppLogger.error('blockUser failed', error: e, stackTrace: st);
      return AppError(_mapError(e, 'Unable to block user.'));
    } catch (e, st) {
      AppLogger.error('blockUser unexpected error', error: e, stackTrace: st);
      return const AppError(
        AppFailure(message: 'Unable to block user. Please try again.'),
      );
    }
  }

  @override
  Future<AppResult<void>> unblockUser({
    required String currentUid,
    required String targetUid,
  }) async {
    if (currentUid.isEmpty || targetUid.isEmpty) {
      return const AppError(
        AppFailure(message: 'Invalid user selected to unblock.'),
      );
    }

    try {
      await _blockedRef(currentUid).doc(targetUid).delete();
      return const AppSuccess(null);
    } on FirebaseException catch (e, st) {
      AppLogger.error('unblockUser failed', error: e, stackTrace: st);
      return AppError(_mapError(e, 'Unable to unblock user.'));
    } catch (e, st) {
      AppLogger.error('unblockUser unexpected error', error: e, stackTrace: st);
      return const AppError(
        AppFailure(message: 'Unable to unblock user. Please try again.'),
      );
    }
  }

  AppFailure _mapError(FirebaseException e, String fallback) {
    final message = switch (e.code) {
      'permission-denied' => 'You do not have permission to update block list.',
      'unavailable' || 'network-request-failed' =>
        'Network error. Check your internet connection and try again.',
      _ => '$fallback (${e.code})',
    };
    return AppFailure(code: e.code, message: message, cause: e);
  }
}
