import 'package:flutter/material.dart';

const List<String> _shortMonths = <String>[
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

/// Returns true if [a] and [b] fall on the same local calendar day.
bool isSameCalendarDay(DateTime a, DateTime b) {
  final localA = a.toLocal();
  final localB = b.toLocal();
  return localA.year == localB.year &&
      localA.month == localB.month &&
      localA.day == localB.day;
}

/// Formats a message date as `Today`, `Yesterday`, `12 Dec`, or `12 Dec 2025`
/// when [date] is in a different calendar year than [now].
String formatChatDateLabel(DateTime date, {DateTime? now}) {
  final localDate = date.toLocal();
  final localNow = (now ?? DateTime.now()).toLocal();

  final today = DateTime(localNow.year, localNow.month, localNow.day);
  final target = DateTime(localDate.year, localDate.month, localDate.day);
  final yesterday = DateTime(today.year, today.month, today.day - 1);

  if (target == today) return 'Today';
  if (target == yesterday) return 'Yesterday';

  final month = _shortMonths[target.month - 1];
  if (target.year == today.year) {
    return '${target.day} $month';
  }
  return '${target.day} $month ${target.year}';
}

/// Inline or floating sticky date pill divider shown between message days.
class ChatDateSeparator extends StatelessWidget {
  const ChatDateSeparator({
    super.key,
    required this.label,
    this.isSticky = false,
  });

  final String label;
  final bool isSticky;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    final backgroundColor = isDark
        ? theme.colorScheme.surfaceContainerHighest.withValues(
            alpha: isSticky ? 0.94 : 0.85,
          )
        : Colors.white.withValues(alpha: isSticky ? 0.98 : 0.96);

    return Center(
      child: Container(
        margin: EdgeInsets.symmetric(vertical: isSticky ? 0 : 10),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
        decoration: BoxDecoration(
          color: backgroundColor,
          borderRadius: BorderRadius.circular(999),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(
                alpha: isSticky ? (isDark ? 0.28 : 0.1) : (isDark ? 0.14 : 0.04),
              ),
              blurRadius: isSticky ? 8 : 4,
              offset: Offset(0, isSticky ? 2 : 1),
            ),
          ],
        ),
        child: Text(
          label,
          style: theme.textTheme.labelSmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.2,
          ),
        ),
      ),
    );
  }
}

/// Floating circular jump-to-bottom button with an optional new-message badge.
class ScrollToBottomButton extends StatelessWidget {
  const ScrollToBottomButton({
    super.key,
    required this.visible,
    required this.unreadCount,
    required this.onPressed,
  });

  final bool visible;
  final int unreadCount;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final badgeLabel = unreadCount > 99 ? '99+' : '$unreadCount';

    return IgnorePointer(
      ignoring: !visible,
      child: AnimatedOpacity(
        opacity: visible ? 1 : 0,
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOut,
        child: AnimatedScale(
          scale: visible ? 1 : 0.8,
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOut,
          child: Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.center,
            children: [
              Material(
                color: isDark
                    ? theme.colorScheme.surfaceContainerHighest
                    : theme.colorScheme.surface,
                elevation: 4,
                shadowColor: Colors.black.withValues(alpha: isDark ? 0.45 : 0.18),
                shape: CircleBorder(
                  side: BorderSide(
                    color: theme.colorScheme.outline.withValues(alpha: 0.6),
                  ),
                ),
                child: InkWell(
                  onTap: onPressed,
                  customBorder: const CircleBorder(),
                  child: Tooltip(
                    message: 'Scroll to bottom',
                    child: SizedBox(
                      width: 42,
                      height: 42,
                      child: Icon(
                        Icons.keyboard_arrow_down_rounded,
                        color: theme.colorScheme.onSurface,
                        size: 26,
                      ),
                    ),
                  ),
                ),
              ),
              if (unreadCount > 0)
                Positioned(
                  top: -8,
                  child: Container(
                    constraints: const BoxConstraints(minWidth: 20, minHeight: 20),
                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.primary,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: theme.colorScheme.surface,
                        width: 1.5,
                      ),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      badgeLabel,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.onPrimary,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        height: 1.1,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
