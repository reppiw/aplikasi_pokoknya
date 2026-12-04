import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'fcm_service.dart';
import 'room_presence_service.dart';

const String _kFcmProjectId = 'koboted-app';
const Duration _kCooldown = Duration(minutes: 10);

class PingResult {
  const PingResult({required this.success, required this.message, this.sentCount = 0});
  final bool success;
  final String message;
  final int sentCount;
}

/// Handles sending push notifications to all users present in a room.
class RoomPingService {
  RoomPingService._();
  static final RoomPingService instance = RoomPingService._();

  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FirebaseAuth _auth = FirebaseAuth.instance;

  String _cooldownKey(String groupId, String roomId) =>
      'ping_cooldown_${groupId}_$roomId';

  /// Returns the remaining cooldown duration for the current user on this room.
  /// Returns [Duration.zero] if the user can ping right now.
  Future<Duration> remainingCooldown({
    required String groupId,
    required String roomId,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final lastPingMs = prefs.getInt(_cooldownKey(groupId, roomId));
    if (lastPingMs == null) return Duration.zero;

    final lastPing = DateTime.fromMillisecondsSinceEpoch(lastPingMs);
    final elapsed = DateTime.now().difference(lastPing);
    if (elapsed >= _kCooldown) return Duration.zero;

    return _kCooldown - elapsed;
  }

  /// Sends a ping notification to all users currently in [roomId].
  /// Returns a [PingResult] describing success or failure.
  Future<PingResult> pingRoom({
    required String groupId,
    required String roomId,
    required String roomName,
  }) async {
    final uid = _auth.currentUser?.uid;
    if (uid == null) {
      return const PingResult(success: false, message: 'You must be logged in to ping.');
    }

    // 1. Check cooldown
    final remaining = await remainingCooldown(groupId: groupId, roomId: roomId);
    if (remaining > Duration.zero) {
      final m = remaining.inMinutes;
      final s = remaining.inSeconds % 60;
      return PingResult(
        success: false,
        message: 'Cooldown: ${m}m ${s}s remaining.',
      );
    }

    // 2. Get sender's display name
    String senderName = 'Someone';
    try {
      final userDoc = await _firestore.collection('users').doc(uid).get();
      final data = userDoc.data();
      if (data != null) {
        final username = data['username'] as String? ?? '';
        final name = data['name'] as String? ?? '';
        senderName = username.isNotEmpty ? '@$username' : (name.isNotEmpty ? name : 'Someone');
      }
    } catch (_) {}

    // 3. Find who's in the room
    final userIds = await RoomPresenceService.instance.getUsersInRoom(
      groupId: groupId,
      roomId: roomId,
    );

    // Exclude the sender from their own ping
    final targetIds = userIds.where((id) => id != uid).toList();

    if (targetIds.isEmpty) {
      return const PingResult(success: false, message: 'No one else is in this room right now.');
    }

    // 4. Fetch FCM tokens for target users
    final tokens = <String>[];
    try {
      // Firestore whereIn supports up to 30 items; chunk if needed
      final chunks = <List<String>>[];
      for (var i = 0; i < targetIds.length; i += 30) {
        chunks.add(targetIds.sublist(i, i + 30 > targetIds.length ? targetIds.length : i + 30));
      }

      for (final chunk in chunks) {
        final snap = await _firestore
            .collection('users')
            .where(FieldPath.documentId, whereIn: chunk)
            .get();

        for (final doc in snap.docs) {
          final token = doc.data()['fcmToken'] as String?;
          if (token != null && token.isNotEmpty) {
            tokens.add(token);
          }
        }
      }
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[Ping] Failed to fetch FCM tokens: $e');
      }
      return PingResult(success: false, message: 'Failed to fetch notification tokens: $e');
    }

    if (tokens.isEmpty) {
      // Save cooldown anyway so users can't spam queries
      await _saveCooldown(groupId, roomId);
      return const PingResult(
        success: false,
        message: 'No reachable devices found — users may not have notifications enabled.',
      );
    }

    // 5. Get OAuth2 token and send notifications
    String oauthToken;
    try {
      oauthToken = await FcmService.instance.getOAuthAccessToken();
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[Ping] Failed to get OAuth token: $e');
      }
      return PingResult(
        success: false,
        message: 'Notification service unavailable. Is the service account configured?',
      );
    }

    final title = 'Koboted — $roomName';
    final body = '$senderName is calling everyone to $roomName!';

    int successCount = 0;
    int failCount = 0;

    for (final token in tokens) {
      try {
        final response = await http.post(
          Uri.parse(
            'https://fcm.googleapis.com/v1/projects/$_kFcmProjectId/messages:send',
          ),
          headers: {
            'Authorization': 'Bearer $oauthToken',
            'Content-Type': 'application/json',
          },
          body: json.encode({
            'message': {
              'token': token,
              'notification': {
                'title': title,
                'body': body,
              },
              'android': {
                'priority': 'HIGH',
                'notification': {
                  'channel_id': 'room_ping',
                  'click_action': 'FLUTTER_NOTIFICATION_CLICK',
                },
              },
              'data': {
                'type': 'room_ping',
                'groupId': groupId,
                'roomId': roomId,
                'roomName': roomName,
                'senderName': senderName,
              },
            },
          }),
        );

        if (response.statusCode == 200) {
          successCount++;
        } else {
          failCount++;
          if (kDebugMode) {
            debugPrint('[Ping] FCM error for token: ${response.statusCode} ${response.body}');
          }
        }
      } catch (e) {
        failCount++;
        if (kDebugMode) {
          debugPrint('[Ping] HTTP error: $e');
        }
      }
    }

    // 6. Save cooldown timestamp
    await _saveCooldown(groupId, roomId);

    // 7. Log the ping to Firestore for analytics / rate-limiting auditing
    try {
      await _firestore.collection('room_pings').add({
        'groupId': groupId,
        'roomId': roomId,
        'roomName': roomName,
        'senderId': uid,
        'senderName': senderName,
        'sentCount': successCount,
        'timestamp': FieldValue.serverTimestamp(),
      });
    } catch (_) {}

    if (failCount == 0) {
      return PingResult(
        success: true,
        message: 'Pinged $successCount ${successCount == 1 ? 'person' : 'people'}!',
        sentCount: successCount,
      );
    } else if (successCount > 0) {
      return PingResult(
        success: true,
        message: 'Pinged $successCount ${successCount == 1 ? 'person' : 'people'} ($failCount failed).',
        sentCount: successCount,
      );
    } else {
      return PingResult(
        success: false,
        message: 'Failed to deliver all notifications.',
      );
    }
  }

  Future<void> _saveCooldown(String groupId, String roomId) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(
      _cooldownKey(groupId, roomId),
      DateTime.now().millisecondsSinceEpoch,
    );
  }
}
