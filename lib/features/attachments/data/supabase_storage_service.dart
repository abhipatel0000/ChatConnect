import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../../../core/config/supabase_config.dart';
import '../../../core/utils/app_result.dart';
import '../../../core/utils/logger.dart';
import '../domain/attachment_models.dart';
import 'supabase_auth_bridge.dart';

final class _CachedSignedUrl {
  const _CachedSignedUrl({
    required this.url,
    required this.expiresAt,
  });

  final String url;
  final DateTime expiresAt;

  bool get isValid => DateTime.now().isBefore(expiresAt);
}

/// Manages private Supabase Storage uploads, short-lived signed downloads,
/// local caching, image optimization, and safe deletions through the
/// zero-trust `storage-authorize` Supabase Edge Function.
///
/// Direct client access to `storage.objects` is denied by default. Every
/// upload/download/delete is verified server-side against live Firestore
/// chat membership, `blockedUsers`, ownership, and message deletion state.
class SupabaseStorageService {
  SupabaseStorageService({
    required this._authBridge,
    Dio? dio,
  }) : _dio = dio ?? Dio();

  final SupabaseAuthBridge _authBridge;
  final Dio _dio;

  final Map<String, _CachedSignedUrl> _signedUrlCache =
      <String, _CachedSignedUrl>{};
  final Set<String> _activeUploads = <String>{};

  bool get isConfigured => _authBridge.isConfigured;

  String get _authorizeEndpoint =>
      '${SupabaseConfig.normalizedBaseUrl}/functions/v1/${SupabaseConfig.storageAuthorizeFunction}';

  Future<Response<Map<String, dynamic>>> _callAuthorize(
    Map<String, dynamic> body,
  ) async {
    final token = await _authBridge.getRawFirebaseIdToken();
    if (token == null || token.isEmpty) {
      throw StateError('unauthenticated');
    }
    return _dio.post<Map<String, dynamic>>(
      _authorizeEndpoint,
      data: body,
      options: Options(
        headers: <String, String>{
          'Authorization': 'Bearer $token',
          'apikey': SupabaseConfig.supabaseAnonKey,
          'Content-Type': 'application/json',
        },
        connectTimeout: const Duration(seconds: 20),
        receiveTimeout: const Duration(seconds: 25),
        sendTimeout: const Duration(seconds: 25),
      ),
    );
  }

  /// Compresses a picked image locally on-device (zero-cost, no paid APIs).
  /// Falls back to the original path if compression fails.
  Future<({String path, int fileSize, String fileName, String mimeType})>
      optimizeImageForUpload({
    required String sourcePath,
    required String originalFileName,
  }) async {
    final sourceFile = File(sourcePath);
    final originalSize = await sourceFile.length();
    final safeBase = AttachmentUtils.sanitizeFileName(originalFileName)
        .replaceAll(RegExp(r'\.[^.]+$'), '');
    final tempDir = await getTemporaryDirectory();
    final outPath =
        '${tempDir.path}/cc_img_${DateTime.now().microsecondsSinceEpoch}_$safeBase.jpg';

    try {
      final result = await FlutterImageCompress.compressAndGetFile(
        sourcePath,
        outPath,
        minWidth: SupabaseConfig.maxImageDimensionPx,
        minHeight: SupabaseConfig.maxImageDimensionPx,
        quality: SupabaseConfig.imageJpegQuality,
        format: CompressFormat.jpeg,
        keepExif: false,
      );
      if (result != null) {
        final compressedFile = File(result.path);
        final compressedSize = await compressedFile.length();
        if (compressedSize > 0 && compressedSize < originalSize) {
          return (
            path: result.path,
            fileSize: compressedSize,
            fileName: '$safeBase.jpg',
            mimeType: 'image/jpeg',
          );
        }
      }
    } catch (e, st) {
      AppLogger.error(
        'Local image compression failed; using original file',
        error: e,
        stackTrace: st,
      );
    }

    final ext = AttachmentUtils.extractExtension(originalFileName);
    final mime = SupabaseConfig.allowedImageTypes[ext] ?? 'image/jpeg';
    return (
      path: sourcePath,
      fileSize: originalSize,
      fileName: AttachmentUtils.sanitizeFileName(originalFileName),
      mimeType: mime,
    );
  }

