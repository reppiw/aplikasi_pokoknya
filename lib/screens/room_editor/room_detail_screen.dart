import 'dart:async';
import 'package:flutter/material.dart';
import '../../core/theme/app_theme.dart';
import '../../models/room.dart';
import '../../services/room_ping_service.dart';
import '../../services/room_session_manager.dart';

class RoomDetailScreen extends StatefulWidget {
  const RoomDetailScreen({
    super.key,
    required this.room,
    required this.groupId,
    required this.groupName,
    this.roomDescription = 'Suara/Obrolan Santai & Diskusi Tim. Tetap Sopan!',
  });

  final Room room;
  final String groupId;
  final String groupName;
  final String roomDescription;

  @override
  State<RoomDetailScreen> createState() => _RoomDetailScreenState();
}

class _RoomDetailScreenState extends State<RoomDetailScreen> {
  Duration _cooldownRemaining = Duration.zero;
  Timer? _cooldownTimer;
  bool _isPinging = false;

  @override
  void initState() {
    super.initState();
    _refreshCooldown();
  }

  @override
  void dispose() {
    _cooldownTimer?.cancel();
    super.dispose();
  }

  Future<void> _refreshCooldown() async {
    final remaining = await RoomPingService.instance.remainingCooldown(
      groupId: widget.groupId,
      roomId: widget.room.id,
    );
    if (!mounted) return;
    setState(() => _cooldownRemaining = remaining);

    if (remaining > Duration.zero) {
      _startCooldownTick();
    }
  }

