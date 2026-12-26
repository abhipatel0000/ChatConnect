import 'package:flutter/material.dart';

import '../../features/profile/domain/username_helper.dart';

/// Circular avatar supporting a network profile photo with initials fallback
/// and an optional online status indicator dot.
class UserAvatar extends StatelessWidget {
  const UserAvatar({
    super.key,
    required this.name,
    this.initials,
    this.imageUrl,
    this.radius = 22,
    this.backgroundColor,
    this.isOnline = false,
    this.showOnlineIndicator = false,
    this.onTap,
  });

  final String name;
  final String? initials;
  final String? imageUrl;
  final double radius;
  final Color? backgroundColor;
  final bool isOnline;
  final bool showOnlineIndicator;
  final VoidCallback? onTap;

  String get _resolvedInitials {
    if (initials != null && initials!.trim().isNotEmpty) {
      return initials!.trim().toUpperCase();
    }
    return UsernameHelper.computeInitials(name);
  }

  String? get _resolvedImageUrl {
    final trimmed = imageUrl?.trim();
    if (trimmed == null || trimmed.isEmpty) return null;
    if (!trimmed.startsWith('http://') && !trimmed.startsWith('https://')) {
      return null;
    }
    return trimmed;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bg = backgroundColor ?? theme.colorScheme.primaryContainer;
    final fg = backgroundColor != null
        ? Colors.white
        : theme.colorScheme.onPrimaryContainer;
    final url = _resolvedImageUrl;
    final diameter = radius * 2;

    final initialsChild = Text(
      _resolvedInitials,
      style: TextStyle(
        color: fg,
        fontWeight: FontWeight.w600,
        fontSize: radius * 0.72,
      ),
    );

    final circle = CircleAvatar(
      radius: radius,
      backgroundColor: bg,
      child: url == null
          ? initialsChild
          : ClipOval(
              child: Image.network(
                url,
                width: diameter,
                height: diameter,
                fit: BoxFit.cover,
                gaplessPlayback: true,
                loadingBuilder: (context, child, loadingProgress) {
                  if (loadingProgress == null) return child;
                  return Center(child: initialsChild);
                },
                errorBuilder: (context, error, stackTrace) {
                  return Center(child: initialsChild);
                },
              ),
            ),
    );

    final avatar = Stack(
      clipBehavior: Clip.none,
      children: [
        circle,
        if (showOnlineIndicator && isOnline)
          Positioned(
            right: 0,
            bottom: 0,
            child: Container(
              width: radius * 0.52,
              height: radius * 0.52,
              decoration: BoxDecoration(
                color: const Color(0xFF22C55E),
                shape: BoxShape.circle,
                border: Border.all(
                  color: theme.colorScheme.surface,
                  width: 2,
                ),
              ),
            ),
          ),
      ],
    );

    if (onTap == null) return avatar;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(radius + 4),
      child: avatar,
    );
  }
}
