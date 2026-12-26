import 'package:flutter/material.dart';

import '../../core/constants/app_constants.dart';
import '../../features/profile/domain/username_helper.dart';
import '../models/chat_models.dart';

/// Conversation preview tile matching the rounded card layout with squircle gradient avatar.
class ChatListTile extends StatelessWidget {
  const ChatListTile({
    super.key,
    required this.chat,
    required this.onTap,
    this.draftText,
    this.isHighlighted = false,
  });

  final ChatPreview chat;
  final VoidCallback onTap;
  final String? draftText;
  final bool isHighlighted;

  static const _accentLight = Color(0xFF0B8468);
  static const _accentDark = Color(0xFF2DD4BF);

  List<Color> _avatarGradientColors() {
    if (chat.isGroup) {
      return const [Color(0xFF0FB9A8), Color(0xFF1E78E8)];
    }
    const palettes = [
      [Color(0xFFFF9A62), Color(0xFFFF5E7E)],
      [Color(0xFF0FB9A8), Color(0xFF1E78E8)],
      [Color(0xFF8B5CF6), Color(0xFFEC4899)],
      [Color(0xFF3B82F6), Color(0xFF6366F1)],
    ];
    final idx = chat.avatarColorValue.abs() % palettes.length;
    return palettes[idx];
  }

  String? get _resolvedImageUrl {
    final trimmed = chat.avatarUrl?.trim();
    if (trimmed == null || trimmed.isEmpty) return null;
    if (!trimmed.startsWith('http://') && !trimmed.startsWith('https://')) {
      return null;
    }
    return trimmed;
  }

  Widget _buildSquircleAvatar(BuildContext context, Color ringColor) {
    final initials = UsernameHelper.computeInitials(chat.peerName);
    final url = _resolvedImageUrl;
    final gradientColors = _avatarGradientColors();

    final initialsChild = Text(
      initials,
      style: const TextStyle(
        color: Colors.white,
        fontWeight: FontWeight.w700,
        fontSize: 19,
        letterSpacing: 0.2,
      ),
    );

    return Stack(
      clipBehavior: Clip.none,
      children: [
        Container(
          width: 54,
          height: 54,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: gradientColors,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          alignment: Alignment.center,
          child: url == null
              ? initialsChild
              : Image.network(
                  url,
                  width: 54,
                  height: 54,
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
        if (!chat.isGroup && chat.isOnline)
          Positioned(
            right: -2,
            bottom: -2,
            child: Container(
              width: 14,
              height: 14,
              decoration: BoxDecoration(
                color: const Color(0xFF22C55E),
                shape: BoxShape.circle,
                border: Border.all(
                  color: ringColor,
                  width: 2.2,
                ),
              ),
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final hasUnread = chat.unreadCount > 0;
    final trimmedDraft = draftText?.trim() ?? '';
    final hasDraft = trimmedDraft.isNotEmpty;
    final previewText = chat.lastMessage.trim().isEmpty
        ? 'No messages yet'
        : chat.lastMessage;

    final accentColor = isDark ? _accentDark : _accentLight;
    final cardColor = isHighlighted
        ? (isDark ? const Color(0xFF132B25) : const Color(0xFFEDF8F4))
        : Colors.transparent;
    final ringColor = isHighlighted
        ? (isDark ? const Color(0xFF132B25) : const Color(0xFFEDF8F4))
        : (isDark ? theme.colorScheme.surface : Colors.white);
    final titleColor = isDark ? theme.colorScheme.onSurface : const Color(0xFF111827);
    final timeColor = (isHighlighted || hasUnread)
        ? accentColor
        : (isDark ? theme.colorScheme.onSurfaceVariant : const Color(0xFF6B7280));
    final previewColor = isDark
        ? theme.colorScheme.onSurfaceVariant
        : const Color(0xFF6B7280);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 3),
      child: Material(
        color: cardColor,
        borderRadius: BorderRadius.circular(22),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(22),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                _buildSquircleAvatar(context, ringColor),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              chat.peerName,
                              style: TextStyle(
                                color: titleColor,
                                fontSize: 16.5,
                                fontWeight: FontWeight.w700,
                                letterSpacing: -0.2,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: AppConstants.spaceSm),
                          Text(
                            chat.timestampLabel,
                            style: TextStyle(
                              color: timeColor,
                              fontSize: 12.5,
                              fontWeight: (isHighlighted || hasUnread)
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        chat.isGroup
                            ? '${chat.participantCount} ${chat.participantCount == 1 ? 'member' : 'members'}'
                            : '@${chat.peerUsername}',
                        style: TextStyle(
                          color: accentColor,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Expanded(
                            child: hasDraft
                                ? Text.rich(
                                    TextSpan(
                                      children: [
                                        TextSpan(
                                          text: 'Draft: ',
                                          style: TextStyle(
                                            color: theme.colorScheme.error,
                                            fontSize: 13.5,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                        TextSpan(
                                          text: trimmedDraft,
                                          style: TextStyle(
                                            color: previewColor,
                                            fontSize: 13.5,
                                            fontWeight: FontWeight.w400,
                                          ),
                                        ),
                                      ],
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  )
                                : Text(
                                    previewText,
                                    style: TextStyle(
                                      color: previewColor,
                                      fontSize: 13.5,
                                      fontWeight: hasUnread
                                          ? FontWeight.w500
                                          : FontWeight.w400,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                          ),
                          if (hasUnread) ...[
                            const SizedBox(width: AppConstants.spaceSm),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: accentColor,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Text(
                                chat.unreadCount > 99
                                    ? '99+'
                                    : '${chat.unreadCount}',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
