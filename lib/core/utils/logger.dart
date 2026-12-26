import 'package:flutter/foundation.dart';

/// Lightweight logger for debug builds.
abstract final class AppLogger {
  static void info(String message, {String tag = 'ChatConnect'}) {
    if (kDebugMode) {
      debugPrint('[$tag] INFO: $message');
    }
  }

  static void error(
    String message, {
    String tag = 'ChatConnect',
    Object? error,
    StackTrace? stackTrace,
  }) {
    if (kDebugMode) {
      debugPrint('[$tag] ERROR: $message${error != null ? ' -> $error' : ''}');
      if (stackTrace != null) {
        debugPrint(stackTrace.toString());
      }
    }
  }
}
