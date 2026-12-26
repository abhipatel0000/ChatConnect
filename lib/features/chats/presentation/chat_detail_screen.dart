import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import '../../../core/config/supabase_config.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/constants/route_constants.dart';
import '../../../core/utils/app_result.dart';
import '../../../shared/models/chat_models.dart';
import '../../../shared/widgets/app_empty_state.dart';
import '../../../shared/widgets/app_loading_indicator.dart';
import '../../../shared/widgets/message_bubble.dart';
import '../../attachments/data/supabase_storage_service.dart';
import '../../attachments/domain/attachment_models.dart';
import '../../attachments/presentation/widgets/image_attachment_widgets.dart';
import '../../attachments/presentation/widgets/voice_attachment_widgets.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../presence/domain/presence_model.dart';
import '../../presence/presentation/presence_controller.dart';
import '../../profile/domain/username_helper.dart';
import '../../users/domain/discovered_user.dart';
import '../../users/presentation/block_controller.dart';
import '../domain/chat_appearance.dart';
import '../domain/chat_state.dart';
import '../domain/message_model.dart';
import 'chat_appearance_provider.dart';
import 'chat_drafts_provider.dart';
import 'chat_list_controller.dart';
import 'chat_thread_controller.dart';
import 'widgets/chat_appearance_sheet.dart';
import 'widgets/chat_date_separator.dart';

/// Individual 1-on-1 real-time chat screen with presence, last seen, and typing.
class ChatDetailScreen extends ConsumerStatefulWidget {
  const ChatDetailScreen({
    super.key,
    required this.chatId,
    this.chatPreview,
  });

  final String chatId;
  final ChatPreview? chatPreview;

  @override
  ConsumerState<ChatDetailScreen> createState() => _ChatDetailScreenState();
}

class _ChatDetailScreenState extends ConsumerState<ChatDetailScreen> {
  static const double _scrollToBottomThreshold = 120;

  final _messageController = TextEditingController();
  final _messageFocusNode = FocusNode();
  final _scrollController = ScrollController();
  final _listViewportKey = GlobalKey();
  final _messageItemKeys = <String, GlobalKey>{};
  final _imagePicker = ImagePicker();
  final _voiceRecorder = VoiceNoteRecorderController();
  int _lastKnownMessageCount = 0;
  bool _hasComposerText = false;
  bool _showScrollToBottom = false;
  int _unreadBelowCount = 0;
  bool _showStickyDate = false;
  String? _stickyDateLabel;
  Timer? _stickyDateHideTimer;
  Timer? _highlightTimer;
  String? _highlightedMessageId;
  late final ActiveChatIdNotifier _activeChatNotifier;
  TypingDebouncer? _typingDebouncer;
  GroupTypingDebouncer? _groupTypingDebouncer;
  MessageModel? _editingMessage;
  MessageModel? _replyingMessage;

  bool get _isGroup =>
      widget.chatPreview?.isGroup == true || widget.chatId.startsWith('grp_');
  String get _peerUid => _isGroup ? '' : (widget.chatPreview?.peerId ?? '');
  String get _peerName => widget.chatPreview?.peerName ?? 'ChatConnect User';
  String get _peerUsername => widget.chatPreview?.peerUsername ?? 'user';
  int get _peerColorValue => widget.chatPreview?.avatarColorValue ?? 0xFF0F766E;

  ChatThreadArgs get _threadArgs => ChatThreadArgs(
        chatId: widget.chatId,
        peerUid: _peerUid,
        isGroup: _isGroup,
      );

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    _activeChatNotifier = ref.read(activeChatIdProvider.notifier);

    final currentUid = ref.read(authControllerProvider).user?.uid ?? '';
    if (_isGroup) {
      _groupTypingDebouncer = GroupTypingDebouncer(
        repository: ref.read(chatRepositoryProvider),
        chatId: widget.chatId,
        uid: currentUid,
      );
    } else {
      _typingDebouncer = TypingDebouncer(
        repository: ref.read(presenceRepositoryProvider),
        chatId: widget.chatId,
        uid: currentUid,
      );
    }

    final savedDraft = ref.read(chatDraftsProvider)[widget.chatId];
    if (savedDraft != null && savedDraft.isNotEmpty) {
      _messageController.text = savedDraft;
      _messageController.selection = TextSelection.collapsed(
        offset: savedDraft.length,
      );
      _hasComposerText = savedDraft.trim().isNotEmpty;
    }

