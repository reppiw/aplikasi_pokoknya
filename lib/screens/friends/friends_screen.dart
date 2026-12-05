import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

import '../../core/theme/app_theme.dart';
import '../../models/user.dart';
import '../../services/auth_service.dart';
import '../../services/database_service.dart';
import '../../widgets/active_room_banner.dart';
import '../../widgets/user_avatar.dart';
import '../chat/chat_screen.dart';

const _kPalette = [
  NeoColors.accent,
  NeoColors.secondary,
  NeoColors.muted,
  NeoColors.accent,
  NeoColors.muted,
  NeoColors.secondary,
];

Color _colorFor(String name) =>
    _kPalette[name.codeUnits.fold(0, (a, b) => a + b) % _kPalette.length];

class FriendsScreen extends StatefulWidget {
  const FriendsScreen({super.key});

  @override
  State<FriendsScreen> createState() => _FriendsScreenState();
}

class _FriendsScreenState extends State<FriendsScreen> {
  final DatabaseService _db = DatabaseService();
  String? get _currentUserId => AuthService.instance.currentUser?.uid;

  // 0 = MY FRIENDS, 1 = REQUESTS, 2 = DISCOVER PEOPLE
  int _selectedTabIndex = 0;

  void _showSnackBar(String message, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          message,
          style: NeoTextStyles.label.copyWith(color: NeoColors.white),
        ),
        backgroundColor: isError ? NeoColors.accent : NeoColors.ink,
        behavior: SnackBarBehavior.floating,
        shape: const RoundedRectangleBorder(
          side: BorderSide(color: NeoColors.ink, width: 3),
        ),
      ),
    );
  }

  Future<void> _openAddFriendDialog() async {
    final uid = _currentUserId;
    if (uid == null) {
      _showSnackBar('Sesi login tidak ditemukan.', isError: true);
      return;
    }

    final controller = TextEditingController();
    String? result;
    try {
      result = await showDialog<String>(
        context: context,
        builder: (ctx) => Dialog(
          child: Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: NeoColors.cream,
              border: NeoBorder.thick,
              boxShadow: NeoShadows.l,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('ADD FRIEND', style: NeoTextStyles.h3),
                const SizedBox(height: 6),
                Text(
                  'Masukkan username teman yang ingin kamu tambahkan:',
                  style: NeoTextStyles.body.copyWith(fontSize: 13),
                ),
                const SizedBox(height: 16),
                Container(
                  decoration: const BoxDecoration(
                    color: NeoColors.white,
                    border: NeoBorder.thick,
                  ),
                  child: TextField(
                    controller: controller,
                    style: NeoTextStyles.body,
                    autofocus: true,
                    decoration: const InputDecoration(
                      hintText: 'e.g. alex_rv',
                      prefixText: '@',
                      border: InputBorder.none,
                      contentPadding: EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          side: const BorderSide(
                            color: NeoColors.ink,
                            width: 2,
                          ),
                          shape: const RoundedRectangleBorder(
                            borderRadius: BorderRadius.zero,
                          ),
                          padding: const EdgeInsets.symmetric(vertical: 12),
                        ),
                        onPressed: () => Navigator.pop(ctx),
                        child: Text('BATAL', style: NeoTextStyles.label),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: NeoColors.accent,
                          foregroundColor: Colors.white,
                          elevation: 0,
                          side: const BorderSide(
                            color: NeoColors.ink,
                            width: 2,
                          ),
                          shape: const RoundedRectangleBorder(
                            borderRadius: BorderRadius.zero,
                          ),
                          padding: const EdgeInsets.symmetric(vertical: 12),
                        ),
                        onPressed: () {
                          final val = controller.text.trim();
                          if (val.isNotEmpty) Navigator.pop(ctx, val);
                        },
                        child: Text(
                          'TAMBAH',
                          style: NeoTextStyles.label.copyWith(
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
    } finally {
      controller.dispose();
    }

    if (result != null && result.isNotEmpty && mounted) {
      final res = await _db.addFriendByUsername(
        currentUserId: uid,
        username: result,
      );
      _showSnackBar(res.message, isError: !res.success);
    }
  }

  @override
  Widget build(BuildContext context) {
    final uid = _currentUserId;

    return Scaffold(
      backgroundColor: NeoColors.cream,
      appBar: AppBar(
        backgroundColor: NeoColors.cream,
        elevation: 0,
        scrolledUnderElevation: 0,
        title: Text('FRIENDS', style: NeoTextStyles.h2.copyWith(fontSize: 20)),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 14),
            child: GestureDetector(
              onTap: _openAddFriendDialog,
              child: Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: NeoColors.secondary,
                  border: NeoBorder.thin,
                  boxShadow: NeoShadows.s,
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.person_add_alt_1_rounded,
                      color: NeoColors.ink,
                      size: 18,
                    ),
                    SizedBox(width: 6),
                    Text(
                      'ADD',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(4),
          child: Container(color: NeoColors.ink, height: 4),
        ),
      ),
      body: uid == null
          ? Center(
              child: Text(
                'Silakan login terlebih dahulu.',
                style: NeoTextStyles.body,
              ),
            )
          : Column(
              children: [
                const ActiveRoomBanner(),

                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  decoration: const BoxDecoration(
                    border: Border(
                      bottom: BorderSide(color: NeoColors.ink, width: 2),
                    ),
                  ),
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        _buildFilterChip(index: 0, label: 'MY FRIENDS'),
                        const SizedBox(width: 8),
                        _buildFilterChip(index: 1, label: 'REQUESTS'),
                        const SizedBox(width: 8),
                        _buildFilterChip(index: 2, label: 'DISCOVER'),
                      ],
                    ),
                  ),
                ),

                // ── Live List from Firestore ────────────────────────────────
                Expanded(
                  child: _selectedTabIndex == 1
                      ? StreamBuilder<List<AppUser>>(
                          stream: _db.watchIncomingFriendRequests(uid),
                          builder: (context, snapshot) {
                            if (snapshot.hasError) {
                              return _buildErrorState(snapshot.error!);
                            }
                            if (snapshot.connectionState ==
                                    ConnectionState.waiting &&
                                !snapshot.hasData) {
                              return const Center(
                                child: CircularProgressIndicator(
                                  color: NeoColors.ink,
                                ),
                              );
                            }
                            return _buildRequestList(
                              users: snapshot.data ?? const <AppUser>[],
                              uid: uid,
                            );
                          },
                        )
                      : StreamBuilder<List<AppUser>>(
                          stream: _db.watchFriends(uid),
                          builder: (context, friendsSnapshot) {
                            final friendsList =
                                friendsSnapshot.data ?? const <AppUser>[];
                            final friendIds = <String>{
                              for (final f in friendsList) f.id,
                            };

                            if (_selectedTabIndex == 0) {
                              if (friendsSnapshot.hasError) {
                                return _buildErrorState(friendsSnapshot.error!);
                              }
                              if (friendsSnapshot.connectionState ==
                                      ConnectionState.waiting &&
                                  !friendsSnapshot.hasData) {
                                return const Center(
                                  child: CircularProgressIndicator(
                                    color: NeoColors.ink,
                                  ),
                                );
                              }
                              return _buildUserList(
                                users: friendsList,
                                isMyFriend: true,
                                uid: uid,
                              );
                            }

                            return StreamBuilder<Set<String>>(
                              stream: _db.watchOutgoingFriendRequestIds(uid),
                              builder: (context, pendingSnapshot) {
                                if (pendingSnapshot.hasError) {
                                  return _buildErrorState(
                                    pendingSnapshot.error!,
                                  );
                                }
                                if (pendingSnapshot.connectionState ==
                                        ConnectionState.waiting &&
                                    !pendingSnapshot.hasData) {
                                  return const Center(
                                    child: CircularProgressIndicator(
                                      color: NeoColors.ink,
                                    ),
                                  );
                                }

                                final pendingRequestIds =
                                    pendingSnapshot.data ?? const <String>{};

                                return StreamBuilder<List<AppUser>>(
                                  stream: _db.watchAllUsers(excludeUserId: uid),
                                  builder: (context, discoverSnapshot) {
                                    if (discoverSnapshot.hasError) {
                                      return _buildErrorState(
                                        discoverSnapshot.error!,
                                      );
                                    }
                                    if (discoverSnapshot.connectionState ==
                                            ConnectionState.waiting &&
                                        !discoverSnapshot.hasData) {
                                      return const Center(
                                        child: CircularProgressIndicator(
                                          color: NeoColors.ink,
                                        ),
                                      );
                                    }

                                    final allUsers =
                                        discoverSnapshot.data ??
                                        const <AppUser>[];
                                    final availableUsers = allUsers
                                        .where(
                                          (user) =>
                                              !friendIds.contains(user.id) &&
                                              !pendingRequestIds.contains(
                                                user.id,
                                              ),
                                        )
                                        .toList();

                                    return _buildUserList(
                                      users: availableUsers,
                                      isMyFriend: false,
                                      uid: uid,
                                    );
                                  },
                                );
                              },
                            );
                          },
                        ),
                ),
              ],
            ),
    );
  }

  Widget _buildErrorState(Object error) {
    final message =
        error is FirebaseException && error.code == 'permission-denied'
        ? 'Akses Firestore ditolak. Pastikan firestore.rules terbaru sudah dipublikasikan.'
        : 'Gagal memuat daftar: $error';

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Text(
          message,
          style: NeoTextStyles.body,
          textAlign: TextAlign.center,
        ),
      ),
    );
  }

  Widget _buildRequestList({
    required List<AppUser> users,
    required String uid,
  }) {
    if (users.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Text(
            'BELUM ADA PERMINTAAN PERTEMANAN',
            style: NeoTextStyles.h3.copyWith(fontSize: 16),
            textAlign: TextAlign.center,
          ),
        ),
      );
    }

    return ListView.separated(
      padding: EdgeInsets.fromLTRB(
        16,
        16,
        16,
        16 + MediaQuery.of(context).padding.bottom + 80,
      ),
      itemCount: users.length,
      separatorBuilder: (context, index) => const SizedBox(height: 12),
      itemBuilder: (context, index) {
        final user = users[index];
        return _FriendRequestTile(
          user: user,
          onAccept: () async {
            await _db.acceptFriendRequest(
              currentUserId: uid,
              requesterId: user.id,
            );
            _showSnackBar('${user.displayName} sekarang menjadi temanmu.');
          },
          onReject: () async {
            await _db.rejectFriendRequest(
              currentUserId: uid,
              requesterId: user.id,
            );
            _showSnackBar('Permintaan dari ${user.displayName} ditolak.');
          },
        );
      },
    );
  }

  Widget _buildUserList({
    required List<AppUser> users,
    required bool isMyFriend,
    required String uid,
  }) {
    if (users.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: NeoColors.muted,
                  border: NeoBorder.thick,
                ),
                child: const Icon(
                  Icons.people_outline,
                  size: 36,
                  color: NeoColors.ink,
                ),
              ),
              const SizedBox(height: 16),
              Text(
                isMyFriend ? 'BELUM ADA TEMAN' : 'TIDAK ADA PENGGUNA BARU',
                style: NeoTextStyles.h3.copyWith(fontSize: 16),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Text(
                isMyFriend
                    ? 'Gunakan tombol + ADD di atas untuk menambahkan teman via username.'
                    : 'Pengguna yang tersedia sudah berteman atau permintaanmu masih menunggu persetujuan.',
                textAlign: TextAlign.center,
                style: NeoTextStyles.body.copyWith(
                  fontSize: 12,
                  color: Colors.grey[700],
                ),
              ),
            ],
          ),
        ),
      );
    }

    return ListView.separated(
      padding: EdgeInsets.fromLTRB(
        16,
        16,
        16,
        16 + MediaQuery.of(context).padding.bottom + 80,
      ),
      itemCount: users.length,
      separatorBuilder: (context, index) => const SizedBox(height: 12),
      itemBuilder: (context, index) {
        final user = users[index];

        return _FriendTile(
          user: user,
          isFriend: isMyFriend,
          onChat: () {
            Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => ChatScreen(friend: user)),
            );
          },
          onAddFriend: () async {
            final res = await _db.sendFriendRequestById(
              currentUserId: uid,
              targetUserId: user.id,
            );
            _showSnackBar(res.message, isError: !res.success);
          },
          onRemoveFriend: () async {
            await _db.removeFriend(currentUserId: uid, friendId: user.id);
            _showSnackBar('${user.displayName} dihapus dari daftar teman.');
          },
        );
      },
    );
  }

  Widget _buildFilterChip({required int index, required String label}) {
    final isSelected = _selectedTabIndex == index;
    return GestureDetector(
      onTap: () => setState(() => _selectedTabIndex = index),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: isSelected ? NeoColors.ink : NeoColors.white,
          border: NeoBorder.thin,
          boxShadow: isSelected ? NeoShadows.s : [],
        ),
        child: Text(
          label,
          style: NeoTextStyles.label.copyWith(
            fontSize: 11,
            color: isSelected ? NeoColors.white : NeoColors.ink,
          ),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Friend Tile
// ─────────────────────────────────────────────────────────────────────────────

class _FriendTile extends StatelessWidget {
  const _FriendTile({
    required this.user,
    required this.isFriend,
    required this.onChat,
    required this.onAddFriend,
    required this.onRemoveFriend,
  });

  final AppUser user;
  final bool isFriend;
  final VoidCallback onChat;
  final VoidCallback onAddFriend;
  final VoidCallback onRemoveFriend;

  @override
  Widget build(BuildContext context) {
    final name = user.displayName.isNotEmpty
        ? user.displayName
        : (user.username.isNotEmpty ? user.username : 'User');
    final accentColor = _colorFor(name);

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: NeoColors.white,
        border: NeoBorder.thick,
        boxShadow: NeoShadows.s,
      ),
      child: Row(
        children: [
          UserAvatar(
            avatarUrl: user.avatarUrl,
            fallbackText: name,
            size: 46,
            backgroundColor: accentColor,
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  style: NeoTextStyles.body.copyWith(
                    fontWeight: FontWeight.bold,
                    fontSize: 15,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Text(
                  user.username.isNotEmpty
                      ? '@${user.username}'
                      : (user.bio.isNotEmpty ? user.bio : 'Offline'),
                  style: NeoTextStyles.body.copyWith(
                    fontSize: 12,
                    color: NeoColors.ink.withValues(alpha: 0.6),
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _buildIconButton(
                icon: Icons.chat_bubble_outline_rounded,
                tooltip: 'Chat',
                color: NeoColors.secondary,
                onTap: onChat,
              ),
              const SizedBox(width: 8),
              if (isFriend)
                _buildIconButton(
                  icon: Icons.person_remove_outlined,
                  tooltip: 'Hapus Teman',
                  color: NeoColors.cream,
                  onTap: onRemoveFriend,
                )
              else
                _buildIconButton(
                  icon: Icons.person_add_alt_1_outlined,
                  tooltip: 'Tambah Teman',
                  color: NeoColors.accent,
                  onTap: onAddFriend,
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildIconButton({
    required IconData icon,
    required String tooltip,
    required Color color,
    required VoidCallback onTap,
  }) {
    return Tooltip(
      message: tooltip,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: color,
            border: NeoBorder.thin,
            boxShadow: NeoShadows.s,
          ),
          child: Icon(icon, color: NeoColors.ink, size: 20),
        ),
      ),
    );
  }
}

class _FriendRequestTile extends StatelessWidget {
  const _FriendRequestTile({
    required this.user,
    required this.onAccept,
    required this.onReject,
  });

  final AppUser user;
  final VoidCallback onAccept;
  final VoidCallback onReject;

  @override
  Widget build(BuildContext context) {
    final name = user.displayName.isNotEmpty
        ? user.displayName
        : (user.username.isNotEmpty ? user.username : 'User');

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: NeoColors.white,
        border: NeoBorder.thick,
        boxShadow: NeoShadows.s,
      ),
      child: Row(
        children: [
          UserAvatar(
            avatarUrl: user.avatarUrl,
            fallbackText: name,
            size: 46,
            backgroundColor: _colorFor(name),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  style: NeoTextStyles.body.copyWith(
                    fontWeight: FontWeight.bold,
                    fontSize: 15,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  user.username.isNotEmpty ? '@${user.username}' : '',
                  style: NeoTextStyles.body.copyWith(
                    fontSize: 12,
                    color: NeoColors.ink.withValues(alpha: 0.6),
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          _buildAction(
            icon: Icons.close_rounded,
            tooltip: 'Tolak',
            color: NeoColors.cream,
            onTap: onReject,
          ),
          const SizedBox(width: 8),
          _buildAction(
            icon: Icons.check_rounded,
            tooltip: 'Terima',
            color: NeoColors.secondary,
            onTap: onAccept,
          ),
        ],
      ),
    );
  }

  Widget _buildAction({
    required IconData icon,
    required String tooltip,
    required Color color,
    required VoidCallback onTap,
  }) {
    return Tooltip(
      message: tooltip,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: color,
            border: NeoBorder.thin,
            boxShadow: NeoShadows.s,
          ),
          child: Icon(icon, color: NeoColors.ink, size: 20),
        ),
      ),
    );
  }
}
