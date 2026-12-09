import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/app_notification.dart';

/// Unified notification store that merges Firestore `users/{uid}/notifications`
/// with locally cached FCM messages so notifications appear in the Home bell
/// even before backend/rules updates or when received in the foreground.
class NotificationService {
  NotificationService._();
  static final NotificationService instance = NotificationService._();

  static const int _maxCachedNotifications = 50;

  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FirebaseAuth _auth = FirebaseAuth.instance;
  final StreamController<void> _localUpdates =
      StreamController<void>.broadcast();

  String _cacheKey(String uid) => 'notifications_cache_$uid';

  /// Records an incoming FCM [RemoteMessage] into the local notification cache
  /// for the current (or specified) user.
  Future<void> recordFromRemoteMessage(
    RemoteMessage message, {
    String? uid,
  }) async {
    final targetUid = uid ?? _auth.currentUser?.uid;
    if (targetUid == null || targetUid.isEmpty) return;

    final data = message.data;
    final type = data['type']?.toString() ?? 'general';
    final title =
        message.notification?.title ?? data['title']?.toString() ?? 'Koboted';
    final body = message.notification?.body ?? data['body']?.toString() ?? '';

    if (title.isEmpty && body.isEmpty) return;

    final notificationId = message.messageId?.isNotEmpty == true
        ? message.messageId!
        : 'local_${DateTime.now().millisecondsSinceEpoch}';

    final notification = AppNotification(
      id: notificationId,
      type: type,
      title: title,
      body: body,
      createdAt: message.sentTime ?? DateTime.now(),
      groupId: data['groupId']?.toString(),
      roomId: data['roomId']?.toString(),
      roomName: data['roomName']?.toString(),
      senderId: data['senderId']?.toString(),
      senderName: data['senderName']?.toString(),
      read: false,
      isLocalOnly: true,
    );

    final existing = await _loadLocalCache(targetUid);
    if (existing.any((n) => n.id == notification.id)) return;

    final updated = [notification, ...existing];
    if (updated.length > _maxCachedNotifications) {
      updated.removeRange(_maxCachedNotifications, updated.length);
    }
    await _saveLocalCache(targetUid, updated);
  }

  /// Watches all notifications for [uid], sorted newest-first.
  Stream<List<AppNotification>> watchNotifications(String uid) {
    if (uid.isEmpty) return Stream.value(const []);

    late StreamController<List<AppNotification>> controller;
    StreamSubscription<List<AppNotification>>? remoteSub;
    StreamSubscription<void>? localSub;

    var latestRemote = <AppNotification>[];
    var latestLocal = <AppNotification>[];

    void emitMerged() {
      if (controller.isClosed) return;
      controller.add(_mergeNotifications(latestRemote, latestLocal));
    }

    Future<void> refreshLocal() async {
      latestLocal = await _loadLocalCache(uid);
      emitMerged();
    }

    controller = StreamController<List<AppNotification>>(
      onListen: () {
        unawaited(refreshLocal());

        localSub = _localUpdates.stream.listen((_) {
          unawaited(refreshLocal());
        });

        remoteSub = _firestore
            .collection('users')
            .doc(uid)
            .collection('notifications')
            .orderBy('createdAt', descending: true)
            .limit(_maxCachedNotifications)
            .snapshots()
            .map(
              (snap) => snap.docs
                  .map(AppNotification.fromFirestore)
                  .toList(growable: false),
            )
            .handleError((Object error) {
              if (kDebugMode) {
                debugPrint('[Notifications] Firestore stream error: $error');
              }
            })
            .listen((remote) {
              latestRemote = remote;
              emitMerged();
            });
      },
      onCancel: () async {
        await remoteSub?.cancel();
        await localSub?.cancel();
      },
    );

    return controller.stream;
  }

  /// Marks a single notification as read.
  Future<void> markAsRead(String uid, AppNotification notification) async {
    if (uid.isEmpty || notification.read) return;

    if (!notification.isLocalOnly) {
      try {
        await _firestore
            .collection('users')
            .doc(uid)
            .collection('notifications')
            .doc(notification.id)
            .update({'read': true});
      } catch (e) {
        if (kDebugMode) {
          debugPrint('[Notifications] Failed to mark remote read: $e');
        }
      }
    }

    final local = await _loadLocalCache(uid);
    var changed = false;
    final updated = local.map((n) {
      if (n.id == notification.id || _isSameEvent(n, notification)) {
        changed = true;
        return n.copyWith(read: true);
      }
      return n;
    }).toList();
    if (changed) {
      await _saveLocalCache(uid, updated);
    }
  }

  /// Marks all unread notifications as read.
  Future<void> markAllAsRead(
    String uid,
    List<AppNotification> notifications,
  ) async {
    if (uid.isEmpty) return;

    final remoteUnread =
        notifications.where((n) => !n.read && !n.isLocalOnly).toList();
    if (remoteUnread.isNotEmpty) {
      try {
        final batch = _firestore.batch();
        for (final n in remoteUnread) {
          final ref = _firestore
              .collection('users')
              .doc(uid)
              .collection('notifications')
              .doc(n.id);
          batch.update(ref, {'read': true});
        }
        await batch.commit();
      } catch (e) {
        if (kDebugMode) {
          debugPrint('[Notifications] Failed to mark all remote read: $e');
        }
      }
    }

    final local = await _loadLocalCache(uid);
    if (local.any((n) => !n.read)) {
      await _saveLocalCache(
        uid,
        local.map((n) => n.copyWith(read: true)).toList(),
      );
    }
  }

  /// Clears all notifications for [uid] from both Firestore and local cache.
  Future<void> clearAll(
    String uid,
    List<AppNotification> notifications,
  ) async {
    if (uid.isEmpty) return;

    final remote = notifications.where((n) => !n.isLocalOnly).toList();
    if (remote.isNotEmpty) {
      try {
        final batch = _firestore.batch();
        for (final n in remote) {
          final ref = _firestore
              .collection('users')
              .doc(uid)
              .collection('notifications')
              .doc(n.id);
          batch.delete(ref);
        }
        await batch.commit();
      } catch (e) {
        if (kDebugMode) {
          debugPrint('[Notifications] Failed to clear remote notifications: $e');
        }
      }
    }

    await _saveLocalCache(uid, const []);
  }

  List<AppNotification> _mergeNotifications(
    List<AppNotification> remote,
    List<AppNotification> local,
  ) {
    final merged = <AppNotification>[...remote];
    for (final item in local) {
      final hasMatch = remote.any(
        (r) => r.id == item.id || _isSameEvent(r, item),
      );
      if (!hasMatch) {
        merged.add(item);
      }
    }
    merged.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return merged;
  }

  bool _isSameEvent(AppNotification a, AppNotification b) {
    if (a.type != b.type) return false;
    if (a.groupId != b.groupId || a.roomId != b.roomId) return false;
    if (a.senderName != b.senderName) return false;
    return a.createdAt.difference(b.createdAt).abs() <=
        const Duration(seconds: 90);
  }

  Future<List<AppNotification>> _loadLocalCache(String uid) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_cacheKey(uid));
      if (raw == null || raw.isEmpty) return const [];
      final decoded = jsonDecode(raw) as List<dynamic>;
      return decoded
          .whereType<Map<String, dynamic>>()
          .map(AppNotification.fromJson)
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<void> _saveLocalCache(
    String uid,
    List<AppNotification> items,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _cacheKey(uid),
      jsonEncode(items.map((e) => e.toJson()).toList()),
    );
    if (!_localUpdates.isClosed) {
      _localUpdates.add(null);
    }
  }
}
