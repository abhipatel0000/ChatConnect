import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/utils/app_result.dart';
import '../../../chats/domain/message_model.dart';
import '../../domain/attachment_models.dart';
import '../attachment_transfer_controller.dart';

/// Modal preview screen shown before sending a picked gallery image.
class ImagePreviewSendScreen extends StatefulWidget {
  const ImagePreviewSendScreen({
    super.key,
    required this.localPath,
    required this.fileName,
    required this.fileSize,
  });

  final String localPath;
  final String fileName;
  final int fileSize;

  @override
  State<ImagePreviewSendScreen> createState() => _ImagePreviewSendScreenState();
}

class _ImagePreviewSendScreenState extends State<ImagePreviewSendScreen> {
  final _captionController = TextEditingController();

  @override
  void dispose() {
    _captionController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        leading: IconButton(
          tooltip: 'Cancel',
          icon: const Icon(Icons.close_rounded),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Send image',
              style: TextStyle(color: Colors.white, fontSize: 16),
            ),
            Text(
              AttachmentUtils.formatFileSize(widget.fileSize),
              style: const TextStyle(color: Colors.white70, fontSize: 12),
            ),
          ],
        ),
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: Center(
                child: InteractiveViewer(
                  child: Image.file(
                    File(widget.localPath),
                    fit: BoxFit.contain,
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(AppConstants.spaceMd),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _captionController,
                      maxLength: 1000,
                      buildCounter: (_,
                              {required currentLength,
                              required isFocused,
                              required maxLength}) =>
                          null,
                      style: const TextStyle(color: Colors.white),
                      decoration: InputDecoration(
                        hintText: 'Add a caption...',
                        hintStyle: const TextStyle(color: Colors.white60),
                        filled: true,
                        fillColor: Colors.white12,
                        border: OutlineInputBorder(
                          borderRadius:
                              BorderRadius.circular(AppConstants.radiusXl),
                          borderSide: BorderSide.none,
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 12,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: AppConstants.spaceSm),
                  IconButton.filled(
                    tooltip: 'Send photo',
                    onPressed: () =>
                        Navigator.of(context).pop(_captionController.text.trim()),
                    icon: const Icon(Icons.send_rounded),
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

/// Full-screen zoomable viewer for sent/received chat images.
class FullScreenImageViewer extends StatelessWidget {
  const FullScreenImageViewer({
    super.key,
    required this.localPath,
    this.caption = '',
    this.fileName = 'Photo',
  });

  final String localPath;
  final String caption;
  final String fileName;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(
          fileName,
          style: const TextStyle(color: Colors.white, fontSize: 16),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: Center(
                child: InteractiveViewer(
                  minScale: 0.8,
                  maxScale: 4.0,
                  child: Image.file(
                    File(localPath),
                    fit: BoxFit.contain,
                    errorBuilder: (_, _, _) => const Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.broken_image_outlined,
                          color: Colors.white54,
                          size: 56,
                        ),
                        SizedBox(height: 8),
                        Text(
                          'Image is no longer available',
                          style: TextStyle(color: Colors.white70),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            if (caption.trim().isNotEmpty)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(AppConstants.spaceMd),
                color: Colors.black54,
                child: Text(
                  caption,
                  style: const TextStyle(color: Colors.white, fontSize: 14),
                  textAlign: TextAlign.center,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Displays an image attachment inside a [MessageBubble], supporting local
/// optimistic upload progress, private cached download, retry, and full-screen view.
class ImageMessageContent extends ConsumerStatefulWidget {
  const ImageMessageContent({
    super.key,
    required this.message,
    required this.textColor,
    required this.metaColor,
    this.onRetryUpload,
    this.onCancelUpload,
  });

  final MessageModel message;
  final Color textColor;
  final Color metaColor;
  final VoidCallback? onRetryUpload;
  final VoidCallback? onCancelUpload;

  @override
  ConsumerState<ImageMessageContent> createState() =>
      _ImageMessageContentState();
}

class _ImageMessageContentState extends ConsumerState<ImageMessageContent> {
  String? _resolvedLocalPath;
  bool _isUnavailable = false;
  bool _loadScheduled = false;

  @override
  void initState() {
    super.initState();
    _scheduleEnsureLoaded();
  }

  @override
  void didUpdateWidget(covariant ImageMessageContent oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.message.storagePath != widget.message.storagePath ||
        oldWidget.message.localPath != widget.message.localPath ||
        oldWidget.message.messageId != widget.message.messageId) {
      _resolvedLocalPath = null;
      _isUnavailable = false;
      _scheduleEnsureLoaded();
    }
  }

  /// Defer provider state mutations until after the current frame so Riverpod
  /// never throws "Tried to modify a provider while the widget tree was building"
  /// when a receiving user opens a chat with images that have no `localPath`.
  void _scheduleEnsureLoaded() {
    if (_loadScheduled) return;
    _loadScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadScheduled = false;
      if (mounted) {
        _ensureLoaded();
      }
    });
  }

  Future<void> _ensureLoaded() async {
    final msg = widget.message;
    if (msg.localPath != null && await File(msg.localPath!).exists()) {
      if (mounted) {
        setState(() {
          _resolvedLocalPath = msg.localPath;
          _isUnavailable = false;
        });
      }
      return;
    }

    final storagePath = msg.storagePath;
    if (storagePath == null || storagePath.isEmpty || msg.isAttachmentDeleted) {
      if (mounted) setState(() => _isUnavailable = true);
      return;
    }

    final existingTransfer = ref.read(attachmentTransferProvider)[msg.messageId];
    if (existingTransfer?.localPath != null &&
        await File(existingTransfer!.localPath!).exists()) {
      if (mounted) {
        setState(() {
          _resolvedLocalPath = existingTransfer.localPath;
          _isUnavailable = false;
        });
      }
      return;
    }

    // If a download is already in flight for this message, wait for the
    // watched transfer state rather than treating it as failed/unavailable.
    if (existingTransfer?.isActive == true) {
      return;
    }

    if (mounted && _isUnavailable) {
      setState(() => _isUnavailable = false);
    }

    final result = await ref
        .read(attachmentTransferProvider.notifier)
        .downloadAttachment(
          messageId: msg.messageId,
          storagePath: storagePath,
          fileName: msg.fileName ?? 'image.jpg',
        );
    if (!mounted) return;
    switch (result) {
      case AppSuccess<String>(:final data):
        setState(() {
          _resolvedLocalPath = data;
          _isUnavailable = false;
        });
      case AppError<String>(:final failure):
        if (failure.code == 'busy') return;
        setState(() => _isUnavailable = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final transfer = ref.watch(
      attachmentTransferProvider.select((m) => m[widget.message.messageId]),
    );
    final isFailed = widget.message.deliveryState == MessageDeliveryState.failed;
    final isUploading =
        widget.message.deliveryState == MessageDeliveryState.sending;
    final isDownloading =
        !isUploading && (transfer?.isActive ?? false);
    final progress = transfer?.progress ?? 0.0;

    final imagePath =
        _resolvedLocalPath ?? transfer?.localPath ?? widget.message.localPath;
    final hasLocalFile = imagePath != null && File(imagePath).existsSync();
    final showUnavailable =
        !hasLocalFile && (_isUnavailable || (!isDownloading && transfer?.errorMessage != null));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(AppConstants.radiusMd),
          child: SizedBox(
            width: 220,
            height: 220,
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (hasLocalFile)
                  GestureDetector(
                    onTap: () {
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => FullScreenImageViewer(
                            localPath: imagePath,
                            caption: widget.message.text,
                            fileName: widget.message.fileName ?? 'Photo',
                          ),
                        ),
                      );
                    },
                    child: Image.file(
                      File(imagePath),
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => _unavailablePlaceholder(),
                    ),
                  )
                else if (showUnavailable)
                  GestureDetector(
                    onTap: _ensureLoaded,
                    child: _unavailablePlaceholder(
                      message: transfer?.errorMessage,
                      retryLabel: 'Tap to retry',
                    ),
                  )
                else
                  Container(
                    color: theme.colorScheme.surfaceContainerHighest,
                    child: const Center(
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  ),
                if (isUploading || isDownloading)
                  Container(
                    color: Colors.black45,
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          CircularProgressIndicator(
                            value: progress > 0 ? progress : null,
                            color: Colors.white,
                            strokeWidth: 3,
                          ),
                          const SizedBox(height: 6),
                          Text(
                            progress > 0
                                ? '${(progress * 100).round()}%'
                                : (isUploading
                                    ? 'Uploading...'
                                    : 'Downloading...'),
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          if (isUploading && widget.onCancelUpload != null)
                            TextButton(
                              onPressed: widget.onCancelUpload,
                              child: const Text(
                                'Cancel',
                                style: TextStyle(color: Colors.white),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                if (isFailed)
                  Container(
                    color: Colors.black54,
                    child: Center(
                      child: IconButton.filled(
                        onPressed: widget.onRetryUpload,
                        icon: const Icon(Icons.refresh_rounded),
                        tooltip: 'Retry upload',
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        if (widget.message.text.trim().isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(
            widget.message.text,
            style: theme.textTheme.bodyMedium?.copyWith(color: widget.textColor),
          ),
        ],
      ],
    );
  }

  Widget _unavailablePlaceholder({String? message, String? retryLabel}) {
    final displayText = (message != null && message.trim().isNotEmpty)
        ? message.trim()
        : 'Image unavailable';
    return Container(
      color: Colors.black12,
      alignment: Alignment.center,
      padding: const EdgeInsets.all(12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.broken_image_outlined,
            size: 32,
            color: widget.metaColor,
          ),
          const SizedBox(height: 4),
          Text(
            displayText,
            style: TextStyle(color: widget.metaColor, fontSize: 12),
            textAlign: TextAlign.center,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
          ),
          if (retryLabel != null)
            Text(
              retryLabel,
              style: TextStyle(
                color: widget.metaColor,
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
        ],
      ),
    );
  }
}
