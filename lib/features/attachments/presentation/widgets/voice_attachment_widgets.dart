import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

import '../../../../core/config/supabase_config.dart';
import '../../../../core/utils/app_result.dart';
import '../../../chats/domain/message_model.dart';
import '../../domain/attachment_models.dart';
import '../attachment_transfer_controller.dart';

/// Plays a voice note stored in private Supabase Storage (downloaded to local
/// cache on demand) with play/pause, progress bar, duration, and error handling.
class VoiceMessageContent extends ConsumerStatefulWidget {
  const VoiceMessageContent({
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
  ConsumerState<VoiceMessageContent> createState() =>
      _VoiceMessageContentState();
}

class _VoiceMessageContentState extends ConsumerState<VoiceMessageContent> {
  AudioPlayer? _player;
  StreamSubscription<PlayerState>? _stateSub;
  StreamSubscription<Duration>? _posSub;
  StreamSubscription<Duration?>? _durSub;

  bool _isPlaying = false;
  bool _isPreparing = false;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  String? _playbackError;

  @override
  void initState() {
    super.initState();
    if (widget.message.durationMs != null && widget.message.durationMs! > 0) {
      _duration = Duration(milliseconds: widget.message.durationMs!);
    }
  }

  @override
  void dispose() {
    _stateSub?.cancel();
    _posSub?.cancel();
    _durSub?.cancel();
    _player?.dispose();
    super.dispose();
  }

  Future<void> _ensurePlayerInitialized() async {
    if (_player != null) return;
    final player = AudioPlayer();
    _player = player;
    _stateSub = player.playerStateStream.listen((playerState) {
      if (!mounted) return;
      final completed =
          playerState.processingState == ProcessingState.completed;
      if (completed) {
        player.seek(Duration.zero);
        player.pause();
      }
      setState(() {
        _isPlaying = playerState.playing && !completed;
      });
    });
    _posSub = player.positionStream.listen((pos) {
      if (mounted) setState(() => _position = pos);
    });
    _durSub = player.durationStream.listen((dur) {
      if (mounted && dur != null && dur > Duration.zero) {
        setState(() => _duration = dur);
      }
    });
  }

  Future<void> _togglePlayPause() async {
    final msg = widget.message;
    if (msg.deliveryState == MessageDeliveryState.failed) {
      widget.onRetryUpload?.call();
      return;
    }
    if (msg.deliveryState == MessageDeliveryState.sending || _isPreparing) {
      return;
    }

    if (_player != null && _isPlaying) {
      await _player!.pause();
      return;
    }

    setState(() {
      _isPreparing = true;
      _playbackError = null;
    });

    try {
      await _ensurePlayerInitialized();
      String? filePath;

      final transfer = ref.read(attachmentTransferProvider)[msg.messageId];
      if (msg.localPath != null && await File(msg.localPath!).exists()) {
        filePath = msg.localPath;
      } else if (transfer?.localPath != null &&
          await File(transfer!.localPath!).exists()) {
        filePath = transfer.localPath;
      } else if (msg.storagePath != null && msg.storagePath!.isNotEmpty) {
        final result = await ref
            .read(attachmentTransferProvider.notifier)
            .downloadAttachment(
              messageId: msg.messageId,
              storagePath: msg.storagePath!,
              fileName: msg.fileName ?? 'voice.m4a',
            );
        if (result is AppError<String>) {
          if (mounted) {
            setState(() {
              _isPreparing = false;
              _playbackError = result.failure.message;
            });
          }
          return;
        }
        filePath = (result as AppSuccess<String>).data;
      } else {
        if (mounted) {
          setState(() {
            _isPreparing = false;
            _playbackError = 'Audio file unavailable.';
          });
        }
        return;
      }

      if (_player!.audioSource == null) {
        await _player!.setFilePath(filePath!);
      }
      if (mounted) setState(() => _isPreparing = false);
      await _player!.play();
    } catch (_) {
      if (mounted) {
        setState(() {
          _isPreparing = false;
          _playbackError = 'Unable to play voice note.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final transfer = ref.watch(
      attachmentTransferProvider.select((m) => m[widget.message.messageId]),
    );
    final isUploading =
        widget.message.deliveryState == MessageDeliveryState.sending;
    final isFailed =
        widget.message.deliveryState == MessageDeliveryState.failed;
    final isDownloading = !isUploading && (transfer?.isActive ?? false);

    final totalMs = _duration.inMilliseconds > 0
        ? _duration.inMilliseconds
        : (widget.message.durationMs != null && widget.message.durationMs! > 0
            ? widget.message.durationMs!
            : 1);
    final rawProgress = _position.inMilliseconds / totalMs;
    final progress = rawProgress.isFinite ? rawProgress.clamp(0.0, 1.0) : 0.0;

    final displayedTime = _isPlaying || _position > Duration.zero
        ? AttachmentUtils.formatDurationMs(_position.inMilliseconds)
        : AttachmentUtils.formatDurationMs(
            _duration.inMilliseconds > 0
                ? _duration.inMilliseconds
                : widget.message.durationMs,
          );

    return ConstrainedBox(
      constraints: const BoxConstraints(minWidth: 200, maxWidth: 250),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              SizedBox(
                width: 38,
                height: 38,
                child: isUploading || isDownloading || _isPreparing
                    ? Stack(
                        key: const ValueKey('voice_loading_state'),
                        alignment: Alignment.center,
                        children: [
                          CircularProgressIndicator(
                            value: (isUploading || isDownloading) &&
                                    (transfer?.progress ?? 0) > 0
                                ? transfer!.progress
                                : null,
                            strokeWidth: 2.5,
                          ),
                          if (isUploading && widget.onCancelUpload != null)
                            IconButton(
                              key: const ValueKey('voice_cancel_btn'),
                              padding: EdgeInsets.zero,
                              iconSize: 16,
                              onPressed: widget.onCancelUpload,
                              icon: const Icon(Icons.close_rounded),
                            ),
                        ],
                      )
                    : IconButton.filledTonal(
                        key: const ValueKey('voice_play_btn'),
                        padding: EdgeInsets.zero,
                        onPressed: _togglePlayPause,
                        icon: Icon(
                          isFailed
                              ? Icons.refresh_rounded
                              : (_isPlaying
                                  ? Icons.pause_rounded
                                  : Icons.play_arrow_rounded),
                        ),
                      ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SliderTheme(
                      data: SliderTheme.of(context).copyWith(
                        trackHeight: 3,
                        thumbShape:
                            const RoundSliderThumbShape(enabledThumbRadius: 6),
                        overlayShape:
                            const RoundSliderOverlayShape(overlayRadius: 12),
                      ),
                      child: Slider(
                        value: progress,
                        onChanged: (_player != null &&
                                !isUploading &&
                                !isDownloading &&
                                _duration.inMilliseconds > 0)
                            ? (value) {
                                final seekMs =
                                    (value * _duration.inMilliseconds).round();
                                _player!.seek(Duration(milliseconds: seekMs));
                              }
                            : null,
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            isUploading
                                ? 'Uploading ${((transfer?.progress ?? 0) * 100).round()}%'
                                : (isDownloading
                                    ? 'Downloading...'
                                    : displayedTime),
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: widget.metaColor,
                              fontSize: 11,
                            ),
                          ),
                          Icon(
                            Icons.mic_rounded,
                            size: 13,
                            color: widget.metaColor,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (_playbackError != null) ...[
            const SizedBox(height: 2),
            Text(
              _playbackError!,
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.error,
                fontSize: 11,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Self-contained voice recording helper handling microphone permission,
/// AAC `.m4a` recording, duration timer, amplitude stream, and safe cancel.
class VoiceNoteRecorderController {
  final AudioRecorder _recorder = AudioRecorder();
  Timer? _timer;
  StreamSubscription<Amplitude>? _ampSub;
  DateTime? _startedAt;
  String? _currentPath;

  final ValueNotifier<Duration> duration = ValueNotifier<Duration>(Duration.zero);
  final ValueNotifier<double> level = ValueNotifier<double>(0.0);
  final ValueNotifier<bool> isRecording = ValueNotifier<bool>(false);

  Future<bool> hasPermission() => _recorder.hasPermission();

  Future<String?> start() async {
    final granted = await _recorder.hasPermission();
    if (!granted) return 'Microphone permission is required to record voice notes.';

    final tempDir = await getTemporaryDirectory();
    final path =
        '${tempDir.path}/cc_voice_${DateTime.now().microsecondsSinceEpoch}.m4a';
    _currentPath = path;
    _startedAt = DateTime.now();
    duration.value = Duration.zero;
    level.value = 0.0;

    try {
      await _recorder.start(
        const RecordConfig(
          encoder: AudioEncoder.aacLc,
          bitRate: 48000, // Efficient speech quality (~360 KB/min)
          sampleRate: 22050,
          numChannels: 1,
        ),
        path: path,
      );
      isRecording.value = true;
      _timer?.cancel();
      _timer = Timer.periodic(const Duration(milliseconds: 250), (_) {
        if (_startedAt == null) return;
        final elapsed = DateTime.now().difference(_startedAt!);
        duration.value = elapsed;
        if (elapsed >= SupabaseConfig.maxVoiceDuration) {
          stopAndCollect();
        }
      });
      _ampSub?.cancel();
      _ampSub = _recorder
          .onAmplitudeChanged(const Duration(milliseconds: 120))
          .listen((amp) {
        // Normalize dBFS [-60, 0] -> [0, 1]
        final norm = ((amp.current + 60) / 60).clamp(0.0, 1.0);
        level.value = norm;
      });
      return null;
    } catch (_) {
      isRecording.value = false;
      return 'Unable to start voice recording.';
    }
  }

  Future<PendingAttachment?> stopAndCollect() async {
    _timer?.cancel();
    _ampSub?.cancel();
    final elapsedMs = _startedAt != null
        ? DateTime.now().difference(_startedAt!).inMilliseconds
        : 0;
    isRecording.value = false;
    _startedAt = null;

    final path = await _recorder.stop() ?? _currentPath;
    _currentPath = null;
    if (path == null) return null;

    final file = File(path);
    if (!await file.exists()) return null;

    // Discard accidental ultra-short taps (< 500 ms).
    if (elapsedMs < 500) {
      try {
        await file.delete();
      } catch (_) {}
      return null;
    }

    final size = await file.length();
    if (size <= 0) {
      try {
        await file.delete();
      } catch (_) {}
      return null;
    }

    final fileName =
        'voice_${DateTime.now().millisecondsSinceEpoch}.m4a';
    return PendingAttachment(
      type: MessageContentType.voice,
      localPath: path,
      fileName: fileName,
      mimeType: 'audio/mp4',
      fileSize: size,
      durationMs: elapsedMs,
    );
  }

  Future<void> cancel() async {
    _timer?.cancel();
    _ampSub?.cancel();
    isRecording.value = false;
    _startedAt = null;
    final path = _currentPath;
    _currentPath = null;
    try {
      await _recorder.cancel();
    } catch (_) {}
    if (path != null) {
      try {
        final f = File(path);
        if (await f.exists()) await f.delete();
      } catch (_) {}
    }
    duration.value = Duration.zero;
    level.value = 0.0;
  }

  void dispose() {
    _timer?.cancel();
    _ampSub?.cancel();
    duration.dispose();
    level.dispose();
    isRecording.dispose();
    _recorder.dispose();
  }
}

/// Active recording indicator bar with live timer, simple waveform bars, and cancel button.
class VoiceRecordingOverlayBar extends StatelessWidget {
  const VoiceRecordingOverlayBar({
    super.key,
    required this.recorder,
    required this.onCancel,
    required this.onSend,
  });

  final VoiceNoteRecorderController recorder;
  final VoidCallback onCancel;
  final VoidCallback onSend;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Row(
        children: [
          IconButton(
            tooltip: 'Cancel recording',
            onPressed: onCancel,
            icon: Icon(
              Icons.delete_outline_rounded,
              color: theme.colorScheme.error,
            ),
          ),
          const Icon(
            Icons.fiber_manual_record_rounded,
            color: Color(0xFFDC2626),
            size: 14,
          ),
          const SizedBox(width: 6),
          ValueListenableBuilder<Duration>(
            valueListenable: recorder.duration,
            builder: (_, dur, _) => Text(
              AttachmentUtils.formatDurationMs(dur.inMilliseconds),
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: ValueListenableBuilder<double>(
              valueListenable: recorder.level,
              builder: (_, level, _) => Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: List.generate(12, (i) {
                  final factor = ((i % 3) + 1) / 3.0;
                  final h = 6.0 + (level * factor * 20.0);
                  return AnimatedContainer(
                    duration: const Duration(milliseconds: 100),
                    width: 3,
                    height: h,
                    decoration: BoxDecoration(
                      color: theme.colorScheme.primary,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  );
                }),
              ),
            ),
          ),
          const SizedBox(width: 8),
          IconButton.filled(
            tooltip: 'Send voice note',
            onPressed: onSend,
            icon: const Icon(Icons.send_rounded, size: 18),
          ),
        ],
      ),
    );
  }
}
