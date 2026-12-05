import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/avatar_state.dart';
import '../models/group.dart';
import '../models/room.dart';
import '../models/user.dart';

class DatabaseService {
  DatabaseService({FirebaseFirestore? firestore})
    : _firestore = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _firestore;

  // ── Avatars ──────────────────────────────────────────────────────────────────

  CollectionReference<Map<String, dynamic>> _avatarCollection(String groupId) {
    if (groupId.trim().isEmpty) {
      throw ArgumentError.value(groupId, 'groupId', 'Tidak boleh kosong.');
    }
    return _firestore.collection('groups').doc(groupId).collection('avatars');
  }

  Future<List<AvatarState>> fetchGroupAvatarStates(String groupId) async {
    final snapshot = await _avatarCollection(groupId).get();
    return snapshot.docs.map((doc) => AvatarState.fromMap(doc.data())).toList();
  }

  Stream<List<AvatarState>> watchGroupAvatarStates(String groupId) {
    return _avatarCollection(groupId).snapshots().map(
      (snapshot) =>
          snapshot.docs.map((doc) => AvatarState.fromMap(doc.data())).toList(),
    );
  }

  Future<void> saveAvatarState(String groupId, AvatarState state) async {
    await _avatarCollection(groupId)
        .doc(state.userId)
        .set(state.toMap(), SetOptions(merge: true));
  }

  // ── Groups ───────────────────────────────────────────────────────────────────

  CollectionReference<Map<String, dynamic>> _groupsCollection() =>
      _firestore.collection('groups');

  String _generateJoinCode() {
    const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    final rand = Random();
    return List.generate(6, (_) => chars[rand.nextInt(chars.length)]).join();
  }

  /// Create a new group in Firestore.
  Future<Group> createGroup({
    required String name,
    String description = '',
    required String creatorId,
    bool isPrivate = false,
  }) async {
    final docRef = _groupsCollection().doc();
    final joinCode = _generateJoinCode();

    final group = Group(
      id: docRef.id,
      name: name.trim(),
      description: description.trim(),
      joinCode: joinCode,
      ownerId: creatorId,
      adminIds: [creatorId],
      memberIds: [creatorId],
      pendingMemberIds: const [],
      isPrivate: isPrivate,
      createdAt: DateTime.now(),
    );

    await docRef.set(group.toMap());
    return group;
  }

  /// Stream groups where [userId] is an active member.
  Stream<List<Group>> watchUserGroups(String userId) {
    return _groupsCollection()
        .where('memberIds', arrayContains: userId)
        .snapshots()
        .map(
          (snapshot) => snapshot.docs
              .map((doc) => Group.fromFirestore(doc.id, doc.data()))
              .toList(),
        );
  }

  /// Stream all public (open) groups for discovery.
  Stream<List<Group>> watchPublicGroups() {
    return _groupsCollection()
        .where('isPrivate', isEqualTo: false)
        .snapshots()
        .map(
          (snapshot) => snapshot.docs
              .map((doc) => Group.fromFirestore(doc.id, doc.data()))
              .toList(),
        );
  }

  /// Watch a single group document for real-time updates.
  Stream<Group?> watchGroup(String groupId) {
    return _groupsCollection().doc(groupId).snapshots().map((doc) {
      if (!doc.exists || doc.data() == null) return null;
      return Group.fromFirestore(doc.id, doc.data()!);
    });
  }

  /// Fetch a single group by ID once.
  Future<Group?> getGroup(String groupId) async {
    final doc = await _groupsCollection().doc(groupId).get();
    if (!doc.exists || doc.data() == null) return null;
    return Group.fromFirestore(doc.id, doc.data()!);
  }

