import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Persists whether push notifications are enabled on this device.
class NotificationSettingsNotifier extends Notifier<bool> {
  static const _enabledKey = 'cc_notifications_enabled';

  @override
  bool build() {
    _load();
    return true;
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    if (!ref.mounted) return;
    state = prefs.getBool(_enabledKey) ?? true;
  }

  Future<void> setEnabled(bool value) async {
    state = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_enabledKey, value);
  }
}

final notificationsEnabledProvider =
    NotifierProvider<NotificationSettingsNotifier, bool>(
  NotificationSettingsNotifier.new,
);