  /// Requests a server-verified, single-use signed upload URL from
  /// `storage-authorize` and streams the file directly to private Storage
  /// with progress and cancellation support.
  Future<AppResult<String>> uploadFile({
    required String chatId,
    required String messageId,
    required String messageType,
    required String fileName,
    required String storagePath,
    required String localPath,
    required String mimeType,
    required int fileSize,
    required CancelToken cancelToken,
    void Function(double progress)? onProgress,
  }) async {
    if (!isConfigured) {
      return const AppError(
        AppFailure(
          code: 'supabase-not-configured',
          message:
              'Attachment storage is not configured. Set SUPABASE_URL and SUPABASE_ANON_KEY.',
        ),
      );
    }
    if (_activeUploads.contains(storagePath)) {
      return const AppError(
        AppFailure(
          code: 'duplicate-upload',
          message: 'This file is already uploading.',
        ),
      );
    }

    final file = File(localPath);
    if (!await file.exists()) {
      return const AppError(
        AppFailure(
          code: 'file-missing',
          message: 'The selected file could not be found on this device.',
        ),
      );
    }

    _activeUploads.add(storagePath);
    try {
      // 1. Ask Edge Function to verify live Firestore chat membership, blocks,
      //    MIME type, size, and return canonical path + signed upload URL.
      final authResp = await _callAuthorize(<String, dynamic>{
        'action': 'upload',
        'chatId': chatId,
        'messageId': messageId,
        'messageType': messageType,
        'fileName': fileName,
        'mimeType': mimeType,
        'fileSize': fileSize,
      });

      final data = authResp.data ?? const <String, dynamic>{};
      final canonicalPath = (data['storagePath'] as String?) ?? storagePath;
      if (data['alreadyExists'] == true) {
        onProgress?.call(1.0);
        return AppSuccess(canonicalPath);
      }

      final signedUrl = data['signedUrl'] as String?;
      if (signedUrl == null || signedUrl.isEmpty) {
        return const AppError(
          AppFailure(
            code: 'auth-error',
            message: 'Unable to obtain upload authorization.',
          ),
        );
      }

      // 2. Upload bytes directly to Supabase Storage using the single-use signed URL.
      final fileLength = await file.length();
      await _dio.put<dynamic>(
        signedUrl,
        data: file.openRead(),
        cancelToken: cancelToken,
        options: Options(
          headers: <String, dynamic>{
            'Content-Type': mimeType,
            'Content-Length': fileLength,
            'x-upsert': 'false', // Enforce immutable storage objects
          },
          sendTimeout: const Duration(minutes: 2),
          receiveTimeout: const Duration(seconds: 45),
        ),
        onSendProgress: (sent, total) {
          final denom = total > 0 ? total : fileLength;
          if (denom > 0) {
            onProgress?.call((sent / denom).clamp(0.0, 1.0));
          }
        },
      );

      onProgress?.call(1.0);
      return AppSuccess(canonicalPath);
    } on StateError {
      return const AppError(
        AppFailure(
          code: 'unauthenticated',
          message: 'You must be signed in to upload attachments.',
        ),
      );
    } on DioException catch (e, st) {
      if (CancelToken.isCancel(e)) {
        return const AppError(
          AppFailure(code: 'cancelled', message: 'Upload cancelled.'),
        );
      }
      final status = e.response?.statusCode;
      AppLogger.error(
        'Storage upload failed ($status) for $storagePath',
        error: e,
        stackTrace: st,
      );
      if (status == 409) {
        onProgress?.call(1.0);
        return AppSuccess(storagePath);
      }
      if (status == 404) {
        return const AppError(
          AppFailure(
            code: 'function-not-found',
            message:
                'storage-authorize Edge Function not found on Supabase. Deploy it first.',
          ),
        );
      }
      if (status == 401 || status == 403) {
        final serverMsg = (e.response?.data is Map)
            ? ((e.response!.data as Map)['error'] as String?)
            : null;
        return AppError(
          AppFailure(
            code: 'permission-denied',
            message: serverMsg ??
                'You do not have permission to upload to this chat.',
          ),
        );
      }
      if (status == 400 || status == 413) {
        final serverMsg = (e.response?.data is Map)
            ? ((e.response!.data as Map)['error'] as String?)
            : null;
        return AppError(
          AppFailure(
            code: 'file-rejected',
            message: serverMsg ?? 'File does not meet upload requirements.',
          ),
        );
      }
      return const AppError(
        AppFailure(
          code: 'upload-failed',
          message: 'Upload failed. Check your connection and try again.',
        ),
      );
    } catch (e, st) {
      AppLogger.error('Unexpected upload error', error: e, stackTrace: st);
      final clean = e.toString().replaceFirst(RegExp(r'^Exception:\s*'), '');
      return AppError(
        AppFailure(
          code: 'upload-error',
          message: clean.isNotEmpty
              ? clean
              : 'Unable to upload attachment. Please try again.',
        ),
      );
    } finally {
      _activeUploads.remove(storagePath);
    }
  }

