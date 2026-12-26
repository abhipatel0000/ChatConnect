import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Persists unsent message drafts per `chatId` across navigation within the session.
class ChatDraftsNotifier extends Notifier<Map<String, String>> {
  @override
  Map<String, String> build() => const <String, String>{};

  void setDraft(String chatId, String text) {
    if (chatId.isEmpty) return;
    if (text.trim().isEmpty) {
      clearDraft(chatId);
      return;
    }
    if (state[chatId] == text) return;
    state = <String, String>{
      ...state,
      chatId: text,
    };
  }

  void clearDraft(String chatId) {
    if (!state.containsKey(chatId)) return;
    final next = Map<String, String>.from(state)..remove(chatId);
    state = next;
  }
}

final chatDraftsProvider =
    NotifierProvider<ChatDraftsNotifier, Map<String, String>>(
  ChatDraftsNotifier.new,
);
