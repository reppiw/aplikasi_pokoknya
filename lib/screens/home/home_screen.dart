import 'package:flutter/material.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/string_utils.dart';
import '../../models/app_notification.dart';
import '../../models/group.dart';
import '../../models/user.dart';
import '../../services/auth_service.dart';
import '../../services/database_service.dart';
import '../../services/notification_service.dart';
import '../../widgets/grid_background.dart';
import '../../widgets/particle_text/particle_text_widget.dart';
import '../friends/friends_screen.dart';
import '../group/group_menu_screen.dart';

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

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _searchController = TextEditingController();
  final DatabaseService _db = DatabaseService();
  String _searchQuery = '';

  String? get _currentUserId => AuthService.instance.currentUser?.uid;

  @override
  void initState() {
    super.initState();
    _searchController.addListener(_onSearchChanged);
  }

  void _onSearchChanged() {
    final next = _searchController.text.trim().toLowerCase();
    if (next != _searchQuery) {
      setState(() => _searchQuery = next);
    }
  }

  List<Group> _filterGroups(List<Group> groups) {
    if (_searchQuery.isEmpty) return groups;
    return groups.where((g) {
      return g.name.toLowerCase().contains(_searchQuery) ||
          g.description.toLowerCase().contains(_searchQuery);
    }).toList();
  }

  Future<void> _showNotificationsSheet() async {
    final uid = _currentUserId;
    if (uid == null) return;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: NeoColors.cream,
      shape: const RoundedRectangleBorder(
        side: BorderSide(color: NeoColors.ink, width: 3),
      ),
      builder: (ctx) => _NotificationsSheet(
        uid: uid,
        db: _db,
        parentContext: context,
      ),
    );
  }

  @override
  void dispose() {
    _searchController.removeListener(_onSearchChanged);
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      extendBody: true,
      backgroundColor: Colors.transparent,
      body: Stack(
        children: [
          // ── 1. Background image ───────────────────────────────────────────
          Positioned.fill(
            child: Image.asset(
              'assets/Homepage_Background.jpg',
              fit: BoxFit.cover,
            ),
          ),

          // ── 2. Semi-transparent cream overlay (Neo-brutalism canvas) ──────
          Positioned.fill(
            child: ColoredBox(
              color: NeoColors.cream.withValues(alpha: 0.82),
            ),
          ),

          // ── 3. Grid texture overlay ───────────────────────────────────────
          Positioned.fill(
            child: const GridBackground(alpha: 0.06),
          ),

          // ── 4. Scrollable content ─────────────────────────────────────────
          SafeArea(
            child: CustomScrollView(
              slivers: [
                // ── Hero title area ────────────────────────────────────────
                SliverToBoxAdapter(
                  child: _HeroHeader(
                    searchController: _searchController,
                    uid: _currentUserId,
                    db: _db,
                    onNotificationTap: _showNotificationsSheet,
                  ),
                ),

                // ── Popular / Hot Public Groups ────────────────────────────
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(20, 28, 20, 12),
                  sliver: SliverToBoxAdapter(
                    child: _SectionHeading(
                      label: 'POPULAR',
                      title: 'Hot Groups',
                    ),
                  ),
                ),
                SliverToBoxAdapter(
                  child: StreamBuilder<List<Group>>(
                    stream: _db.watchPublicGroups(),
                    builder: (context, snapshot) {
                      final groups = _filterGroups(snapshot.data ?? []);
                      if (groups.isEmpty) {
                        return _EmptyGroupRow(
                          message: _searchQuery.isNotEmpty
                              ? 'NO PUBLIC GROUPS MATCH "$_searchQuery"'
                              : 'NO PUBLIC GROUPS YET',
                        );
                      }
                      return _GroupRow(groups: groups);
                    },
                  ),
                ),

                const SliverToBoxAdapter(child: SizedBox(height: 36)),

                // ── My Groups / For You ─────────────────────────────────────
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                  sliver: SliverToBoxAdapter(
                    child: _SectionHeading(
                      label: 'YOURS',
                      title: 'My Groups',
                    ),
                  ),
                ),
                SliverToBoxAdapter(
                  child: StreamBuilder<List<Group>>(
                    stream: _db.watchUserGroups(_currentUserId ?? ''),
                    builder: (context, snapshot) {
                      final groups = _filterGroups(snapshot.data ?? []);
                      if (groups.isEmpty) {
                        return _EmptyGroupRow(
                          message: _searchQuery.isNotEmpty
                              ? 'NO GROUPS MATCH "$_searchQuery"'
                              : 'JOIN OR CREATE A GROUP IN THE GROUPS TAB',
                        );
                      }
                      return _GroupRow(groups: groups);
                    },
                  ),
                ),

                // ── Bottom padding ─────────────────────────────────────────
                const SliverToBoxAdapter(child: SizedBox(height: 120)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Hero header: particle title + search bar
// ─────────────────────────────────────────────────────────────────────────────

class _HeroHeader extends StatelessWidget {
  const _HeroHeader({
    required this.searchController,
    required this.uid,
    required this.db,
    required this.onNotificationTap,
  });
  final TextEditingController searchController;
  final String? uid;
  final DatabaseService db;
  final VoidCallback onNotificationTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Transform.rotate(
                angle: -0.06,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: NeoColors.accent,
                    border: NeoBorder.thick,
                    boxShadow: NeoShadows.s,
                  ),
                  child: Text(
                    'LIVE',
                    style: NeoTextStyles.label.copyWith(
                      color: NeoColors.white,
                      fontSize: 10,
                    ),
                  ),
                ),
              ),
              const Spacer(),
              _NotificationBellButton(
                uid: uid,
                db: db,
                onTap: onNotificationTap,
              ),
            ],
          ),

          const SizedBox(height: 8),

          // ── Particle text logo ─────────────────────────────────────────
          SizedBox(
            height: 120,
            child: ParticleText(
              text: 'KOBOTED',
              fontSize: 64,
              fontWeight: FontWeight.w700,
              color: NeoColors.ink,
              highlightColor: NeoColors.accent,
              scatter: 160,
              gatherDuration: const Duration(milliseconds: 1600),
              stagger: const Duration(milliseconds: 380),
              pointerRepel: 40,
              repelRadius: 110,
              idleDrift: 0.6,
              particleSize: 2.2,
              glow: false,
              trigger: ParticleTrigger.mount,
            ),
          ),

          const SizedBox(height: 16),

          _SearchBar(controller: searchController),
        ],
      ),
    );
  }
}

