import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../firebase_options.dart';
import '../utils/logger.dart';

/// Captures the outcome of Firebase initialization at app startup.
final class FirebaseInitStatus {
  const FirebaseInitStatus({
    required this.isInitialized,
    this.errorMessage,
  });

  final bool isInitialized;
  final String? errorMessage;
}

/// Centralizes Firebase SDK initialization outside UI widgets.
abstract final class FirebaseService {
  static Future<FirebaseInitStatus> initialize() async {
    try {
      if (Firebase.apps.isNotEmpty) {
        return const FirebaseInitStatus(isInitialized: true);
      }

      await Firebase.initializeApp(
        options: DefaultFirebaseOptions.currentPlatform,
      );
      AppLogger.info('Firebase initialized successfully.');
      return const FirebaseInitStatus(isInitialized: true);
    } on UnimplementedError catch (e) {
      AppLogger.info(
        'Firebase not yet configured: ${e.message ?? 'Run flutterfire configure'}',
      );
      return FirebaseInitStatus(
        isInitialized: false,
        errorMessage: e.message,
      );
    } catch (e, st) {
      AppLogger.error(
        'Firebase initialization failed.',
        error: e,
        stackTrace: st,
      );
      return FirebaseInitStatus(
        isInitialized: false,
        errorMessage: e.toString(),
      );
    }
  }
}

/// Overridden in `ProviderScope` at startup with the actual init result.
final firebaseInitStatusProvider = Provider<FirebaseInitStatus>((ref) {
  return const FirebaseInitStatus(
    isInitialized: false,
    errorMessage: 'Firebase initialization has not run.',
  );
});

final firebaseAuthProvider = Provider<FirebaseAuth>((ref) {
  return FirebaseAuth.instance;
});

final firestoreProvider = Provider<FirebaseFirestore>((ref) {
  return FirebaseFirestore.instance;
});

final realtimeDatabaseProvider = Provider<FirebaseDatabase>((ref) {
  return FirebaseDatabase.instance;
});
