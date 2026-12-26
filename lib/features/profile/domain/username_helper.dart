import '../../../core/utils/app_result.dart';

/// Utilities for username validation, case-insensitive normalization, and avatars.
abstract final class UsernameHelper {
  static final RegExp _usernameRegex = RegExp(r'^[a-zA-Z0-9._]{3,20}$');

  static const List<int> avatarPalette = [
    0xFF0F766E,
    0xFF0369A1,
    0xFF7C3AED,
    0xFFB45309,
    0xFFBE185D,
    0xFF15803D,
    0xFF4338CA,
  ];

  /// Strips optional leading `@`, trims whitespace, and lowercases.
  static String normalize(String raw) {
    var value = raw.trim();
    if (value.startsWith('@')) {
      value = value.substring(1);
    }
    return value.trim().toLowerCase();
  }

  /// Strips optional leading `@` and trims without altering case.
  static String cleanDisplay(String raw) {
    var value = raw.trim();
    if (value.startsWith('@')) {
      value = value.substring(1);
    }
    return value.trim();
  }

  /// Validates username format and returns the cleaned display username.
  static AppResult<String> validate(String raw) {
    final cleaned = cleanDisplay(raw);
    if (cleaned.isEmpty) {
      return const AppError(
        AppFailure(
          code: 'empty-username',
          message: 'Please choose a username.',
        ),
      );
    }

    if (!_usernameRegex.hasMatch(cleaned)) {
      return const AppError(
        AppFailure(
          code: 'invalid-username',
          message:
              'Username must be 3–20 characters (letters, numbers, . or _).',
        ),
      );
    }

    if (cleaned.startsWith('.') ||
        cleaned.endsWith('.') ||
        cleaned.contains('..')) {
      return const AppError(
        AppFailure(
          code: 'invalid-username',
          message: 'Username cannot start, end, or contain consecutive dots.',
        ),
      );
    }

    return AppSuccess(cleaned);
  }

  static String computeInitials(String name) {
    final parts = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((p) => p.isNotEmpty)
        .toList();
    if (parts.isEmpty) return '?';
    if (parts.length == 1) {
      return parts.first[0].toUpperCase();
    }
    return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
  }
}
