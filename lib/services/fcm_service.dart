import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import 'notification_service.dart';

/// Manages FCM token lifecycle, foreground local push notifications, and
/// syncing incoming pushes into [NotificationService].
class FcmService {
  FcmService._();
  static final FcmService instance = FcmService._();

  static const String _roomPingChannelId = 'room_ping';
  static const String _roomPingChannelName = 'Room Pings';
  static const String _roomPingChannelDesc =
      'Push notifications when someone pings everyone in a room';

  static const AndroidNotificationChannel _roomPingChannel =
      AndroidNotificationChannel(
    _roomPingChannelId,
    _roomPingChannelName,
    description: _roomPingChannelDesc,
    importance: Importance.max,
    playSound: true,
    enableVibration: true,
  );

  final FirebaseMessaging _messaging = FirebaseMessaging.instance;
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FirebaseAuth _auth = FirebaseAuth.instance;
  final FlutterLocalNotificationsPlugin _localNotifications =
      FlutterLocalNotificationsPlugin();

  bool _initialized = false;
  bool _localNotificationsReady = false;
  StreamSubscription<User?>? _authSubscription;
  StreamSubscription<String>? _tokenRefreshSubscription;
  StreamSubscription<RemoteMessage>? _foregroundMessageSubscription;
  StreamSubscription<RemoteMessage>? _openedAppSubscription;

  /// Stream of FCM messages received while the app is in the foreground.
  Stream<RemoteMessage> get onForegroundMessage => FirebaseMessaging.onMessage;

  /// Initialize FCM: request permission, configure foreground push display,
  /// retrieve token, and listen for refreshes/messages.
  Future<void> initialize() async {
    if (_initialized) return;

    await _initLocalNotifications();

    // Request notification permissions (required on iOS, polite on Android 13+)
    final settings = await _messaging.requestPermission(
      alert: true,
      badge: true,
      sound: true,
    );

    if (settings.authorizationStatus == AuthorizationStatus.authorized ||
        settings.authorizationStatus == AuthorizationStatus.provisional) {
      if (kDebugMode) {
        debugPrint('[FCM] Notification permission granted.');
      }
    } else {
      if (kDebugMode) {
        debugPrint('[FCM] Notification permission denied.');
      }
      return;
    }

    // Allow iOS/macOS to show system notification banners even in foreground.
    await _messaging.setForegroundNotificationPresentationOptions(
      alert: true,
      badge: true,
      sound: true,
    );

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

    // Listen for foreground messages: show an actual push notification banner
    // AND record the notification in the Home notification center.
    _foregroundMessageSubscription =
        FirebaseMessaging.onMessage.listen((message) async {
      if (kDebugMode) {
        debugPrint(
          '[FCM] Foreground message: ${message.notification?.title} — '
          '${message.notification?.body}',
        );
      }
      await NotificationService.instance.recordFromRemoteMessage(message);
      await _showForegroundPushNotification(message);
    });

    // Record notifications that launched or resumed the app from background.
    _openedAppSubscription =
        FirebaseMessaging.onMessageOpenedApp.listen((message) async {
      await NotificationService.instance.recordFromRemoteMessage(message);
    });

    final initialMessage = await _messaging.getInitialMessage();
    if (initialMessage != null) {
      await NotificationService.instance
          .recordFromRemoteMessage(initialMessage);
    }
  }

  Future<void> _initLocalNotifications() async {
    if (_localNotificationsReady || kIsWeb) return;
    try {
      const androidSettings =
          AndroidInitializationSettings('@mipmap/ic_launcher');
      const darwinSettings = DarwinInitializationSettings(
        requestAlertPermission: false,
        requestBadgePermission: false,
        requestSoundPermission: false,
      );
      const initSettings = InitializationSettings(
        android: androidSettings,
        iOS: darwinSettings,
        macOS: darwinSettings,
      );

      await _localNotifications.initialize(settings: initSettings);

      final androidPlugin =
          _localNotifications.resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>();
      await androidPlugin?.createNotificationChannel(_roomPingChannel);

      _localNotificationsReady = true;
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[FCM] Failed to initialize local notifications: $e');
      }
    }
  }

  Future<void> _showForegroundPushNotification(RemoteMessage message) async {
    if (!_localNotificationsReady || kIsWeb) return;

    final title = message.notification?.title ??
        message.data['title']?.toString() ??
        'Koboted';
    final body =
        message.notification?.body ?? message.data['body']?.toString() ?? '';

    if (title.isEmpty && body.isEmpty) return;

    // On iOS/macOS, setForegroundNotificationPresentationOptions already shows
    // the notification banner when `message.notification` is present.
    // On Android, FCM suppresses foreground notifications, so we always show
    // a high-priority local notification on Android (and data-only messages).
    final isApple = !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.iOS ||
            defaultTargetPlatform == TargetPlatform.macOS);
    if (isApple && message.notification != null) return;

    final notificationId =
        message.messageId?.hashCode ?? DateTime.now().millisecondsSinceEpoch;

    const androidDetails = AndroidNotificationDetails(
      _roomPingChannelId,
      _roomPingChannelName,
      channelDescription: _roomPingChannelDesc,
      importance: Importance.max,
      priority: Priority.high,
      playSound: true,
      enableVibration: true,
    );
    const darwinDetails = DarwinNotificationDetails(
      presentAlert: true,
      presentBadge: true,
      presentSound: true,
    );
    const details = NotificationDetails(
      android: androidDetails,
      iOS: darwinDetails,
      macOS: darwinDetails,
    );

    try {
      await _localNotifications.show(
        id: notificationId & 0x7fffffff,
        title: title,
        body: body,
        notificationDetails: details,
      );
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[FCM] Failed to show foreground notification: $e');
      }
    }
  }

  /// Cancel active listeners (useful for cleanup or testing).
  Future<void> dispose() async {
    await _authSubscription?.cancel();
    await _tokenRefreshSubscription?.cancel();
    await _foregroundMessageSubscription?.cancel();
    await _openedAppSubscription?.cancel();
    _authSubscription = null;
    _tokenRefreshSubscription = null;
    _foregroundMessageSubscription = null;
    _openedAppSubscription = null;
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
