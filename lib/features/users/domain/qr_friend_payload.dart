import '../../../core/utils/app_result.dart';
import '../../profile/domain/username_helper.dart';

/// Builds and parses QR code payloads for adding friends without typing usernames.
abstract final class QrFriendPayload {
  static const String scheme = 'chatconnect';
  static const String host = 'user';

  /// Encodes a username into a `chatconnect://user/<normalized>` URI string.
  static String buildPayload(String username) {
    final normalized = UsernameHelper.normalize(username);
    return '$scheme://$host/$normalized';
  }

  /// Extracts and validates a normalized username from a scanned QR value.
  ///
  /// Accepts `chatconnect://user/<username>` URIs as well as plain `@username`
  /// or `username` strings. Returns `null` if the payload is not valid.
  static String? parseUsername(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;

    String candidate = trimmed;
    final uri = Uri.tryParse(trimmed);
    if (uri != null && uri.scheme.isNotEmpty) {
      if (uri.scheme.toLowerCase() != scheme ||
          uri.host.toLowerCase() != host ||
          uri.pathSegments.length != 1) {
        return null;
      }
      candidate = uri.pathSegments.first;
    }

    final validation = UsernameHelper.validate(candidate);
    if (validation is AppError<String>) {
      return null;
    }
    return UsernameHelper.normalize(candidate);
  }
}
