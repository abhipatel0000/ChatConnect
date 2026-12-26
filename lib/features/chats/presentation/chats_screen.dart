import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/constants/route_constants.dart';
import '../../../shared/models/chat_models.dart';
import '../../../shared/widgets/app_empty_state.dart';
import '../../../shared/widgets/app_error_view.dart';
import '../../../shared/widgets/app_loading_indicator.dart';
import '../../../shared/widgets/chat_list_tile.dart';
import '../../presence/presentation/presence_controller.dart';
import '../domain/chat_state.dart';
import 'chat_drafts_provider.dart';
import 'chat_list_controller.dart';

/// Home screen showing real-time Firestore conversations sorted by latest message.
class ChatsScreen extends ConsumerStatefulWidget {
  const ChatsScreen({super.key});

  @override
  ConsumerState<ChatsScreen> createState() => _ChatsScreenState();
}

class _ChatsScreenState extends ConsumerState<ChatsScreen> {
  final _searchController = TextEditingController();
  bool _isSearching = false;
  String _query = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _toggleSearch() {
    setState(() {
      _isSearching = !_isSearching;
      if (!_isSearching) {
        _searchController.clear();
        _query = '';
      }
    });
  }

  String _formatTimestamp(DateTime? dt) {
    if (dt == null) return '';
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final date = DateTime(dt.year, dt.month, dt.day);
    if (date == today) {
      final hh = dt.hour.toString().padLeft(2, '0');
      final mm = dt.minute.toString().padLeft(2, '0');
      return '$hh:$mm';
    }
    if (today.difference(date).inDays == 1) {
      return 'Yesterday';
    }
    return '${dt.day.toString().padLeft(2, '0')}/${dt.month.toString().padLeft(2, '0')}';
  }

  List<ChatListItem> _filterItems(List<ChatListItem> items) {
    final trimmed = _query.trim().toLowerCase();
    if (trimmed.isEmpty) return items;
    return items.where((item) {
      return item.peer.name.toLowerCase().contains(trimmed) ||
          item.peer.username.toLowerCase().contains(trimmed) ||
          item.chat.lastMessage.toLowerCase().contains(trimmed);
    }).toList();
  }

  Widget _buildHeaderIconButton({
    required IconData icon,
    required String tooltip,
    required VoidCallback onPressed,
  }) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.white.withValues(alpha: 0.22),
        borderRadius: BorderRadius.circular(13),
        child: InkWell(
          onTap: onPressed,
          borderRadius: BorderRadius.circular(13),
          child: SizedBox(
            width: 40,
            height: 40,
            child: Icon(
              icon,
              color: Colors.white,
              size: 21,
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final chatListAsync = ref.watch(chatListProvider);
    final sheetColor = isDark ? theme.colorScheme.surface : Colors.white;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light.copyWith(
        statusBarColor: Colors.transparent,
      ),
      child: Scaffold(
        body: Container(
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
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 18, 14),
                  child: Row(
                    children: [
                      Expanded(
                        child: _isSearching
                            ? TextField(
                                controller: _searchController,
                                autofocus: true,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 16,
                                  fontWeight: FontWeight.w500,
                                ),
                                cursorColor: Colors.white,
                                decoration: InputDecoration(
                                  hintText: 'Search conversations...',
                                  hintStyle: TextStyle(
                                    color: Colors.white.withValues(alpha: 0.72),
                                    fontSize: 16,
                                    fontWeight: FontWeight.w400,
                                  ),
                                  border: InputBorder.none,
                                  enabledBorder: InputBorder.none,
                                  focusedBorder: InputBorder.none,
                                  filled: false,
                                  contentPadding: EdgeInsets.zero,
                                  isDense: true,
                                ),
                                onChanged: (value) =>
                                    setState(() => _query = value),
                              )
                            : const Text(
                                AppConstants.appName,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 25,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: -0.5,
                                ),
                              ),
                      ),
                      const SizedBox(width: 10),
                      _buildHeaderIconButton(
                        icon: Icons.person_add_alt_outlined,
                        tooltip: 'New group',
                        onPressed: () =>
                            context.pushNamed(RouteConstants.createGroupName),
                      ),
                      const SizedBox(width: 10),
                      _buildHeaderIconButton(
                        icon: _isSearching
                            ? Icons.close_rounded
                            : Icons.search_rounded,
                        tooltip: _isSearching ? 'Close search' : 'Search chats',
                        onPressed: _toggleSearch,
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: Container(
                    width: double.infinity,
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(
                      color: sheetColor,
                      borderRadius: const BorderRadius.vertical(
                        top: Radius.circular(28),
                      ),
                    ),
                    child: chatListAsync.when(
                      loading: () => const AppLoadingIndicator(
                        message: 'Loading conversations...',
                      ),
                      error: (error, _) => AppErrorView(
                        title: 'Unable to load chats',
                        message: 'Check your internet connection and try again.',
                        onRetry: () => ref.invalidate(chatListProvider),
                      ),
                      data: (items) {
                        final filtered = _filterItems(items);
                        if (filtered.isEmpty) {
                          return AppEmptyState(
                            icon: Icons.chat_bubble_outline_rounded,
                            title: _query.isNotEmpty
                                ? 'No matching chats'
                                : 'No conversations yet',
                            message: _query.isNotEmpty
                                ? 'Try searching for a different name, username, or message.'
                                : 'Find someone by username to start your first conversation.',
                            actionLabel: _query.isNotEmpty
                                ? 'Clear search'
                                : 'Find People',
                            onAction: () {
                              if (_query.isNotEmpty) {
                                _searchController.clear();
                                setState(() => _query = '');
                              } else {
                                context.go(RouteConstants.peoplePath);
                              }
                            },
                          );
                        }

                        final drafts = ref.watch(chatDraftsProvider);

                        return ListView.builder(
                          padding: const EdgeInsets.only(top: 14, bottom: 16),
                          itemCount: filtered.length,
                          itemBuilder: (context, index) {
                            final item = filtered[index];
                            final isOnline = item.isGroup
                                ? false
                                : (ref
                                        .watch(
                                          userPresenceProvider(item.peer.uid),
                                        )
                                        .value
                                        ?.isOnline ??
                                    false);
                            final rawLastMessage = ref.watch(
                              effectiveChatLastMessageProvider(item),
                            );
                            final lastMessage = (item.isGroup &&
                                    rawLastMessage.isNotEmpty &&
                                    item.lastMessageSenderName != null &&
                                    item.lastMessageSenderName!.isNotEmpty)
                                ? '${item.lastMessageSenderName}: $rawLastMessage'
                                : rawLastMessage;
                            final preview = ChatPreview(
                              id: item.chat.chatId,
                              peerId: item.peer.uid,
                              peerName: item.peer.name,
                              peerUsername: item.peer.username,
                              avatarColorValue: item.peer.avatarColorValue,
                              avatarUrl: item.peer.avatarUrl,
                              lastMessage: lastMessage,
                              timestampLabel: _formatTimestamp(
                                item.chat.lastMessageAt ?? item.chat.updatedAt,
                              ),
                              unreadCount: item.unreadCountPlaceholder,
                              isOnline: isOnline,
                              isGroup: item.isGroup,
                              participantCount: item.chat.participants.length,
                            );

                            return ChatListTile(
                              chat: preview,
                              draftText: drafts[item.chat.chatId],
                              isHighlighted: index == 0,
                              onTap: () => context.pushNamed(
                                RouteConstants.chatDetailName,
                                pathParameters: {'chatId': item.chat.chatId},
                                extra: preview,
                              ),
                            );
                          },
                        );
                      },
                    ),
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
