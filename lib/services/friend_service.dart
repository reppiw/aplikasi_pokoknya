import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

class FriendService {
  FriendService._();

  static final FriendService instance = FriendService._();

  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FirebaseAuth _auth = FirebaseAuth.instance;

  /// Menambahkan teman berdasarkan `@username` ke sub-koleksi `users/{uid}/friends`.
  Future<void> addFriendByUsername(String rawUsername) async {
    final currentUser = _auth.currentUser;
    if (currentUser == null) {
      throw Exception('Kamu harus login terlebih dahulu.');
    }

    final username = rawUsername.trim().toLowerCase().replaceFirst('@', '');
    if (username.isEmpty) {
      throw Exception('Masukkan username teman terlebih dahulu.');
    }

    // 1. Cari UID pemilik username dari koleksi `usernames`
    final usernameSnap =
    await _firestore.collection('usernames').doc(username).get();
    if (!usernameSnap.exists) {
      throw Exception('Username "@$username" tidak ditemukan.');
    }

    final friendUid = usernameSnap.data()?['uid'] as String?;
    if (friendUid == null || friendUid.isEmpty) {
      throw Exception('Data pengguna untuk "@$username" tidak valid.');
    }

    if (friendUid == currentUser.uid) {
      throw Exception('Kamu tidak bisa menambahkan akun sendiri sebagai teman.');
    }

    // 2. Ambil data profil teman dari koleksi `users/{friendUid}`
    final friendUserSnap =
    await _firestore.collection('users').doc(friendUid).get();
    final friendData = friendUserSnap.data() ?? <String, dynamic>{};

    final friendName = (friendData['name'] as String?)?.trim().isNotEmpty == true
        ? (friendData['name'] as String).trim()
        : username;
    final friendUsername =
    (friendData['username'] as String?)?.trim().isNotEmpty == true
        ? (friendData['username'] as String).trim().toLowerCase()
        : username;
    final friendAvatar = (friendData['photoUrl'] as String?) ??
        (friendData['avatarUrl'] as String?) ??
        '';

    // 3. Simpan ke `users/{currentUid}/friends/{friendUid}`
    await _firestore
        .collection('users')
        .doc(currentUser.uid)
        .collection('friends')
        .doc(friendUid)
        .set({
      'uid': friendUid,
      'name': friendName,
      'username': friendUsername,
      'avatarUrl': friendAvatar,
      'addedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  /// Stream daftar teman yang tersimpan di Firestore.
  Stream<QuerySnapshot>? watchFriends() {
    final uid = _auth.currentUser?.uid;
    if (uid == null) return null;
    return _firestore
        .collection('users')
        .doc(uid)
        .collection('friends')
        .orderBy('addedAt', descending: true)
        .snapshots();
  }
}