class _SearchBar extends StatefulWidget {
  const _SearchBar({required this.controller});
  final TextEditingController controller;

  @override
  State<_SearchBar> createState() => _SearchBarState();
}

class _SearchBarState extends State<_SearchBar> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    return Focus(
      onFocusChange: (f) => setState(() => _focused = f),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        decoration: BoxDecoration(
          color: NeoColors.white,
          border: NeoBorder.thick,
          boxShadow: _focused ? NeoShadows.m : NeoShadows.s,
        ),
        child: Row(
          children: [
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 14),
              child: Icon(Icons.search_rounded, color: NeoColors.ink, size: 22),
            ),
            Expanded(
              child: TextField(
                controller: widget.controller,
                style: NeoTextStyles.body,
                decoration: InputDecoration(
                  hintText: 'Search groups, rooms, members…',
                  hintStyle: NeoTextStyles.body.copyWith(
                    color: NeoColors.ink.withValues(alpha: 0.4),
                  ),
                  border: InputBorder.none,
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(vertical: 14),
                ),
              ),
            ),
            ValueListenableBuilder<TextEditingValue>(
              valueListenable: widget.controller,
              builder: (context, value, _) {
                if (value.text.isEmpty) return const SizedBox.shrink();
                return IconButton(
                  icon: const Icon(Icons.close_rounded, size: 18, color: NeoColors.ink),
                  onPressed: widget.controller.clear,
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _SectionHeading extends StatelessWidget {
  const _SectionHeading({required this.label, required this.title});
  final String label;
  final String title;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(
            color: NeoColors.secondary,
            border: NeoBorder.thick,
            boxShadow: NeoShadows.s,
          ),
          child: Text(
            label,
            style: NeoTextStyles.label.copyWith(fontSize: 10),
          ),
        ),
        const SizedBox(width: 10),
        Text(title, style: NeoTextStyles.h3),
      ],
    );
  }
}