  /// Requests a server-verified short-lived signed download URL (5 min TTL)
  /// from `storage-authorize` after live Firestore membership & deletion checks.
  Future<AppResult<String>> getSignedDownloadUrl(String storagePath) async {
    if (!isConfigured) {
      return const AppError(
        AppFailure(
          code: 'supabase-not-configured',
          message: 'Attachment storage is not configured.',
        ),
      );
    }
    final cached = _signedUrlCache[storagePath];
    if (cached != null && cached.isValid) {
      return AppSuccess(cached.url);
    }

    try {
      final resp = await _callAuthorize(<String, dynamic>{
        'action': 'download',
        'storagePath': storagePath,
      });
      final data = resp.data ?? const <String, dynamic>{};
      final signedUrl = data['signedUrl'] as String?;
      final expiresIn =
          (data['expiresInSeconds'] as num?)?.toInt() ??
              SupabaseConfig.signedUrlTtlSeconds;

      if (signedUrl == null || signedUrl.isEmpty) {
        return const AppError(
          AppFailure(
            code: 'object-not-found',
            message: 'This attachment is no longer available.',
          ),
        );
      }

      _signedUrlCache[storagePath] = _CachedSignedUrl(
        url: signedUrl,
        expiresAt: DateTime.now().add(Duration(seconds: expiresIn - 30)),
      );
      return AppSuccess(signedUrl);
    } on StateError {
      return const AppError(
        AppFailure(
          code: 'unauthenticated',
          message: 'Sign in required to access this attachment.',
        ),
      );
    } on DioException catch (e, st) {
      final status = e.response?.statusCode;
      AppLogger.error(
        'Signed download authorization failed ($status)',
        error: e,
        stackTrace: st,
      );
      if (status == 401 || status == 403) {
        final serverMsg = (e.response?.data is Map)
            ? ((e.response!.data as Map)['error'] as String?)
            : null;
        return AppError(
          AppFailure(
            code: 'permission-denied',
            message: serverMsg ??
                'You do not have permission to access this attachment.',
          ),
        );
      }
      if (status == 404 || status == 410) {
        final serverMsg = (e.response?.data is Map)
            ? ((e.response!.data as Map)['error'] as String?)
            : null;
        return AppError(
          AppFailure(
            code: 'object-not-found',
            message: serverMsg ?? 'This attachment is no longer available.',
          ),
        );
      }
      return const AppError(
        AppFailure(
          code: 'storage-error',
          message: 'Unable to load attachment. Check your connection.',
        ),
      );
    } catch (e, st) {
      AppLogger.error(
        'Unexpected signed download error',
        error: e,
        stackTrace: st,
      );
      return const AppError(
        AppFailure(
          code: 'storage-error',
          message: 'Unable to load attachment. Check your connection.',
        ),
      );
    }
  }

  /// Resolves the deterministic local cache path for a downloaded attachment.
  Future<File> getLocalCacheFile({
    required String storagePath,
    required String fileName,
  }) async {
    final cacheRoot = await getApplicationCacheDirectory();
    final safeDir = storagePath.hashCode.toUnsigned(32).toRadixString(16);
    final safeName = AttachmentUtils.sanitizeFileName(fileName);
    final dir = Directory('${cacheRoot.path}/chat_attachments/$safeDir');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return File('${dir.path}/$safeName');
  }