    Future.microtask(() {
      if (mounted) {
        _activeChatNotifier.setActive(widget.chatId);
      }
    });
  }

  @override
  void dispose() {
    _stickyDateHideTimer?.cancel();
    _highlightTimer?.cancel();
    _typingDebouncer?.dispose();
    _groupTypingDebouncer?.dispose();
    Future.microtask(() {
      try {
        _activeChatNotifier.setActive(null);
      } catch (_) {}
    });
    _scrollController.removeListener(_onScroll);
    _voiceRecorder.dispose();
    _messageFocusNode.dispose();
    _messageController.dispose();
    _scrollController.dispose();
    _messageItemKeys.clear();
    super.dispose();
  }

  GlobalKey _keyForMessage(String messageId) {
    return _messageItemKeys.putIfAbsent(messageId, GlobalKey.new);
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final position = _scrollController.position;

    if (position.pixels <= 60) {
      ref
          .read(chatThreadControllerProvider(_threadArgs).notifier)
          .loadOlderMessages();
    }

    final distanceFromBottom = position.maxScrollExtent - position.pixels;
    final shouldShow = distanceFromBottom > _scrollToBottomThreshold;
    final shouldResetUnread = !shouldShow && _unreadBelowCount > 0;
    if (shouldShow != _showScrollToBottom || shouldResetUnread) {
      setState(() {
        _showScrollToBottom = shouldShow;
        if (!shouldShow) {
          _unreadBelowCount = 0;
        }
      });
    }
  }

  void _updateStickyDateLabel(List<MessageModel> messages) {
    if (messages.isEmpty) return;
    final viewportContext = _listViewportKey.currentContext;
    if (viewportContext == null) return;
    final viewportBox = viewportContext.findRenderObject();
    if (viewportBox is! RenderBox || !viewportBox.attached) return;

    final viewportTop = viewportBox.localToGlobal(Offset.zero).dy;
    String? foundLabel;

    for (final msg in messages) {
      final key = _messageItemKeys[msg.messageId];
      final ctx = key?.currentContext;
      if (ctx == null) continue;
      final box = ctx.findRenderObject();
      if (box is! RenderBox || !box.attached) continue;

      final top = box.localToGlobal(Offset.zero).dy;
      final bottom = top + box.size.height;
      if (bottom > viewportTop + 6) {
        foundLabel = formatChatDateLabel(msg.createdAt ?? DateTime.now());
        break;
      }
    }

    if (foundLabel != null && foundLabel != _stickyDateLabel) {
      setState(() {
        _stickyDateLabel = foundLabel;
      });
    }
  }

  bool _handleScrollNotification(
    ScrollNotification notification,
    List<MessageModel> messages,
  ) {
    if (notification.depth != 0) return false;
    if (notification is ScrollStartNotification ||
        notification is ScrollUpdateNotification) {
      _stickyDateHideTimer?.cancel();
      _updateStickyDateLabel(messages);
      if (!_showStickyDate && _stickyDateLabel != null) {
        setState(() => _showStickyDate = true);
      }
    } else if (notification is ScrollEndNotification) {
      _stickyDateHideTimer?.cancel();
      _stickyDateHideTimer = Timer(const Duration(milliseconds: 1400), () {
        if (mounted && _showStickyDate) {
          setState(() => _showStickyDate = false);
        }
      });
    }
    return false;
  }

  void _jumpToBottomFromButton() {
    if (_unreadBelowCount > 0) {
      setState(() => _unreadBelowCount = 0);
    }
    _scrollToBottom();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollController.hasClients) return;
      _scrollController.animateTo(
        _scrollController.position.maxScrollExtent,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
      );
    });
  }

  void _startEditing(MessageModel message) {
    setState(() {
      _replyingMessage = null;
      _editingMessage = message;
      _messageController.text = message.text;
      _messageController.selection = TextSelection.collapsed(
        offset: message.text.length,
      );
    });
    _messageFocusNode.requestFocus();
  }

  void _cancelEditing() {
    final savedDraft = ref.read(chatDraftsProvider)[widget.chatId] ?? '';
    setState(() {
      _editingMessage = null;
      _messageController.text = savedDraft;
      _messageController.selection = TextSelection.collapsed(
        offset: savedDraft.length,
      );
    });
  }

  void _startReplying(MessageModel message) {
    if (message.isDeleted ||
        message.deliveryState != MessageDeliveryState.sent) {
      return;
    }
    setState(() {
      if (_editingMessage != null) {
        final savedDraft = ref.read(chatDraftsProvider)[widget.chatId] ?? '';
        _editingMessage = null;
        _messageController.text = savedDraft;
        _messageController.selection = TextSelection.collapsed(
          offset: savedDraft.length,
        );
      }
      _replyingMessage = message;
    });
    _messageFocusNode.requestFocus();
  }

  void _cancelReplying() {
    if (_replyingMessage == null) return;
    setState(() => _replyingMessage = null);
  }

  String _displayNameForSenderId(String senderId) {
    final currentUser = ref.read(authControllerProvider).user;
    if (currentUser != null && senderId == currentUser.uid) {
      final name = currentUser.displayName.trim();
      return name.isNotEmpty ? name : 'User';
    }
    if (_isGroup) {
      return ref.read(publicProfileProvider(senderId)).value?.name ?? 'Member';
    }
    return ref.read(publicProfileProvider(_peerUid)).value?.name ?? _peerName;
  }

  MessageReply? _buildCurrentReplySnapshot() {
    final target = _replyingMessage;
    if (target == null) return null;
    return MessageReply.fromMessage(
      message: target,
      senderName: _displayNameForSenderId(target.senderId),
    );
  }

  void _flashHighlight(String messageId) {
    _highlightTimer?.cancel();
    setState(() => _highlightedMessageId = messageId);
    _highlightTimer = Timer(const Duration(milliseconds: 1400), () {
      if (mounted && _highlightedMessageId == messageId) {
        setState(() => _highlightedMessageId = null);
      }
    });
  }

  Future<void> _scrollToOriginalMessage(String targetMessageId) async {
    if (targetMessageId.isEmpty) return;

    // 1) If already built in the widget tree, scroll right to it.
    final immediateCtx = _messageItemKeys[targetMessageId]?.currentContext;
    if (immediateCtx != null && immediateCtx.mounted) {
      await Scrollable.ensureVisible(
        immediateCtx,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOutCubic,
        alignment: 0.4,
      );
      if (mounted) _flashHighlight(targetMessageId);
      return;
    }

    // 2) Try loading older pages (up to 3) if the message isn't loaded yet.
    var threadState = ref.read(chatThreadControllerProvider(_threadArgs));
    var messages = threadState.orderedMessages;
    var index = messages.indexWhere((m) => m.messageId == targetMessageId);
    var attempts = 0;
    while (index == -1 && threadState.hasMore && attempts < 3) {
      attempts += 1;
      await ref
          .read(chatThreadControllerProvider(_threadArgs).notifier)
          .loadOlderMessages();
      if (!mounted) return;
      threadState = ref.read(chatThreadControllerProvider(_threadArgs));
      messages = threadState.orderedMessages;
      index = messages.indexWhere((m) => m.messageId == targetMessageId);
    }

    if (index == -1) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Original message is not available'),
          ),
        );
      }
      return;
    }

    // 3) Scroll approximately to the target index so ListView builds it, then align cleanly.
    if (_scrollController.hasClients && messages.isNotEmpty) {
      final ratio = (index / messages.length).clamp(0.0, 1.0);
      final targetOffset = _scrollController.position.maxScrollExtent * ratio;
      await _scrollController.animateTo(
        targetOffset,
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
      );
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;

      final builtCtx = _messageItemKeys[targetMessageId]?.currentContext;
      if (builtCtx != null && builtCtx.mounted) {
        await Scrollable.ensureVisible(
          builtCtx,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          alignment: 0.4,
        );
      }
      if (mounted) _flashHighlight(targetMessageId);
    }
  }

  Future<void> _sendMessage() async {
    final text = _messageController.text.trim();
    if (text.isEmpty) return;

    _typingDebouncer?.stopTyping();
    _groupTypingDebouncer?.stopTyping();

    final editing = _editingMessage;
    if (editing != null) {
      if (text == editing.text) {
        _cancelEditing();
        return;
      }
      final ok = await ref
          .read(chatThreadControllerProvider(_threadArgs).notifier)
          .editMessage(editing, text);
      if (!mounted) return;
      if (ok) {
        _cancelEditing();
      } else {
        final error =
            ref.read(chatThreadControllerProvider(_threadArgs)).errorMessage;
        if (error != null) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(error)));
        }
      }
      return;
    }

    final replySnapshot = _buildCurrentReplySnapshot();
    _messageController.clear();
    setState(() {
      _hasComposerText = false;
      _replyingMessage = null;
    });
    ref.read(chatDraftsProvider.notifier).clearDraft(widget.chatId);
    await ref
        .read(chatThreadControllerProvider(_threadArgs).notifier)
        .sendMessage(text, replyTo: replySnapshot);
    _scrollToBottom();
  }

  void _showAttachmentMenu() {
    FocusScope.of(context).unfocus();
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.photo_library_outlined),
                title: const Text('Gallery'),
                subtitle: Text(
                  'JPG, PNG, WebP • Max ${SupabaseConfig.maxSizeLabelForBytes(SupabaseConfig.maxImageBytes)}',
                ),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  _pickAndSendImage();
                },
              ),
              ListTile(
                leading: const Icon(Icons.insert_drive_file_outlined),
                title: const Text('Document'),
                subtitle: Text(
                  'PDF, DOC, DOCX, XLS, XLSX, TXT, CSV • Max ${SupabaseConfig.maxSizeLabelForBytes(SupabaseConfig.maxDocumentBytes)}',
                ),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  _pickAndSendDocument();
                },
              ),
              ListTile(
                leading: const Icon(Icons.mic_none_rounded),
                title: const Text('Voice message'),
                subtitle: Text(
                  'AAC audio • Max ${SupabaseConfig.maxSizeLabelForBytes(SupabaseConfig.maxVoiceBytes)}',
                ),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  _startVoiceRecording();
                },
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _pickAndSendImage() async {
    try {
      final picked = await _imagePicker.pickImage(source: ImageSource.gallery);
      if (picked == null || !mounted) return;

      final optimized = await ref
          .read(supabaseStorageServiceProvider)
          .optimizeImageForUpload(
            sourcePath: picked.path,
            originalFileName: picked.name,
          );
      if (!mounted) return;

      final validation = AttachmentUtils.validateAttachment(
        type: MessageContentType.image,
        fileName: optimized.fileName,
        fileSize: optimized.fileSize,
      );
      if (!validation.isValid) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(validation.errorMessage ?? 'Invalid image.')),
        );
        return;
      }

      final caption = await Navigator.of(context).push<String>(
        MaterialPageRoute<String>(
          fullscreenDialog: true,
          builder: (_) => ImagePreviewSendScreen(
            localPath: optimized.path,
            fileName: validation.sanitizedFileName,
            fileSize: optimized.fileSize,
          ),
        ),
      );
      if (caption == null || !mounted) return;

      final replySnapshot = _buildCurrentReplySnapshot();
      if (mounted && _replyingMessage != null) {
        setState(() => _replyingMessage = null);
      }
      await ref
          .read(chatThreadControllerProvider(_threadArgs).notifier)
          .sendAttachment(
            PendingAttachment(
              type: MessageContentType.image,
              localPath: optimized.path,
              fileName: validation.sanitizedFileName,
              mimeType: validation.mimeType,
              fileSize: optimized.fileSize,
              caption: caption,
            ),
            replyTo: replySnapshot,
          );
      _scrollToBottom();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Unable to pick image from gallery.')),
        );
      }
    }
  }

  Future<void> _pickAndSendDocument() async {
    try {
      final result = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: SupabaseConfig.allowedDocumentTypes.keys.toList(),
      );
      final picked = result.singleOrNull;
      final filePath = picked?.path;
      if (picked == null || filePath == null || !mounted) return;

      final fileSize = await File(filePath).length();
      final validation = AttachmentUtils.validateAttachment(
        type: MessageContentType.file,
        fileName: picked.name,
        fileSize: fileSize,
      );
      if (!validation.isValid) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(validation.errorMessage ?? 'Invalid file.')),
          );
        }
        return;
      }

      final replySnapshot = _buildCurrentReplySnapshot();
      if (mounted && _replyingMessage != null) {
        setState(() => _replyingMessage = null);
      }
      await ref
          .read(chatThreadControllerProvider(_threadArgs).notifier)
          .sendAttachment(
            PendingAttachment(
              type: MessageContentType.file,
              localPath: filePath,
              fileName: validation.sanitizedFileName,
              mimeType: validation.mimeType,
              fileSize: fileSize,
            ),
            replyTo: replySnapshot,
          );
      _scrollToBottom();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Unable to pick document.')),
        );
      }
    }
  }

  Future<void> _startVoiceRecording() async {
    final error = await _voiceRecorder.start();
    if (error != null && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error)));
    }
  }

  Future<void> _stopAndSendVoiceRecording() async {
    final attachment = await _voiceRecorder.stopAndCollect();
    if (attachment == null || !mounted) return;

    final validation = AttachmentUtils.validateAttachment(
      type: MessageContentType.voice,
      fileName: attachment.fileName,
      fileSize: attachment.fileSize,
    );
    if (!validation.isValid) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(validation.errorMessage ?? 'Invalid voice note.'),
        ),
      );
      return;
    }

    final replySnapshot = _buildCurrentReplySnapshot();
    if (mounted && _replyingMessage != null) {
      setState(() => _replyingMessage = null);
    }
    await ref
        .read(chatThreadControllerProvider(_threadArgs).notifier)
        .sendAttachment(attachment, replyTo: replySnapshot);
    _scrollToBottom();
  }

  Future<void> _cancelVoiceRecording() async {
    await _voiceRecorder.cancel();
  }

  Future<void> _showMessageActions(
    MessageModel message,
    bool isOutgoing,
  ) async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) {
        final theme = Theme.of(sheetContext);
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (!message.isDeleted)
                ListTile(
                  leading: const Icon(Icons.reply_rounded),
                  title: const Text('Reply'),
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    _startReplying(message);
                  },
                ),
              if (!message.isDeleted &&
                  (!message.isAttachment || message.text.trim().isNotEmpty))
                ListTile(
                  leading: const Icon(Icons.copy_rounded),
                  title: const Text('Copy'),
                  onTap: () async {
                    Navigator.of(sheetContext).pop();
                    await Clipboard.setData(ClipboardData(text: message.text));
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Message copied')),
                      );
                    }
                  },
                ),
              if (isOutgoing && !message.isDeleted && !message.isAttachment)
                ListTile(
                  leading: const Icon(Icons.edit_outlined),
                  title: const Text('Edit'),
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    _startEditing(message);
                  },
                ),
              ListTile(
                leading: const Icon(Icons.visibility_off_outlined),
                title: const Text('Delete for me'),
                onTap: () async {
                  Navigator.of(sheetContext).pop();
                  await _deleteMessageForMe(message);
                },
              ),
              if (isOutgoing && !message.isDeleted)
                ListTile(
                  leading: Icon(
                    Icons.delete_outline_rounded,
                    color: theme.colorScheme.error,
                  ),
                  title: Text(
                    'Delete for everyone',
                    style: TextStyle(color: theme.colorScheme.error),
                  ),
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    _confirmDeleteMessage(message);
                  },
                ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _deleteMessageForMe(MessageModel message) async {
    if (_editingMessage?.messageId == message.messageId) {
      _cancelEditing();
    }
    if (_replyingMessage?.messageId == message.messageId) {
      _cancelReplying();
    }
    final ok = await ref
        .read(chatThreadControllerProvider(_threadArgs).notifier)
        .deleteMessageForMe(message);
    if (!mounted) return;
    if (ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Message deleted for you')),
      );
    } else {
      final error =
          ref.read(chatThreadControllerProvider(_threadArgs)).errorMessage;
      if (error != null) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error)));
      }
    }
  }

  Future<void> _confirmClearChat() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Clear chat for you?'),
        content: Text(
          'All messages in this chat will be hidden from your view. '
          '$_peerName\'s chat history will not be affected.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(dialogContext).colorScheme.error,
              foregroundColor: Theme.of(dialogContext).colorScheme.onError,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Clear chat'),
          ),
        ],
      ),
    );

    if (confirmed == true && mounted) {
      if (_editingMessage != null) _cancelEditing();
      if (_replyingMessage != null) _cancelReplying();
      final ok = await ref
          .read(chatThreadControllerProvider(_threadArgs).notifier)
          .clearChatForMe();
      if (!mounted) return;
      if (ok) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Chat cleared for you')),
        );
      } else {
        final error =
            ref.read(chatThreadControllerProvider(_threadArgs)).errorMessage;
        if (error != null) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(error)));
        }
      }
    }
  }

  Future<void> _confirmDeleteMessage(MessageModel message) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete message for everyone?'),
        content: Text(
          'This message will be deleted for both you and $_peerName.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(dialogContext).colorScheme.error,
              foregroundColor: Theme.of(dialogContext).colorScheme.onError,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (confirmed == true && mounted) {
      if (_editingMessage?.messageId == message.messageId) {
        _cancelEditing();
      }
      final ok = await ref
          .read(chatThreadControllerProvider(_threadArgs).notifier)
          .deleteMessageForEveryone(message);
      if (!ok && mounted) {
        final error =
            ref.read(chatThreadControllerProvider(_threadArgs)).errorMessage;
        if (error != null) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(error)));
        }
      }
    }
  }

  Future<void> _toggleBlockUser({
    required String currentUid,
    required bool isCurrentlyBlocked,
  }) async {
    if (_peerUid.isEmpty || currentUid.isEmpty) return;

    if (isCurrentlyBlocked) {
      final result = await ref.read(blockRepositoryProvider).unblockUser(
            currentUid: currentUid,
            targetUid: _peerUid,
          );
      if (!mounted) return;
      final msg = result is AppError<void>
          ? result.failure.message
          : 'Unblocked @$_peerUsername';
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Block $_peerName?'),
        content: Text(
          '@$_peerUsername will no longer be able to send you messages.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(dialogContext).colorScheme.error,
              foregroundColor: Theme.of(dialogContext).colorScheme.onError,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Block'),
          ),
        ],
      ),
    );

    if (confirmed == true && mounted) {
      _typingDebouncer?.stopTyping();
    _groupTypingDebouncer?.stopTyping();
      if (_editingMessage != null) _cancelEditing();
      if (_replyingMessage != null) _cancelReplying();
      final result = await ref.read(blockRepositoryProvider).blockUser(
            currentUid: currentUid,
            targetUid: _peerUid,
          );
      if (!mounted) return;
      final msg = result is AppError<void>
          ? result.failure.message
          : 'Blocked @$_peerUsername';
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
    }
  }

  void _openPeerProfile(DiscoveredUser? cachedProfile) {
    if (_peerUid.isEmpty) return;
    final user = cachedProfile ??
        DiscoveredUser(
          uid: _peerUid,
          name: _peerName,
          username: _peerUsername,
          avatarInitials: UsernameHelper.computeInitials(_peerName),
          avatarColorValue: _peerColorValue,
          avatarUrl: widget.chatPreview?.avatarUrl,
        );
    context.pushNamed(
      RouteConstants.discoveredUserProfileName,
      extra: user,
    );
  }

  Widget _buildHeaderAvatar({
    required String name,
    required int colorValue,
    required String? imageUrl,
    required bool isOnline,
    required bool isGroup,
  }) {
    final initials = UsernameHelper.computeInitials(name);
    final url = imageUrl?.trim();
    final hasValidUrl = url != null &&
        url.isNotEmpty &&
        (url.startsWith('http://') || url.startsWith('https://'));

    final List<Color> gradientColors;
    if (isGroup) {
      gradientColors = const [Color(0xFF0FB9A8), Color(0xFF1E78E8)];
    } else {
      const palettes = [
        [Color(0xFFFF9A62), Color(0xFFFF5E7E)],
        [Color(0xFF0FB9A8), Color(0xFF1E78E8)],
        [Color(0xFF8B5CF6), Color(0xFFEC4899)],
        [Color(0xFF3B82F6), Color(0xFF6366F1)],
      ];
      gradientColors = palettes[colorValue.abs() % palettes.length];
    }

    final initialsChild = Text(
      initials,
      style: const TextStyle(
        color: Colors.white,
        fontWeight: FontWeight.w700,
        fontSize: 15,
        letterSpacing: 0.2,
      ),
    );

    return Stack(
      clipBehavior: Clip.none,
      children: [
        Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: gradientColors,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          alignment: Alignment.center,
          child: !hasValidUrl
              ? initialsChild
              : Image.network(
                  url,
                  width: 42,
                  height: 42,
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
        if (!isGroup && isOnline)
          Positioned(
            right: -2,
            bottom: -2,
            child: Container(
              width: 13,
              height: 13,
              decoration: BoxDecoration(
                color: const Color(0xFF22C55E),
                shape: BoxShape.circle,
                border: Border.all(
                  color: const Color(0xFF0A7D64),
                  width: 2,
                ),
              ),
            ),
          ),
      ],
    );
  }

  String _formatTime(DateTime? dt) {
    if (dt == null) return '';
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    return '$hh:$mm';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final currentUid = ref.watch(authControllerProvider).user?.uid ?? '';
    final threadState = ref.watch(chatThreadControllerProvider(_threadArgs));
    final groupChat =
        _isGroup ? ref.watch(groupChatProvider(widget.chatId)).value : null;
    final isBlocked =
        _isGroup ? false : ref.watch(isUserBlockedProvider(_peerUid));
    final peerProfile = (_isGroup || _peerUid.isEmpty)
        ? null
        : ref.watch(publicProfileProvider(_peerUid)).value;
    final chatAppearance = ref.watch(chatAppearanceProvider(widget.chatId));
    final outgoingBubbleColor =
        (!isDark && chatAppearance.accent == BubbleAccentPreset.defaultTeal)
            ? const Color(0xFFD9FCD6)
            : chatAppearance.accent.bubbleColor(isDark: isDark);
    final presence = _isGroup
        ? const UserPresence()
        : (ref.watch(userPresenceProvider(_peerUid)).value ??
            const UserPresence());
    final isPeerTyping = _isGroup
        ? false
        : (ref
                .watch(
                  peerTypingProvider(
                    (chatId: widget.chatId, peerUid: _peerUid),
                  ),
                )
                .value ??
            false);
    final groupTypingUids = _isGroup
        ? ref.watch(groupTypingUidsProvider(widget.chatId))
        : const <String>[];
    final typingNames = _isGroup
        ? groupTypingUids
            .map(
              (uid) =>
                  ref.watch(publicProfileProvider(uid)).value?.name ??
                  'Someone',
            )
            .toList()
        : const <String>[];
    final isAnyGroupTyping = typingNames.isNotEmpty;
    final groupTypingLabel = typingNames.length == 1
        ? '${typingNames.first} is typing...'
        : (typingNames.length == 2
            ? '${typingNames[0]} and ${typingNames[1]} are typing...'
            : '${typingNames.length} people are typing...');

    final headerName = _isGroup
        ? (groupChat?.displayGroupName ?? _peerName)
        : (peerProfile?.name ?? _peerName);
    final headerColor = _isGroup
        ? (groupChat?.groupAvatarColorValue ?? _peerColorValue)
        : (peerProfile?.avatarColorValue ?? _peerColorValue);
    final participantCount =
        groupChat?.participants.length ?? widget.chatPreview?.participantCount ?? 0;

    final messages = threadState.orderedMessages;
    final activeIds = messages.map((m) => m.messageId).toSet();
    _messageItemKeys.removeWhere((id, _) => !activeIds.contains(id));

    ref.listen<ChatThreadState>(
      chatThreadControllerProvider(_threadArgs),
      (prev, next) {
        final nextMessages = next.orderedMessages;
        final nextCount = nextMessages.length;
        final prevMessages = prev?.orderedMessages;
        final prevCount = prevMessages?.length ?? _lastKnownMessageCount;

        if (prev == null || (prev.isInitialLoading && !next.isInitialLoading)) {
          _lastKnownMessageCount = nextCount;
          if (_unreadBelowCount != 0) {
            setState(() => _unreadBelowCount = 0);
          }
          _scrollToBottom();
          return;
        }

        if (nextCount > prevCount && !next.isLoadingOlder) {
          final prevIds =
              (prevMessages ?? const <MessageModel>[]).map((m) => m.messageId).toSet();
          final addedMessages =
              nextMessages.where((m) => !prevIds.contains(m.messageId)).toList();
          final hasOutgoing =
              addedMessages.any((m) => m.senderId == currentUid);

          if (hasOutgoing || !_showScrollToBottom) {
            if (_unreadBelowCount != 0) {
              setState(() => _unreadBelowCount = 0);
            }
            _scrollToBottom();
          } else if (addedMessages.isNotEmpty) {
            setState(() {
              _unreadBelowCount += addedMessages.length;
            });
          }
        }
        _lastKnownMessageCount = nextCount;
      },
    );

    final presenceText = _isGroup ? null : presence.formatLabel();
    final subtitleText = _isGroup
        ? (isAnyGroupTyping
            ? groupTypingLabel
            : '$participantCount ${participantCount == 1 ? 'member' : 'members'}')
        : (isPeerTyping ? 'typing...' : (presenceText ?? '@$_peerUsername'));
    final highlightSubtitle = _isGroup
        ? isAnyGroupTyping
        : (isPeerTyping || presence.isOnline);
    final greenAccent =
        isDark ? const Color(0xFF2DD4BF) : const Color(0xFF0B8468);
    final composerBg = isDark ? theme.colorScheme.surface : Colors.white;
    final inputFill = isDark
        ? theme.colorScheme.surfaceContainerHighest
        : const Color(0xFFF2F4F3);

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light.copyWith(
        statusBarColor: Colors.transparent,
      ),
      child: Scaffold(
        backgroundColor:
            isDark ? theme.scaffoldBackgroundColor : const Color(0xFFF4F6F5),
        body: Column(
          children: [
            Container(
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    Color(0xFF065341),
                    Color(0xFF0A7D64),
                    Color(0xFF0F9B7B),
                  ],
                ),
              ),
              child: SafeArea(
                bottom: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(4, 6, 4, 10),
                  child: Row(
                    children: [
                      IconButton(
                        tooltip: 'Back',
                        onPressed: () => Navigator.of(context).maybePop(),
                        icon: const Icon(
                          Icons.arrow_back_rounded,
                          color: Colors.white,
                        ),
                      ),
                      Expanded(
                        child: InkWell(
                          onTap: _isGroup
                              ? () => context.pushNamed(
                                    RouteConstants.groupInfoName,
                                    pathParameters: {'chatId': widget.chatId},
                                  )
                              : (_peerUid.isNotEmpty
                                  ? () => _openPeerProfile(peerProfile)
                                  : null),
                          borderRadius:
                              BorderRadius.circular(AppConstants.radiusMd),
                          child: Row(
                            children: [
                              _buildHeaderAvatar(
                                name: headerName,
                                colorValue: headerColor,
                                imageUrl: _isGroup
                                    ? null
                                    : (peerProfile?.avatarUrl ??
                                        widget.chatPreview?.avatarUrl),
                                isOnline: presence.isOnline,
                                isGroup: _isGroup,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Row(
                                      children: [
                                        Flexible(
                                          child: Text(
                                            headerName,
                                            style: const TextStyle(
                                              color: Colors.white,
                                              fontSize: 17.5,
                                              fontWeight: FontWeight.w700,
                                              letterSpacing: -0.2,
                                            ),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                        if (!_isGroup && presence.isOnline) ...[
                                          const SizedBox(width: 7),
                                          Container(
                                            width: 8,
                                            height: 8,
                                            decoration: const BoxDecoration(
                                              color: Color(0xFF22C55E),
                                              shape: BoxShape.circle,
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                    const SizedBox(height: 1),
                                    Text(
                                      subtitleText,
                                      style: TextStyle(
                                        color: Colors.white.withValues(
                                          alpha: highlightSubtitle ? 0.92 : 0.8,
                                        ),
                                        fontSize: 12.5,
                                        fontWeight:
                                            (isPeerTyping || isAnyGroupTyping)
                                                ? FontWeight.w600
                                                : FontWeight.w400,
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      if (_isGroup)
                        IconButton(
                          tooltip: 'Group info',
                          onPressed: () => context.pushNamed(
                            RouteConstants.groupInfoName,
                            pathParameters: {'chatId': widget.chatId},
                          ),
                          icon: const Icon(
                            Icons.info_outline_rounded,
                            color: Colors.white,
                          ),
                        ),
                      if (_isGroup || _peerUid.isNotEmpty)
                        PopupMenuButton<String>(
                          tooltip: 'More options',
                          icon: const Icon(
                            Icons.more_vert_rounded,
                            color: Colors.white,
                          ),
                          onSelected: (value) {
                            if (value == 'group_info') {
                              context.pushNamed(
                                RouteConstants.groupInfoName,
                                pathParameters: {'chatId': widget.chatId},
                              );
                            } else if (value == 'appearance') {
                              showChatAppearanceSheet(
                                context,
                                chatId: widget.chatId,
                              );
                            } else if (value == 'clear_chat') {
                              _confirmClearChat();
                            } else if (value == 'toggle_block') {
                              _toggleBlockUser(
                                currentUid: currentUid,
                                isCurrentlyBlocked: isBlocked,
                              );
                            }
                          },
                          itemBuilder: (context) => [
                            if (_isGroup)
                              const PopupMenuItem<String>(
                                value: 'group_info',
                                child: Row(
                                  children: [
                                    Icon(Icons.group_outlined, size: 20),
                                    SizedBox(width: 10),
                                    Text('Group info'),
                                  ],
                                ),
                              ),
                            const PopupMenuItem<String>(
                              value: 'appearance',
                              child: Row(
                                children: [
                                  Icon(Icons.palette_outlined, size: 20),
                                  SizedBox(width: 10),
                                  Text('Wallpaper & color'),
                                ],
                              ),
                            ),
                            const PopupMenuItem<String>(
                              value: 'clear_chat',
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.cleaning_services_outlined,
                                    size: 20,
                                  ),
                                  SizedBox(width: 10),
                                  Text('Clear chat'),
                                ],
                              ),
                            ),
                            if (!_isGroup)
                              PopupMenuItem<String>(
                                value: 'toggle_block',
                                child: Row(
                                  children: [
                                    Icon(
                                      isBlocked
                                          ? Icons.lock_open_rounded
                                          : Icons.block_rounded,
                                      size: 20,
                                      color: isBlocked
                                          ? null
                                          : Theme.of(context).colorScheme.error,
                                    ),
                                    const SizedBox(width: 10),
                                    Text(
                                      isBlocked ? 'Unblock user' : 'Block user',
                                      style: TextStyle(
                                        color: isBlocked
                                            ? null
                                            : Theme.of(context)
                                                .colorScheme
                                                .error,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                    ],
                  ),
                ),
              ),
            ),
            if (threadState.errorMessage != null)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(
                horizontal: AppConstants.spaceMd,
                vertical: AppConstants.spaceSm,
              ),
              color: theme.colorScheme.error.withValues(alpha: 0.12),
              child: Text(
                threadState.errorMessage!,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
            ),
          Expanded(
            child: ChatWallpaperBackground(
              appearance: chatAppearance,
              child: threadState.isInitialLoading
                  ? const AppLoadingIndicator(message: 'Loading messages...')
                  : (messages.isEmpty && !isPeerTyping && !isAnyGroupTyping)
                      ? AppEmptyState(
                          icon: Icons.chat_bubble_outline_rounded,
                          title: _isGroup
                              ? 'Welcome to $headerName'
                              : 'Say hello to $headerName',
                          message:
                              'Send a message below to start your conversation.',
                        )
                      : Stack(
                          children: [
                            NotificationListener<ScrollNotification>(
                              onNotification: (notification) =>
                                  _handleScrollNotification(
                                notification,
                                messages,
                              ),
                              child: ListView.builder(
                                key: _listViewportKey,
                                controller: _scrollController,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: AppConstants.spaceMd,
                                  vertical: AppConstants.spaceSm,
                                ),
                                itemCount: messages.length +
                                    (threadState.hasMore ? 1 : 0) +
                                    ((isPeerTyping || isAnyGroupTyping) ? 1 : 0),
                                itemBuilder: (context, index) {
                                  if (threadState.hasMore && index == 0) {
                                    return Padding(
                                      padding: const EdgeInsets.only(bottom: 8),
                                      child: Center(
                                        child: threadState.isLoadingOlder
                                            ? const SizedBox(
                                                width: 20,
                                                height: 20,
                                                child:
                                                    CircularProgressIndicator(
                                                  strokeWidth: 2,
                                                ),
                                              )
                                            : TextButton(
                                                onPressed: () => ref
                                                    .read(
                                                      chatThreadControllerProvider(
                                                        _threadArgs,
                                                      ).notifier,
                                                    )
                                                    .loadOlderMessages(),
                                                child: const Text(
                                                  'Load older messages',
                                                ),
                                              ),
                                      ),
                                    );
                                  }

                                  final msgIndex =
                                      threadState.hasMore ? index - 1 : index;

                                  if ((isPeerTyping || isAnyGroupTyping) &&
                                      msgIndex == messages.length) {
                                    return TypingIndicatorBubble(
                                      peerName: _isGroup
                                          ? (typingNames.length == 1
                                              ? typingNames.first
                                              : typingNames.join(', '))
                                          : headerName,
                                    );
                                  }

                                  final msg = messages[msgIndex];
                                  final isOutgoing = msg.senderId == currentUid;
                                  final senderName = (_isGroup && !isOutgoing)
                                      ? (ref
                                              .watch(
                                                publicProfileProvider(
                                                  msg.senderId,
                                                ),
                                              )
                                              .value
                                              ?.name ??
                                          'Member')
                                      : null;
                                  final effectiveDate =
                                      msg.createdAt ?? DateTime.now();
                                  final showDateHeader = msgIndex == 0 ||
                                      !isSameCalendarDay(
                                        messages[msgIndex - 1].createdAt ??
                                            DateTime.now(),
                                        effectiveDate,
                                      );

                                  final canReply = !msg.isDeleted &&
                                      msg.deliveryState ==
                                          MessageDeliveryState.sent;
                                  final reply = msg.replyTo;
                                  final replySenderLabel = reply == null
                                      ? null
                                      : (reply.senderId == currentUid
                                          ? 'You'
                                          : (reply.senderName.isNotEmpty
                                              ? reply.senderName
                                              : _displayNameForSenderId(
                                                  reply.senderId,
                                                )));

                                  final bubble = SwipeToReply(
                                    enabled: canReply,
                                    onReply: () => _startReplying(msg),
                                    child: MessageBubble(
                                      key: ValueKey(msg.messageId),
                                      message: msg,
                                      isOutgoing: isOutgoing,
                                      outgoingBubbleColor: outgoingBubbleColor,
                                      senderName: senderName,
                                      replySenderLabel: replySenderLabel,
                                      isHighlighted: _highlightedMessageId ==
                                          msg.messageId,
                                      hideReceiptIcon: _isGroup,
                                      timestampLabel:
                                          _formatTime(msg.createdAt),
                                      onReplyTap: reply == null
                                          ? null
                                          : () => _scrollToOriginalMessage(
                                                reply.messageId,
                                              ),
                                      onRetry: () => ref
                                          .read(
                                            chatThreadControllerProvider(
                                              _threadArgs,
                                            ).notifier,
                                          )
                                          .retryMessage(msg),
                                      onCancelUpload: () => ref
                                          .read(
                                            chatThreadControllerProvider(
                                              _threadArgs,
                                            ).notifier,
                                          )
                                          .cancelPendingAttachment(
                                            msg.messageId,
                                          ),
                                      onLongPress: () =>
                                          _showMessageActions(msg, isOutgoing),
                                    ),
                                  );

                                  return KeyedSubtree(
                                    key: _keyForMessage(msg.messageId),
                                    child: showDateHeader
                                        ? Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.stretch,
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              ChatDateSeparator(
                                                label: formatChatDateLabel(
                                                  effectiveDate,
                                                ),
                                              ),
                                              bubble,
                                            ],
                                          )
                                        : bubble,
                                  );
                                },
                              ),
                            ),
                            Positioned(
                              top: 10,
                              left: 0,
                              right: 0,
                              child: IgnorePointer(
                                child: AnimatedOpacity(
                                  opacity: (_showStickyDate &&
                                          _stickyDateLabel != null)
                                      ? 1
                                      : 0,
                                  duration: const Duration(milliseconds: 180),
                                  curve: Curves.easeOut,
                                  child: ChatDateSeparator(
                                    label: _stickyDateLabel ?? '',
                                    isSticky: true,
                                  ),
                                ),
                              ),
                            ),
                            Positioned(
                              right: 14,
                              bottom: 14,
                              child: ScrollToBottomButton(
                                visible: _showScrollToBottom,
                                unreadCount: _unreadBelowCount,
                                onPressed: _jumpToBottomFromButton,
                              ),
                            ),
                          ],
                        ),
            ),
          ),
          Divider(
            height: 1,
            thickness: 1,
            color: isDark ? theme.colorScheme.outline : const Color(0xFFEEF0F4),
          ),
          if (isBlocked)
            SafeArea(
              top: false,
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: AppConstants.spaceMd,
                  vertical: AppConstants.spaceSm,
                ),
                color: theme.colorScheme.surfaceContainerHighest,
                child: Row(
                  children: [
                    Icon(
                      Icons.block_rounded,
                      size: 18,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'You blocked @$_peerUsername.',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: () => _toggleBlockUser(
                        currentUid: currentUid,
                        isCurrentlyBlocked: true,
                      ),
                      child: const Text('Unblock'),
                    ),
                  ],
                ),
              ),
            )
          else
            ColoredBox(
              color: composerBg,
              child: SafeArea(
                top: false,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_editingMessage != null)
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.fromLTRB(
                          AppConstants.spaceMd,
                          AppConstants.spaceXs,
                          AppConstants.spaceXs,
                          AppConstants.spaceXs,
                        ),
                        color: theme.colorScheme.surfaceContainerHighest,
                        child: Row(
                          children: [
                            Icon(
                              Icons.edit_rounded,
                              size: 18,
                              color: greenAccent,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    'Editing message',
                                    style: theme.textTheme.labelMedium?.copyWith(
                                      color: greenAccent,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  Text(
                                    _editingMessage!.text,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.bodySmall,
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              tooltip: 'Cancel edit',
                              onPressed: _cancelEditing,
                              icon: const Icon(Icons.close_rounded, size: 18),
                            ),
                          ],
                        ),
                      )
                    else if (_replyingMessage != null)
                      Builder(
                        builder: (context) {
                          final target = _replyingMessage!;
                          final snapshot = MessageReply.fromMessage(
                            message: target,
                            senderName: target.senderId == currentUid
                                ? 'You'
                                : _displayNameForSenderId(target.senderId),
                          );
                          return ReplyPreviewBar(
                            senderLabel: target.senderId == currentUid
                                ? 'yourself'
                                : snapshot.senderName,
                            previewText: snapshot.previewText,
                            contentType: snapshot.contentType,
                            onCancel: _cancelReplying,
                          );
                        },
                      ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                      child: ValueListenableBuilder<bool>(
                        valueListenable: _voiceRecorder.isRecording,
                        builder: (context, isRecording, _) {
                          if (isRecording) {
                            return VoiceRecordingOverlayBar(
                              recorder: _voiceRecorder,
                              onCancel: _cancelVoiceRecording,
                              onSend: _stopAndSendVoiceRecording,
                            );
                          }
                          return Row(
                            children: [
                              Expanded(
                                child: Container(
                                  decoration: BoxDecoration(
                                    color: inputFill,
                                    borderRadius: BorderRadius.circular(26),
                                  ),
                                  child: Row(
                                    children: [
                                      if (_editingMessage == null)
                                        IconButton(
                                          tooltip: 'Attach file',
                                          onPressed: _showAttachmentMenu,
                                          icon: Icon(
                                            Icons.attach_file_rounded,
                                            color: isDark
                                                ? theme.colorScheme
                                                    .onSurfaceVariant
                                                : const Color(0xFF6B7280),
                                            size: 22,
                                          ),
                                        )
                                      else
                                        const SizedBox(width: 16),
                                      Expanded(
                                        child: TextField(
                                          controller: _messageController,
                                          focusNode: _messageFocusNode,
                                          minLines: 1,
                                          maxLines: 4,
                                          maxLength: 4000,
                                          buildCounter: (_,
                                                  {required currentLength,
                                                  required isFocused,
                                                  required maxLength}) =>
                                              null,
                                          textInputAction:
                                              TextInputAction.newline,
                                          keyboardType: TextInputType.multiline,
                                          onChanged: (text) {
                                            final hasText =
                                                text.trim().isNotEmpty;
                                            if (hasText != _hasComposerText) {
                                              setState(() =>
                                                  _hasComposerText = hasText);
                                            }
                                            if (_editingMessage == null) {
                                              _typingDebouncer
                                                  ?.onTextChanged(text);
                                              _groupTypingDebouncer
                                                  ?.onTextChanged(text);
                                              ref
                                                  .read(
                                                    chatDraftsProvider.notifier,
                                                  )
                                                  .setDraft(
                                                    widget.chatId,
                                                    text,
                                                  );
                                            }
                                          },
                                          decoration: InputDecoration(
                                            hintText: _editingMessage != null
                                                ? 'Edit message...'
                                                : 'Message...',
                                            hintStyle: TextStyle(
                                              color: isDark
                                                  ? theme.colorScheme
                                                      .onSurfaceVariant
                                                  : const Color(0xFF6B7280),
                                              fontSize: 15.5,
                                            ),
                                            filled: false,
                                            contentPadding:
                                                const EdgeInsets.fromLTRB(
                                              0,
                                              12,
                                              16,
                                              12,
                                            ),
                                            border: InputBorder.none,
                                            enabledBorder: InputBorder.none,
                                            focusedBorder: InputBorder.none,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              if (_editingMessage != null || _hasComposerText)
                                SizedBox(
                                  width: 48,
                                  height: 48,
                                  child: IconButton.filled(
                                    style: IconButton.styleFrom(
                                      backgroundColor: greenAccent,
                                      foregroundColor: isDark
                                          ? const Color(0xFF042F2E)
                                          : Colors.white,
                                    ),
                                    tooltip: _editingMessage != null
                                        ? 'Save edit'
                                        : 'Send message',
                                    onPressed: _sendMessage,
                                    icon: Icon(
                                      _editingMessage != null
                                          ? Icons.check_rounded
                                          : Icons.send_rounded,
                                      size: 22,
                                    ),
                                  ),
                                )
                              else
                                GestureDetector(
                                  onLongPressStart: (_) =>
                                      _startVoiceRecording(),
                                  onLongPressEnd: (_) =>
                                      _stopAndSendVoiceRecording(),
                                  child: SizedBox(
                                    width: 48,
                                    height: 48,
                                    child: IconButton.filled(
                                      style: IconButton.styleFrom(
                                        backgroundColor: greenAccent,
                                        foregroundColor: isDark
                                            ? const Color(0xFF042F2E)
                                            : Colors.white,
                                      ),
                                      tooltip:
                                          'Hold to record voice note (or tap to start)',
                                      onPressed: _startVoiceRecording,
                                      icon: const Icon(
                                        Icons.mic_none_rounded,
                                        size: 23,
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    ),
    );
  }
}