  /// Join a group using its 6-character [code].
  Future<({bool success, String message, Group? group})> joinGroupByCode({
    required String code,
    required String userId,
  }) async {
    final cleanCode = code.trim().toUpperCase();
    final snapshot = await _groupsCollection()
        .where('joinCode', isEqualTo: cleanCode)
        .limit(1)
        .get();

    if (snapshot.docs.isEmpty) {
      return (
        success: false,
        message: 'Grup dengan kode "$cleanCode" tidak ditemukan.',
        group: null,
      );
    }

    final doc = snapshot.docs.first;
    final group = Group.fromFirestore(doc.id, doc.data());

    if (group.isMember(userId)) {
      return (
        success: false,
        message: 'Kamu sudah menjadi anggota grup ini!',
        group: group,
      );
    }

    if (group.isPending(userId)) {
      return (
        success: false,
        message: 'Permintaan bergabung masih menunggu persetujuan admin.',
        group: group,
      );
    }

    if (group.isPrivate) {
      await doc.reference.update({
        'pendingMemberIds': FieldValue.arrayUnion([userId]),
      });
      return (
        success: true,
        message: 'Permintaan bergabung dikirim ke admin grup.',
        group: group.copyWith(
          pendingMemberIds: [...group.pendingMemberIds, userId],
        ),
      );
    } else {
      await doc.reference.update({
        'memberIds': FieldValue.arrayUnion([userId]),
      });
      return (
        success: true,
        message: 'Berhasil bergabung dengan grup ${group.name}!',
        group: group.copyWith(memberIds: [...group.memberIds, userId]),
      );
    }
  }

  /// Join a public group directly by [groupId].
  Future<void> joinPublicGroup({
    required String groupId,
    required String userId,
  }) async {
    await _groupsCollection().doc(groupId).update({
      'memberIds': FieldValue.arrayUnion([userId]),
    });
  }

  /// Delete a group document by [groupId].
  Future<void> deleteGroup(String groupId) async {
    await _groupsCollection().doc(groupId).delete();
  }

  /// Accept a pending user's join request.
  Future<void> acceptMemberRequest({
    required String groupId,
    required String userId,
  }) async {
    await _groupsCollection().doc(groupId).update({
      'pendingMemberIds': FieldValue.arrayRemove([userId]),
      'memberIds': FieldValue.arrayUnion([userId]),
    });
  }

  /// Reject/decline a pending user's join request.
  Future<void> rejectMemberRequest({
    required String groupId,
    required String userId,
  }) async {
    await _groupsCollection().doc(groupId).update({
      'pendingMemberIds': FieldValue.arrayRemove([userId]),
    });
  }

  /// Promote a regular member to Admin.
  Future<void> promoteToAdmin({
    required String groupId,
    required String userId,
  }) async {
    await _groupsCollection().doc(groupId).update({
      'adminIds': FieldValue.arrayUnion([userId]),
    });
  }

  /// Demote an Admin to regular Member.
  Future<void> demoteAdmin({
    required String groupId,
    required String userId,
  }) async {
    await _groupsCollection().doc(groupId).update({
      'adminIds': FieldValue.arrayRemove([userId]),
    });
  }

  /// Update group info and privacy (Public <-> Private).
  Future<void> updateGroupSettings({
    required String groupId,
    String? name,
    String? description,
    bool? isPrivate,
  }) async {
    final Map<String, dynamic> updates = {};
    if (name != null && name.trim().isNotEmpty) {
      updates['name'] = name.trim();
    }
    if (description != null) {
      updates['description'] = description.trim();
    }
    if (isPrivate != null) {
      updates['isPrivate'] = isPrivate;
    }
    if (updates.isNotEmpty) {
      await _groupsCollection().doc(groupId).update(updates);
    }
  }

  /// Remove/kick a member from the group.
  Future<void> removeMember({
    required String groupId,
    required String userId,
  }) async {
    await _groupsCollection().doc(groupId).update({
      'memberIds': FieldValue.arrayRemove([userId]),
      'adminIds': FieldValue.arrayRemove([userId]),
      'pendingMemberIds': FieldValue.arrayRemove([userId]),
    });
  }

