import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

/// Tracks which room a user is currently in by writing to Firestore.
/// Keeps a heartbeat to show "last seen" for offline detection.
class RoomPresenceService {
  RoomPresenceService._();
  static final RoomPresenceService instance = RoomPresenceService._();

  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FirebaseAuth _auth = FirebaseAuth.instance;

  Timer? _heartbeatTimer;
  String? _currentGroupId;
  String? _currentRoomId;

  /// Mark the current user as "in room X" for group Y.
  Future<void> joinRoom({required String groupId, required String roomId}) async {
    final uid = _auth.currentUser?.uid;
    if (uid == null) return;

    _currentGroupId = groupId;
    _currentRoomId = roomId;

    await _writePresence(groupId, uid, roomId);

    // Start a 30-second heartbeat to keep lastSeen fresh
    _heartbeatTimer?.cancel();
    _heartbeatTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (_currentGroupId != null && _currentRoomId != null) {
        _writePresence(_currentGroupId!, uid, _currentRoomId!);
      }
    });

    if (kDebugMode) {
      debugPrint('[Presence] Joined room $roomId in group $groupId');
    }
  }

  /// Mark the current user as no longer in any room (clears presence).
  Future<void> leaveRoom() async {
    final uid = _auth.currentUser?.uid;
    if (uid == null || _currentGroupId == null) return;

    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;

    try {
      await _firestore
          .collection('groups')
          .doc(_currentGroupId!)
          .collection('roomPresence')
          .doc(uid)
          .delete();

      if (kDebugMode) {
        debugPrint('[Presence] Left room in group $_currentGroupId');
      }
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[Presence] Failed to leave room: $e');
      }
    } finally {
      _currentGroupId = null;
      _currentRoomId = null;
    }
  }

  Future<void> _writePresence(String groupId, String uid, String roomId) async {
    try {
      await _firestore
          .collection('groups')
          .doc(groupId)
          .collection('roomPresence')
          .doc(uid)
          .set({
        'userId': uid,
        'roomId': roomId,
        'lastSeen': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[Presence] Failed to write: $e');
      }
    }
  }

  /// Query all users currently in the given room (last seen < 5 minutes ago).
  Future<List<String>> getUsersInRoom({required String groupId, required String roomId}) async {
    try {
      final fiveMinutesAgo = DateTime.now().subtract(const Duration(minutes: 5));

      final snapshot = await _firestore
          .collection('groups')
          .doc(groupId)
          .collection('roomPresence')
          .where('roomId', isEqualTo: roomId)
          .where('lastSeen', isGreaterThan: Timestamp.fromDate(fiveMinutesAgo))
          .get();

      return snapshot.docs.map((doc) => doc.id).toList();
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[Presence] Failed to query users in room: $e');
      }
      return [];
    }
  }
}
