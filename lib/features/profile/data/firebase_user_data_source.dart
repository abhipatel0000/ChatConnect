import 'package:cloud_firestore/cloud_firestore.dart';

import '../domain/user_model.dart';

/// Thrown when a requested username is already claimed by another user.
class UsernameAlreadyTakenException implements Exception {
  const UsernameAlreadyTakenException(this.username);
  final String username;
}

/// Firestore data source for `users/{uid}`, `publicProfiles/{uid}`, and `usernames/{normalized}`.
class FirebaseUserDataSource {
  FirebaseUserDataSource({required this._firestore});

  final FirebaseFirestore _firestore;

  DocumentReference<Map<String, dynamic>> _userDoc(String uid) =>
      _firestore.collection('users').doc(uid);

  DocumentReference<Map<String, dynamic>> _publicDoc(String uid) =>
      _firestore.collection('publicProfiles').doc(uid);

  DocumentReference<Map<String, dynamic>> _usernameDoc(
    String normalizedUsername,
  ) =>
      _firestore.collection('usernames').doc(normalizedUsername);

  Future<UserModel?> getUserProfile(String uid) async {
    final doc = await _userDoc(uid).get();
    if (!doc.exists) return null;
    return UserModel.fromFirestore(doc);
  }

  Stream<UserModel?> watchUserProfile(String uid) {
    return _userDoc(uid).snapshots().map((doc) {
      if (!doc.exists) return null;
      return UserModel.fromFirestore(doc);
    });
  }

  Future<UserModel> createProfileIfAbsent(UserModel profile) async {
    final userRef = _userDoc(profile.uid);
    final publicRef = _publicDoc(profile.uid);
    final usernameRef = _usernameDoc(profile.normalizedUsername);

    await _firestore.runTransaction((transaction) async {
      final userSnap = await transaction.get(userRef);
      if (userSnap.exists) {
        return;
      }

      final usernameSnap = await transaction.get(usernameRef);
      if (usernameSnap.exists) {
        final ownerUid = usernameSnap.data()?['uid'] as String?;
        if (ownerUid != profile.uid) {
          throw UsernameAlreadyTakenException(profile.username);
        }
      }

      transaction.set(usernameRef, <String, dynamic>{
        'uid': profile.uid,
        'username': profile.username,
        'createdAt': FieldValue.serverTimestamp(),
      });
      transaction.set(userRef, profile.toPrivateCreateMap());
      transaction.set(publicRef, profile.toPublicMap(isCreate: true));
    });

    final created = await userRef.get();
    return UserModel.fromFirestore(created);
  }

  Future<UserModel> updateProfile({
    required String uid,
    required String name,
    required String username,
    required String normalizedUsername,
    required String about,
    required String avatarInitials,
    required int avatarColorValue,
  }) async {
    final userRef = _userDoc(uid);
    final publicRef = _publicDoc(uid);
    final newUsernameRef = _usernameDoc(normalizedUsername);

    await _firestore.runTransaction((transaction) async {
      final userSnap = await transaction.get(userRef);
      if (!userSnap.exists) {
        throw StateError('User profile does not exist.');
      }

      final currentData = userSnap.data() ?? const <String, dynamic>{};
      final oldNormalized =
          (currentData['normalizedUsername'] as String?) ?? '';

      if (oldNormalized != normalizedUsername) {
        final newUsernameSnap = await transaction.get(newUsernameRef);
        if (newUsernameSnap.exists) {
          final ownerUid = newUsernameSnap.data()?['uid'] as String?;
          if (ownerUid != uid) {
            throw UsernameAlreadyTakenException(username);
          }
        }
        if (oldNormalized.isNotEmpty) {
          transaction.delete(_usernameDoc(oldNormalized));
        }
        transaction.set(newUsernameRef, <String, dynamic>{
          'uid': uid,
          'username': username,
          'createdAt': FieldValue.serverTimestamp(),
        });
      }

      transaction.update(userRef, <String, dynamic>{
        'name': name,
        'username': username,
        'normalizedUsername': normalizedUsername,
        'about': about,
        'avatarInitials': avatarInitials,
        'avatarColorValue': avatarColorValue,
        'updatedAt': FieldValue.serverTimestamp(),
      });

      transaction.set(
        publicRef,
        <String, dynamic>{
          'uid': uid,
          'name': name,
          'username': username,
          'normalizedUsername': normalizedUsername,
          'about': about,
          'avatarInitials': avatarInitials,
          'avatarColorValue': avatarColorValue,
          'updatedAt': FieldValue.serverTimestamp(),
        },
        SetOptions(merge: true),
      );
    });

    final updated = await userRef.get();
    return UserModel.fromFirestore(updated);
  }

  Future<UserModel> updateAvatarUrl({
    required String uid,
    required String avatarUrl,
  }) async {
    final userRef = _userDoc(uid);
    final publicRef = _publicDoc(uid);

    await _firestore.runTransaction((transaction) async {
      final userSnap = await transaction.get(userRef);
      if (!userSnap.exists) {
        throw StateError('User profile does not exist.');
      }

      transaction.update(userRef, <String, dynamic>{
        'avatarUrl': avatarUrl,
        'updatedAt': FieldValue.serverTimestamp(),
      });

      transaction.set(
        publicRef,
        <String, dynamic>{
          'avatarUrl': avatarUrl,
          'updatedAt': FieldValue.serverTimestamp(),
        },
        SetOptions(merge: true),
      );
    });

    final updated = await userRef.get();
    return UserModel.fromFirestore(updated);
  }
}
