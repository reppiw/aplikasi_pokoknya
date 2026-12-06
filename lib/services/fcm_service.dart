import 'dart:async';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

/// Manages FCM token lifecycle and foreground message stream.
class FcmService {
  FcmService._();
  static final FcmService instance = FcmService._();

  final FirebaseMessaging _messaging = FirebaseMessaging.instance;
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FirebaseAuth _auth = FirebaseAuth.instance;

  bool _initialized = false;
  StreamSubscription<User?>? _authSubscription;
  StreamSubscription<String>? _tokenRefreshSubscription;
  StreamSubscription<RemoteMessage>? _foregroundMessageSubscription;

  /// Stream of FCM messages received while the app is in the foreground.
  Stream<RemoteMessage> get onForegroundMessage => FirebaseMessaging.onMessage;

  /// Initialize FCM: request permission, retrieve token, listen for refreshes
  /// and auth state changes so tokens are saved even if login happens later.
  Future<void> initialize() async {
    if (_initialized) return;

    // Request notification permissions (required on iOS, polite on Android 13+)
    final settings = await _messaging.requestPermission(
      alert: true,
      badge: true,
      sound: true,
    );

    if (settings.authorizationStatus == AuthorizationStatus.authorized) {
      if (kDebugMode) {
        debugPrint('[FCM] Notification permission granted.');
      }
    } else {
      if (kDebugMode) {
        debugPrint('[FCM] Notification permission denied.');
      }
      return;
    }

    _initialized = true;

    // Retrieve and store the FCM token if already signed in
    await _retrieveAndStoreToken();

    // Re-sync FCM token whenever a user signs in (handles startup-before-login)
    _authSubscription = _auth.authStateChanges().listen((user) {
      if (user != null) {
        _retrieveAndStoreToken();
      }
    });

    // Listen for token refreshes (rare but possible)
    _tokenRefreshSubscription = _messaging.onTokenRefresh.listen((newToken) {
      _storeTokenForCurrentUser(newToken);
    });

    // Listen for foreground messages so they can be handled in-app
    _foregroundMessageSubscription = FirebaseMessaging.onMessage.listen((message) {
      if (kDebugMode) {
        debugPrint(
          '[FCM] Foreground message: ${message.notification?.title} — '
          '${message.notification?.body}',
        );
      }
    });
  }

  /// Cancel active listeners (useful for cleanup or testing).
  Future<void> dispose() async {
    await _authSubscription?.cancel();
    await _tokenRefreshSubscription?.cancel();
    await _foregroundMessageSubscription?.cancel();
    _authSubscription = null;
    _tokenRefreshSubscription = null;
    _foregroundMessageSubscription = null;
    _initialized = false;
  }

  Future<void> _retrieveAndStoreToken() async {
    try {
      final token = await _messaging.getToken();
      if (token != null) {
        await _storeTokenForCurrentUser(token);
        if (kDebugMode) {
          debugPrint('[FCM] Token retrieved: ${token.substring(0, 20)}...');
        }
      }
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[FCM] Failed to retrieve token: $e');
      }
    }
  }

  Future<void> _storeTokenForCurrentUser(String token) async {
    final uid = _auth.currentUser?.uid;
    if (uid == null) return;

    try {
      await _firestore.collection('users').doc(uid).set(
        {'fcmToken': token, 'fcmTokenUpdatedAt': FieldValue.serverTimestamp()},
        SetOptions(merge: true),
      );
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[FCM] Failed to store token: $e');
      }
    }
  }
}
