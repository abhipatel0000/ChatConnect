import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/constants/app_constants.dart';
import '../../core/theme/app_colors.dart';
import '../../features/attachments/domain/attachment_models.dart';
import '../../features/attachments/presentation/widgets/file_attachment_widget.dart';
import '../../features/attachments/presentation/widgets/image_attachment_widgets.dart';
import '../../features/attachments/presentation/widgets/voice_attachment_widgets.dart';
import '../../features/chats/domain/message_model.dart';

/// Message bubble with sent, delivered, read, sending, retry, quoted reply,
/// and Phase 11 image/file/voice attachment support.
class MessageBubble extends StatelessWidget {
  const MessageBubble({
    super.key,
    required this.message,
    required this.isOutgoing,
    required this.timestampLabel,
    this.outgoingBubbleColor,
    this.senderName,
    this.replySenderLabel,
    this.isHighlighted = false,
    this.hideReceiptIcon = false,
    this.onRetry,
    this.onCancelUpload,
    this.onLongPress,
    this.onReplyTap,
  });

  final MessageModel message;
  final bool isOutgoing;
  final String timestampLabel;
  final Color? outgoingBubbleColor;
  final String? senderName;
  final String? replySenderLabel;
  final bool isHighlighted;
  final bool hideReceiptIcon;
  final VoidCallback? onRetry;
  final VoidCallback? onCancelUpload;
  final VoidCallback? onLongPress;
  final VoidCallback? onReplyTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    final bubbleColor = isOutgoing
        ? (outgoingBubbleColor ??
            (isDark
                ? AppColors.outgoingBubbleDark
                : AppColors.outgoingBubbleLight))
        : (isDark
            ? AppColors.incomingBubbleDark
            : AppColors.incomingBubbleLight);

    final textColor =
        isDark ? AppColors.textPrimaryDark : AppColors.textPrimaryLight;
    final metaColor =
        isDark ? AppColors.textSecondaryDark : AppColors.textSecondaryLight;

