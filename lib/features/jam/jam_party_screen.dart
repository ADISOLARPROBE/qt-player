import 'dart:async';
import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/theme/app_colors.dart';
import '../../core/widgets/press_bounce.dart';
import '../../data/auth/auth_provider.dart';
import '../../data/jam/jam_sync_service.dart';
import '../../data/models/jam_session_model.dart';
import '../../data/models/music_track.dart';
import '../../data/playback/melo_audio_handler.dart';
import '../../data/youtube/youtube_music_service.dart';

/// Party / Listen Together screen:
/// - Lobby (`!jamState.isActive`): Simple, clean Create Room & Join Room cards with zero clutter.
/// - Active Room (`jamState.isActive`): Inspired by the dark obsidian Party Room + Party Settings
///   reference with Room Summary banner, 3-cover stage, host/guest sync controls, 10-listener row,
///   Queue/Chat toggle, numbered queue cards, and dedicated Party Settings modal.
class JamPartyScreen extends ConsumerStatefulWidget {
  const JamPartyScreen({super.key});

  @override
  ConsumerState<JamPartyScreen> createState() => _JamPartyScreenState();
}

class _JamPartyScreenState extends ConsumerState<JamPartyScreen> {
  final TextEditingController _roomNameCtrl = TextEditingController();
  final TextEditingController _joinCodeCtrl = TextEditingController();
  final TextEditingController _chatCtrl = TextEditingController();
  final FocusNode _joinCodeFocus = FocusNode();

  JamTransportMode _lobbyMode = JamTransportMode.onlineRoomCode;
  String? _localValidationError;
  double? _pendingHostSeekMs;
  int _activeBottomTab = 0; // 0 = Queue, 1 = Chat

  @override
  void dispose() {
    _roomNameCtrl.dispose();
    _joinCodeCtrl.dispose();
    _chatCtrl.dispose();
    _joinCodeFocus.dispose();
    super.dispose();
  }

  void _copyRoomCode(String code) {
    Clipboard.setData(ClipboardData(text: code));
    HapticFeedback.lightImpact();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Copied room code $code'),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _shareRoomCode(JamSessionState jamState) async {
    final code = jamState.roomCode;
    final text = jamState.transportMode == JamTransportMode.nearbyWifiP2P
        ? 'Join my QT Player LAN Jam room! Enter $code on the same Wi-Fi network.'
        : 'Join my QT Player Jamming Party ("${jamState.roomName}")! Enter room code: $code';
    await Share.share(text, subject: 'QT Player Jamming Party Invite');
  }

  Future<void> _handleCreateRoom() async {
    setState(() => _localValidationError = null);
    FocusScope.of(context).unfocus();
    await ref.read(jamSessionProvider.notifier).createRoom(
          mode: _lobbyMode,
          roomName: _roomNameCtrl.text.trim(),
        );
  }

  Future<void> _handleJoinRoom() async {
    final raw = _joinCodeCtrl.text.trim();
    if (raw.isEmpty) {
      setState(() {
        _localValidationError = _lobbyMode == JamTransportMode.onlineRoomCode
            ? 'Enter a room code (e.g. JAM-7K9P).'
            : 'Enter host IP & port (e.g. 192.168.1.42:8765).';
      });
      _joinCodeFocus.requestFocus();
      return;
    }
    if (_lobbyMode == JamTransportMode.onlineRoomCode && raw.length < 4) {
      setState(() {
        _localValidationError = 'Room code must be at least 4 characters.';
      });
      _joinCodeFocus.requestFocus();
      return;
    }

    setState(() => _localValidationError = null);
    FocusScope.of(context).unfocus();
    await ref.read(jamSessionProvider.notifier).joinRoom(
          mode: _lobbyMode,
          roomCode: raw,
        );
  }

