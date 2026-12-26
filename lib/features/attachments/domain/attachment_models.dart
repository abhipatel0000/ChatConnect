import 'package:dio/dio.dart';

import '../../../core/config/supabase_config.dart';

/// Supported ChatConnect message types (Phase 11).
enum MessageContentType {
  text,
  image,
  file,
  voice;

  static MessageContentType fromString(String? value) {
    return switch (value) {
      'image' => MessageContentType.image,
      'file' => MessageContentType.file,
      'voice' => MessageContentType.voice,
      _ => MessageContentType.text,
    };
  }

  bool get isAttachment => this != MessageContentType.text;

  String get firestoreValue => name;
}

/// Transfer progress state for an upload or download in flight.
final class AttachmentTransferState {
  const AttachmentTransferState({
    this.progress = 0.0,
    this.isActive = false,
    this.errorMessage,
    this.localPath,
    this.cancelToken,
  });

  /// Progress from `0.0` to `1.0`.
  final double progress;
  final bool isActive;
  final String? errorMessage;
  final String? localPath;
  final CancelToken? cancelToken;

  bool get hasFailed => errorMessage != null && !isActive;

  AttachmentTransferState copyWith({
    double? progress,
    bool? isActive,
    String? errorMessage,
    bool clearError = false,
    String? localPath,
    CancelToken? cancelToken,
    bool clearCancelToken = false,
  }) {
    return AttachmentTransferState(
      progress: progress ?? this.progress,
      isActive: isActive ?? this.isActive,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      localPath: localPath ?? this.localPath,
      cancelToken:
          clearCancelToken ? null : (cancelToken ?? this.cancelToken),
    );
  }
}

/// Local draft attachment picked/recorded before upload begins.
final class PendingAttachment {
  const PendingAttachment({
    required this.type,
    required this.localPath,
    required this.fileName,
    required this.mimeType,
    required this.fileSize,
    this.caption = '',
    this.durationMs,
  });

  final MessageContentType type;
  final String localPath;
  final String fileName;
  final String mimeType;
  final int fileSize;
  final String caption;
  final int? durationMs;
}

/// Validation result for an attachment file.
final class AttachmentValidationResult {
  const AttachmentValidationResult.valid({
    required this.mimeType,
    required this.sanitizedFileName,
  })  : isValid = true,
        errorMessage = null;

  const AttachmentValidationResult.invalid(this.errorMessage)
      : isValid = false,
        mimeType = '',
        sanitizedFileName = '';

  final bool isValid;
  final String mimeType;
  final String sanitizedFileName;
  final String? errorMessage;
}

/// Central helper for deterministic, collision-free Supabase Storage paths,
/// validation, and human-readable formatting.
abstract final class AttachmentUtils {
  /// Builds the RLS-enforced unique path:
  /// `chats/{chatId}/{senderId}/{messageId}/{sanitizedFileName}`
  static String buildStoragePath({
    required String chatId,
    required String senderId,
    required String messageId,
    required String fileName,
  }) {
    final safeName = sanitizeFileName(fileName);
    return 'chats/$chatId/$senderId/$messageId/$safeName';
  }

  /// Strips directory separators, traversal sequences, and unsafe characters.
  static String sanitizeFileName(String raw) {
    var name = raw.replaceAll('\\', '/').split('/').last.trim();
    name = name.replaceAll('..', '');
    name = name.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
    name = name.replaceAll(RegExp(r'_+'), '_');
    if (name.isEmpty || name == '.' || name == '_') {
      return 'attachment';
    }
    if (name.length > 120) {
      final dotIndex = name.lastIndexOf('.');
      if (dotIndex > 0 && name.length - dotIndex <= 10) {
        final ext = name.substring(dotIndex);
        name = '${name.substring(0, 120 - ext.length)}$ext';
      } else {
        name = name.substring(0, 120);
      }
    }
    return name;
  }

  static String extractExtension(String fileName) {
    final base = fileName.replaceAll('\\', '/').split('/').last;
    final dot = base.lastIndexOf('.');
    if (dot < 0 || dot == base.length - 1) return '';
    return base.substring(dot + 1).toLowerCase();
  }

  static AttachmentValidationResult validateAttachment({
    required MessageContentType type,
    required String fileName,
    required int fileSize,
  }) {
    if (fileSize <= 0) {
      return const AttachmentValidationResult.invalid(
        'Selected file is empty.',
      );
    }

    final ext = extractExtension(fileName);
    final sanitized = sanitizeFileName(fileName);

    switch (type) {
      case MessageContentType.image:
        final mime = SupabaseConfig.allowedImageTypes[ext];
        if (mime == null) {
          return const AttachmentValidationResult.invalid(
            'Unsupported image format. Please choose JPG, PNG, or WebP.',
          );
        }
        if (fileSize > SupabaseConfig.maxImageBytes) {
          return AttachmentValidationResult.invalid(
            'Image exceeds the ${SupabaseConfig.maxSizeLabelForBytes(SupabaseConfig.maxImageBytes)} limit.',
          );
        }
        return AttachmentValidationResult.valid(
          mimeType: mime,
          sanitizedFileName: sanitized,
        );

      case MessageContentType.file:
        final mime = SupabaseConfig.allowedDocumentTypes[ext];
        if (mime == null) {
          return const AttachmentValidationResult.invalid(
            'Unsupported file type. Allowed: PDF, DOC, DOCX, XLS, XLSX, TXT, CSV.',
          );
        }
        if (fileSize > SupabaseConfig.maxDocumentBytes) {
          return AttachmentValidationResult.invalid(
            'Document exceeds the ${SupabaseConfig.maxSizeLabelForBytes(SupabaseConfig.maxDocumentBytes)} limit.',
          );
        }
        return AttachmentValidationResult.valid(
          mimeType: mime,
          sanitizedFileName: sanitized,
        );

      case MessageContentType.voice:
        final mime = SupabaseConfig.allowedVoiceTypes[ext];
        if (mime == null) {
          return const AttachmentValidationResult.invalid(
            'Unsupported audio format for voice notes.',
          );
        }
        if (fileSize > SupabaseConfig.maxVoiceBytes) {
          return AttachmentValidationResult.invalid(
            'Voice note exceeds the ${SupabaseConfig.maxSizeLabelForBytes(SupabaseConfig.maxVoiceBytes)} limit.',
          );
        }
        return AttachmentValidationResult.valid(
          mimeType: mime,
          sanitizedFileName: sanitized,
        );

      case MessageContentType.text:
        return const AttachmentValidationResult.invalid(
          'Text messages do not accept file attachments.',
        );
    }
  }

  /// Formats bytes as `B`, `KB`, or `MB`.
  static String formatFileSize(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  /// Formats milliseconds as `m:ss` (e.g., `0:07`, `1:42`).
  static String formatDurationMs(int? durationMs) {
    if (durationMs == null || durationMs <= 0) return '0:00';
    final totalSeconds = (durationMs / 1000).round();
    final minutes = totalSeconds ~/ 60;
    final seconds = totalSeconds % 60;
    return '$minutes:${seconds.toString().padLeft(2, '0')}';
  }

  /// Preview string stored in `chats/{chatId}.lastMessage`.
  static String previewTextFor({
    required MessageContentType type,
    required String fileName,
    String caption = '',
  }) {
    return switch (type) {
      MessageContentType.image =>
        caption.trim().isNotEmpty ? '📷 ${caption.trim()}' : '📷 Photo',
      MessageContentType.file => '📎 $fileName',
      MessageContentType.voice => '🎤 Voice message',
      MessageContentType.text => caption.trim(),
    };
  }
}