  /// Fetch a single user's profile by [userId].
  Future<AppUser?> getUser(String userId) async {
    final cleanId = userId.trim();
    if (cleanId.isEmpty) return null;
    final doc = await _firestore.collection('users').doc(cleanId).get();
    if (!doc.exists || doc.data() == null) return null;
    return AppUser.fromFirestore(doc.id, doc.data()!);
  }

  /// Helper to fetch user profiles for a list of [userIds].
  Future<List<AppUser>> fetchUsers(List<String> userIds) async {
    if (userIds.isEmpty) return [];

    // Firestore whereIn has a limit of 30 items per query
    final List<AppUser> users = [];
    final chunks = <List<String>>[];
    for (var i = 0; i < userIds.length; i += 30) {
      chunks.add(userIds.sublist(i, min(i + 30, userIds.length)));
    }

    for (final chunk in chunks) {
      final snapshot = await _firestore
          .collection('users')
          .where(FieldPath.documentId, whereIn: chunk)
          .get();

      users.addAll(
        snapshot.docs.map((d) => AppUser.fromFirestore(d.id, d.data())),
      );
    }

    return users;
  }

  // ── Friends & Users ─────────────────────────────────────────────────────────

  /// Send a friend request to the owner of [username].
  Future<({bool success, String message, AppUser? user})> addFriendByUsername({
    required String currentUserId,
    required String username,
  }) async {
    final cleanUsername = username.trim().toLowerCase();
    if (cleanUsername.isEmpty) {
      return (
        success: false,
        message: 'Username tidak boleh kosong.',
        user: null,
      );
    }

    final usernameDoc = await _firestore
        .collection('usernames')
        .doc(cleanUsername)
        .get();
    if (!usernameDoc.exists || usernameDoc.data() == null) {
      return (
        success: false,
        message: 'Pengguna "@$cleanUsername" tidak ditemukan.',
        user: null,
      );
    }

    final targetUid = (usernameDoc.data()!['uid'] as String? ?? '').trim();
    if (targetUid.isEmpty) {
      return (
        success: false,
        message: 'Profil pengguna tidak valid.',
        user: null,
      );
    }

    if (targetUid == currentUserId) {
      return (
        success: false,
        message: 'Kamu tidak bisa menambahkan dirimu sendiri.',
        user: null,
      );
    }

    return sendFriendRequestById(
      currentUserId: currentUserId,
      targetUserId: targetUid,
    );
  }

  /// Send a friend request directly by user ID, including Google users without
  /// a registered username.
  Future<({bool success, String message, AppUser? user})>
  sendFriendRequestById({
    required String currentUserId,
    required String targetUserId,
  }) async {
    final targetUid = targetUserId.trim();
    if (targetUid.isEmpty) {
      return (
        success: false,
        message: 'Profil pengguna tidak valid.',
        user: null,
      );
    }
    if (targetUid == currentUserId) {
      return (
        success: false,
        message: 'Kamu tidak bisa menambahkan dirimu sendiri.',
        user: null,
      );
    }

    final targetProfile = await _firestore
        .collection('users')
        .doc(targetUid)
        .get();
    if (!targetProfile.exists || targetProfile.data() == null) {
      return (
        success: false,
        message: 'Profil pengguna tidak ditemukan.',
        user: null,
      );
    }
    final targetUser = AppUser.fromFirestore(targetUid, targetProfile.data()!);

    final requestRef = _friendRequestRef(currentUserId, targetUid);
    final reverseRequestRef = _friendRequestRef(targetUid, currentUserId);
    final currentUserRef = _firestore.collection('users').doc(currentUserId);

    final result = await _firestore.runTransaction((transaction) async {
      final currentUserSnapshot = await transaction.get(currentUserRef);
      final outgoingSnapshot = await transaction.get(requestRef);
      final incomingSnapshot = await transaction.get(reverseRequestRef);
      final existingFriendIds = List<String>.from(
        currentUserSnapshot.data()?['friendIds'] ?? [],
      );

      if (existingFriendIds.contains(targetUid)) {
        return 'Kalian sudah berteman.';
      }
      if (incomingSnapshot.exists &&
          incomingSnapshot.data()?['status'] == 'pending') {
        return 'Pengguna ini sudah mengirim permintaan. Lihat tab REQUESTS.';
      }
      if (outgoingSnapshot.exists &&
          outgoingSnapshot.data()?['status'] == 'pending') {
        return 'Permintaan pertemanan masih menunggu persetujuan.';
      }

      transaction.set(requestRef, {
        'senderId': currentUserId,
        'receiverId': targetUid,
        'status': 'pending',
        'createdAt': FieldValue.serverTimestamp(),
      });
      return null;
    });

    if (result != null) {
      return (success: false, message: result, user: targetUser);
    }

    final displayName = targetUser.displayName.isNotEmpty
        ? targetUser.displayName
        : targetUser.username.isNotEmpty
        ? '@${targetUser.username}'
        : 'pengguna ini';

    return (
      success: true,
      message: 'Permintaan pertemanan dikirim ke $displayName.',
      user: targetUser,
    );
  }

