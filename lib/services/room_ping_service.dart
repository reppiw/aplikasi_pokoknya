import 'dart:convert';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

const String _kBackendUrl = String.fromEnvironment('BACKEND_URL');
const Duration _kCooldown = Duration(minutes: 10);

class PingResult {
  const PingResult({required this.success, required this.message, this.sentCount = 0});
  final bool success;
  final String message;
  final int sentCount;
}

/// Handles sending push notifications to all users present in a room
/// via the authenticated backend endpoint.
class RoomPingService {
  RoomPingService._();
  static final RoomPingService instance = RoomPingService._();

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
    final user = _auth.currentUser;
    if (user == null) {
      return const PingResult(success: false, message: 'You must be logged in to ping.');
    }

    if (_kBackendUrl.isEmpty) {
      return const PingResult(
        success: false,
        message: 'Backend URL is not configured (--dart-define=BACKEND_URL).',
      );
    }

    // 1. Check local cooldown for immediate UX feedback
    final remaining = await remainingCooldown(groupId: groupId, roomId: roomId);
    if (remaining > Duration.zero) {
      final m = remaining.inMinutes;
      final s = remaining.inSeconds % 60;
      return PingResult(
        success: false,
        message: 'Cooldown: ${m}m ${s}s remaining.',
      );
    }

    // 2. Call backend /ping-room with Firebase ID token
    try {
      final idToken = await user.getIdToken();
      if (idToken == null) {
        return const PingResult(success: false, message: 'Failed to authenticate session.');
      }

      final baseUrl = _kBackendUrl.endsWith('/')
          ? _kBackendUrl.substring(0, _kBackendUrl.length - 1)
          : _kBackendUrl;

      final response = await http.post(
        Uri.parse('$baseUrl/ping-room'),
        headers: {
          'Authorization': 'Bearer $idToken',
          'Content-Type': 'application/json',
        },
        body: json.encode({
          'groupId': groupId,
          'roomId': roomId,
          'roomName': roomName,
        }),
      );

      final data = json.decode(response.body) as Map<String, dynamic>;
      final success = data['success'] as bool? ?? (response.statusCode == 200);
      final message = data['message'] as String? ??
          data['error'] as String? ??
          'Unexpected response from server (${response.statusCode}).';
      final sentCount = (data['sentCount'] as num?)?.toInt() ?? 0;

      if (success) {
        await _saveCooldown(groupId, roomId);
      }

      return PingResult(success: success, message: message, sentCount: sentCount);
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[Ping] Backend request failed: $e');
      }
      return PingResult(success: false, message: 'Failed to send ping: $e');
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