    final isFailed = message.deliveryState == MessageDeliveryState.failed;
    final isSending = message.deliveryState == MessageDeliveryState.sending;
    final isDeleted = message.isDeleted;
    final reply = (!isDeleted) ? message.replyTo : null;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeOut,
      padding: const EdgeInsets.symmetric(horizontal: 2),
      decoration: BoxDecoration(
        color: isHighlighted
            ? theme.colorScheme.primary.withValues(alpha: isDark ? 0.22 : 0.14)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(AppConstants.radiusLg),
      ),
      child: Align(
        alignment: isOutgoing ? Alignment.centerRight : Alignment.centerLeft,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: MediaQuery.sizeOf(context).width * 0.78,
          ),
          child: GestureDetector(
            onTap: isFailed ? onRetry : null,
            onLongPress: (!isFailed && !isSending) ? onLongPress : null,
            child: Container(
              margin: const EdgeInsets.symmetric(vertical: 3),
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
              decoration: BoxDecoration(
                color: bubbleColor,
                borderRadius: BorderRadius.only(
                  topLeft: const Radius.circular(18),
                  topRight: const Radius.circular(18),
                  bottomLeft: Radius.circular(isOutgoing ? 18 : 4),
                  bottomRight: Radius.circular(isOutgoing ? 4 : 18),
                ),
                boxShadow: isDark
                    ? null
                    : [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.045),
                          blurRadius: 4,
                          offset: const Offset(0, 1),
                        ),
                      ],
                border: isFailed
                    ? Border.all(color: theme.colorScheme.error, width: 1.2)
                    : null,
              ),
              child: Column(
                crossAxisAlignment:
                    (!isOutgoing && senderName != null && senderName!.isNotEmpty) ||
                            reply != null
                        ? CrossAxisAlignment.start
                        : CrossAxisAlignment.end,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (!isOutgoing &&
                      senderName != null &&
                      senderName!.isNotEmpty) ...[
                    Text(
                      senderName!,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.primary,
                        fontWeight: FontWeight.w700,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                  ],
                  if (reply != null) ...[
                    _QuotedReplyCard(
                      reply: reply,
                      senderLabel: replySenderLabel ?? reply.senderName,
                      isOutgoingBubble: isOutgoing,
                      onTap: onReplyTap,
                    ),
                    const SizedBox(height: 6),
                  ],
                if (isDeleted)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.block_rounded,
                        size: 15,
                        color: metaColor,
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          isOutgoing
                              ? 'You deleted this message'
                              : 'This message was deleted',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: metaColor,
                            fontStyle: FontStyle.italic,
                          ),
                        ),
                      ),
                    ],
                  )
                else
                  switch (message.contentType) {
                    MessageContentType.image => ImageMessageContent(
                        message: message,
                        textColor: textColor,
                        metaColor: metaColor,
                        onRetryUpload: onRetry,
                        onCancelUpload: onCancelUpload,
                      ),
                    MessageContentType.file => FileMessageContent(
                        message: message,
                        textColor: textColor,
                        metaColor: metaColor,
                        onRetryUpload: onRetry,
                        onCancelUpload: onCancelUpload,
                      ),
                    MessageContentType.voice => VoiceMessageContent(
                        message: message,
                        textColor: textColor,
                        metaColor: metaColor,
                        onRetryUpload: onRetry,
                        onCancelUpload: onCancelUpload,
                      ),
                    MessageContentType.text => Text(
                        message.text,
                        style: theme.textTheme.bodyLarge
                            ?.copyWith(color: textColor),
                      ),
                  },
                const SizedBox(height: 4),
                Align(
                  alignment: Alignment.centerRight,
                  widthFactor: 1.0,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (isFailed) ...[
                        Icon(
                          Icons.error_outline_rounded,
                          size: 13,
                          color: theme.colorScheme.error,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          'Failed • Tap to retry',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: theme.colorScheme.error,
                            fontSize: 11,
                          ),
                        ),
                      ] else if (isSending) ...[
                        Icon(
                          Icons.schedule_rounded,
                          size: 13,
                          color: metaColor,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          'Sending...',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: metaColor,
                            fontSize: 11,
                          ),
                        ),
                      ] else ...[
                        if (!isDeleted && message.isEdited) ...[
                          Text(
                            'Edited • ',
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: metaColor,
                              fontSize: 11,
                              fontStyle: FontStyle.italic,
                            ),
                          ),
                        ],
                        Text(
                          timestampLabel,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: metaColor,
                            fontSize: 11,
                          ),
                        ),
                        if (isOutgoing && !isDeleted && !hideReceiptIcon) ...[
                          const SizedBox(width: 4),
                          _ReceiptIcon(
                            status: message.status,
                            hasPendingWrites: message.hasPendingWrites,
                            defaultColor: metaColor,
                            readColor: isDark
                                ? const Color(0xFF2DD4BF)
                                : const Color(0xFF0B8468),
                          ),
                        ],
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
    );
  }
}

class _QuotedReplyCard extends StatelessWidget {
  const _QuotedReplyCard({
    required this.reply,
    required this.senderLabel,
    required this.isOutgoingBubble,
    this.onTap,
  });