  void _startCooldownTick() {
    _cooldownTimer?.cancel();
    _cooldownTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      final newRemaining = _cooldownRemaining - const Duration(seconds: 1);
      if (newRemaining <= Duration.zero) {
        _cooldownTimer?.cancel();
        setState(() => _cooldownRemaining = Duration.zero);
      } else {
        setState(() => _cooldownRemaining = newRemaining);
      }
    });
  }

  Future<void> _sendPing() async {
    if (_isPinging || _cooldownRemaining > Duration.zero) return;

    setState(() => _isPinging = true);

    // Capture messenger before async gap
    final messenger = ScaffoldMessenger.of(context);

    final result = await RoomPingService.instance.pingRoom(
      groupId: widget.groupId,
      roomId: widget.room.id,
      roomName: widget.room.name,
    );

    if (!mounted) return;
    setState(() => _isPinging = false);

    if (result.success) {
      await _refreshCooldown();
      _startCooldownTick();
    }

    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(result.message, style: NeoTextStyles.label),
          backgroundColor: result.success ? NeoColors.ink : NeoColors.accent,
          duration: const Duration(seconds: 3),
        ),
      );
  }

  String _formatCooldown(Duration d) {
    final m = d.inMinutes.toString().padLeft(2, '0');
    final s = (d.inSeconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final sessionManager = RoomSessionManager();
    final isCurrentlyInThisRoom = sessionManager.isInRoom(widget.room.id);
    final canPing = _cooldownRemaining == Duration.zero && !_isPinging;

    return Scaffold(
      backgroundColor: NeoColors.cream,
      appBar: AppBar(
        backgroundColor: NeoColors.cream,
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded, color: NeoColors.ink, size: 28),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(
          widget.groupName.toUpperCase(),
          style: NeoTextStyles.h3.copyWith(fontSize: 16),
        ),
        centerTitle: true,
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(4),
          child: Container(color: NeoColors.ink, height: 4),
        ),
      ),
      body: Stack(
        children: [
          // ── Scrollable content ───────────────────────────────────────────
          SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 160),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // ── 1. Room header ────────────────────────────────────────
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: NeoColors.secondary,
                        border: NeoBorder.thick,
                        boxShadow: NeoShadows.s,
                      ),
                      child: const Icon(
                        Icons.meeting_room_outlined,
                        color: NeoColors.ink,
                        size: 28,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            widget.room.name.toUpperCase(),
                            style: NeoTextStyles.h2.copyWith(fontSize: 22),
                          ),
                          const SizedBox(height: 4),
                          if (isCurrentlyInThisRoom)
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: const Color(0xFF00D166),
                                border: NeoBorder.thin,
                              ),
                              child: Text(
                                'YOU\'RE HERE',
                                style: NeoTextStyles.label.copyWith(fontSize: 9),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 20),

                // ── 2. Room topic ─────────────────────────────────────────
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: NeoColors.white,
                    border: NeoBorder.thick,
                    boxShadow: NeoShadows.s,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.info_outline_rounded, size: 16, color: NeoColors.ink),
                          const SizedBox(width: 6),
                          Text('ROOM TOPIC', style: NeoTextStyles.label.copyWith(fontSize: 10)),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        widget.roomDescription,
                        style: NeoTextStyles.body.copyWith(fontSize: 13, height: 1.3),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 24),

                // ── 3. Ping button ────────────────────────────────────────
                _PingButton(
                  canPing: canPing,
                  isPinging: _isPinging,
                  cooldownRemaining: _cooldownRemaining,
                  formatCooldown: _formatCooldown,
                  onPing: _sendPing,
                ),
              ],
            ),
          ),

          // ── 4. Bottom bar: Join / Leave ──────────────────────────────────
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: Container(
              padding: const EdgeInsets.all(20),
              decoration: const BoxDecoration(
                color: NeoColors.cream,
                border: Border(top: BorderSide(color: NeoColors.ink, width: 4)),
                boxShadow: [BoxShadow(color: NeoColors.ink, offset: Offset(0, -4))],
              ),
              child: isCurrentlyInThisRoom
                  ? ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: NeoColors.accent,
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        shape: const RoundedRectangleBorder(
                          side: BorderSide(color: NeoColors.ink, width: 3),
                          borderRadius: BorderRadius.zero,
                        ),
                        elevation: 0,
                      ),
                      onPressed: () {
                        setState(() {
                          sessionManager.leaveCurrentRoom();
                        });
                      },
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Icon(Icons.call_end_rounded, color: NeoColors.white),
                          const SizedBox(width: 10),
                          Text(
                            'LEAVE ROOM',
                            style: NeoTextStyles.button.copyWith(color: NeoColors.white),
                          ),
                        ],
                      ),
                    )
                  : ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF00D166),
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        shape: const RoundedRectangleBorder(
                          side: BorderSide(color: NeoColors.ink, width: 3),
                          borderRadius: BorderRadius.zero,
                        ),
                        elevation: 0,
                      ),
                      onPressed: () {
                        setState(() {
                          sessionManager.joinRoom(
                            roomId: widget.room.id,
                            roomName: widget.room.name,
                            groupId: widget.groupId,
                            groupName: widget.groupName,
                          );
                        });
                      },
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Icon(Icons.login_rounded, color: NeoColors.ink),
                          const SizedBox(width: 10),
                          Text(
                            'JOIN ROOM',
                            style: NeoTextStyles.button.copyWith(color: NeoColors.ink),
                          ),
                        ],
                      ),
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PingButton extends StatelessWidget {
  const _PingButton({
    required this.canPing,
    required this.isPinging,
    required this.cooldownRemaining,
    required this.formatCooldown,
    required this.onPing,
  });

  final bool canPing;
  final bool isPinging;
  final Duration cooldownRemaining;
  final String Function(Duration) formatCooldown;
  final VoidCallback onPing;

  @override
  Widget build(BuildContext context) {
    final onCooldown = cooldownRemaining > Duration.zero;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(Icons.campaign_rounded, size: 16, color: NeoColors.ink),
            const SizedBox(width: 6),
            Text('PING ROOM', style: NeoTextStyles.label.copyWith(fontSize: 10)),
          ],
        ),
        const SizedBox(height: 10),
        GestureDetector(
          onTap: canPing ? onPing : null,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 20),
            decoration: BoxDecoration(
              color: onCooldown || isPinging ? NeoColors.muted : NeoColors.secondary,
              border: NeoBorder.thick,
              boxShadow: canPing ? NeoShadows.m : [],
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (isPinging)
                  const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2.5, color: NeoColors.ink),
                  )
                else
                  const Icon(Icons.campaign_rounded, color: NeoColors.ink, size: 22),
                const SizedBox(width: 10),
                Text(
                  isPinging
                      ? 'PINGING...'
                      : onCooldown
                          ? 'PING (${formatCooldown(cooldownRemaining)})'
                          : 'PING ALL IN ROOM',
                  style: NeoTextStyles.button.copyWith(
                    color: onCooldown || isPinging
                        ? NeoColors.ink.withValues(alpha: 0.5)
                        : NeoColors.ink,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          onCooldown
              ? 'You can ping again in ${formatCooldown(cooldownRemaining)}.'
              : 'Sends a push notification to everyone in this room.',
          style: NeoTextStyles.body.copyWith(
            fontSize: 11,
            color: NeoColors.ink.withValues(alpha: 0.55),
          ),
        ),
      ],
    );
  }
}