  DocumentReference<Map<String, dynamic>> _friendRequestRef(
    String senderId,
    String receiverId,
  ) {
    return _firestore
        .collection('friend_requests')
        .doc(senderId)
        .collection('outgoing')
        .doc(receiverId);
  }

  /// Watch pending friend requests received by [userId].
  Stream<List<AppUser>> watchIncomingFriendRequests(String userId) {
    return _firestore
        .collectionGroup('outgoing')
        .where('receiverId', isEqualTo: userId)
        .where('status', isEqualTo: 'pending')
        .snapshots()
        .asyncMap(
          (snapshot) => fetchUsers(
            snapshot.docs
                .map((doc) => doc.data()['senderId'] as String)
                .toList(),
          ),
        );
  }

  /// Watch IDs of users with an outgoing pending request from [userId].
  Stream<Set<String>> watchOutgoingFriendRequestIds(String userId) {
    return _firestore
        .collection('friend_requests')
        .doc(userId)
        .collection('outgoing')
        .snapshots()
        .map(
          (snapshot) => snapshot.docs
              .where((doc) => doc.data()['status'] == 'pending')
              .map((doc) => doc.id)
              .toSet(),
        );
  }

  /// Accept a pending friend request and add both users to each other's list.
  Future<void> acceptFriendRequest({
    required String currentUserId,
    required String requesterId,
  }) async {
    final requestRef = _friendRequestRef(requesterId, currentUserId);
    final currentUserRef = _firestore.collection('users').doc(currentUserId);
    final requesterRef = _firestore.collection('users').doc(requesterId);

    await _firestore.runTransaction((transaction) async {
      final requestSnapshot = await transaction.get(requestRef);
      final currentUserSnapshot = await transaction.get(currentUserRef);
      final requesterSnapshot = await transaction.get(requesterRef);

      if (!requestSnapshot.exists ||
          requestSnapshot.data()?['status'] != 'pending') {
        throw StateError('Permintaan pertemanan ini sudah tidak tersedia.');
      }
      if (!currentUserSnapshot.exists || !requesterSnapshot.exists) {
        throw StateError('Profil pengguna tidak ditemukan.');
      }

      final currentFriendIds = List<String>.from(
        currentUserSnapshot.data()?['friendIds'] ?? [],
      );
      final requesterFriendIds = List<String>.from(
        requesterSnapshot.data()?['friendIds'] ?? [],
      );

      transaction.update(requestRef, {'status': 'accepted'});
      if (!currentFriendIds.contains(requesterId)) {
        transaction.set(currentUserRef, {
          'friendIds': FieldValue.arrayUnion([requesterId]),
        }, SetOptions(merge: true));
      }
      if (!requesterFriendIds.contains(currentUserId)) {
        transaction.set(requesterRef, {
          'friendIds': FieldValue.arrayUnion([currentUserId]),
        }, SetOptions(merge: true));
      }
    });
  }

