import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../domain/chat_appearance.dart';

/// Persists global and per-chat wallpaper & bubble accent preferences locally
/// on-device via `SharedPreferences` (₹0, zero cloud reads/writes).
class ChatAppearanceState {
  const ChatAppearanceState({
    this.global = const ChatAppearance(),
    this.perChat = const <String, ChatAppearance>{},
  });

  final ChatAppearance global;
  final Map<String, ChatAppearance> perChat;

  ChatAppearance effectiveFor(String? chatId) {
    if (chatId != null && perChat.containsKey(chatId)) {
      return perChat[chatId]!;
    }
    return global;
  }

  ChatAppearanceState copyWith({
    ChatAppearance? global,
    Map<String, ChatAppearance>? perChat,
  }) {
    return ChatAppearanceState(
      global: global ?? this.global,
      perChat: perChat ?? this.perChat,
    );
  }
}

class ChatAppearanceNotifier extends Notifier<ChatAppearanceState> {
  static const _globalWallpaperKey = 'cc_wp_global';
  static const _globalAccentKey = 'cc_accent_global';
  static const _globalCustomPathKey = 'cc_wp_path_global';
  static const _perChatIdsKey = 'cc_wp_chat_ids';

  static String _wpKey(String chatId) => 'cc_wp_chat_$chatId';
  static String _accentKey(String chatId) => 'cc_accent_chat_$chatId';
  static String _pathKey(String chatId) => 'cc_wp_path_chat_$chatId';

  @override
  ChatAppearanceState build() {
    _load();
    return const ChatAppearanceState();
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    if (!ref.mounted) return;

    final global = ChatAppearance(
      wallpaper:
          ChatWallpaperPreset.fromId(prefs.getString(_globalWallpaperKey)),
      accent: BubbleAccentPreset.fromId(prefs.getString(_globalAccentKey)),
      customWallpaperPath: prefs.getString(_globalCustomPathKey),
    );

    final chatIds = prefs.getStringList(_perChatIdsKey) ?? const <String>[];
    final perChat = <String, ChatAppearance>{};
    for (final id in chatIds) {
      perChat[id] = ChatAppearance(
        wallpaper: ChatWallpaperPreset.fromId(prefs.getString(_wpKey(id))),
        accent: BubbleAccentPreset.fromId(prefs.getString(_accentKey(id))),
        customWallpaperPath: prefs.getString(_pathKey(id)),
      );
    }

    state = ChatAppearanceState(global: global, perChat: perChat);
  }

  Future<void> setWallpaper(
    ChatWallpaperPreset preset, {
    String? chatId,
  }) async {
    final current = state.effectiveFor(chatId);
    final updated = current.copyWith(
      wallpaper: preset,
      clearCustomPath: preset != ChatWallpaperPreset.customImage,
    );
    await _save(updated, chatId: chatId);
  }

  Future<void> setAccent(
    BubbleAccentPreset accent, {
    String? chatId,
  }) async {
    final current = state.effectiveFor(chatId);
    final updated = current.copyWith(accent: accent);
    await _save(updated, chatId: chatId);
  }

  Future<void> setCustomWallpaperFromFile(
    String sourcePath, {
    String? chatId,
  }) async {
    final docsDir = await getApplicationDocumentsDirectory();
    final wpDir = Directory('${docsDir.path}/wallpapers');
    if (!await wpDir.exists()) {
      await wpDir.create(recursive: true);
    }
    final key = chatId ?? 'global';
    final destPath =
        '${wpDir.path}/wp_${key}_${DateTime.now().millisecondsSinceEpoch}.jpg';
    await File(sourcePath).copy(destPath);

    final current = state.effectiveFor(chatId);
    final oldPath = current.customWallpaperPath;
    if (oldPath != null && oldPath != destPath) {
      try {
        final oldFile = File(oldPath);
        if (await oldFile.exists()) await oldFile.delete();
      } catch (_) {}
    }

    final updated = current.copyWith(
      wallpaper: ChatWallpaperPreset.customImage,
      customWallpaperPath: destPath,
    );
    await _save(updated, chatId: chatId);
  }

  Future<void> reset({String? chatId}) async {
    final prefs = await SharedPreferences.getInstance();
    if (!ref.mounted) return;

    if (chatId == null) {
      final oldPath = state.global.customWallpaperPath;
      if (oldPath != null) _deleteFileQuietly(oldPath);
      await prefs.remove(_globalWallpaperKey);
      await prefs.remove(_globalAccentKey);
      await prefs.remove(_globalCustomPathKey);
      state = state.copyWith(global: const ChatAppearance());
      return;
    }

    final oldPath = state.perChat[chatId]?.customWallpaperPath;
    if (oldPath != null) _deleteFileQuietly(oldPath);
    await prefs.remove(_wpKey(chatId));
    await prefs.remove(_accentKey(chatId));
    await prefs.remove(_pathKey(chatId));
    final ids = List<String>.from(
      prefs.getStringList(_perChatIdsKey) ?? const <String>[],
    )..remove(chatId);
    await prefs.setStringList(_perChatIdsKey, ids);

    final nextPerChat = Map<String, ChatAppearance>.from(state.perChat)
      ..remove(chatId);
    state = state.copyWith(perChat: nextPerChat);
  }

  Future<void> _save(ChatAppearance value, {String? chatId}) async {
    final prefs = await SharedPreferences.getInstance();
    if (!ref.mounted) return;

    if (chatId == null) {
      await prefs.setString(_globalWallpaperKey, value.wallpaper.id);
      await prefs.setString(_globalAccentKey, value.accent.id);
      if (value.customWallpaperPath != null) {
        await prefs.setString(
          _globalCustomPathKey,
          value.customWallpaperPath!,
        );
      } else {
        await prefs.remove(_globalCustomPathKey);
      }
      state = state.copyWith(global: value);
      return;
    }

    await prefs.setString(_wpKey(chatId), value.wallpaper.id);
    await prefs.setString(_accentKey(chatId), value.accent.id);
    if (value.customWallpaperPath != null) {
      await prefs.setString(_pathKey(chatId), value.customWallpaperPath!);
    } else {
      await prefs.remove(_pathKey(chatId));
    }

    final ids = List<String>.from(
      prefs.getStringList(_perChatIdsKey) ?? const <String>[],
    );
    if (!ids.contains(chatId)) {
      ids.add(chatId);
      await prefs.setStringList(_perChatIdsKey, ids);
    }

    final nextPerChat = Map<String, ChatAppearance>.from(state.perChat);
    nextPerChat[chatId] = value;
    state = state.copyWith(perChat: nextPerChat);
  }

  void _deleteFileQuietly(String path) {
    try {
      final f = File(path);
      if (f.existsSync()) f.deleteSync();
    } catch (_) {}
  }
}

final chatAppearanceStateProvider =
    NotifierProvider<ChatAppearanceNotifier, ChatAppearanceState>(
  ChatAppearanceNotifier.new,
);

/// Returns the effective [ChatAppearance] for [chatId] (or global default if null).
final chatAppearanceProvider =
    Provider.family<ChatAppearance, String?>((ref, chatId) {
  return ref.watch(chatAppearanceStateProvider).effectiveFor(chatId);
});