  /// Downloads a private attachment to local cache with progress & cancellation.
  /// Returns immediately if a valid cached copy already exists.
  Future<AppResult<String>> downloadToCache({
    required String storagePath,
    required String fileName,
    required CancelToken cancelToken,
    void Function(double progress)? onProgress,
  }) async {
    final targetFile = await getLocalCacheFile(
      storagePath: storagePath,
      fileName: fileName,
    );
    if (await targetFile.exists() && await targetFile.length() > 0) {
      onProgress?.call(1.0);
      return AppSuccess(targetFile.path);
    }

    final urlResult = await getSignedDownloadUrl(storagePath);
    if (urlResult is AppError<String>) {
      return AppError(urlResult.failure);
    }
    final signedUrl = (urlResult as AppSuccess<String>).data;

    final tempPath = '${targetFile.path}.part';
    try {
      await _dio.download(
        signedUrl,
        tempPath,
        cancelToken: cancelToken,
        options: Options(
          connectTimeout: const Duration(seconds: 20),
          receiveTimeout: const Duration(minutes: 2),
        ),
        onReceiveProgress: (received, total) {
          if (total > 0) {
            onProgress?.call((received / total).clamp(0.0, 1.0));
          }
        },
      );

      final tempFile = File(tempPath);
      if (!await tempFile.exists() || await tempFile.length() == 0) {
        return const AppError(
          AppFailure(
            code: 'empty-download',
            message: 'Downloaded file was empty.',
          ),
        );
      }
      try {
        await tempFile.rename(targetFile.path);
      } on FileSystemException {
        await tempFile.copy(targetFile.path);
        await tempFile.delete();
      }
      onProgress?.call(1.0);
      return AppSuccess(targetFile.path);
    } on DioException catch (e, st) {
      try {
        final tempFile = File(tempPath);
        if (await tempFile.exists()) await tempFile.delete();
      } catch (_) {}
      if (CancelToken.isCancel(e)) {
        return const AppError(
          AppFailure(code: 'cancelled', message: 'Download cancelled.'),
        );
      }
      AppLogger.error('Attachment download failed', error: e, stackTrace: st);
      if (e.response?.statusCode == 404) {
        _signedUrlCache.remove(storagePath);
        return const AppError(
          AppFailure(
            code: 'object-not-found',
            message: 'This file is no longer available.',
          ),
        );
      }
      return const AppError(
        AppFailure(
          code: 'download-failed',
          message: 'Download failed. Tap to retry.',
        ),
      );
    } catch (e, st) {
      AppLogger.error('Unexpected download error', error: e, stackTrace: st);
      return const AppError(
        AppFailure(
          code: 'download-error',
          message: 'Unable to download attachment.',
        ),
      );
    }
  }

  /// Safely deletes an object uploaded by the current user through
  /// `storage-authorize`, which verifies uploader ownership, Firestore chat
  /// membership, and ensures no other active message references `storagePath`.
  Future<AppResult<void>> deleteObject(String storagePath) async {
    if (!isConfigured || storagePath.isEmpty) {
      return const AppSuccess(null);
    }
    try {
      await _callAuthorize(<String, dynamic>{
        'action': 'delete',
        'storagePath': storagePath,
      });
      _signedUrlCache.remove(storagePath);
      return const AppSuccess(null);
    } on StateError {
      return const AppError(
        AppFailure(
          code: 'unauthenticated',
          message: 'Sign in required to delete attachment.',
        ),
      );
    } on DioException catch (e, st) {
      AppLogger.error(
        'Storage delete authorization failed (${e.response?.statusCode})',
        error: e,
        stackTrace: st,
      );
      return const AppError(
        AppFailure(
          code: 'delete-failed',
          message: 'Unable to delete remote attachment.',
        ),
      );
    } catch (e, st) {
      AppLogger.error(
        'Unexpected storage delete error',
        error: e,
        stackTrace: st,
      );
      return const AppError(
        AppFailure(
          code: 'delete-error',
          message: 'Unable to delete remote attachment.',
        ),
      );
    }
  }

  void invalidateSignedUrl(String storagePath) {
    _signedUrlCache.remove(storagePath);
  }

  /// Compresses a picked profile photo locally to a crisp 512x512 JPEG.
  Future<({String path, int fileSize, String mimeType})>
      optimizeAvatarForUpload({
    required String sourcePath,
    required String originalFileName,
  }) async {
    final sourceFile = File(sourcePath);
    final originalSize = await sourceFile.length();
    final tempDir = await getTemporaryDirectory();
    final outPath =
        '${tempDir.path}/cc_avatar_${DateTime.now().microsecondsSinceEpoch}.jpg';

    try {
      final result = await FlutterImageCompress.compressAndGetFile(
        sourcePath,
        outPath,
        minWidth: SupabaseConfig.maxAvatarDimensionPx,
        minHeight: SupabaseConfig.maxAvatarDimensionPx,
        quality: SupabaseConfig.avatarJpegQuality,
        format: CompressFormat.jpeg,
        keepExif: false,
      );
      if (result != null) {
        final compressedFile = File(result.path);
        final compressedSize = await compressedFile.length();
        if (compressedSize > 0 && compressedSize <= SupabaseConfig.maxAvatarBytes) {
          return (
            path: result.path,
            fileSize: compressedSize,
            mimeType: 'image/jpeg',
          );
        }
      }
    } catch (e, st) {
      AppLogger.error(
        'Local avatar compression failed; using original file',
        error: e,
        stackTrace: st,
      );
    }

    final ext = AttachmentUtils.extractExtension(originalFileName);
    final mime = SupabaseConfig.allowedImageTypes[ext] ?? 'image/jpeg';
    return (
      path: sourcePath,
      fileSize: originalSize,
      mimeType: mime,
    );
  }

