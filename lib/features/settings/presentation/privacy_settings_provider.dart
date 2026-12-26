import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// User privacy preferences persisted locally via `SharedPreferences`.
@immutable
class PrivacySettings {
  const PrivacySettings({
    this.showOnlineStatus = true,
    this.showLastSeen = true,
    this.readReceipts = true,
  });

  final bool showOnlineStatus;
  final bool showLastSeen;
  final bool readReceipts;

  PrivacySettings copyWith({
    bool? showOnlineStatus,
    bool? showLastSeen,
    bool? readReceipts,
  }) {
    return PrivacySettings(
      showOnlineStatus: showOnlineStatus ?? this.showOnlineStatus,
      showLastSeen: showLastSeen ?? this.showLastSeen,
      readReceipts: readReceipts ?? this.readReceipts,
    );
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is PrivacySettings &&
            other.showOnlineStatus == showOnlineStatus &&
            other.showLastSeen == showLastSeen &&
            other.readReceipts == readReceipts);
  }

  @override
  int get hashCode =>
      Object.hash(showOnlineStatus, showLastSeen, readReceipts);
}

class PrivacySettingsNotifier extends Notifier<PrivacySettings> {
  static const _showOnlineStatusKey = 'cc_privacy_show_online';
  static const _showLastSeenKey = 'cc_privacy_show_last_seen';
  static const _readReceiptsKey = 'cc_privacy_read_receipts';

  @override
  PrivacySettings build() {
    _load();
    return const PrivacySettings();
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    if (!ref.mounted) return;
    state = PrivacySettings(
      showOnlineStatus: prefs.getBool(_showOnlineStatusKey) ?? true,
      showLastSeen: prefs.getBool(_showLastSeenKey) ?? true,
      readReceipts: prefs.getBool(_readReceiptsKey) ?? true,
    );
  }

  Future<void> setShowOnlineStatus(bool value) async {
    state = state.copyWith(showOnlineStatus: value);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_showOnlineStatusKey, value);
  }

  Future<void> setShowLastSeen(bool value) async {
    state = state.copyWith(showLastSeen: value);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_showLastSeenKey, value);
  }

  Future<void> setReadReceipts(bool value) async {
    state = state.copyWith(readReceipts: value);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_readReceiptsKey, value);
  }
}

final privacySettingsProvider =
    NotifierProvider<PrivacySettingsNotifier, PrivacySettings>(
  PrivacySettingsNotifier.new,
);
