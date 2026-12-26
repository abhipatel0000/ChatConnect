import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart' hide User;

import '../../../core/config/supabase_config.dart';
import '../../../core/utils/logger.dart';

/// Bridges Firebase Authentication to Supabase's official Firebase
/// Third-Party Auth integration.
///
/// - Firebase Auth remains the sole identity provider.
/// - Every Supabase request receives the active Firebase ID token via
///   `SupabaseClient.accessToken`.
/// - When a user's Firebase ID token lacks `role: 'authenticated'`, calls the
///   trusted `provision-firebase-role` Supabase Edge Function once and then
///   force-refreshes the Firebase ID token.
/// - Never holds any Supabase service-role key or Firebase Admin credential.
class SupabaseAuthBridge {
  SupabaseAuthBridge({
    required this._firebaseAuth,
    Dio? dio,
  }) : _dio = dio ?? Dio();

  final FirebaseAuth _firebaseAuth;
  final Dio _dio;

  SupabaseClient? _client;
  final Map<String, Future<void>> _inFlightProvisions = <String, Future<void>>{};
  final Set<String> _verifiedUids = <String>{};

  bool get isConfigured => SupabaseConfig.isConfigured;

  /// Returns the lazily initialized [SupabaseClient] configured with
  /// Firebase third-party auth token injection.
  SupabaseClient get client {
    if (!isConfigured) {
      throw StateError(
        'Supabase is not configured. Provide SUPABASE_URL and '
        'SUPABASE_ANON_KEY via --dart-define.',
      );
    }
    return _client ??= SupabaseClient(
      SupabaseConfig.normalizedBaseUrl,
      SupabaseConfig.supabaseAnonKey,
      accessToken: () => getAuthenticatedFirebaseToken(),
    );
  }

  /// Returns the active user's raw Firebase ID token (without requiring
  /// `provision-firebase-role` first). Used by zero-trust Edge Functions like
  /// `storage-authorize` that verify the Firebase JWT directly via Google JWKS
  /// and check live Firestore membership.
  Future<String?> getRawFirebaseIdToken() async {
    final user = _firebaseAuth.currentUser;
    if (user == null) return null;
    final token = await user.getIdToken(false);
    if (token == null || token.isEmpty) return null;
    return token;
  }

  /// Ensures the active Firebase user has the `role: 'authenticated'` claim
  /// and returns a valid Firebase ID token for Supabase requests.
  Future<String?> getAuthenticatedFirebaseToken({
    bool forceProvisionCheck = false,
  }) async {
    final user = _firebaseAuth.currentUser;
    if (user == null) return null;

    var token = await user.getIdToken(false);
    if (token == null || token.isEmpty) return null;

    if (!forceProvisionCheck &&
        (_verifiedUids.contains(user.uid) || _hasAuthenticatedRoleClaim(token))) {
      _verifiedUids.add(user.uid);
      return token;
    }

    await _ensureRoleClaimProvisioned(user, token);
    token = await user.getIdToken(true);
    if (token != null && _hasAuthenticatedRoleClaim(token)) {
      _verifiedUids.add(user.uid);
    }
    return token;
  }

  /// Clears cached role-verification state on sign-out.
  void clearSessionCache() {
    _verifiedUids.clear();
  }

  Future<void> _ensureRoleClaimProvisioned(User user, String idToken) {
    final existing = _inFlightProvisions[user.uid];
    if (existing != null) return existing;

    final future = _callProvisionEdgeFunction(idToken).whenComplete(() {
      _inFlightProvisions.remove(user.uid);
    });
    _inFlightProvisions[user.uid] = future;
    return future;
  }

  Future<void> _callProvisionEdgeFunction(String idToken) async {
    if (!isConfigured) {
      throw StateError(
        'Supabase is not configured. Provide SUPABASE_URL and '
        'SUPABASE_ANON_KEY via --dart-define.',
      );
    }
    final endpoint =
        '${SupabaseConfig.normalizedBaseUrl}/functions/v1/${SupabaseConfig.roleProvisionFunction}';

    try {
      await _dio.post<Map<String, dynamic>>(
        endpoint,
        options: Options(
          headers: <String, String>{
            'Authorization': 'Bearer $idToken',
            'apikey': SupabaseConfig.supabaseAnonKey,
            'Content-Type': 'application/json',
          },
          receiveTimeout: const Duration(seconds: 20),
          sendTimeout: const Duration(seconds: 20),
        ),
      );
    } on DioException catch (e, st) {
      AppLogger.error(
        'provision-firebase-role failed (${e.response?.statusCode})',
        error: e,
        stackTrace: st,
      );
      throw Exception(
        'Unable to verify attachment permissions. Please check your connection and try again.',
      );
    }
  }

  /// Decodes the JWT payload locally (without trusting it for authorization)
  /// purely to avoid redundant calls to the provisioning Edge Function.
  static bool _hasAuthenticatedRoleClaim(String jwt) {
    try {
      final parts = jwt.split('.');
      if (parts.length != 3) return false;
      final normalized = base64Url.normalize(parts[1]);
      final decoded = utf8.decode(base64Url.decode(normalized));
      final payload = jsonDecode(decoded);
      if (payload is Map<String, dynamic>) {
        return payload['role'] == 'authenticated';
      }
      return false;
    } catch (_) {
      return false;
    }
  }
}

final supabaseAuthBridgeProvider = Provider<SupabaseAuthBridge>((ref) {
  return SupabaseAuthBridge(firebaseAuth: FirebaseAuth.instance);
});