  /// Uploads a compressed profile photo through `storage-authorize`
  /// (`action: 'avatar_upload'`) and returns the public photo URL.
  Future<AppResult<String>> uploadProfilePhoto({
    required String localPath,
    required String mimeType,
    required int fileSize,
  }) async {
    if (!isConfigured) {
      return const AppError(
        AppFailure(
          code: 'supabase-not-configured',
          message:
              'Profile photo storage is not configured. Set SUPABASE_URL and SUPABASE_ANON_KEY.',
        ),
      );
    }

    if (fileSize <= 0 || fileSize > SupabaseConfig.maxAvatarBytes) {
      return const AppError(
        AppFailure(
          code: 'avatar-too-large',
          message: 'Profile photo must be 2 MB or smaller.',
        ),
      );
    }

    final file = File(localPath);
    if (!await file.exists()) {
      return const AppError(
        AppFailure(
          code: 'file-missing',
          message: 'The selected image could not be found on this device.',
        ),
      );
    }

    try {
      final authResp = await _callAuthorize(<String, dynamic>{
        'action': 'avatar_upload',
        'mimeType': mimeType,
        'fileSize': fileSize,
      });

      final data = authResp.data ?? const <String, dynamic>{};
      final signedUrl = data['signedUrl'] as String?;
      final photoUrl = data['photoUrl'] as String?;
      if (signedUrl == null ||
          signedUrl.isEmpty ||
          photoUrl == null ||
          photoUrl.isEmpty) {
        return const AppError(
          AppFailure(
            code: 'auth-error',
            message: 'Unable to obtain profile photo upload authorization.',
          ),
        );
      }

      final fileLength = await file.length();
      await _dio.put<dynamic>(
        signedUrl,
        data: file.openRead(),
        options: Options(
          headers: <String, dynamic>{
            'Content-Type': mimeType,
            'Content-Length': fileLength,
            'x-upsert': 'false',
          },
          sendTimeout: const Duration(seconds: 45),
          receiveTimeout: const Duration(seconds: 30),
        ),
      );

      return AppSuccess(photoUrl);
    } on StateError {
      return const AppError(
        AppFailure(
          code: 'unauthenticated',
          message: 'You must be signed in to update your profile photo.',
        ),
      );
    } on DioException catch (e, st) {
      final status = e.response?.statusCode;
      AppLogger.error(
        'Profile photo upload failed ($status)',
        error: e,
        stackTrace: st,
      );
      final serverMsg = (e.response?.data is Map)
          ? ((e.response!.data as Map)['error'] as String?)
          : null;
      return AppError(
        AppFailure(
          code: status == 404 ? 'function-not-found' : 'avatar-upload-failed',
          message: serverMsg ??
              (status == 404
                  ? 'storage-authorize Edge Function not updated yet. Redeploy it to enable profile photos.'
                  : 'Unable to upload profile photo. Check your connection and try again.'),
        ),
      );
    } catch (e, st) {
      AppLogger.error(
        'Unexpected profile photo upload error',
        error: e,
        stackTrace: st,
      );
      return const AppError(
        AppFailure(
          code: 'avatar-upload-error',
          message: 'Unable to upload profile photo. Please try again.',
        ),
      );
    }
  }

  /// Deletes a previously uploaded profile photo owned by the current user.
  Future<AppResult<void>> deleteProfilePhoto(String photoUrl) async {
    if (!isConfigured || photoUrl.trim().isEmpty) {
      return const AppSuccess(null);
    }
    try {
      await _callAuthorize(<String, dynamic>{
        'action': 'avatar_delete',
        'photoUrl': photoUrl.trim(),
      });
      return const AppSuccess(null);
    } on DioException catch (e, st) {
      AppLogger.error(
        'Profile photo delete failed (${e.response?.statusCode})',
        error: e,
        stackTrace: st,
      );
      return const AppError(
        AppFailure(
          code: 'avatar-delete-failed',
          message: 'Unable to remove old profile photo.',
        ),
      );
    } catch (e, st) {
      AppLogger.error(
        'Unexpected profile photo delete error',
        error: e,
        stackTrace: st,
      );
      return const AppError(
        AppFailure(
          code: 'avatar-delete-error',
          message: 'Unable to remove old profile photo.',
        ),
      );
    }
  }
}

final supabaseStorageServiceProvider = Provider<SupabaseStorageService>((ref) {
  return SupabaseStorageService(
    authBridge: ref.watch(supabaseAuthBridgeProvider),
  );
});
