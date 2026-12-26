import '../../../core/utils/logger.dart';
import '../domain/presence_model.dart';
import '../domain/presence_repository.dart';
import 'rtdb_presence_data_source.dart';

/// RTDB-backed implementation of [PresenceRepository].
final class RtdbPresenceRepository implements PresenceRepository {
  RtdbPresenceRepository(this._dataSource);

  final RtdbPresenceDataSource _dataSource;

  @override
  Future<void> startPresence(String uid) async {
    try {
      await _dataSource.startPresence(uid);
    } catch (e, st) {
      AppLogger.error('startPresence failed', error: e, stackTrace: st);
    }
  }

  @override
  Future<void> stopPresence(String uid) async {
    try {
      await _dataSource.stopPresence(uid);
    } catch (e, st) {
      AppLogger.error('stopPresence failed', error: e, stackTrace: st);
    }
  }

  @override
  Stream<UserPresence> watchUserPresence(String uid) {
    return _dataSource.watchUserPresence(uid);
  }

  @override
  Future<void> setTyping({
    required String chatId,
    required String uid,
    required bool isTyping,
  }) async {
    try {
      await _dataSource.setTyping(
        chatId: chatId,
        uid: uid,
        isTyping: isTyping,
      );
    } catch (e, st) {
      AppLogger.error('setTyping failed', error: e, stackTrace: st);
    }
  }

  @override
  Stream<bool> watchPeerTyping({
    required String chatId,
    required String peerUid,
  }) {
    return _dataSource.watchPeerTyping(chatId: chatId, peerUid: peerUid);
  }
}
