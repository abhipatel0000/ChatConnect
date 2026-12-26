import 'package:cloud_firestore/cloud_firestore.dart';

import '../../../core/utils/app_result.dart';
import '../../../core/utils/logger.dart';
import '../domain/discovered_user.dart';
import '../domain/user_discovery_repository.dart';

/// Firestore-backed implementation of [UserDiscoveryRepository] (Spark-only).
final class FirebaseUserDiscoveryRepository implements UserDiscoveryRepository {
  FirebaseUserDiscoveryRepository(this._firestore);

  final FirebaseFirestore _firestore;

  @override
  Future<AppResult<DiscoveredUser?>> findUserByUsername({
    required String normalizedUsername,
  }) async {
    try {
      final indexSnap = await _firestore
          .collection('usernames')
          .doc(normalizedUsername)
          .get();

      if (!indexSnap.exists) {
        return const AppSuccess(null);
      }

      final targetUid = indexSnap.data()?['uid'] as String?;
      if (targetUid == null || targetUid.isEmpty) {
        return const AppSuccess(null);
      }

      // Read only `publicProfiles/{uid}` so private `users/{uid}` (email) is never accessed.
      final publicSnap = await _firestore
          .collection('publicProfiles')
          .doc(targetUid)
          .get();

      if (!publicSnap.exists || publicSnap.data() == null) {
        return const AppSuccess(null);
      }

      return AppSuccess(DiscoveredUser.fromMap(publicSnap.data()!));
    } on FirebaseException catch (e, st) {
      AppLogger.error(
        'findUserByUsername failed (${e.code})',
        error: e,
        stackTrace: st,
      );
      return AppError(_mapFirestoreError(e));
    } catch (e, st) {
      AppLogger.error(
        'findUserByUsername unexpected error',
        error: e,
        stackTrace: st,
      );
      return const AppError(
        AppFailure(
          message: 'Unable to search right now. Check your connection and try again.',
        ),
      );
    }
  }

  @override
  String buildDirectConversationId({
    required String currentUid,
    required String peerUid,
  }) {
    final ids = [currentUid, peerUid]..sort();
    return '${ids[0]}_${ids[1]}';
  }

  AppFailure _mapFirestoreError(FirebaseException e) {
    final message = switch (e.code) {
      'permission-denied' => 'Please sign in to search for users.',
      'unavailable' || 'network-request-failed' =>
        'Network unavailable. Please check your internet connection.',
      _ => 'Unable to complete search (${e.code}). Please try again.',
    };
    return AppFailure(code: e.code, message: message, cause: e);
  }
}
