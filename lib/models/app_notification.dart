import 'package:cloud_firestore/cloud_firestore.dart';

/// Represents an in-app notification shown in the Home notification sheet.
class AppNotification {
  const AppNotification({
    required this.id,
    required this.type,
    required this.title,
    required this.body,
    required this.createdAt,
    this.groupId,
    this.roomId,
    this.roomName,
    this.senderId,
    this.senderName,
    this.read = false,
    this.isLocalOnly = false,
  });

  final String id;
  final String type;
  final String title;
  final String body;
  final DateTime createdAt;
  final String? groupId;
  final String? roomId;
  final String? roomName;
  final String? senderId;
  final String? senderName;
  final bool read;
  final bool isLocalOnly;

  AppNotification copyWith({
    bool? read,
    bool? isLocalOnly,
  }) {
    return AppNotification(
      id: id,
      type: type,
      title: title,
      body: body,
      createdAt: createdAt,
      groupId: groupId,
      roomId: roomId,
      roomName: roomName,
      senderId: senderId,
      senderName: senderName,
      read: read ?? this.read,
      isLocalOnly: isLocalOnly ?? this.isLocalOnly,
    );
  }

  factory AppNotification.fromFirestore(
    DocumentSnapshot<Map<String, dynamic>> doc,
  ) {
    final data = doc.data() ?? const <String, dynamic>{};
    final ts = data['createdAt'];
    final createdAt = ts is Timestamp
        ? ts.toDate()
        : (ts is String ? DateTime.tryParse(ts) : null) ?? DateTime.now();

    return AppNotification(
      id: doc.id,
      type: data['type'] as String? ?? 'general',
      title: data['title'] as String? ?? 'Koboted',
      body: data['body'] as String? ?? '',
      createdAt: createdAt,
      groupId: data['groupId'] as String?,
      roomId: data['roomId'] as String?,
      roomName: data['roomName'] as String?,
      senderId: data['senderId'] as String?,
      senderName: data['senderName'] as String?,
      read: data['read'] as bool? ?? false,
      isLocalOnly: false,
    );
  }

  factory AppNotification.fromJson(Map<String, dynamic> json) {
    return AppNotification(
      id: json['id'] as String? ?? '',
      type: json['type'] as String? ?? 'general',
      title: json['title'] as String? ?? 'Koboted',
      body: json['body'] as String? ?? '',
      createdAt: DateTime.tryParse(json['createdAt'] as String? ?? '') ??
          DateTime.now(),
      groupId: json['groupId'] as String?,
      roomId: json['roomId'] as String?,
      roomName: json['roomName'] as String?,
      senderId: json['senderId'] as String?,
      senderName: json['senderName'] as String?,
      read: json['read'] as bool? ?? false,
      isLocalOnly: json['isLocalOnly'] as bool? ?? true,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'type': type,
      'title': title,
      'body': body,
      'createdAt': createdAt.toIso8601String(),
      if (groupId != null) 'groupId': groupId,
      if (roomId != null) 'roomId': roomId,
      if (roomName != null) 'roomName': roomName,
      if (senderId != null) 'senderId': senderId,
      if (senderName != null) 'senderName': senderName,
      'read': read,
      'isLocalOnly': isLocalOnly,
    };
  }
}
