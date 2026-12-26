import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';

/// Built-in chat background wallpaper options (plus custom local gallery image).
enum ChatWallpaperPreset {
  defaultBlank('default', 'Default'),
  subtleDots('dots', 'Dots'),
  oceanMist('ocean', 'Ocean'),
  warmSand('sand', 'Sand'),
  softDusk('dusk', 'Dusk'),
  quietPine('pine', 'Pine'),
  customImage('custom', 'Photo');

  const ChatWallpaperPreset(this.id, this.label);

  final String id;
  final String label;

  static ChatWallpaperPreset fromId(String? id) {
    return ChatWallpaperPreset.values.firstWhere(
      (p) => p.id == id,
      orElse: () => ChatWallpaperPreset.defaultBlank,
    );
  }

  /// Light/dark gradient colors for gradient presets. Returns null for non-gradient presets.
  List<Color>? gradientColors({required bool isDark}) {
    return switch (this) {
      ChatWallpaperPreset.oceanMist => isDark
          ? const [Color(0xFF0F2027), Color(0xFF16323F)]
          : const [Color(0xFFE0F2FE), Color(0xFFECFDF5)],
      ChatWallpaperPreset.warmSand => isDark
          ? const [Color(0xFF231C14), Color(0xFF2E2216)]
          : const [Color(0xFFFEF3C7), Color(0xFFFFF7ED)],
      ChatWallpaperPreset.softDusk => isDark
          ? const [Color(0xFF1E1B2E), Color(0xFF2A1E36)]
          : const [Color(0xFFEDE9FE), Color(0xFFFCE7F3)],
      ChatWallpaperPreset.quietPine => isDark
          ? const [Color(0xFF12231B), Color(0xFF172E24)]
          : const [Color(0xFFDCFCE7), Color(0xFFF0FDF4)],
      _ => null,
    };
  }
}

/// Outgoing message bubble accent color presets (light & dark mode aware).
enum BubbleAccentPreset {
  defaultTeal('teal', 'Teal', Color(0xFF0F766E)),
  oceanBlue('blue', 'Blue', Color(0xFF2563EB)),
  indigo('indigo', 'Indigo', Color(0xFF4F46E5)),
  purple('purple', 'Purple', Color(0xFF7C3AED)),
  rose('rose', 'Rose', Color(0xFFE11D48)),
  amber('amber', 'Amber', Color(0xFFD97706)),
  emerald('emerald', 'Emerald', Color(0xFF059669));

  const BubbleAccentPreset(this.id, this.label, this.swatchColor);

  final String id;
  final String label;
  final Color swatchColor;

  static BubbleAccentPreset fromId(String? id) {
    return BubbleAccentPreset.values.firstWhere(
      (p) => p.id == id,
      orElse: () => BubbleAccentPreset.defaultTeal,
    );
  }

  /// Resolves the outgoing bubble fill color with balanced contrast for light/dark themes.
  Color bubbleColor({required bool isDark}) {
    if (this == BubbleAccentPreset.defaultTeal) {
      return isDark ? AppColors.outgoingBubbleDark : AppColors.outgoingBubbleLight;
    }
    return isDark
        ? Color.alphaBlend(
            swatchColor.withValues(alpha: 0.38),
            const Color(0xFF111827),
          )
        : Color.alphaBlend(
            swatchColor.withValues(alpha: 0.16),
            Colors.white,
          );
  }
}

/// Effective chat appearance settings (global default or per-chat override).
final class ChatAppearance {
  const ChatAppearance({
    this.wallpaper = ChatWallpaperPreset.defaultBlank,
    this.accent = BubbleAccentPreset.defaultTeal,
    this.customWallpaperPath,
  });

  final ChatWallpaperPreset wallpaper;
  final BubbleAccentPreset accent;
  final String? customWallpaperPath;

  bool get isDefault =>
      wallpaper == ChatWallpaperPreset.defaultBlank &&
      accent == BubbleAccentPreset.defaultTeal &&
      customWallpaperPath == null;

  ChatAppearance copyWith({
    ChatWallpaperPreset? wallpaper,
    BubbleAccentPreset? accent,
    String? customWallpaperPath,
    bool clearCustomPath = false,
  }) {
    return ChatAppearance(
      wallpaper: wallpaper ?? this.wallpaper,
      accent: accent ?? this.accent,
      customWallpaperPath: clearCustomPath
          ? null
          : (customWallpaperPath ?? this.customWallpaperPath),
    );
  }
}
