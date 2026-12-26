/// Represents a user's real-time online status and last-seen timestamp.
final class UserPresence {
  const UserPresence({
    this.isOnline = false,
    this.lastSeen,
  });

  final bool isOnline;
  final DateTime? lastSeen;

  /// Formats presence into a clean, readable UI label.
  /// Returns `null` when no presence data is available.
  String? formatLabel({DateTime? now}) {
    if (isOnline) return 'Online';
    final seen = lastSeen;
    if (seen == null) return null;

    final refNow = now ?? DateTime.now();
    final diff = refNow.difference(seen);
    if (diff.inSeconds < 120 && !diff.isNegative) {
      return 'Last seen recently';
    }

    final today = DateTime(refNow.year, refNow.month, refNow.day);
    final seenDay = DateTime(seen.year, seen.month, seen.day);
    final hh = seen.hour.toString().padLeft(2, '0');
    final mm = seen.minute.toString().padLeft(2, '0');

    if (seenDay == today) {
      return 'Last seen today at $hh:$mm';
    }
    if (today.difference(seenDay).inDays == 1) {
      return 'Last seen yesterday at $hh:$mm';
    }
    final dd = seen.day.toString().padLeft(2, '0');
    final mo = seen.month.toString().padLeft(2, '0');
    return 'Last seen $dd/$mo at $hh:$mm';
  }
}
