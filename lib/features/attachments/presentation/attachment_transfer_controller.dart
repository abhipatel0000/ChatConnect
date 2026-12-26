import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/app_result.dart';
import '../data/supabase_storage_service.dart';
import '../domain/attachment_models.dart';

/// Tracks active/failed/completed upload & download progress keyed by `messageId`.
class AttachmentTransferController
    extends Notifier<Map<String, AttachmentTransferState>> {
  @override
  Map<String, AttachmentTransferState> build() =>
      const <String, AttachmentTransferState>{};

  void setProgress(
    String messageId, {
    required double progress,
    required bool isActive,
    CancelToken? cancelToken,
    String? localPath,
  }) {
    final current = state[messageId] ?? const AttachmentTransferState();
    state = <String, AttachmentTransferState>{
      ...state,
      messageId: current.copyWith(
        progress: progress,
        isActive: isActive,
        clearError: true,
        cancelToken: cancelToken,
        localPath: localPath,
      ),
    };
  }

  void setFailed(String messageId, String message) {
    final current = state[messageId] ?? const AttachmentTransferState();
    state = <String, AttachmentTransferState>{
      ...state,
      messageId: current.copyWith(
        isActive: false,
        errorMessage: message,
        clearCancelToken: true,
      ),
    };
  }

  void setCompleted(String messageId, {String? localPath}) {
    final current = state[messageId] ?? const AttachmentTransferState();
    state = <String, AttachmentTransferState>{
      ...state,
      messageId: current.copyWith(
        progress: 1.0,
        isActive: false,
        clearError: true,
        clearCancelToken: true,
        localPath: localPath,
      ),
    };
  }

  void cancel(String messageId) {
    final current = state[messageId];
    if (current?.cancelToken != null && !current!.cancelToken!.isCancelled) {
      current.cancelToken!.cancel('Cancelled by user');
    }
    setFailed(messageId, 'Cancelled');
  }

  void clear(String messageId) {
    final next = Map<String, AttachmentTransferState>.from(state);
    next.remove(messageId);
    state = next;
  }

  /// Downloads an attachment to local cache if needed, emitting progress.
  Future<AppResult<String>> downloadAttachment({
    required String messageId,
    required String storagePath,
    required String fileName,
  }) async {
    final existing = state[messageId];
    if (existing != null && existing.isActive) {
      return const AppError(
        AppFailure(code: 'busy', message: 'Download already in progress.'),
      );
    }

    final cancelToken = CancelToken();
    setProgress(
      messageId,
      progress: 0.0,
      isActive: true,
      cancelToken: cancelToken,
    );

    try {
      final result =
          await ref.read(supabaseStorageServiceProvider).downloadToCache(
                storagePath: storagePath,
                fileName: fileName,
                cancelToken: cancelToken,
                onProgress: (p) {
                  if (!ref.mounted) return;
                  setProgress(
                    messageId,
                    progress: p,
                    isActive: true,
                    cancelToken: cancelToken,
                  );
                },
              );

      if (!ref.mounted) return result;
      switch (result) {
        case AppSuccess<String>(:final data):
          setCompleted(messageId, localPath: data);
        case AppError<String>(:final failure):
          setFailed(messageId, failure.message);
      }
      return result;
    } catch (_) {
      const failure = AppFailure(
        code: 'download-error',
        message: 'Unable to download attachment. Tap to retry.',
      );
      if (ref.mounted) {
        setFailed(messageId, failure.message);
      }
      return const AppError(failure);
    }
  }
}

final attachmentTransferProvider = NotifierProvider<
    AttachmentTransferController, Map<String, AttachmentTransferState>>(
  AttachmentTransferController.new,
);
