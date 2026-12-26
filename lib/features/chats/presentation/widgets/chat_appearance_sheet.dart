import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/theme/app_colors.dart';
import '../../domain/chat_appearance.dart';
import '../chat_appearance_provider.dart';

/// Renders the configured chat wallpaper behind the message list.
class ChatWallpaperBackground extends StatelessWidget {
  const ChatWallpaperBackground({
    super.key,
    required this.appearance,
    required this.child,
  });

  final ChatAppearance appearance;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final customPath = appearance.customWallpaperPath;

    if (appearance.wallpaper == ChatWallpaperPreset.customImage &&
        customPath != null &&
        File(customPath).existsSync()) {
      return Stack(
        fit: StackFit.expand,
        children: [
          Image.file(
            File(customPath),
            fit: BoxFit.cover,
            errorBuilder: (_, _, _) => const SizedBox.shrink(),
          ),
          // Subtle scrim so message bubbles remain crisp and readable.
          ColoredBox(
            color: isDark
                ? Colors.black.withValues(alpha: 0.45)
                : Colors.white.withValues(alpha: 0.25),
          ),
          child,
        ],
      );
    }

    final gradient = appearance.wallpaper.gradientColors(isDark: isDark);
    if (gradient != null) {
      return DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: gradient,
          ),
        ),
        child: child,
      );
    }

    if (appearance.wallpaper == ChatWallpaperPreset.subtleDots) {
      return CustomPaint(
        painter: _SubtleDotsPainter(
          dotColor: (isDark ? Colors.white : theme.colorScheme.primary)
              .withValues(alpha: isDark ? 0.08 : 0.11),
        ),
        child: child,
      );
    }

    return child;
  }
}

class _SubtleDotsPainter extends CustomPainter {
  const _SubtleDotsPainter({required this.dotColor});

  final Color dotColor;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = dotColor;
    const spacing = 22.0;
    for (double y = 10; y < size.height; y += spacing) {
      final xOffset = ((y ~/ spacing).isOdd) ? spacing / 2 : 0.0;
      for (double x = 10 + xOffset; x < size.width; x += spacing) {
        canvas.drawCircle(Offset(x, y), 1.6, paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _SubtleDotsPainter oldDelegate) =>
      oldDelegate.dotColor != dotColor;
}

/// Modal bottom sheet to pick a custom chat wallpaper and bubble accent color.
/// Pass [chatId] to customize a single chat, or `null` to set the global default.
Future<void> showChatAppearanceSheet(
  BuildContext context, {
  String? chatId,
}) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (_) => _ChatAppearanceSheet(chatId: chatId),
  );
}

class _ChatAppearanceSheet extends ConsumerWidget {
  const _ChatAppearanceSheet({this.chatId});

  final String? chatId;

