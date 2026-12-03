import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

class UsernameService {
  UsernameService._();

  static final UsernameService instance = UsernameService._();

  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FirebaseAuth _auth = FirebaseAuth.instance;

  static final RegExp _usernameRegex = RegExp(r'^[a-z0-9_]{3,}$');

  Future<void> updateUsername(String newUsername) async {
    final user = _auth.currentUser;
    if (user == null) {
      throw Exception('Kamu harus login terlebih dahulu untuk mengubah username.');
    }

    final normalized = newUsername.trim().toLowerCase();

    if (!_usernameRegex.hasMatch(normalized)) {
      throw Exception(
        'Username minimal 3 karakter dan hanya boleh berisi huruf kecil, angka, atau underscore (_).',
      );
    }

    final userDocRef = _firestore.collection('users').doc(user.uid);
    final newUsernameDocRef = _firestore.collection('usernames').doc(normalized);

    await _firestore.runTransaction((transaction) async {
      final userSnap = await transaction.get(userDocRef);
      final userData = userSnap.data();

      final oldUsernameRaw = userData?['username'];
      final oldUsername = oldUsernameRaw is String && oldUsernameRaw.isNotEmpty
          ? oldUsernameRaw.trim().toLowerCase()
          : null;

      if (oldUsername == normalized) {
        return;
      }

      final newUsernameSnap = await transaction.get(newUsernameDocRef);
      if (newUsernameSnap.exists) {
        final ownerUid = newUsernameSnap.data()?['uid'];
        if (ownerUid != null && ownerUid != user.uid) {
          throw Exception('Username "@$normalized" sudah digunakan.');
        }
      }

      if (oldUsername != null && oldUsername != normalized) {
        final oldUsernameDocRef =
        _firestore.collection('usernames').doc(oldUsername);
        final oldUsernameSnap = await transaction.get(oldUsernameDocRef);
        if (oldUsernameSnap.exists &&
            oldUsernameSnap.data()?['uid'] == user.uid) {
          transaction.delete(oldUsernameDocRef);
        }
      }

      transaction.set(newUsernameDocRef, {'uid': user.uid});
      transaction.set(
        userDocRef,
        {
          'uid': user.uid,
          'username': normalized,
          'updatedAt': FieldValue.serverTimestamp(),
        },
        SetOptions(merge: true),
      );
    });
  }

  Stream<DocumentSnapshot>? watchUserProfile() {
    final user = _auth.currentUser;
    if (user == null) return null;
    return _firestore.collection('users').doc(user.uid).snapshots();
  }
}