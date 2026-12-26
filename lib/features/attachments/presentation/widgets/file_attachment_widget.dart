import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:open_filex/open_filex.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/utils/app_result.dart';
import '../../../chats/domain/message_model.dart';
import '../../domain/attachment_models.dart';
import '../attachment_transfer_controller.dart';

/// Displays a downloadable document attachment card inside a [MessageBubble].
///
/// Files are never executed inside ChatConnect; they are downloaded to private
/// app cache and handed off to an external Android viewer via `open_filex`.
class FileMessageContent extends ConsumerWidget {
  const FileMessageContent({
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

  IconData _iconForExtension(String ext) {
    return switch (ext) {
      'pdf' => Icons.picture_as_pdf_rounded,
      'doc' || 'docx' => Icons.description_rounded,
      'xls' || 'xlsx' || 'csv' => Icons.table_chart_rounded,
      'txt' => Icons.article_rounded,
      _ => Icons.insert_drive_file_rounded,
    };
  }

  Color _badgeColorForExtension(String ext, ThemeData theme) {
    return switch (ext) {
      'pdf' => const Color(0xFFDC2626),
      'doc' || 'docx' => const Color(0xFF2563EB),
      'xls' || 'xlsx' || 'csv' => const Color(0xFF16A34A),
      _ => theme.colorScheme.primary,
    };
  }

  Future<void> _openOrDownload(
    BuildContext context,
    WidgetRef ref,
    AttachmentTransferState? transfer,
  ) async {
    final isFailed = message.deliveryState == MessageDeliveryState.failed;
    if (isFailed) {
      onRetryUpload?.call();
      return;
    }
    if (message.deliveryState == MessageDeliveryState.sending) return;

    final existingPath = transfer?.localPath ?? message.localPath;
    if (existingPath != null && await File(existingPath).exists()) {
      final result = await OpenFilex.open(existingPath);
      if (result.type != ResultType.done && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Unable to open file: ${result.message}')),
        );
      }
      return;
    }

    final storagePath = message.storagePath;
    if (storagePath == null ||
        storagePath.isEmpty ||
        message.isAttachmentDeleted) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('This file is no longer available.')),
        );
      }
      return;
    }

    final downloadResult = await ref
        .read(attachmentTransferProvider.notifier)
        .downloadAttachment(
          messageId: message.messageId,
          storagePath: storagePath,
          fileName: message.fileName ?? 'document',
        );
    if (!context.mounted) return;
    switch (downloadResult) {
      case AppSuccess<String>(:final data):
        final openResult = await OpenFilex.open(data);
        if (openResult.type != ResultType.done && context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Downloaded, but no app can open it: ${openResult.message}'),
            ),
          );
        }
      case AppError<String>(:final failure):
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(failure.message)),
        );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final transfer = ref.watch(
      attachmentTransferProvider.select((m) => m[message.messageId]),
    );
    final fileName = message.fileName ?? 'Document';
    final ext = AttachmentUtils.extractExtension(fileName);
    final sizeLabel = message.fileSize != null
        ? AttachmentUtils.formatFileSize(message.fileSize!)
        : '';

    final isUploading = message.deliveryState == MessageDeliveryState.sending;
    final isUploadFailed = message.deliveryState == MessageDeliveryState.failed;
    final isTransferring = isUploading || (transfer?.isActive ?? false);
    final progress = transfer?.progress ?? 0.0;
    final hasDownloadError = !isUploadFailed && (transfer?.hasFailed ?? false);

    return InkWell(
      borderRadius: BorderRadius.circular(AppConstants.radiusMd),
      onTap: () => _openOrDownload(context, ref, transfer),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 210, maxWidth: 260),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: _badgeColorForExtension(ext, theme)
                        .withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(
                    _iconForExtension(ext),
                    color: _badgeColorForExtension(ext, theme),
                    size: 22,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        fileName,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: textColor,
                          fontWeight: FontWeight.w600,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        [
                          if (ext.isNotEmpty) ext.toUpperCase(),
                          if (sizeLabel.isNotEmpty) sizeLabel,
                        ].join(' • '),
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: metaColor,
                        ),
                      ),
                    ],
                  ),
                ),
                if (isTransferring)
                  IconButton(
                    tooltip: 'Cancel',
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.close_rounded, size: 18),
                    onPressed: () {
                      if (isUploading) {
                        onCancelUpload?.call();
                      } else {
                        ref
                            .read(attachmentTransferProvider.notifier)
                            .cancel(message.messageId);
                      }
                    },
                  )
                else if (isUploadFailed || hasDownloadError)
                  Icon(
                    Icons.refresh_rounded,
                    color: theme.colorScheme.error,
                    size: 20,
                  )
                else
                  Icon(
                    Icons.download_rounded,
                    color: metaColor,
                    size: 20,
                  ),
              ],
            ),
            if (isTransferring) ...[
              const SizedBox(height: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: progress > 0 ? progress : null,
                  minHeight: 4,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                isUploading
                    ? 'Uploading ${(progress * 100).round()}%'
                    : 'Downloading ${(progress * 100).round()}%',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: metaColor,
                  fontSize: 10,
                ),
              ),
            ] else if (hasDownloadError) ...[
              const SizedBox(height: 4),
              Text(
                '${transfer?.errorMessage ?? 'Download failed'} • Tap to retry',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.error,
                  fontSize: 11,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
