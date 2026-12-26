import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/firebase_service.dart';
import '../domain/presence_repository.dart';
import 'rtdb_presence_data_source.dart';
import 'rtdb_presence_repository.dart';

final rtdbPresenceDataSourceProvider = Provider<RtdbPresenceDataSource>((ref) {
  return RtdbPresenceDataSource(
    database: ref.watch(realtimeDatabaseProvider),
  );
});

final presenceRepositoryProvider = Provider<PresenceRepository>((ref) {
  return RtdbPresenceRepository(ref.watch(rtdbPresenceDataSourceProvider));
});
