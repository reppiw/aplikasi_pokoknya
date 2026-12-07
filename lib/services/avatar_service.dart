import 'dart:convert';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:image_picker/image_picker.dart';

class AvatarService {
  AvatarService._();

  static final AvatarService instance = AvatarService._();

  final ImagePicker _picker = ImagePicker();
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FirebaseAuth _auth = FirebaseAuth.instance;

  /// Memilih gambar dari galeri, mengompresi, dan mengembalikan string data URL
  /// (`data:image/jpeg;base64,...`) atau `null` jika batal. Tidak memerlukan login.
  Future<String?> pickAvatarDataUri() async {
    final picked = await _picker.pickImage(
      source: ImageSource.gallery,
      imageQuality: 85,
    );
    if (picked == null) return null;

    final rawBytes = await picked.readAsBytes();
    final Uint8List compressedBytes =
        await FlutterImageCompress.compressWithList(
      rawBytes,
      minWidth: 320,
      minHeight: 320,
      quality: 75,
      format: CompressFormat.jpeg,
    );

    final base64String = base64Encode(compressedBytes);
    return 'data:image/jpeg;base64,$base64String';
  }

  /// Memilih gambar dari galeri, mengompresi, dan menyimpannya ke Firestore (`users/{uid}`).
  /// Mengembalikan string data URL (`data:image/jpeg;base64,...`) atau `null` jika batal.
  Future<String?> pickAndSaveAvatar() async {
    final uid = _auth.currentUser?.uid;
    if (uid == null) {
      throw Exception('Kamu harus login terlebih dahulu.');
    }

    final avatarDataUri = await pickAvatarDataUri();
    if (avatarDataUri == null) return null;

    await _firestore.collection('users').doc(uid).set({
      'photoUrl': avatarDataUri,
      'avatarUrl': avatarDataUri,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));

    return avatarDataUri;
  }
}