import 'dart:async';
import 'dart:math' as math;
import 'dart:ui';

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

/// Real-time Jamming Party screen supporting Socket.IO Online Rooms (max 10 participants)
/// and Nearby Wi-Fi P2P LAN sessions with strict host-only playback controls.
class JamPartyScreen extends ConsumerStatefulWidget {
  const JamPartyScreen({super.key});

  @override
  ConsumerState<JamPartyScreen> createState() => _JamPartyScreenState();
}

class _JamPartyScreenState extends ConsumerState<JamPartyScreen> {
  final TextEditingController _roomNameCtrl = TextEditingController();
  final TextEditingController _joinCodeCtrl = TextEditingController();
  final TextEditingController _chatCtrl = TextEditingController();

  JamTransportMode _lobbyMode = JamTransportMode.onlineRoomCode;
  String? _localValidationError;
  double? _pendingHostSeekMs;

  @override
  void dispose() {
    _roomNameCtrl.dispose();
    _joinCodeCtrl.dispose();
    _chatCtrl.dispose();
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
        ? 'Join my Melo LAN Jam room! Enter $code on the same Wi-Fi network.'
        : 'Join my Melo Jamming Party ("${jamState.roomName}")! Enter room code: $code';
    await Share.share(text, subject: 'Melo Jamming Party Invite');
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
      return;
    }
    if (_lobbyMode == JamTransportMode.onlineRoomCode && raw.length < 4) {
      setState(() {
        _localValidationError = 'Room code must be at least 4 characters.';
      });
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
        backgroundColor: AppColors.elevatedCard,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text(
          isHost ? 'Close Jam Room?' : 'Leave Jam Room?',
          style: GoogleFonts.plusJakartaSans(
            color: Colors.white,
            fontWeight: FontWeight.w700,
          ),
        ),
        content: Text(
          isHost
              ? 'Closing this room ends synchronized playback for all connected listeners.'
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
              backgroundColor: isHost ? AppColors.liveCoral : AppColors.accentLavender,
              foregroundColor: AppColors.textDark,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(isHost ? 'Close Room' : 'Leave'),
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
      backgroundColor: AppColors.obsidian,
      body: Stack(
        fit: StackFit.expand,
        children: [
          // Subtle ambient glow backdrop
          Positioned(
            top: -120,
            left: -80,
            child: Container(
              width: 320,
              height: 320,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: [
                    AppColors.liveCoral.withValues(alpha: 0.22),
                    Colors.transparent,
                  ],
                ),
              ),
            ),
          ),
          SafeArea(
            bottom: false,
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 240),
              child: jamState.isActive
                  ? _buildActiveRoom(context, jamState, bottomPadding)
                  : _buildLobby(context, jamState, bottomPadding),
            ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Entry Lobby
  // ---------------------------------------------------------------------------

  Widget _buildLobby(
    BuildContext context,
    JamSessionState jamState,
    double bottomPadding,
  ) {
    final currentTrack = ref.watch(
      meloPlayerProvider.select((s) => s.currentTrack),
    );
    final activeError = _localValidationError ?? jamState.errorMessage;
    final isConnecting = jamState.isConnecting;

    return ListView(
      key: const ValueKey('jam_lobby'),
      padding: EdgeInsets.fromLTRB(20, 16, 20, 180 + bottomPadding),
      children: [
        Row(
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: AppColors.liveCoral.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: AppColors.liveCoral.withValues(alpha: 0.35),
                ),
              ),
              child: const Icon(
                Icons.spatial_audio_rounded,
                color: AppColors.liveCoral,
                size: 24,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Jamming Party',
                    style: GoogleFonts.plusJakartaSans(
                      color: Colors.white,
                      fontSize: 24,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  Text(
                    'Listen together live • Up to 10 listeners per room',
                    style: GoogleFonts.plusJakartaSans(
                      color: AppColors.textSecondary,
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 20),

        // Transport mode selector
        Container(
          padding: const EdgeInsets.all(5),
          decoration: BoxDecoration(
            color: AppColors.elevatedCard,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: AppColors.glassStroke),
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
              const SizedBox(width: 6),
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
        const SizedBox(height: 16),

        if (activeError != null && activeError.isNotEmpty) ...[
          _ErrorBanner(
            message: activeError,
            onDismiss: () {
              setState(() => _localValidationError = null);
              ref.read(jamSessionProvider.notifier).clearError();
            },
          ),
          const SizedBox(height: 14),
        ],

        // Host a Room Card
        _GlassCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.sensors_rounded,
                    color: AppColors.accentLavender,
                    size: 20,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Host a Jam Room',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.plusJakartaSans(
                        color: Colors.white,
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                _lobbyMode == JamTransportMode.onlineRoomCode
                    ? 'Generates a unique room code. Everyone in the room syncs to your playback.'
                    : 'Starts a direct LAN WebSocket server on port 8765 for nearby Wi-Fi devices.',
                style: GoogleFonts.plusJakartaSans(
                  color: AppColors.textSecondary,
                  fontSize: 12.5,
                  height: 1.4,
                ),
              ),
              if (currentTrack != null) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.05),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.music_note_rounded,
                        size: 16,
                        color: AppColors.accentMint,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Starting with: ${currentTrack.title} • ${currentTrack.artist}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.plusJakartaSans(
                            color: Colors.white.withValues(alpha: 0.85),
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 12),
              TextField(
                controller: _roomNameCtrl,
                enabled: !isConnecting,
                style: const TextStyle(color: Colors.white, fontSize: 14),
                decoration: _inputDecoration(
                  hint: 'Room name (optional, e.g. Late Night Chill)',
                  icon: Icons.edit_rounded,
                ),
              ),
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: isConnecting ? null : _handleCreateRoom,
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.liveCoral,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  icon: isConnecting
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.add_circle_outline_rounded, size: 19),
                  label: Text(
                    isConnecting ? 'Creating Room...' : 'Create Jam Room',
                    style: GoogleFonts.plusJakartaSans(
                      fontWeight: FontWeight.w700,
                      fontSize: 14,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // Join a Room Card
        _GlassCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.group_add_rounded,
                    color: AppColors.accentMint,
                    size: 20,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Join a Room',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.plusJakartaSans(
                        color: Colors.white,
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                _lobbyMode == JamTransportMode.onlineRoomCode
                    ? 'Enter your friend’s JAM room code to join up to 10 listeners live.'
                    : 'Enter the host device’s IP address & port shown in their P2P room.',
                style: GoogleFonts.plusJakartaSans(
                  color: AppColors.textSecondary,
                  fontSize: 12.5,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _joinCodeCtrl,
                enabled: !isConnecting,
                textCapitalization: _lobbyMode == JamTransportMode.onlineRoomCode
                    ? TextCapitalization.characters
                    : TextCapitalization.none,
                style: const TextStyle(color: Colors.white, fontSize: 14),
                onSubmitted: (_) => _handleJoinRoom(),
                decoration: _inputDecoration(
                  hint: _lobbyMode == JamTransportMode.onlineRoomCode
                      ? 'Enter room code (e.g. JAM-7K9P)'
                      : 'Host IP:Port (e.g. 192.168.1.42:8765)',
                  icon: Icons.vpn_key_rounded,
                ),
              ),
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: isConnecting ? null : _handleJoinRoom,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    side: BorderSide(color: AppColors.accentMint.withValues(alpha: 0.55)),
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  icon: const Icon(Icons.login_rounded, size: 19),
                  label: Text(
                    isConnecting ? 'Joining...' : 'Join Room',
                    style: GoogleFonts.plusJakartaSans(
                      fontWeight: FontWeight.w700,
                      fontSize: 14,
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
  // Active Jam Room
  // ---------------------------------------------------------------------------

  Widget _buildActiveRoom(
    BuildContext context,
    JamSessionState jamState,
    double bottomPadding,
  ) {
    final playerPos = ref.watch(meloPlayerProvider.select((s) => s.position));
    final playerPlaying = ref.watch(meloPlayerProvider.select((s) => s.isPlaying));
    final myUserId = ref.watch(authControllerProvider.select((s) => s.user?.id ?? 'local_user'));
    final activeTrack = jamState.syncedTrack;
    final durationMs = math.max(1, activeTrack?.duration.inMilliseconds ?? 180000);
    final displayPosMs = jamState.isHost
        ? (_pendingHostSeekMs?.round() ?? playerPos.inMilliseconds)
        : jamState.syncedPositionMs;
    final sliderMax = durationMs.toDouble();
    final sliderVal = displayPosMs.clamp(0, durationMs).toDouble();

    return ListView(
      key: const ValueKey('jam_active_room'),
      padding: EdgeInsets.fromLTRB(18, 12, 18, 140 + bottomPadding),
      children: [
        // Room Header + Copy/Share + Leave/Close
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    jamState.roomName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.plusJakartaSans(
                      color: Colors.white,
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      InkWell(
                        onTap: () => _copyRoomCode(jamState.roomCode),
                        borderRadius: BorderRadius.circular(10),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.glassPill,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: AppColors.glassStroke),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                jamState.roomCode,
                                style: GoogleFonts.jetBrainsMono(
                                  color: AppColors.accentLavender,
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(width: 6),
                              const Icon(
                                Icons.copy_rounded,
                                size: 13,
                                color: AppColors.textSecondary,
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      IconButton(
                        tooltip: 'Share invite',
                        onPressed: () => _shareRoomCode(jamState),
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(
                          Icons.share_rounded,
                          size: 18,
                          color: Colors.white70,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            PressBounce(
              onTap: () => _confirmLeaveOrClose(jamState),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: AppColors.liveCoral.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: AppColors.liveCoral.withValues(alpha: 0.4),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      jamState.isHost
                          ? Icons.power_settings_new_rounded
                          : Icons.exit_to_app_rounded,
                      color: AppColors.liveCoral,
                      size: 16,
                    ),
                    const SizedBox(width: 5),
                    Text(
                      jamState.isHost ? 'End' : 'Leave',
                      style: GoogleFonts.plusJakartaSans(
                        color: AppColors.liveCoral,
                        fontWeight: FontWeight.w700,
                        fontSize: 12.5,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),

        // Sync & Connection Banner
        _SyncStatusBanner(jamState: jamState),

        if (jamState.errorMessage != null && jamState.errorMessage!.isNotEmpty) ...[
          const SizedBox(height: 10),
          _ErrorBanner(
            message: jamState.errorMessage!,
            onDismiss: () => ref.read(jamSessionProvider.notifier).clearError(),
          ),
        ],
        const SizedBox(height: 14),

        // Synced Deck Card (Host-only controls vs Guest Read-Only Indicator)
        _GlassCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  _TrackArtworkBox(coverUrl: activeTrack?.coverUrl ?? ''),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: jamState.isHost
                                ? AppColors.liveCoral.withValues(alpha: 0.18)
                                : AppColors.accentMint.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            jamState.isHost
                                ? 'HOST DECK • BROADCASTING'
                                : 'SYNCED WITH ${jamState.hostName.toUpperCase()}',
                            style: GoogleFonts.plusJakartaSans(
                              color: jamState.isHost
                                  ? AppColors.liveCoral
                                  : AppColors.accentMint,
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.6,
                            ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          activeTrack?.title ?? 'No song selected yet',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.plusJakartaSans(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          activeTrack?.artist ??
                              (jamState.isHost
                                  ? 'Play any song or add to queue below'
                                  : 'Waiting for host to play a song'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.plusJakartaSans(
                            color: AppColors.textSecondary,
                            fontSize: 12.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),

              SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  trackHeight: 3.5,
                  thumbShape: RoundSliderThumbShape(
                    enabledThumbRadius: jamState.isHost ? 6 : 0,
                  ),
                  overlayShape: SliderComponentShape.noOverlay,
                  activeTrackColor: AppColors.liveCoral,
                  inactiveTrackColor: AppColors.seekTrackInactive,
                  disabledActiveTrackColor: AppColors.accentMint,
                  disabledInactiveTrackColor: AppColors.seekTrackInactive,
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
                      color: AppColors.textTimestamp,
                      fontSize: 11,
                    ),
                  ),
                  Text(
                    _formatMs(durationMs),
                    style: GoogleFonts.jetBrainsMono(
                      color: AppColors.textTimestamp,
                      fontSize: 11,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),

              if (jamState.isHost)
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    IconButton(
                      onPressed: () =>
                          ref.read(jamSessionProvider.notifier).hostSkipPrevious(),
                      icon: const Icon(Icons.skip_previous_rounded, size: 30),
                      color: Colors.white,
                    ),
                    const SizedBox(width: 14),
                    GestureDetector(
                      onTap: () =>
                          ref.read(jamSessionProvider.notifier).hostPlayPause(),
                      child: Container(
                        width: 52,
                        height: 52,
                        decoration: const BoxDecoration(
                          shape: BoxShape.circle,
                          color: Colors.white,
                        ),
                        child: Icon(
                          playerPlaying
                              ? Icons.pause_rounded
                              : Icons.play_arrow_rounded,
                          color: AppColors.textDark,
                          size: 30,
                        ),
                      ),
                    ),
                    const SizedBox(width: 14),
                    IconButton(
                      onPressed: () =>
                          ref.read(jamSessionProvider.notifier).hostSkipNext(),
                      icon: const Icon(Icons.skip_next_rounded, size: 30),
                      color: Colors.white,
                    ),
                  ],
                )
              else
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.05),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(
                        Icons.lock_clock_rounded,
                        size: 15,
                        color: AppColors.accentMint,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        'Host controls playback • Your audio stays synced',
                        style: GoogleFonts.plusJakartaSans(
                          color: AppColors.textSecondary,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // Listeners Roster (real members up to 10, invite via room code)
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              'Listeners (${jamState.participants.length} / ${jamState.maxParticipants})',
              style: GoogleFonts.plusJakartaSans(
                color: Colors.white,
                fontSize: 15,
                fontWeight: FontWeight.w700,
              ),
            ),
            TextButton.icon(
              onPressed: () => _copyRoomCode(jamState.roomCode),
              icon: const Icon(Icons.person_add_alt_1_rounded, size: 16),
              label: const Text('Invite Code'),
            ),
          ],
        ),
        SizedBox(
          height: 66,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: jamState.participants.length,
            separatorBuilder: (_, __) => const SizedBox(width: 10),
            itemBuilder: (_, index) {
              final p = jamState.participants[index];
              return Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: AppColors.elevatedCard,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: p.isHost
                        ? AppColors.liveCoral.withValues(alpha: 0.45)
                        : AppColors.glassStroke,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Stack(
                      children: [
                        CircleAvatar(
                          radius: 17,
                          backgroundColor: AppColors.glassPill,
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
                        Positioned(
                          right: 0,
                          bottom: 0,
                          child: Container(
                            width: 9,
                            height: 9,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: p.isOnline
                                  ? AppColors.accentMint
                                  : Colors.amber,
                              border: Border.all(
                                color: AppColors.elevatedCard,
                                width: 1.5,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(width: 9),
                    Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              p.name,
                              style: GoogleFonts.plusJakartaSans(
                                color: Colors.white,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            if (p.isHost) ...[
                              const SizedBox(width: 5),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 5,
                                  vertical: 1,
                                ),
                                decoration: BoxDecoration(
                                  color: AppColors.liveCoral.withValues(alpha: 0.2),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  'HOST',
                                  style: GoogleFonts.plusJakartaSans(
                                    color: AppColors.liveCoral,
                                    fontSize: 9,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                        Text(
                          p.isOnline ? '${p.latencyMs}ms' : 'reconnecting...',
                          style: GoogleFonts.jetBrainsMono(
                            color: AppColors.textTimestamp,
                            fontSize: 10.5,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 18),

        // Shared Queue
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              'Shared Queue (${jamState.sharedQueue.length})',
              style: GoogleFonts.plusJakartaSans(
                color: Colors.white,
                fontSize: 15,
                fontWeight: FontWeight.w700,
              ),
            ),
            FilledButton.tonalIcon(
              onPressed: _openSongQueuePicker,
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.glassPill,
                foregroundColor: Colors.white,
              ),
              icon: const Icon(Icons.add_rounded, size: 17),
              label: const Text('Add Song'),
            ),
          ],
        ),
        const SizedBox(height: 10),
        if (jamState.sharedQueue.isEmpty)
          _GlassCard(
            child: Center(
              child: Text(
                'Queue is empty. Tap "Add Song" to add tracks for the room.',
                style: GoogleFonts.plusJakartaSans(
                  color: AppColors.textSecondary,
                  fontSize: 12.5,
                ),
              ),
            ),
          )
        else
          ...jamState.sharedQueue.map((item) {
            final isNow = item.track.id == jamState.syncedTrackId;
            final canRemove = jamState.isHost || item.addedByUserId == myUserId;
            return Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: isNow
                    ? AppColors.liveCoral.withValues(alpha: 0.12)
                    : AppColors.elevatedCard,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: isNow
                      ? AppColors.liveCoral.withValues(alpha: 0.35)
                      : AppColors.glassStroke,
                ),
              ),
              child: Row(
                children: [
                  _TrackArtworkBox(coverUrl: item.track.coverUrl, size: 46),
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
                            fontWeight: FontWeight.w700,
                            fontSize: 13.5,
                          ),
                        ),
                        Text(
                          '${item.track.artist} • Added by ${item.addedBy}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.plusJakartaSans(
                            color: AppColors.textSecondary,
                            fontSize: 11.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Upvote',
                    onPressed: () => ref
                        .read(jamSessionProvider.notifier)
                        .upvoteSong(item.track.id),
                    icon: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.arrow_upward_rounded,
                          size: 16,
                          color: AppColors.accentLavender,
                        ),
                        const SizedBox(width: 2),
                        Text(
                          '${item.upvotes}',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (canRemove && !isNow)
                    IconButton(
                      tooltip: 'Remove from queue',
                      onPressed: () => ref
                          .read(jamSessionProvider.notifier)
                          .removeSongFromQueue(item.track.id),
                      icon: const Icon(
                        Icons.close_rounded,
                        size: 17,
                        color: AppColors.textSecondary,
                      ),
                    ),
                ],
              ),
            );
          }),
        const SizedBox(height: 16),

        // Quick Reactions & Room Chat
        Text(
          'Live Vibes & Chat',
          style: GoogleFonts.plusJakartaSans(
            color: Colors.white,
            fontSize: 15,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          children: ['🔥', '❤️', '🎧', '✨', '🙌', '💥'].map((emoji) {
            return PressBounce(
              onTap: () => ref
                  .read(jamSessionProvider.notifier)
                  .triggerEmojiReaction(emoji),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                decoration: BoxDecoration(
                  color: AppColors.elevatedCard,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppColors.glassStroke),
                ),
                child: Text(emoji, style: const TextStyle(fontSize: 17)),
              ),
            );
          }).toList(),
        ),
        const SizedBox(height: 12),

        _GlassCard(
          child: Column(
            children: [
              if (jamState.chatMessages.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  child: Text(
                    'Say hello to the room...',
                    style: GoogleFonts.plusJakartaSans(
                      color: AppColors.textSecondary,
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
                                color: AppColors.accentLavender,
                                fontWeight: FontWeight.w700,
                                fontSize: 12.5,
                              ),
                            ),
                            Expanded(
                              child: Text(
                                m.message,
                                style: GoogleFonts.plusJakartaSans(
                                  color: Colors.white,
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
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _chatCtrl,
                      style: const TextStyle(color: Colors.white, fontSize: 13.5),
                      onSubmitted: (val) {
                        if (val.trim().isEmpty) return;
                        ref.read(jamSessionProvider.notifier).sendChatMessage(val);
                        _chatCtrl.clear();
                      },
                      decoration: _inputDecoration(
                        hint: 'Send a message to the room...',
                        icon: Icons.chat_bubble_outline_rounded,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filled(
                    onPressed: () {
                      final txt = _chatCtrl.text.trim();
                      if (txt.isEmpty) return;
                      ref.read(jamSessionProvider.notifier).sendChatMessage(txt);
                      _chatCtrl.clear();
                    },
                    style: IconButton.styleFrom(
                      backgroundColor: AppColors.liveCoral,
                      foregroundColor: Colors.white,
                    ),
                    icon: const Icon(Icons.send_rounded, size: 18),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  InputDecoration _inputDecoration({
    required String hint,
    required IconData icon,
  }) {
    return InputDecoration(
      hintText: hint,
      hintStyle: const TextStyle(color: AppColors.textMuted, fontSize: 13),
      prefixIcon: Icon(icon, size: 18, color: AppColors.textSecondary),
      filled: true,
      fillColor: AppColors.glassPill,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: AppColors.glassStroke),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: AppColors.glassStroke),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: AppColors.accentLavender),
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
// Supporting Widgets
// -----------------------------------------------------------------------------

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
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
          decoration: BoxDecoration(
            color: selected
                ? Colors.white.withValues(alpha: 0.14)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 16,
                color: selected ? Colors.white : AppColors.textSecondary,
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.plusJakartaSans(
                    color: selected ? Colors.white : AppColors.textSecondary,
                    fontSize: 12.5,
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

class _GlassCard extends StatelessWidget {
  final Widget child;
  const _GlassCard({required this.child});

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AppColors.elevatedCard.withValues(alpha: 0.88),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: AppColors.glassStroke),
          ),
          child: child,
        ),
      ),
    );
  }
}

class _SyncStatusBanner extends StatelessWidget {
  final JamSessionState jamState;
  const _SyncStatusBanner({required this.jamState});

  @override
  Widget build(BuildContext context) {
    final isWarning =
        jamState.hostDisconnected ||
        jamState.connectionStatus == JamConnectionStatus.reconnecting;
    final tint = isWarning ? Colors.amber : AppColors.accentMint;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: tint.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: tint.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: [
          Icon(
            isWarning ? Icons.sync_problem_rounded : Icons.verified_rounded,
            size: 16,
            color: tint,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              jamState.driftSummary,
              style: GoogleFonts.plusJakartaSans(
                color: tint,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          Text(
            jamState.transportMode.shortLabel,
            style: GoogleFonts.jetBrainsMono(
              color: Colors.white70,
              fontSize: 11,
            ),
          ),
        ],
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
          const Icon(Icons.error_outline_rounded, color: AppColors.liveCoral, size: 18),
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
            icon: const Icon(Icons.close_rounded, size: 16, color: Colors.white70),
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
      color: AppColors.glassPill,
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
        color: AppColors.elevatedCard,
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
                prefixIcon: const Icon(Icons.search_rounded, color: Colors.white70),
                filled: true,
                fillColor: AppColors.glassPill,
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
              color: AppColors.liveCoral,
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
                      color: AppColors.liveCoral,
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