  /// Reject a pending friend request.
  Future<void> rejectFriendRequest({
    required String currentUserId,
    required String requesterId,
  }) async {
    final requestRef = _friendRequestRef(requesterId, currentUserId);

    await _firestore.runTransaction((transaction) async {
      final requestSnapshot = await transaction.get(requestRef);
      if (!requestSnapshot.exists ||
          requestSnapshot.data()?['status'] != 'pending') {
        throw StateError('Permintaan pertemanan ini sudah tidak tersedia.');
      }
      transaction.delete(requestRef);
    });
  }

  /// Remove a friend from both users' friend lists atomically.
  Future<void> removeFriend({
    required String currentUserId,
    required String friendId,
  }) async {
    final batch = _firestore.batch();
    batch.update(_firestore.collection('users').doc(currentUserId), {
      'friendIds': FieldValue.arrayRemove([friendId]),
    });
    batch.update(_firestore.collection('users').doc(friendId), {
      'friendIds': FieldValue.arrayRemove([currentUserId]),
    });
    await batch.commit();
  }

  /// Watch friends of [currentUserId].
  Stream<List<AppUser>> watchFriends(String currentUserId) {
    return _firestore
        .collection('users')
        .doc(currentUserId)
        .snapshots()
        .asyncMap((snap) async {
          if (!snap.exists || snap.data() == null) return <AppUser>[];
          final friendIds = List<String>.from(snap.data()!['friendIds'] ?? []);
          if (friendIds.isEmpty) return <AppUser>[];
          return fetchUsers(friendIds);
        });
  }

  /// Watch all registered users (excluding current user), useful for discovery.
  Stream<List<AppUser>> watchAllUsers({String? excludeUserId}) {
    return _firestore.collection('users').limit(50).snapshots().map((snapshot) {
      return snapshot.docs
          .where((d) => excludeUserId == null || d.id != excludeUserId)
          .map((d) => AppUser.fromFirestore(d.id, d.data()))
          .toList();
    });
  }

  // ── Rooms ────────────────────────────────────────────────────────────────────

  CollectionReference<Map<String, dynamic>> _roomsCollection(String groupId) =>
      _firestore.collection('groups').doc(groupId).collection('rooms');

  /// Watch the live list of rooms for [groupId].
  /// Falls back to an empty list; callers should supply [defaultRooms()] when empty.
  Stream<List<Room>> watchGroupRooms(String groupId) {
    return _roomsCollection(groupId).snapshots().map((snapshot) {
      if (snapshot.docs.isEmpty) return <Room>[];
      return snapshot.docs
          .map((doc) => Room.fromFirestore(doc.id, doc.data()))
          .toList();
    });
  }

  /// Fetch rooms once (non-streaming).
  Future<List<Room>> fetchGroupRooms(String groupId) async {
    final snapshot = await _roomsCollection(groupId).get();
    if (snapshot.docs.isEmpty) return [];
    return snapshot.docs
        .map((doc) => Room.fromFirestore(doc.id, doc.data()))
        .toList();
  }

  /// Save the entire room list for [groupId].
  /// Performs a batched write: adds/updates all provided rooms.
  Future<void> saveGroupRooms(String groupId, List<Room> rooms) async {
    final batch = _firestore.batch();
    final col = _roomsCollection(groupId);

    // Delete rooms that are no longer in the list
    final existing = await col.get();
    final newIds = rooms.map((r) => r.id).toSet();
    for (final doc in existing.docs) {
      if (!newIds.contains(doc.id)) {
        batch.delete(doc.reference);
      }
    }

    // Write/update all current rooms
    for (final room in rooms) {
      batch.set(col.doc(room.id), room.toMap());
    }

    await batch.commit();
  }

  /// Save or update a single room for [groupId].
  Future<void> saveRoom(String groupId, Room room) async {
    await _roomsCollection(groupId).doc(room.id).set(room.toMap());
  }

  /// Delete a single room by ID.
  Future<void> deleteRoom(String groupId, String roomId) async {
    await _roomsCollection(groupId).doc(roomId).delete();
  }
}