  final MessageReply reply;
  final String senderLabel;
  final bool isOutgoingBubble;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final accentColor =
        isDark ? const Color(0xFF2DD4BF) : const Color(0xFF0B8468);
    final bgColor = isDark
        ? Colors.black.withValues(alpha: 0.22)
        : (isOutgoingBubble
            ? const Color(0xFF0B8468).withValues(alpha: 0.09)
            : theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.7));
    final textColor =
        isDark ? AppColors.textSecondaryDark : const Color(0xFF374151);
    final mediaIcon = switch (reply.contentType) {
      MessageContentType.image => Icons.photo_outlined,
      MessageContentType.file => Icons.insert_drive_file_outlined,
      MessageContentType.voice => Icons.mic_none_rounded,
      MessageContentType.text => null,
    };

    return Material(
      color: bgColor,
      borderRadius: BorderRadius.circular(10),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: IntrinsicHeight(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                width: 3.5,
                color: accentColor,
              ),
              Flexible(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(8, 6, 10, 6),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        senderLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: accentColor,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 1),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (mediaIcon != null) ...[
                            Icon(mediaIcon, size: 13, color: textColor),
                            const SizedBox(width: 4),
                          ],
                          Flexible(
                            child: Text(
                              reply.previewText,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: textColor,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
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

/// Quoted reply preview bar displayed above the message composer.
class ReplyPreviewBar extends StatelessWidget {
  const ReplyPreviewBar({
    super.key,
    required this.senderLabel,
    required this.previewText,
    required this.contentType,
    required this.onCancel,
  });

  final String senderLabel;
  final String previewText;
  final MessageContentType contentType;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final mediaIcon = switch (contentType) {
      MessageContentType.image => Icons.photo_outlined,
      MessageContentType.file => Icons.insert_drive_file_outlined,
      MessageContentType.voice => Icons.mic_none_rounded,
      MessageContentType.text => null,
    };

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(
        AppConstants.spaceMd,
        AppConstants.spaceXs,
        AppConstants.spaceXs,
        AppConstants.spaceXs,
      ),
      color: theme.colorScheme.surfaceContainerHighest,
      child: IntrinsicHeight(
        child: Row(
          children: [
            Container(
              width: 3.5,
              decoration: BoxDecoration(
                color: theme.colorScheme.primary,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(width: 10),
            Icon(
              Icons.reply_rounded,
              size: 18,
              color: theme.colorScheme.primary,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Replying to $senderLabel',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: theme.colorScheme.primary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Row(
                    children: [
                      if (mediaIcon != null) ...[
                        Icon(
                          mediaIcon,
                          size: 13,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                        const SizedBox(width: 4),
                      ],
                      Expanded(
                        child: Text(
                          previewText,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: 'Cancel reply',
              onPressed: onCancel,
              icon: const Icon(Icons.close_rounded, size: 18),
            ),
          ],
        ),
      ),
    );
  }
}

/// Wraps a message bubble with a smooth swipe-right-to-reply gesture.
class SwipeToReply extends StatefulWidget {
  const SwipeToReply({
    super.key,
    required this.child,
    required this.onReply,
    this.enabled = true,
  });

  final Widget child;
  final VoidCallback onReply;
  final bool enabled;

  @override
  State<SwipeToReply> createState() => _SwipeToReplyState();
}

class _SwipeToReplyState extends State<SwipeToReply>
    with SingleTickerProviderStateMixin {
  static const double _triggerThreshold = 56.0;
  static const double _maxDrag = 80.0;

  late final AnimationController _resetController;
  Animation<double>? _resetAnimation;
  double _dragExtent = 0.0;
  bool _triggeredHaptic = false;

  @override
  void initState() {
    super.initState();
    _resetController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 180),
    )..addListener(() {
        final anim = _resetAnimation;
        if (anim != null) {
          setState(() => _dragExtent = anim.value);
        }
      });
  }

  @override
  void dispose() {
    _resetController.dispose();
    super.dispose();
  }

  void _onHorizontalDragStart(DragStartDetails details) {
    if (!widget.enabled) return;
    _resetController.stop();
    _triggeredHaptic = false;
  }

  void _onHorizontalDragUpdate(DragUpdateDetails details) {
    if (!widget.enabled) return;
    final next = _dragExtent + details.delta.dx;
    if (next <= 0) {
      if (_dragExtent != 0) {
        setState(() => _dragExtent = 0);
      }
      return;
    }

    // Apply gentle resistance beyond the trigger threshold.
    final damped = next <= _triggerThreshold
        ? next
        : _triggerThreshold + ((next - _triggerThreshold) * 0.35);
    final clamped = damped.clamp(0.0, _maxDrag);

    if (!_triggeredHaptic && clamped >= _triggerThreshold) {
      _triggeredHaptic = true;
      HapticFeedback.lightImpact();
    } else if (_triggeredHaptic && clamped < _triggerThreshold) {
      _triggeredHaptic = false;
    }

    setState(() => _dragExtent = clamped);
  }

  void _onHorizontalDragEnd(DragEndDetails details) {
    if (!widget.enabled) return;
    final shouldReply = _dragExtent >= _triggerThreshold;
    _resetAnimation = Tween<double>(begin: _dragExtent, end: 0.0).animate(
      CurvedAnimation(parent: _resetController, curve: Curves.easeOutCubic),
    );
    _resetController.forward(from: 0.0);
    _triggeredHaptic = false;

    if (shouldReply) {
      widget.onReply();
    }
  }

  void _onHorizontalDragCancel() {
    if (_dragExtent == 0) return;
    _resetAnimation = Tween<double>(begin: _dragExtent, end: 0.0).animate(
      CurvedAnimation(parent: _resetController, curve: Curves.easeOutCubic),
    );
    _resetController.forward(from: 0.0);
    _triggeredHaptic = false;
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return widget.child;

    final theme = Theme.of(context);
    final progress = (_dragExtent / _triggerThreshold).clamp(0.0, 1.0);
    final iconScale = 0.65 + (0.35 * progress);

    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onHorizontalDragStart: _onHorizontalDragStart,
      onHorizontalDragUpdate: _onHorizontalDragUpdate,
      onHorizontalDragEnd: _onHorizontalDragEnd,
      onHorizontalDragCancel: _onHorizontalDragCancel,
      child: Stack(
        alignment: Alignment.centerLeft,
        children: [
          if (_dragExtent > 2)
            Positioned(
              left: 6,
              child: Opacity(
                opacity: progress,
                child: Transform.scale(
                  scale: iconScale,
                  child: Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: theme.colorScheme.primary.withValues(
                        alpha: progress >= 1.0 ? 0.2 : 0.1,
                      ),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.reply_rounded,
                      size: 18,
                      color: theme.colorScheme.primary,
                    ),
                  ),
                ),
              ),
            ),
          Transform.translate(
            offset: Offset(_dragExtent, 0),
            child: widget.child,
          ),
        ],
      ),
    );
  }
}

class _ReceiptIcon extends StatelessWidget {
  const _ReceiptIcon({
    required this.status,
    required this.hasPendingWrites,
    required this.defaultColor,
    required this.readColor,
  });

  final MessageReceiptStatus status;
  final bool hasPendingWrites;
  final Color defaultColor;
  final Color readColor;

  @override
  Widget build(BuildContext context) {
    if (hasPendingWrites) {
      return Icon(
        Icons.schedule_rounded,
        size: 14,
        color: defaultColor,
      );
    }
    return switch (status) {
      MessageReceiptStatus.sent => Icon(
          Icons.check_rounded,
          size: 14,
          color: defaultColor,
        ),
      MessageReceiptStatus.delivered => Icon(
          Icons.done_all_rounded,
          size: 14,
          color: defaultColor,
        ),
      MessageReceiptStatus.read => Icon(
          Icons.done_all_rounded,
          size: 14,
          color: readColor,
        ),
    };
  }
}

/// Animated 3-dot typing indicator bubble shown at the bottom of a conversation thread.
class TypingIndicatorBubble extends StatefulWidget {
  const TypingIndicatorBubble({super.key, required this.peerName});

  final String peerName;

  @override
  State<TypingIndicatorBubble> createState() => _TypingIndicatorBubbleState();
}

class _TypingIndicatorBubbleState extends State<TypingIndicatorBubble>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final bubbleColor =
        isDark ? AppColors.incomingBubbleDark : AppColors.incomingBubbleLight;
    final dotColor = theme.colorScheme.primary;
    final labelColor =
        isDark ? AppColors.textSecondaryDark : AppColors.textSecondaryLight;

    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: bubbleColor,
          borderRadius: const BorderRadius.only(
            topLeft: Radius.circular(AppConstants.radiusLg),
            topRight: Radius.circular(AppConstants.radiusLg),
            bottomLeft: Radius.circular(4),
            bottomRight: Radius.circular(AppConstants.radiusLg),
          ),
          border: Border.all(
            color: theme.colorScheme.outline.withValues(alpha: 0.6),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (widget.peerName.trim().isNotEmpty) ...[
              Flexible(
                child: Text(
                  widget.peerName,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: labelColor,
                    fontWeight: FontWeight.w600,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 8),
            ],
            AnimatedBuilder(
              animation: _controller,
              builder: (context, _) {
                return Row(
                  mainAxisSize: MainAxisSize.min,
                  children: List.generate(3, (index) {
                    // Phase-shift each dot for a smooth staggered bounce wave.
                    final phase = (_controller.value * 2 * math.pi) -
                        (index * 0.75);
                    final wave = math.max(0.0, math.sin(phase));
                    final translateY = -3.5 * wave;
                    final scale = 0.85 + (0.25 * wave);
                    final opacity = 0.4 + (0.6 * wave);

                    return Padding(
                      padding: EdgeInsets.only(right: index == 2 ? 0 : 4),
                      child: Transform.translate(
                        offset: Offset(0, translateY),
                        child: Transform.scale(
                          scale: scale,
                          child: Opacity(
                            opacity: opacity,
                            child: Container(
                              width: 7,
                              height: 7,
                              decoration: BoxDecoration(
                                color: dotColor,
                                shape: BoxShape.circle,
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  }),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}
