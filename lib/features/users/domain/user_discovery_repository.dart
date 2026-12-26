import '../../../core/utils/app_result.dart';
import 'discovered_user.dart';

/// Contract for exact-match username discovery using Firestore.
abstract interface class UserDiscoveryRepository {
  /// Looks up a registered user by case-insensitive normalized username.
  /// Returns `AppSuccess(null)` when no user owns that username.
  Future<AppResult<DiscoveredUser?>> findUserByUsername({
    required String normalizedUsername,
  });

  /// Returns a deterministic 1-on-1 conversation ID for two UIDs so duplicate
  /// conversations are never created.
  String buildDirectConversationId({
    required String currentUid,
    required String peerUid,
  });
}
