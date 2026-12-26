import 'package:flutter/material.dart';

/// Consistent, minimal color palette for ChatConnect light and dark themes.
abstract final class AppColors {
  // Brand & Accent (refined emerald-teal inspired by modern messaging apps)
  static const Color primaryLight = Color(0xFF0F766E);
  static const Color primaryDark = Color(0xFF2DD4BF);
  static const Color onPrimaryLight = Color(0xFFFFFFFF);
  static const Color onPrimaryDark = Color(0xFF042F2E);

  static const Color primaryContainerLight = Color(0xFFCCFBF1);
  static const Color primaryContainerDark = Color(0xFF134E4A);

  // Surfaces - Light
  static const Color backgroundLight = Color(0xFFF8FAFC);
  static const Color surfaceLight = Color(0xFFFFFFFF);
  static const Color surfaceVariantLight = Color(0xFFF1F5F9);
  static const Color dividerLight = Color(0xFFE2E8F0);

  // Surfaces - Dark
  static const Color backgroundDark = Color(0xFF0B1117);
  static const Color surfaceDark = Color(0xFF121A22);
  static const Color surfaceVariantDark = Color(0xFF1B2632);
  static const Color dividerDark = Color(0xFF243240);

  // Text
  static const Color textPrimaryLight = Color(0xFF0F172A);
  static const Color textSecondaryLight = Color(0xFF475569);
  static const Color textPrimaryDark = Color(0xFFF1F5F9);
  static const Color textSecondaryDark = Color(0xFF94A3B8);

  // Semantic
  static const Color success = Color(0xFF16A34A);
  static const Color warning = Color(0xFFD97706);
  static const Color errorLight = Color(0xFFDC2626);
  static const Color errorDark = Color(0xFFF87171);

  // Chat bubble tokens (for upcoming messaging phases)
  static const Color outgoingBubbleLight = Color(0xFFD1FAE5);
  static const Color outgoingBubbleDark = Color(0xFF115E59);
  static const Color incomingBubbleLight = Color(0xFFFFFFFF);
  static const Color incomingBubbleDark = Color(0xFF1B2632);
}