  Future<void> _confirmLeaveOrClose(JamSessionState jamState) async {
    final isHost = jamState.isHost;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF14141A),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text(
          isHost ? 'End Party for Everyone?' : 'Leave Party?',
          style: GoogleFonts.plusJakartaSans(
            color: Colors.white,
            fontWeight: FontWeight.w700,
          ),
        ),
        content: Text(
          isHost
              ? 'This ends synchronized playback for all listeners in "${jamState.roomName}".'
              : 'You will leave "${jamState.roomName}" and stop synced playback.',
          style: GoogleFonts.plusJakartaSans(color: AppColors.textSecondary),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Stay'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor:
                  isHost ? const Color(0xFFD63038) : Colors.white,
              foregroundColor:
                  isHost ? Colors.white : const Color(0xFF0B0B0F),
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(isHost ? 'End Party' : 'Leave'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final ctrl = ref.read(jamSessionProvider.notifier);
    if (isHost) {
      await ctrl.closeRoom();
    } else {
      await ctrl.leaveRoom();
    }
  }

  void _openPartySettings(JamSessionState jamState) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _PartySettingsSheet(
        onCopyInvite: () => _copyRoomCode(jamState.roomCode),
        onShareInvite: () => _shareRoomCode(jamState),
        onEndParty: () async {
          Navigator.of(context).pop();
          await ref.read(jamSessionProvider.notifier).closeRoom();
        },
        onLeaveParty: () async {
          Navigator.of(context).pop();
          await ref.read(jamSessionProvider.notifier).leaveRoom();
        },
      ),
    );
  }

  void _openSongQueuePicker() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const _JamSongSearchSheet(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final jamState = ref.watch(jamSessionProvider);
    final bottomPadding = MediaQuery.of(context).padding.bottom;

    return Scaffold(
      backgroundColor: const Color(0xFF08080A),
      body: SafeArea(
        bottom: false,
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 220),
          child: jamState.isActive
              ? _buildActiveRoom(context, jamState, bottomPadding)
              : _buildSimpleLobby(context, jamState, bottomPadding),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Simple, Minimal Create / Join Room Lobby (Zero Unnecessary Text)
  // ---------------------------------------------------------------------------

  Widget _buildSimpleLobby(
    BuildContext context,
    JamSessionState jamState,
    double bottomPadding,
  ) {
    final activeError = _localValidationError ?? jamState.errorMessage;
    final isConnecting = jamState.isConnecting;

    return ListView(
      key: const ValueKey('jam_lobby'),
      physics: const BouncingScrollPhysics(
        parent: AlwaysScrollableScrollPhysics(),
      ),
      padding: EdgeInsets.fromLTRB(20, 18, 20, 180 + bottomPadding),
      children: [
        Row(
          children: [
            Text(
              'Party',
              style: GoogleFonts.plusJakartaSans(
                color: Colors.white,
                fontSize: 26,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.6,
              ),
            ),
            Text(
              '.',
              style: GoogleFonts.plusJakartaSans(
                color: const Color(0xFFFF2D3B),
                fontSize: 26,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),

        // Mode Switcher
        Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: const Color(0xFF14141A),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
          ),
          child: Row(
            children: [
              _ModePill(
                label: 'Online Room Code',
                icon: Icons.public_rounded,
                selected: _lobbyMode == JamTransportMode.onlineRoomCode,
                onTap: isConnecting
                    ? () {}
                    : () => setState(() {
                          _lobbyMode = JamTransportMode.onlineRoomCode;
                          _localValidationError = null;
                          ref.read(jamSessionProvider.notifier).clearError();
                        }),
              ),
              const SizedBox(width: 4),
              _ModePill(
                label: 'Nearby Wi-Fi P2P',
                icon: Icons.wifi_tethering_rounded,
                selected: _lobbyMode == JamTransportMode.nearbyWifiP2P,
                onTap: isConnecting
                    ? () {}
                    : () => setState(() {
                          _lobbyMode = JamTransportMode.nearbyWifiP2P;
                          _localValidationError = null;
                          ref.read(jamSessionProvider.notifier).clearError();
                        }),
              ),
            ],
          ),
        ),

        if (activeError != null && activeError.isNotEmpty) ...[
          const SizedBox(height: 14),
          _ErrorBanner(
            message: activeError,
            onDismiss: () {
              setState(() => _localValidationError = null);
              ref.read(jamSessionProvider.notifier).clearError();
            },
          ),
        ],
        const SizedBox(height: 18),

        // Simple Create Room Card
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: const Color(0xFF131319),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: _roomNameCtrl,
                enabled: !isConnecting,
                style: GoogleFonts.plusJakartaSans(
                  color: Colors.white,
                  fontSize: 14,
                ),
                decoration: _inputDecoration(
                  hint: 'Party name (optional)',
                  icon: Icons.edit_outlined,
                ),
              ),
              const SizedBox(height: 12),
              PressBounce(
                onTap: isConnecting ? () {} : _handleCreateRoom,
                child: Container(
                  width: double.infinity,
                  height: 48,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(24),
                  ),
                  child: isConnecting
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Color(0xFF0D0D12),
                          ),
                        )
                      : Text(
                          'Create Jam Room',
                          style: GoogleFonts.plusJakartaSans(
                            color: const Color(0xFF0D0D12),
                            fontSize: 14.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // Simple Join Room Card
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: const Color(0xFF131319),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: _joinCodeCtrl,
                focusNode: _joinCodeFocus,
                enabled: !isConnecting,
                textCapitalization: _lobbyMode == JamTransportMode.onlineRoomCode
                    ? TextCapitalization.characters
                    : TextCapitalization.none,
                style: GoogleFonts.jetBrainsMono(
                  color: Colors.white,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
                onSubmitted: (_) => _handleJoinRoom(),
                decoration: _inputDecoration(
                  hint: _lobbyMode == JamTransportMode.onlineRoomCode
                      ? 'Room code (e.g. JAM-7K9P)'
                      : 'Host IP:Port (e.g. 192.168.1.42:8765)',
                  icon: Icons.vpn_key_rounded,
                ),
              ),
              const SizedBox(height: 12),
              PressBounce(
                onTap: isConnecting ? () {} : _handleJoinRoom,
                child: Container(
                  width: double.infinity,
                  height: 48,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: const Color(0xFF1E1E26),
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.16),
                    ),
                  ),
                  child: Text(
                    isConnecting ? 'Joining...' : 'Join Room',
                    style: GoogleFonts.plusJakartaSans(
                      color: Colors.white,
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Active Party Room — Inspired by the Uploaded Party Room Mockup
  // ---------------------------------------------------------------------------

  Widget _buildActiveRoom(
    BuildContext context,
    JamSessionState jamState,
    double bottomPadding,
  ) {
    final playerPos = ref.watch(meloPlayerProvider.select((s) => s.position));
    final playerPlaying =
        ref.watch(meloPlayerProvider.select((s) => s.isPlaying));
    final playerState = ref.watch(meloPlayerProvider);
    final playerCtrl = ref.read(meloPlayerProvider.notifier);
    final myUserId = ref.watch(
      authControllerProvider.select((s) => s.user?.id ?? 'local_user'),
    );

    final activeTrack = jamState.syncedTrack;
    final durationMs =
        math.max(1, activeTrack?.duration.inMilliseconds ?? 180000);
    final displayPosMs = jamState.isHost
        ? (_pendingHostSeekMs?.round() ?? playerPos.inMilliseconds)
        : jamState.syncedPositionMs;
    final sliderMax = durationMs.toDouble();
    final sliderVal = displayPosMs.clamp(0, durationMs).toDouble();

    final queueTracks = jamState.sharedQueue.map((q) => q.track).toList();
    final activeQIdx =
        queueTracks.indexWhere((t) => t.id == jamState.syncedTrackId);
    final prevCoverTrack = activeQIdx > 0
        ? queueTracks[activeQIdx - 1]
        : (queueTracks.length > 1 ? queueTracks.last : null);
    final nextCoverTrack =
        (activeQIdx >= 0 && activeQIdx + 1 < queueTracks.length)
            ? queueTracks[activeQIdx + 1]
            : (queueTracks.length > 1 ? queueTracks.first : null);

    final syncWarning = jamState.hostDisconnected ||
        jamState.connectionStatus == JamConnectionStatus.reconnecting;

    return ListView(
      key: const ValueKey('jam_active_room'),
      physics: const BouncingScrollPhysics(
        parent: AlwaysScrollableScrollPhysics(),
      ),
      padding: EdgeInsets.fromLTRB(16, 8, 16, 175 + bottomPadding),
      children: [
        // 1. Top Bar: Circular Back/Leave | Green Dot "Live Party" + Room Name | Circular Party Settings
        Row(
          children: [
            PressBounce(
              onTap: () => _confirmLeaveOrClose(jamState),
              child: const _CircleBtn(icon: Icons.arrow_back_rounded),
            ),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 6.5,
                        height: 6.5,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: syncWarning
                              ? Colors.amber
                              : const Color(0xFF4ADE80),
                        ),
                      ),
                      const SizedBox(width: 5),
                      Text(
                        'Live Party',
                        style: GoogleFonts.plusJakartaSans(
                          color: syncWarning
                              ? Colors.amber
                              : const Color(0xFF4ADE80),
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 1),
                  Text(
                    jamState.roomName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.plusJakartaSans(
                      color: Colors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
            PressBounce(
              onTap: () => _confirmLeaveOrClose(jamState),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                margin: const EdgeInsets.only(right: 6),
                decoration: BoxDecoration(
                  color: const Color(0xFF17171E),
                  borderRadius: BorderRadius.circular(14),
                  border:
                      Border.all(color: Colors.white.withValues(alpha: 0.12)),
                ),
                child: Text(
                  jamState.isHost ? 'End' : 'Leave',
                  style: GoogleFonts.plusJakartaSans(
                    color: Colors.white70,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
            PressBounce(
              onTap: () => _openPartySettings(jamState),
              child: const _CircleBtn(icon: Icons.tune_rounded),
            ),
          ],
        ),
        const SizedBox(height: 14),

        // 2. Room Summary Banner Card (Left Cover • Hosted by • Code • Overlapping Avatars • White "Invite")
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: const Color(0xFF131318),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
          ),
          child: Row(
            children: [
              _TrackArtworkBox(coverUrl: activeTrack?.coverUrl ?? '', size: 60),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            jamState.roomName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.plusJakartaSans(
                              color: Colors.white,
                              fontSize: 14.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          '${jamState.participants.length}/${jamState.maxParticipants}',
                          style: GoogleFonts.jetBrainsMono(
                            color: Colors.white70,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Hosted by ${jamState.hostName} • Code ${jamState.roomCode}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.plusJakartaSans(
                        color: const Color(0xFF8B8D9B),
                        fontSize: 11.5,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: _OverlappingAvatarStack(
                            participants: jamState.participants,
                          ),
                        ),
                        InkWell(
                          onTap: () => _copyRoomCode(jamState.roomCode),
                          borderRadius: BorderRadius.circular(10),
                          child: Container(
                            padding: const EdgeInsets.all(6),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.07),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: const Icon(
                              Icons.copy_rounded,
                              size: 14,
                              color: Colors.white70,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        PressBounce(
                          onTap: () => _shareRoomCode(jamState),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Text(
                              'Invite',
                              style: GoogleFonts.plusJakartaSans(
                                color: const Color(0xFF0C0C10),
                                fontSize: 11.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        if (jamState.errorMessage != null &&
            jamState.errorMessage!.isNotEmpty) ...[
          _ErrorBanner(
            message: jamState.errorMessage!,
            onDismiss: () => ref.read(jamSessionProvider.notifier).clearError(),
          ),
          const SizedBox(height: 10),
        ],

        // 3. Role / Sync Bar ("Maya controls playback"  |  "Synced")
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: const Color(0xFF16161C),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    jamState.isHost
                        ? Icons.sensors_rounded
                        : Icons.headphones_rounded,
                    size: 13,
                    color: Colors.white70,
                  ),
                  const SizedBox(width: 5),
                  Text(
                    jamState.isHost
                        ? 'You control playback'
                        : '${jamState.hostName} controls playback',
                    style: GoogleFonts.plusJakartaSans(
                      color: Colors.white70,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
            Text(
              syncWarning ? jamState.connectionStatus.label : 'Synced',
              style: GoogleFonts.plusJakartaSans(
                color: syncWarning ? Colors.amber : const Color(0xFF4ADE80),
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),

        // 4. Centered 3-Cover Peek Stage + Title & Artist
        SizedBox(
          height: 184,
          child: Stack(
            alignment: Alignment.center,
            children: [
              if (prevCoverTrack != null &&
                  prevCoverTrack.id != activeTrack?.id)
                Positioned(
                  left: 6,
                  child: Opacity(
                    opacity: 0.42,
                    child: _TrackArtworkBox(
                      coverUrl: prevCoverTrack.coverUrl,
                      size: 136,
                    ),
                  ),
                ),
              if (nextCoverTrack != null &&
                  nextCoverTrack.id != activeTrack?.id)
                Positioned(
                  right: 6,
                  child: Opacity(
                    opacity: 0.42,
                    child: _TrackArtworkBox(
                      coverUrl: nextCoverTrack.coverUrl,
                      size: 136,
                    ),
                  ),
                ),
              Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(18),
                  border:
                      Border.all(color: Colors.white.withValues(alpha: 0.14)),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.65),
                      blurRadius: 24,
                      offset: const Offset(0, 12),
                    ),
                  ],
                ),
                child: _TrackArtworkBox(
                  coverUrl: activeTrack?.coverUrl ?? '',
                  size: 176,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        Text(
          activeTrack?.title ?? 'No track playing',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: GoogleFonts.plusJakartaSans(
            color: Colors.white,
            fontSize: 20,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.3,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          activeTrack?.artist ?? 'Add a song to start jamming',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: GoogleFonts.plusJakartaSans(
            color: const Color(0xFF8B8D9B),
            fontSize: 13,
            fontWeight: FontWeight.w500,
          ),
        ),
        const SizedBox(height: 16),

        // 5. Playback Controls Row (Host Transport vs Guest Synced Pill)
        if (jamState.isHost)
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconButton(
                visualDensity: VisualDensity.compact,
                onPressed: playerCtrl.toggleShuffle,
                icon: Icon(
                  Icons.shuffle_rounded,
                  size: 18,
                  color: playerState.isShuffleEnabled
                      ? Colors.white
                      : Colors.white54,
                ),
              ),
              const SizedBox(width: 6),
              PressBounce(
                onTap: () =>
                    ref.read(jamSessionProvider.notifier).hostSkipPrevious(),
                child: const _CircleBtn(
                  icon: Icons.fast_rewind_rounded,
                  size: 40,
                  iconSize: 19,
                ),
              ),
              const SizedBox(width: 10),
              PressBounce(
                onTap: () =>
                    ref.read(jamSessionProvider.notifier).hostPlayPause(),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(24),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        playerPlaying
                            ? Icons.pause_rounded
                            : Icons.play_arrow_rounded,
                        color: const Color(0xFF0A0A0E),
                        size: 20,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        playerPlaying ? 'In sync' : 'Paused',
                        style: GoogleFonts.plusJakartaSans(
                          color: const Color(0xFF0A0A0E),
                          fontSize: 13.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 10),
              PressBounce(
                onTap: () =>
                    ref.read(jamSessionProvider.notifier).hostSkipNext(),
                child: const _CircleBtn(
                  icon: Icons.fast_forward_rounded,
                  size: 40,
                  iconSize: 19,
                ),
              ),
              const SizedBox(width: 6),
              IconButton(
                visualDensity: VisualDensity.compact,
                onPressed: playerCtrl.cycleRepeatMode,
                icon: Icon(
                  playerState.repeatMode == RepeatModeState.one
                      ? Icons.repeat_one_rounded
                      : Icons.repeat_rounded,
                  size: 18,
                  color: playerState.repeatMode != RepeatModeState.off
                      ? Colors.white
                      : Colors.white54,
                ),
              ),
            ],
          )
        else
          Center(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                color: const Color(0xFF17171E),
                borderRadius: BorderRadius.circular(20),
                border:
                    Border.all(color: Colors.white.withValues(alpha: 0.12)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.lock_clock_rounded,
                    size: 15,
                    color: Color(0xFF4ADE80),
                  ),
                  const SizedBox(width: 7),
                  Text(
                    'Host controls playback • Your audio stays synced',
                    style: GoogleFonts.plusJakartaSans(
                      color: Colors.white70,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
        const SizedBox(height: 10),

        // Scrubber
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            trackHeight: 3,
            thumbShape: RoundSliderThumbShape(
              enabledThumbRadius: jamState.isHost ? 5.5 : 0,
            ),
            overlayShape: SliderComponentShape.noOverlay,
            activeTrackColor: Colors.white,
            inactiveTrackColor: const Color(0xFF23232B),
            disabledActiveTrackColor: Colors.white70,
            disabledInactiveTrackColor: const Color(0xFF23232B),
          ),
          child: Slider(
            value: sliderVal,
            min: 0,
            max: sliderMax,
            onChanged: jamState.isHost
                ? (v) => setState(() => _pendingHostSeekMs = v)
                : null,
            onChangeEnd: jamState.isHost
                ? (v) {
                    setState(() => _pendingHostSeekMs = null);
                    ref
                        .read(jamSessionProvider.notifier)
                        .hostSeekTo(Duration(milliseconds: v.round()));
                  }
                : null,
          ),
        ),
        const SizedBox(height: 4),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              _formatMs(displayPosMs),
              style: GoogleFonts.jetBrainsMono(
                color: const Color(0xFF7B7D8C),
                fontSize: 11,
              ),
            ),
            Text(
              _formatMs(durationMs),
              style: GoogleFonts.jetBrainsMono(
                color: const Color(0xFF7B7D8C),
                fontSize: 11,
              ),
            ),
          ],
        ),
        const SizedBox(height: 18),

        // 6. Listeners Row (`Listeners (X / 10)`)
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              'Listeners (${jamState.participants.length} / ${jamState.maxParticipants})',
              style: GoogleFonts.plusJakartaSans(
                color: Colors.white,
                fontSize: 14.5,
                fontWeight: FontWeight.w700,
              ),
            ),
            Text(
              '${jamState.participants.length} active',
              style: GoogleFonts.plusJakartaSans(
                color: const Color(0xFF7B7D8C),
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: 70,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: jamState.participants.length,
            separatorBuilder: (_, __) => const SizedBox(width: 14),
            itemBuilder: (_, idx) {
              final p = jamState.participants[idx];
              final firstName = p.name.trim().split(' ').first;
              return Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Stack(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(2),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: p.isHost
                                ? Colors.white
                                : Colors.white.withValues(alpha: 0.16),
                            width: p.isHost ? 1.8 : 1.0,
                          ),
                        ),
                        child: CircleAvatar(
                          radius: 20,
                          backgroundColor: const Color(0xFF1B1B22),
                          backgroundImage: p.avatarUrl.isNotEmpty
                              ? CachedNetworkImageProvider(p.avatarUrl)
                              : null,
                          child: p.avatarUrl.isEmpty
                              ? Text(
                                  p.name.isNotEmpty
                                      ? p.name[0].toUpperCase()
                                      : '?',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w700,
                                  ),
                                )
                              : null,
                        ),
                      ),
                      Positioned(
                        right: 1,
                        bottom: 1,
                        child: Container(
                          width: 10,
                          height: 10,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: p.isOnline
                                ? const Color(0xFF4ADE80)
                                : Colors.amber,
                            border: Border.all(
                              color: const Color(0xFF0A0A0D),
                              width: 1.6,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    firstName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.plusJakartaSans(
                      color: p.isHost ? Colors.white : Colors.white70,
                      fontSize: 11,
                      fontWeight: p.isHost ? FontWeight.w700 : FontWeight.w500,
                    ),
                  ),
                ],
              );
            },
          ),
        ),
        const SizedBox(height: 14),

        // 7. Segmented Pill Bar: Queue (N) | Chat
        Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: const Color(0xFF14141A),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
          ),
          child: Row(
            children: [
              _ModePill(
                label: 'Queue (${jamState.sharedQueue.length})',
                icon: Icons.queue_music_rounded,
                selected: _activeBottomTab == 0,
                onTap: () => setState(() => _activeBottomTab = 0),
              ),
              const SizedBox(width: 4),
              _ModePill(
                label: 'Chat',
                icon: Icons.chat_bubble_outline_rounded,
                selected: _activeBottomTab == 1,
                onTap: () => setState(() => _activeBottomTab = 1),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        if (_activeBottomTab == 0) ...[
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Up next • tap arrows to vote',
                style: GoogleFonts.plusJakartaSans(
                  color: const Color(0xFF7B7D8C),
                  fontSize: 11.5,
                  fontWeight: FontWeight.w500,
                ),
              ),
              PressBounce(
                onTap: _openSongQueuePicker,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.add_rounded,
                        size: 15,
                        color: Color(0xFF0A0A0E),
                      ),
                      const SizedBox(width: 3),
                      Text(
                        'Add song',
                        style: GoogleFonts.plusJakartaSans(
                          color: const Color(0xFF0A0A0E),
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (jamState.sharedQueue.isEmpty)
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: const Color(0xFF131318),
                borderRadius: BorderRadius.circular(16),
                border:
                    Border.all(color: Colors.white.withValues(alpha: 0.07)),
              ),
              child: Center(
                child: Text(
                  'Queue is empty. Tap "+ Add song" to add tracks.',
                  style: GoogleFonts.plusJakartaSans(
                    color: const Color(0xFF8B8D9B),
                    fontSize: 12.5,
                  ),
                ),
              ),
            )
          else
            for (int i = 0; i < jamState.sharedQueue.length; i++)
              _PartyQueueCard(
                rank: i + 1,
                item: jamState.sharedQueue[i],
                isNowPlaying:
                    jamState.sharedQueue[i].track.id == jamState.syncedTrackId,
                canRemove: jamState.isHost ||
                    jamState.sharedQueue[i].addedByUserId == myUserId,
                onUpvote: () => ref
                    .read(jamSessionProvider.notifier)
                    .upvoteSong(jamState.sharedQueue[i].track.id),
                onRemove: () => ref
                    .read(jamSessionProvider.notifier)
                    .removeSongFromQueue(jamState.sharedQueue[i].track.id),
              ),
        ] else ...[
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: ['🔥', '❤️', '🎧', '✨', '🙌', '💥'].map((emoji) {
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: PressBounce(
                    onTap: () => ref
                        .read(jamSessionProvider.notifier)
                        .triggerEmojiReaction(emoji),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFF15151C),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.08),
                        ),
                      ),
                      child: Text(emoji, style: const TextStyle(fontSize: 16)),
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFF131318),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
            ),
            child: Column(
              children: [
                if (jamState.chatMessages.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    child: Text(
                      'No messages yet.',
                      style: GoogleFonts.plusJakartaSans(
                        color: const Color(0xFF7B7D8C),
                        fontSize: 12.5,
                      ),
                    ),
                  )
                else
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 200),
                    child: ListView.builder(
                      shrinkWrap: true,
                      itemCount: jamState.chatMessages.length,
                      itemBuilder: (_, idx) {
                        final m = jamState.chatMessages[idx];
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${m.senderName}: ',
                                style: GoogleFonts.plusJakartaSans(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 12.5,
                                ),
                              ),
                              Expanded(
                                child: Text(
                                  m.message,
                                  style: GoogleFonts.plusJakartaSans(
                                    color: Colors.white70,
                                    fontSize: 12.5,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _chatCtrl,
                        style:
                            const TextStyle(color: Colors.white, fontSize: 13),
                        onSubmitted: (val) {
                          if (val.trim().isEmpty) return;
                          ref
                              .read(jamSessionProvider.notifier)
                              .sendChatMessage(val);
                          _chatCtrl.clear();
                        },
                        decoration: _inputDecoration(
                          hint: 'Message the party...',
                          icon: Icons.chat_bubble_outline_rounded,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton.filled(
                      onPressed: () {
                        final txt = _chatCtrl.text.trim();
                        if (txt.isEmpty) return;
                        ref
                            .read(jamSessionProvider.notifier)
                            .sendChatMessage(txt);
                        _chatCtrl.clear();
                      },
                      style: IconButton.styleFrom(
                        backgroundColor: Colors.white,
                        foregroundColor: const Color(0xFF0A0A0E),
                      ),
                      icon: const Icon(Icons.arrow_upward_rounded, size: 18),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  InputDecoration _inputDecoration({
    required String hint,
    required IconData icon,
  }) {
    return InputDecoration(
      hintText: hint,
      hintStyle: TextStyle(
        color: Colors.white.withValues(alpha: 0.42),
        fontSize: 13,
      ),
      prefixIcon: Icon(
        icon,
        size: 17,
        color: Colors.white.withValues(alpha: 0.60),
      ),
      filled: true,
      fillColor: const Color(0xFF1A1A22),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.09)),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.09)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.36)),
      ),
    );
  }

  String _formatMs(int ms) {
    final d = Duration(milliseconds: math.max(0, ms));
    final mins = d.inMinutes;
    final secs = (d.inSeconds % 60).toString().padLeft(2, '0');
    return '$mins:$secs';
  }
}

// -----------------------------------------------------------------------------
// Party Settings Sheet (Right Panel of Reference Mockup)
// -----------------------------------------------------------------------------

class _PartySettingsSheet extends ConsumerWidget {
  final VoidCallback onCopyInvite;
  final VoidCallback onShareInvite;
  final Future<void> Function() onEndParty;
  final Future<void> Function() onLeaveParty;

  const _PartySettingsSheet({
    required this.onCopyInvite,
    required this.onShareInvite,
    required this.onEndParty,
    required this.onLeaveParty,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final jamState = ref.watch(jamSessionProvider);
    final myUserId = ref.watch(
      authControllerProvider.select((s) => s.user?.id ?? 'local_user'),
    );

    return Container(
      height: MediaQuery.of(context).size.height * 0.86,
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 22),
      decoration: const BoxDecoration(
        color: Color(0xFF0B0B0F),
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      child: Column(
        children: [
          Container(
            width: 38,
            height: 4,
            decoration: BoxDecoration(
              color: Colors.white24,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              PressBounce(
                onTap: () => Navigator.of(context).pop(),
                child: const _CircleBtn(icon: Icons.arrow_back_rounded),
              ),
              Expanded(
                child: Text(
                  'Party settings',
                  textAlign: TextAlign.center,
                  style: GoogleFonts.plusJakartaSans(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 36),
            ],
          ),
          const SizedBox(height: 18),
          Expanded(
            child: ListView(
              physics: const BouncingScrollPhysics(),
              children: [
                // Invite Friends Card
                _SettingsBlock(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Invite friends',
                        style: GoogleFonts.plusJakartaSans(
                          color: Colors.white,
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Invite code',
                                  style: GoogleFonts.plusJakartaSans(
                                    color: const Color(0xFF8B8D9B),
                                    fontSize: 11,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  jamState.roomCode,
                                  style: GoogleFonts.jetBrainsMono(
                                    color: Colors.white,
                                    fontSize: 15,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          PressBounce(
                            onTap: onCopyInvite,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 8,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.08),
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: Text(
                                'Copy code',
                                style: GoogleFonts.plusJakartaSans(
                                  color: Colors.white,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          PressBounce(
                            onTap: onShareInvite,
                            child: const _CircleBtn(
                              icon: Icons.share_rounded,
                              size: 34,
                              iconSize: 16,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),

                // Permissions & Room Info
                _SettingsBlock(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Permissions & sync',
                        style: GoogleFonts.plusJakartaSans(
                          color: Colors.white,
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 10),
                      _PermissionLine(
                        title: 'Host-only playback',
                        subtitle: 'Only ${jamState.hostName} can play, pause, seek, or skip',
                        enabled: true,
                      ),
                      const SizedBox(height: 8),
                      _PermissionLine(
                        title: 'Room capacity',
                        subtitle:
                            'Up to ${jamState.maxParticipants} listeners • ${jamState.driftSummary}',
                        enabled: true,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),

                // Participants List
                _SettingsBlock(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'Participants',
                            style: GoogleFonts.plusJakartaSans(
                              color: Colors.white,
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            '${jamState.participants.length} / ${jamState.maxParticipants}',
                            style: GoogleFonts.jetBrainsMono(
                              color: const Color(0xFF8B8D9B),
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      for (final p in jamState.participants)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Row(
                            children: [
                              CircleAvatar(
                                radius: 17,
                                backgroundColor: const Color(0xFF22222B),
                                backgroundImage: p.avatarUrl.isNotEmpty
                                    ? CachedNetworkImageProvider(p.avatarUrl)
                                    : null,
                                child: p.avatarUrl.isEmpty
                                    ? Text(
                                        p.name.isNotEmpty
                                            ? p.name[0].toUpperCase()
                                            : '?',
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      )
                                    : null,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      p.id == myUserId
                                          ? '${p.name} (You)'
                                          : p.name,
                                      style: GoogleFonts.plusJakartaSans(
                                        color: Colors.white,
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    Text(
                                      p.isHost
                                          ? 'Host'
                                          : (p.isOnline
                                              ? 'Online • ${p.latencyMs}ms'
                                              : 'Reconnecting...'),
                                      style: GoogleFonts.plusJakartaSans(
                                        color: const Color(0xFF8B8D9B),
                                        fontSize: 11.5,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              if (p.isHost)
                                const Icon(
                                  Icons.verified_user_outlined,
                                  size: 16,
                                  color: Colors.white70,
                                ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),

                if (jamState.isHost) ...[
                  PressBounce(
                    onTap: onEndParty,
                    child: Container(
                      width: double.infinity,
                      height: 48,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: const Color(0xFFB71C24),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Text(
                        'End party for everyone',
                        style: GoogleFonts.plusJakartaSans(
                          color: Colors.white,
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                ],

                PressBounce(
                  onTap: onLeaveParty,
                  child: Container(
                    width: double.infinity,
                    height: 48,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: const Color(0xFF181820),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.10),
                      ),
                    ),
                    child: Text(
                      'Leave party',
                      style: GoogleFonts.plusJakartaSans(
                        color: Colors.white,
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SettingsBlock extends StatelessWidget {
  final Widget child;
  const _SettingsBlock({required this.child});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF14141A),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: child,
    );
  }
}

class _PermissionLine extends StatelessWidget {
  final String title;
  final String subtitle;
  final bool enabled;

  const _PermissionLine({
    required this.title,
    required this.subtitle,
    required this.enabled,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: GoogleFonts.plusJakartaSans(
                  color: Colors.white,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Text(
                subtitle,
                style: GoogleFonts.plusJakartaSans(
                  color: const Color(0xFF8B8D9B),
                  fontSize: 11.5,
                ),
              ),
            ],
          ),
        ),
        Icon(
          enabled ? Icons.check_circle_rounded : Icons.circle_outlined,
          size: 18,
          color: enabled ? Colors.white : Colors.white38,
        ),
      ],
    );
  }
}

// -----------------------------------------------------------------------------
// Supporting Widgets
// -----------------------------------------------------------------------------

class _CircleBtn extends StatelessWidget {
  final IconData icon;
  final double size;
  final double iconSize;

  const _CircleBtn({
    required this.icon,
    this.size = 36,
    this.iconSize = 18,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: const Color(0xFF17171E),
        border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
      ),
      child: Icon(icon, size: iconSize, color: Colors.white),
    );
  }
}

class _ModePill extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  const _ModePill({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 8),
          decoration: BoxDecoration(
            color: selected ? const Color(0xFF23232C) : Colors.transparent,
            borderRadius: BorderRadius.circular(11),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 15,
                color: selected ? Colors.white : const Color(0xFF7B7D8C),
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.plusJakartaSans(
                    color: selected ? Colors.white : const Color(0xFF7B7D8C),
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PartyQueueCard extends StatelessWidget {
  final int rank;
  final JamQueueItem item;
  final bool isNowPlaying;
  final bool canRemove;
  final VoidCallback onUpvote;
  final VoidCallback onRemove;

  const _PartyQueueCard({
    required this.rank,
    required this.item,
    required this.isNowPlaying,
    required this.canRemove,
    required this.onUpvote,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          SizedBox(
            width: 24,
            child: Text(
              '$rank',
              textAlign: TextAlign.center,
              style: GoogleFonts.jetBrainsMono(
                color: isNowPlaying ? Colors.white : const Color(0xFF7B7D8C),
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Container(
              padding: const EdgeInsets.all(9),
              decoration: BoxDecoration(
                color: const Color(0xFF131318),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: isNowPlaying
                      ? Colors.white.withValues(alpha: 0.24)
                      : Colors.white.withValues(alpha: 0.07),
                ),
              ),
              child: Row(
                children: [
                  _TrackArtworkBox(coverUrl: item.track.coverUrl, size: 44),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.track.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.plusJakartaSans(
                            color: Colors.white,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${item.track.artist} • Added by ${item.addedBy}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.plusJakartaSans(
                            color: const Color(0xFF7D7F8E),
                            fontSize: 11.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                  InkWell(
                    onTap: onUpvote,
                    borderRadius: BorderRadius.circular(8),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 4,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.arrow_upward_rounded,
                            size: 14,
                            color: Colors.white70,
                          ),
                          const SizedBox(width: 2),
                          Text(
                            '${item.upvotes}',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (canRemove && !isNowPlaying)
                    InkWell(
                      onTap: onRemove,
                      borderRadius: BorderRadius.circular(8),
                      child: const Padding(
                        padding: EdgeInsets.all(4),
                        child: Icon(
                          Icons.close_rounded,
                          size: 15,
                          color: Color(0xFF7D7F8E),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _OverlappingAvatarStack extends StatelessWidget {
  final List<JamParticipant> participants;

  const _OverlappingAvatarStack({required this.participants});

  @override
  Widget build(BuildContext context) {
    final visible = participants.take(4).toList();
    if (visible.isEmpty) return const SizedBox.shrink();

    const size = 24.0;
    const overlap = 16.0;
    final totalWidth = size + (visible.length - 1) * overlap;

    return SizedBox(
      width: totalWidth,
      height: size,
      child: Stack(
        children: [
          for (int i = 0; i < visible.length; i++)
            Positioned(
              left: i * overlap,
              child: Container(
                width: size,
                height: size,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: const Color(0xFF23232D),
                  border: Border.all(
                    color: const Color(0xFF131318),
                    width: 1.8,
                  ),
                ),
                child: ClipOval(
                  child: visible[i].avatarUrl.isNotEmpty
                      ? CachedNetworkImage(
                          imageUrl: visible[i].avatarUrl,
                          fit: BoxFit.cover,
                          errorWidget: (_, __, ___) =>
                              _initialBadge(visible[i].name),
                        )
                      : _initialBadge(visible[i].name),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _initialBadge(String name) {
    return Center(
      child: Text(
        name.isNotEmpty ? name[0].toUpperCase() : '?',
        style: GoogleFonts.plusJakartaSans(
          color: Colors.white,
          fontSize: 10,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  final String message;
  final VoidCallback onDismiss;
  const _ErrorBanner({required this.message, required this.onDismiss});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.liveCoral.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.liveCoral.withValues(alpha: 0.45)),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.error_outline_rounded,
            color: AppColors.liveCoral,
            size: 18,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: GoogleFonts.plusJakartaSans(
                color: Colors.white,
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          IconButton(
            onPressed: onDismiss,
            visualDensity: VisualDensity.compact,
            icon: const Icon(
              Icons.close_rounded,
              size: 16,
              color: Colors.white70,
            ),
          ),
        ],
      ),
    );
  }
}

class _TrackArtworkBox extends StatelessWidget {
  final String coverUrl;
  final double size;
  const _TrackArtworkBox({required this.coverUrl, this.size = 60});

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: SizedBox(
        width: size,
        height: size,
        child: coverUrl.isNotEmpty
            ? CachedNetworkImage(
                imageUrl: coverUrl,
                fit: BoxFit.cover,
                errorWidget: (_, __, ___) => _placeholder(),
              )
            : _placeholder(),
      ),
    );
  }

  Widget _placeholder() {
    return Container(
      color: const Color(0xFF1F1F27),
      child: const Icon(Icons.music_note_rounded, color: Colors.white54),
    );
  }
}

class _JamSongSearchSheet extends ConsumerStatefulWidget {
  const _JamSongSearchSheet();

  @override
  ConsumerState<_JamSongSearchSheet> createState() =>
      _JamSongSearchSheetState();
}

class _JamSongSearchSheetState extends ConsumerState<_JamSongSearchSheet> {
  final TextEditingController _searchCtrl = TextEditingController();
  List<MusicTrack> _results = MusicTrack.demoTracks;
  bool _loading = false;
  Timer? _debounce;

  @override
  void dispose() {
    _debounce?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  void _onQueryChanged(String q) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () => _runSearch(q));
  }

  Future<void> _runSearch(String query) async {
    if (!mounted) return;
    setState(() => _loading = true);
    try {
      final yt = ref.read(youtubeMusicServiceProvider);
      final tracks = await yt.search(query, limit: 20);
      if (!mounted) return;
      setState(() {
        _results = tracks;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      height: MediaQuery.of(context).size.height * 0.72,
      decoration: const BoxDecoration(
        color: Color(0xFF121218),
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: Column(
        children: [
          const SizedBox(height: 10),
          Container(
            width: 40,
            height: 4,
            decoration: BoxDecoration(
              color: Colors.white24,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
            child: TextField(
              controller: _searchCtrl,
              autofocus: true,
              style: const TextStyle(color: Colors.white),
              onChanged: _onQueryChanged,
              onSubmitted: _runSearch,
              decoration: InputDecoration(
                hintText: 'Search songs to add to Jam queue...',
                hintStyle: const TextStyle(color: AppColors.textMuted),
                prefixIcon:
                    const Icon(Icons.search_rounded, color: Colors.white70),
                filled: true,
                fillColor: const Color(0xFF1C1C24),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ),
          if (_loading)
            const LinearProgressIndicator(
              minHeight: 2,
              color: Colors.white,
            ),
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              itemCount: _results.length,
              itemBuilder: (_, idx) {
                final track = _results[idx];
                return ListTile(
                  leading: _TrackArtworkBox(coverUrl: track.coverUrl, size: 46),
                  title: Text(
                    track.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontSize: 14),
                  ),
                  subtitle: Text(
                    track.artist,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 12,
                    ),
                  ),
                  trailing: IconButton(
                    icon: const Icon(
                      Icons.add_circle_rounded,
                      color: Colors.white,
                    ),
                    onPressed: () {
                      ref
                          .read(jamSessionProvider.notifier)
                          .addSongToQueue(track);
                      Navigator.of(context).pop();
                    },
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