  Future<void> _pickCustomPhoto(BuildContext context, WidgetRef ref) async {
    try {
      final picker = ImagePicker();
      final picked = await picker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 1600,
        maxHeight: 1600,
        imageQuality: 82,
      );
      if (picked == null) return;
      await ref
          .read(chatAppearanceStateProvider.notifier)
          .setCustomWallpaperFromFile(picked.path, chatId: chatId);
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Unable to pick wallpaper image.')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final appearance = ref.watch(chatAppearanceProvider(chatId));
    final notifier = ref.read(chatAppearanceStateProvider.notifier);

    final outgoingColor = appearance.accent.bubbleColor(isDark: isDark);
    final incomingColor = isDark
        ? AppColors.incomingBubbleDark
        : AppColors.incomingBubbleLight;

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          AppConstants.spaceMd,
          0,
          AppConstants.spaceMd,
          AppConstants.spaceLg,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    chatId == null
                        ? 'Default chat appearance'
                        : 'Chat wallpaper & color',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                if (!appearance.isDefault)
                  TextButton(
                    onPressed: () => notifier.reset(chatId: chatId),
                    child: const Text('Reset'),
                  ),
              ],
            ),
            const SizedBox(height: AppConstants.spaceSm),
            // Live mini preview
            ClipRRect(
              borderRadius: BorderRadius.circular(AppConstants.radiusLg),
              child: Container(
                height: 112,
                width: double.infinity,
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerLowest,
                  border: Border.all(
                    color: theme.colorScheme.outline.withValues(alpha: 0.4),
                  ),
                  borderRadius: BorderRadius.circular(AppConstants.radiusLg),
                ),
                child: ChatWallpaperBackground(
                  appearance: appearance,
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Align(
                          alignment: Alignment.centerLeft,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 7,
                            ),
                            decoration: BoxDecoration(
                              color: incomingColor,
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Text(
                              'Hey! How does this look?',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: isDark
                                    ? AppColors.textPrimaryDark
                                    : AppColors.textPrimaryLight,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Align(
                          alignment: Alignment.centerRight,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 7,
                            ),
                            decoration: BoxDecoration(
                              color: outgoingColor,
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Text(
                              'Love this vibe! ✨',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: isDark
                                    ? AppColors.textPrimaryDark
                                    : AppColors.textPrimaryLight,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: AppConstants.spaceMd),
            Text(
              'Bubble accent color',
              style: theme.textTheme.titleSmall?.copyWith(
                color: theme.colorScheme.primary,
              ),
            ),
            const SizedBox(height: AppConstants.spaceSm),
            Wrap(
              spacing: 12,
              runSpacing: 10,
              children: BubbleAccentPreset.values.map((preset) {
                final selected = appearance.accent == preset;
                return InkWell(
                  borderRadius: BorderRadius.circular(24),
                  onTap: () => notifier.setAccent(preset, chatId: chatId),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: preset.swatchColor,
                          shape: BoxShape.circle,
                          border: selected
                              ? Border.all(
                                  color: theme.colorScheme.onSurface,
                                  width: 2.5,
                                )
                              : null,
                        ),
                        child: selected
                            ? const Icon(
                                Icons.check_rounded,
                                color: Colors.white,
                                size: 20,
                              )
                            : null,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        preset.label,
                        style: theme.textTheme.labelSmall,
                      ),
                    ],
                  ),
                );
              }).toList(),
            ),
            const SizedBox(height: AppConstants.spaceMd),
            Text(
              'Chat wallpaper',
              style: theme.textTheme.titleSmall?.copyWith(
                color: theme.colorScheme.primary,
              ),
            ),
            const SizedBox(height: AppConstants.spaceSm),
            SizedBox(
              height: 92,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  ...ChatWallpaperPreset.values
                      .where((p) => p != ChatWallpaperPreset.customImage)
                      .map((preset) {
                    final selected = appearance.wallpaper == preset;
                    return Padding(
                      padding: const EdgeInsets.only(right: 10),
                      child: _WallpaperTile(
                        label: preset.label,
                        selected: selected,
                        preview: ChatWallpaperBackground(
                          appearance: ChatAppearance(wallpaper: preset),
                          child: const SizedBox.expand(),
                        ),
                        onTap: () =>
                            notifier.setWallpaper(preset, chatId: chatId),
                      ),
                    );
                  }),
                  _WallpaperTile(
                    label: 'Gallery',
                    selected:
                        appearance.wallpaper == ChatWallpaperPreset.customImage,
                    preview: ColoredBox(
                      color: theme.colorScheme.surfaceContainerHighest,
                      child: const Center(
                        child: Icon(Icons.add_photo_alternate_outlined),
                      ),
                    ),
                    onTap: () => _pickCustomPhoto(context, ref),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _WallpaperTile extends StatelessWidget {
  const _WallpaperTile({
    required this.label,
    required this.selected,
    required this.preview,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final Widget preview;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return GestureDetector(
      onTap: onTap,
      child: SizedBox(
        width: 66,
        child: Column(
          children: [
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surfaceContainerLowest,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: selected
                          ? theme.colorScheme.primary
                          : theme.colorScheme.outline.withValues(alpha: 0.5),
                      width: selected ? 2.4 : 1,
                    ),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: preview,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              label,
              style: theme.textTheme.labelSmall?.copyWith(
                fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }
}