class _GroupRow extends StatefulWidget {
  const _GroupRow({required this.groups});
  final List<Group> groups;

  @override
  State<_GroupRow> createState() => _GroupRowState();
}

class _GroupRowState extends State<_GroupRow> {
  late final ScrollController _controller;
  bool _atEnd = false;

  @override
  void initState() {
    super.initState();
    _controller = ScrollController()..addListener(_onScroll);
  }

  void _onScroll() {
    final atEnd = _controller.position.pixels >=
        _controller.position.maxScrollExtent - 24;
    if (atEnd != _atEnd) setState(() => _atEnd = atEnd);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 190,
      child: Stack(
        children: [
          ListView.separated(
            controller: _controller,
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 20),
            itemCount: widget.groups.length,
            separatorBuilder: (context, index) => const SizedBox(width: 12),
            itemBuilder: (context, i) => _GroupCard(group: widget.groups[i]),
          ),
          if (!_atEnd)
            Positioned(
              right: 0,
              top: 0,
              bottom: 0,
              width: 48,
              child: IgnorePointer(
                child: Container(
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.centerLeft,
                      end: Alignment.centerRight,
                      colors: [Colors.transparent, NeoColors.cream],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _EmptyGroupRow extends StatelessWidget {
  const _EmptyGroupRow({required this.message});
  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 20),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: NeoColors.white,
        border: NeoBorder.thick,
        boxShadow: NeoShadows.s,
      ),
      child: Row(
        children: [
          const Icon(Icons.info_outline, color: NeoColors.ink),
          const SizedBox(width: 12),
          Expanded(
            child: Text(message, style: NeoTextStyles.label.copyWith(fontSize: 12)),
          ),
        ],
      ),
    );
  }
}

class _GroupCard extends StatefulWidget {
  const _GroupCard({required this.group});
  final Group group;

  @override
  State<_GroupCard> createState() => _GroupCardState();
}

class _GroupCardState extends State<_GroupCard> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final initials = initialsFor(widget.group.name);
    final accentColor = _colorFor(widget.group.name);

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() {
        _hovered = false;
        _pressed = false;
      }),
      child: GestureDetector(
        onTapDown: (_) => setState(() => _pressed = true),
        onTapUp: (_) => setState(() => _pressed = false),
        onTapCancel: () => setState(() => _pressed = false),
        onTap: () {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (context) => GroupMenuScreen(
                groupId: widget.group.id,
                initialGroup: widget.group,
              ),
            ),
          );
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          width: 152,
          transform: _pressed
              ? Matrix4.translationValues(4.0, 4.0, 0)
              : _hovered
                  ? Matrix4.translationValues(-2.0, -2.0, 0)
                  : Matrix4.identity(),
          decoration: BoxDecoration(
            color: NeoColors.cream,
            border: NeoBorder.thick,
            boxShadow: _pressed
                ? []
                : _hovered
                    ? NeoShadows.l
                    : NeoShadows.m,
          ),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 46,
                  height: 46,
                  decoration: BoxDecoration(
                    color: accentColor,
                    border: NeoBorder.thick,
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    initials,
                    style: NeoTextStyles.h3.copyWith(
                      fontSize: 15,
                      letterSpacing: 0.5,
                      color: NeoColors.ink,
                    ),
                  ),
                ),
                const Spacer(),
                Text(
                  widget.group.name.toUpperCase(),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: NeoTextStyles.body.copyWith(
                    fontSize: 12,
                    height: 1.25,
                    letterSpacing: 0.3,
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: const BoxDecoration(
                        color: Color(0xFF00D166),
                        shape: BoxShape.circle,
                        border: Border.fromBorderSide(
                          BorderSide(color: NeoColors.ink, width: 1.5),
                        ),
                      ),
                    ),
                    const SizedBox(width: 5),
                    Expanded(
                      child: Text(
                        '#${widget.group.joinCode}',
                        style: NeoTextStyles.label.copyWith(
                          fontSize: 9,
                          letterSpacing: 1.0,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    Text(
                      '${widget.group.memberIds.length}',
                      style: NeoTextStyles.label.copyWith(fontSize: 9),
                    ),
                    const SizedBox(width: 3),
                    const Icon(Icons.people_outline_rounded, size: 11, color: NeoColors.ink),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _NeoIconButton extends StatefulWidget {
  const _NeoIconButton({required this.icon, required this.onTap});
  final IconData icon;
  final VoidCallback onTap;

  @override
  State<_NeoIconButton> createState() => _NeoIconButtonState();
}

class _NeoIconButtonState extends State<_NeoIconButton> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown: (_) => setState(() => _pressed = true),
      onTapUp: (_) => setState(() => _pressed = false),
      onTapCancel: () => setState(() => _pressed = false),
      onTap: widget.onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 100),
        width: 44,
        height: 44,
        transform: _pressed
            ? Matrix4.translationValues(3.0, 3.0, 0)
            : Matrix4.identity(),
        decoration: BoxDecoration(
          color: NeoColors.white,
          border: NeoBorder.thick,
          boxShadow: _pressed ? [] : NeoShadows.s,
        ),
        child: Icon(widget.icon, color: NeoColors.ink, size: 22),
      ),
    );
  }
}

class _NotificationBellButton extends StatelessWidget {
  const _NotificationBellButton({
    required this.uid,
    required this.db,
    required this.onTap,
  });

  final String? uid;
  final DatabaseService db;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final userId = uid;
    if (userId == null || userId.isEmpty) {
      return _NeoIconButton(
        icon: Icons.notifications_outlined,
        onTap: onTap,
      );
    }

    return StreamBuilder<List<AppNotification>>(
      stream: NotificationService.instance.watchNotifications(userId),
      builder: (context, notifSnap) {
        final unreadPings =
            (notifSnap.data ?? const []).where((n) => !n.read).length;

        return StreamBuilder<List<Group>>(
          stream: db.watchUserGroups(userId),
          builder: (context, groupSnap) {
            final pendingJoins = (groupSnap.data ?? const [])
                .where((g) => g.isAdmin(userId) && g.pendingMemberIds.isNotEmpty)
                .fold<int>(0, (sum, g) => sum + g.pendingMemberIds.length);

            return StreamBuilder<List<AppUser>>(
              stream: db.watchIncomingFriendRequests(userId),
              builder: (context, friendSnap) {
                final friendReqs = (friendSnap.data ?? const []).length;
                final totalUnread = unreadPings + pendingJoins + friendReqs;

                return Stack(
                  clipBehavior: Clip.none,
                  children: [
                    _NeoIconButton(
                      icon: totalUnread > 0
                          ? Icons.notifications_active_outlined
                          : Icons.notifications_outlined,
                      onTap: onTap,
                    ),
                    if (totalUnread > 0)
                      Positioned(
                        top: -6,
                        right: -6,
                        child: IgnorePointer(
                          child: Container(
                            constraints: const BoxConstraints(
                              minWidth: 20,
                              minHeight: 20,
                            ),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 5,
                              vertical: 2,
                            ),
                            decoration: const BoxDecoration(
                              color: NeoColors.accent,
                              border: NeoBorder.thin,
                            ),
                            alignment: Alignment.center,
                            child: Text(
                              totalUnread > 99 ? '99+' : '$totalUnread',
                              style: NeoTextStyles.label.copyWith(
                                color: NeoColors.white,
                                fontSize: 10,
                                height: 1.0,
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                );
              },
            );
          },
        );
      },
    );
  }
}

class _NotificationsSheet extends StatelessWidget {
  const _NotificationsSheet({
    required this.uid,
    required this.db,
    required this.parentContext,
  });

  final String uid;
  final DatabaseService db;
  final BuildContext parentContext;

  String _formatRelativeTime(DateTime dt) {
    final diff = DateTime.now().difference(dt);
    if (diff.inSeconds < 60) return 'JUST NOW';
    if (diff.inMinutes < 60) return '${diff.inMinutes}M AGO';
    if (diff.inHours < 24) return '${diff.inHours}H AGO';
    return '${diff.inDays}D AGO';
  }

  @override
  Widget build(BuildContext context) {
    final maxHeight = MediaQuery.of(context).size.height * 0.72;

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxHeight),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
        child: StreamBuilder<List<AppNotification>>(
          stream: NotificationService.instance.watchNotifications(uid),
          builder: (context, notifSnap) {
            final notifications = notifSnap.data ?? const [];
            final hasUnread = notifications.any((n) => !n.read);

            return StreamBuilder<List<Group>>(
              stream: db.watchUserGroups(uid),
              builder: (context, groupSnap) {
                final pendingGroups = (groupSnap.data ?? const [])
                    .where((g) => g.isAdmin(uid) && g.pendingMemberIds.isNotEmpty)
                    .toList();

                return StreamBuilder<List<AppUser>>(
                  stream: db.watchIncomingFriendRequests(uid),
                  builder: (context, friendSnap) {
                    final friendRequests = friendSnap.data ?? const [];
                    final isEmpty = notifications.isEmpty &&
                        pendingGroups.isEmpty &&
                        friendRequests.isEmpty;

                    return Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text('NOTIFICATIONS', style: NeoTextStyles.h3),
                            const Spacer(),
                            if (hasUnread)
                              TextButton(
                                onPressed: () => NotificationService.instance
                                    .markAllAsRead(uid, notifications),
                                child: Text(
                                  'READ ALL',
                                  style: NeoTextStyles.label.copyWith(
                                    fontSize: 10,
                                    color: NeoColors.ink,
                                  ),
                                ),
                              ),
                            if (notifications.isNotEmpty)
                              TextButton(
                                onPressed: () => NotificationService.instance
                                    .clearAll(uid, notifications),
                                child: Text(
                                  'CLEAR',
                                  style: NeoTextStyles.label.copyWith(
                                    fontSize: 10,
                                    color: NeoColors.accent,
                                  ),
                                ),
                              ),
                            IconButton(
                              icon: const Icon(Icons.close, color: NeoColors.ink),
                              onPressed: () => Navigator.pop(context),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        if (isEmpty)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 28),
                            child: Center(
                              child: Text(
                                'NO PENDING NOTIFICATIONS',
                                style: NeoTextStyles.label
                                    .copyWith(color: Colors.grey[700]),
                              ),
                            ),
                          )
                        else
                          Flexible(
                            child: ListView(
                              shrinkWrap: true,
                              children: [
                                if (notifications.isNotEmpty) ...[
                                  _SheetSectionLabel('ROOM PINGS & ALERTS'),
                                  ...notifications.map(
                                    (n) => _NotificationCard(
                                      badgeText: n.read ? 'READ' : 'NEW',
                                      badgeColor: n.read
                                          ? NeoColors.muted
                                          : NeoColors.accent,
                                      badgeTextColor: n.read
                                          ? NeoColors.ink
                                          : NeoColors.white,
                                      title: n.title.toUpperCase(),
                                      subtitle: n.body,
                                      trailingText:
                                          _formatRelativeTime(n.createdAt),
                                      highlighted: !n.read,
                                      onTap: () async {
                                        await NotificationService.instance
                                            .markAsRead(uid, n);
                                        if (!context.mounted) return;
                                        Navigator.pop(context);
                                        final gId = n.groupId;
                                        if (gId != null && gId.isNotEmpty) {
                                          Navigator.push(
                                            parentContext,
                                            MaterialPageRoute(
                                              builder: (_) =>
                                                  GroupMenuScreen(groupId: gId),
                                            ),
                                          );
                                        }
                                      },
                                    ),
                                  ),
                                ],
                                if (pendingGroups.isNotEmpty) ...[
                                  _SheetSectionLabel('GROUP JOIN REQUESTS'),
                                  ...pendingGroups.map(
                                    (g) => _NotificationCard(
                                      badgeText: '${g.pendingMemberIds.length}',
                                      badgeColor: NeoColors.secondary,
                                      badgeTextColor: NeoColors.ink,
                                      title: g.name.toUpperCase(),
                                      subtitle:
                                          '${g.pendingMemberIds.length} pending join request(s)',
                                      onTap: () {
                                        Navigator.pop(context);
                                        Navigator.push(
                                          parentContext,
                                          MaterialPageRoute(
                                            builder: (_) => GroupMenuScreen(
                                              groupId: g.id,
                                              initialGroup: g,
                                            ),
                                          ),
                                        );
                                      },
                                    ),
                                  ),
                                ],
                                if (friendRequests.isNotEmpty) ...[
                                  _SheetSectionLabel('FRIEND REQUESTS'),
                                  ...friendRequests.map(
                                    (u) => _NotificationCard(
                                      badgeText: 'REQ',
                                      badgeColor: NeoColors.secondary,
                                      badgeTextColor: NeoColors.ink,
                                      title: (u.username.isNotEmpty
                                              ? '@${u.username}'
                                              : u.displayName)
                                          .toUpperCase(),
                                      subtitle: 'Sent you a friend request',
                                      onTap: () {
                                        Navigator.pop(context);
                                        Navigator.push(
                                          parentContext,
                                          MaterialPageRoute(
                                            builder: (_) =>
                                                const FriendsScreen(),
                                          ),
                                        );
                                      },
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                      ],
                    );
                  },
                );
              },
            );
          },
        ),
      ),
    );
  }
}

class _SheetSectionLabel extends StatelessWidget {
  const _SheetSectionLabel(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 6, bottom: 8),
      child: Text(
        text,
        style: NeoTextStyles.label.copyWith(
          fontSize: 10,
          color: Colors.grey[700],
          letterSpacing: 1.0,
        ),
      ),
    );
  }
}

class _NotificationCard extends StatelessWidget {
  const _NotificationCard({
    required this.badgeText,
    required this.badgeColor,
    required this.badgeTextColor,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.trailingText,
    this.highlighted = false,
  });

  final String badgeText;
  final Color badgeColor;
  final Color badgeTextColor;
  final String title;
  final String subtitle;
  final String? trailingText;
  final bool highlighted;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: highlighted ? const Color(0xFFFFF5EE) : NeoColors.white,
            border: highlighted ? NeoBorder.thick : NeoBorder.thin,
            boxShadow: NeoShadows.s,
          ),
          child: Row(
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: badgeColor,
                  border: NeoBorder.thin,
                ),
                child: Text(
                  badgeText,
                  style: NeoTextStyles.label.copyWith(
                    fontSize: 11,
                    color: badgeTextColor,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            title,
                            style: NeoTextStyles.label.copyWith(fontSize: 13),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (trailingText != null) ...[
                          const SizedBox(width: 8),
                          Text(
                            trailingText!,
                            style: NeoTextStyles.label.copyWith(
                              fontSize: 9,
                              color: Colors.grey[700],
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: NeoTextStyles.body.copyWith(fontSize: 12),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              const Icon(Icons.arrow_forward_rounded, color: NeoColors.ink),
            ],
          ),
        ),
      ),
    );
  }
}
