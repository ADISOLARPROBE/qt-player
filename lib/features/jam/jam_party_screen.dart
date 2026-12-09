import 'dart:async';
import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/theme/app_colors.dart';
import '../../core/widgets/avatar_image.dart';
import '../../core/widgets/press_bounce.dart';
import '../../data/auth/auth_provider.dart';
import '../../data/jam/jam_sync_service.dart';
import '../../data/models/jam_session_model.dart';
import '../../data/models/music_track.dart';
import '../../data/playback/local_library_service.dart';
import '../../data/playback/melo_audio_handler.dart';
import '../../data/youtube/youtube_music_service.dart';

/// Real-time Jamming Party screen:
/// - Lobby (`!jamState.isActive`): Electric violet hero poster card with stacked white & translucent
///   pill CTAs (inspired by Reference 2).
/// - Active Room (`jamState.isActive`): Monochrome obsidian canvas with top queue strip, crisp white
///   hero deck card, overlapping listener avatars, hairline status rows, left-accent chat callout,
///   and numbered vertical timeline queue (inspired by Reference 1).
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
        backgroundColor: const Color(0xFF14141B),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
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
              backgroundColor: Colors.white,
              foregroundColor: const Color(0xFF0B0B0F),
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
      backgroundColor:
          jamState.isActive ? const Color(0xFF050507) : const Color(0xFF10091B),
      body: Stack(
        fit: StackFit.expand,
        children: [
          if (!jamState.isActive)
            Positioned(
              top: -90,
              left: -40,
              right: -40,
              height: 360,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: RadialGradient(
                      center: const Alignment(0, -0.35),
                      radius: 0.95,
                      colors: [
                        const Color(0xFF7B42FF).withValues(alpha: 0.34),
                        const Color(0xFF31145C).withValues(alpha: 0.16),
                        Colors.transparent,
                      ],
                    ),
                  ),
                ),
              ),
            ),
          SafeArea(
            bottom: false,
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 260),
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
  // Entry Lobby — Reference 2 Style (Violet Hero Poster Card + Stacked Pill CTAs)
  // ---------------------------------------------------------------------------

  Widget _buildLobby(
    BuildContext context,
    JamSessionState jamState,
    double bottomPadding,
  ) {
    final currentTrack = ref.watch(
      meloPlayerProvider.select((s) => s.currentTrack),
    );
    final userAvatarUrl = ref.watch(
      libraryProvider.select((s) => s.userAvatarUrl),
    );
    final activeError = _localValidationError ?? jamState.errorMessage;
    final isConnecting = jamState.isConnecting;

    return ListView(
      key: const ValueKey('jam_lobby'),
      physics: const BouncingScrollPhysics(
        parent: AlwaysScrollableScrollPhysics(),
      ),
      padding: EdgeInsets.fromLTRB(20, 14, 20, 190 + bottomPadding),
      children: [
        // Top Header ("Jam Party" + top-right capsule with share/avatar like Coach header)
        Row(
          children: [
            Expanded(
              child: Text(
                'Jam Party',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.plusJakartaSans(
                  color: Colors.white,
                  fontSize: 28,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.6,
                ),
              ),
            ),
            Container(
              padding: const EdgeInsets.fromLTRB(12, 5, 6, 5),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.09),
                borderRadius: BorderRadius.circular(24),
                border: Border.all(
                  color: Colors.white.withValues(alpha: 0.14),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    _lobbyMode == JamTransportMode.onlineRoomCode
                        ? Icons.public_rounded
                        : Icons.wifi_tethering_rounded,
                    size: 17,
                    color: Colors.white.withValues(alpha: 0.88),
                  ),
                  const SizedBox(width: 10),
                  ClipOval(
                    child: AvatarImage(
                      pathOrUrl: userAvatarUrl,
                      size: 30,
                      iconSize: 16,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),

        // Compact Mode Selector Row
        Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.06),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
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
        const SizedBox(height: 18),

        Text(
          'Session Pass',
          style: GoogleFonts.plusJakartaSans(
            color: Colors.white,
            fontSize: 15.5,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 12),

        // Luminous Violet Hero Poster Card (Reference 2)
        Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(32),
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomCenter,
              colors: [
                Color(0xFF7A4BFF),
                Color(0xFF8B63FF),
                Color(0xFFD0A9F9),
              ],
              stops: [0.0, 0.52, 1.0],
            ),
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.32),
              width: 1.1,
            ),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF6E3AFF).withValues(alpha: 0.36),
                blurRadius: 34,
                offset: const Offset(0, 16),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(31),
            child: CustomPaint(
              painter: _SubtleGridPainter(),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 22),
                child: Column(
                  children: [
                    // Top micro telemetry row (like 0% | Training Plan | 21.1K)
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Container(
                          width: 42,
                          height: 42,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.34),
                              width: 1.4,
                            ),
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            '10\nMAX',
                            textAlign: TextAlign.center,
                            style: GoogleFonts.jetBrainsMono(
                              color: Colors.white,
                              fontSize: 8.5,
                              height: 1.05,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        Flexible(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            child: Text(
                              _lobbyMode == JamTransportMode.onlineRoomCode
                                  ? 'Cloud Synced Room'
                                  : 'Direct Wi-Fi P2P',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.plusJakartaSans(
                                color: Colors.white.withValues(alpha: 0.90),
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                        Text(
                          'LIVE',
                          style: GoogleFonts.plusJakartaSans(
                            color: Colors.white,
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.5,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 26),

                    // Big Bold Display Headline
                    Text(
                      'LISTEN\nTOGETHER',
                      textAlign: TextAlign.center,
                      style: GoogleFonts.plusJakartaSans(
                        color: Colors.white,
                        fontSize: 38,
                        height: 0.96,
                        fontWeight: FontWeight.w900,
                        letterSpacing: -1.1,
                      ),
                    ),
                    const SizedBox(height: 14),

                    // Frosted Center Pill Badge
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 7,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.20),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.26),
                        ),
                      ),
                      child: Text(
                        currentTrack != null
                            ? 'Ready • ${currentTrack.title}'
                            : 'Up to 10 Listeners • Drift-Calibrated',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.plusJakartaSans(
                          color: Colors.white,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(height: 20),

                    Text(
                      _lobbyMode == JamTransportMode.onlineRoomCode
                          ? 'Host a synchronized room code or enter a friend’s invite below to listen in lockstep.'
                          : 'Broadcast lossless audio timing directly across nearby phones on the same Wi-Fi.',
                      textAlign: TextAlign.center,
                      style: GoogleFonts.plusJakartaSans(
                        color: Colors.white.withValues(alpha: 0.86),
                        fontSize: 12.5,
                        height: 1.4,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 22),

                    // Primary Solid White Pill Button ("Create Jam Room")
                    PressBounce(
                      onTap: isConnecting ? () {} : _handleCreateRoom,
                      child: Container(
                        width: double.infinity,
                        height: 52,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(26),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.14),
                              blurRadius: 12,
                              offset: const Offset(0, 4),
                            ),
                          ],
                        ),
                        child: isConnecting
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2.2,
                                  color: Color(0xFF191129),
                                ),
                              )
                            : Text(
                                'Create Jam Room',
                                style: GoogleFonts.plusJakartaSans(
                                  color: const Color(0xFF171026),
                                  fontSize: 15,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                      ),
                    ),
                    const SizedBox(height: 10),

                    // Secondary Translucent Frosted Pill Button ("Join Room")
                    PressBounce(
                      onTap: isConnecting ? () {} : _handleJoinRoom,
                      child: Container(
                        width: double.infinity,
                        height: 52,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.22),
                          borderRadius: BorderRadius.circular(26),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.52),
                            width: 1.2,
                          ),
                        ),
                        child: Text(
                          isConnecting ? 'Connecting...' : 'Join Room',
                          style: GoogleFonts.plusJakartaSans(
                            color: Colors.white,
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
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

        const SizedBox(height: 22),

        // Lower "Room Setup" notes & inputs (like "Coach Notes" below the hero card in Reference 2)
        Text(
          'Room Code & Setup',
          style: GoogleFonts.plusJakartaSans(
            color: Colors.white,
            fontSize: 16,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.06),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.12),
            ),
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
                      ? 'Invite code to join (e.g. JAM-7K9P)'
                      : 'Host IP:Port (e.g. 192.168.1.42:8765)',
                  icon: Icons.vpn_key_rounded,
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _roomNameCtrl,
                enabled: !isConnecting,
                style: GoogleFonts.plusJakartaSans(
                  color: Colors.white,
                  fontSize: 13.5,
                ),
                decoration: _inputDecoration(
                  hint: 'Custom room title when hosting (optional)',
                  icon: Icons.edit_outlined,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Active Jam Room — Reference 1 Style (Monochrome Pitch Black + Crisp White Hero
  // Card + Hairline Status Rows + Left-Bar Live Chat + Numbered Timeline Queue)
  // ---------------------------------------------------------------------------

  Widget _buildActiveRoom(
    BuildContext context,
    JamSessionState jamState,
    double bottomPadding,
  ) {
    final playerPos = ref.watch(meloPlayerProvider.select((s) => s.position));
    final playerPlaying =
        ref.watch(meloPlayerProvider.select((s) => s.isPlaying));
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

    final stripTracks = <MusicTrack>[
      if (activeTrack != null) activeTrack,
      ...jamState.sharedQueue
          .map((q) => q.track)
          .where((t) => t.id != activeTrack?.id),
    ].take(6).toList();

    final latestChat =
        jamState.chatMessages.isNotEmpty ? jamState.chatMessages.last : null;

    return Stack(
      children: [
        ListView(
          key: const ValueKey('jam_active_room'),
          physics: const BouncingScrollPhysics(
            parent: AlwaysScrollableScrollPhysics(),
          ),
          padding: EdgeInsets.fromLTRB(18, 10, 18, 200 + bottomPadding),
          children: [
            // 1. Minimal Monochrome Top Bar (Back/Room Name + Pill Action Button like "<- Austria ... [Map]")
            Row(
              children: [
                IconButton(
                  visualDensity: VisualDensity.compact,
                  onPressed: () => _confirmLeaveOrClose(jamState),
                  icon: const Icon(
                    Icons.arrow_back_rounded,
                    color: Colors.white,
                    size: 21,
                  ),
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    jamState.roomName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.plusJakartaSans(
                      color: Colors.white,
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Share invite',
                  visualDensity: VisualDensity.compact,
                  onPressed: () => _shareRoomCode(jamState),
                  icon: const Icon(
                    Icons.ios_share_rounded,
                    color: Colors.white70,
                    size: 19,
                  ),
                ),
                const SizedBox(width: 4),
                PressBounce(
                  onTap: () => _confirmLeaveOrClose(jamState),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 13,
                      vertical: 7,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFF15151A),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.20),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          jamState.isHost
                              ? Icons.power_settings_new_rounded
                              : Icons.logout_rounded,
                          size: 14,
                          color: Colors.white,
                        ),
                        const SizedBox(width: 5),
                        Text(
                          jamState.isHost ? 'End' : 'Leave',
                          style: GoogleFonts.plusJakartaSans(
                            color: Colors.white,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),

            // 2. Top Queue Thumbnail Strip (matching the mini rounded gallery strip in Reference 1)
            if (stripTracks.isNotEmpty) ...[
              const SizedBox(height: 12),
              SizedBox(
                height: 76,
                child: Center(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    physics: const BouncingScrollPhysics(),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        for (int i = 0; i < stripTracks.length; i++) ...[
                          if (i > 0) const SizedBox(width: 8),
                          _QueueStripThumb(
                            track: stripTracks[i],
                            isFocused: stripTracks[i].id == activeTrack?.id,
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ],
            const SizedBox(height: 14),

            if (jamState.errorMessage != null &&
                jamState.errorMessage!.isNotEmpty) ...[
              _ErrorBanner(
                message: jamState.errorMessage!,
                onDismiss: () =>
                    ref.read(jamSessionProvider.notifier).clearError(),
              ),
              const SizedBox(height: 12),
            ],

            // 3. Signature Crisp White Hero Card (Reference 1 centerpiece)
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xFFF7F7FA),
                borderRadius: BorderRadius.circular(26),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.45),
                    blurRadius: 24,
                    offset: const Offset(0, 10),
                  ),
                ],
              ),
              child: Column(
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Left Rounded Cover with Dark Timestamp Pill (like "-8°C" badge)
                      Stack(
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(18),
                            child: SizedBox(
                              width: 108,
                              height: 108,
                              child: (activeTrack != null &&
                                      activeTrack.coverUrl.isNotEmpty)
                                  ? CachedNetworkImage(
                                      imageUrl: activeTrack.coverUrl,
                                      fit: BoxFit.cover,
                                      errorWidget: (_, __, ___) =>
                                          _lightCardPlaceholder(),
                                    )
                                  : _lightCardPlaceholder(),
                            ),
                          ),
                          Positioned(
                            bottom: 7,
                            left: 7,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3.5,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFF0E0E12)
                                    .withValues(alpha: 0.88),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                _formatMs(displayPosMs),
                                style: GoogleFonts.jetBrainsMono(
                                  color: Colors.white,
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(width: 14),

                      // Right Track Details + Overlapping Avatars + Split Stat Pill
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const SizedBox(height: 2),
                            Text(
                              activeTrack?.title ?? 'Waiting for First Track',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.plusJakartaSans(
                                color: const Color(0xFF0D0D12),
                                fontSize: 16.5,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.3,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              activeTrack?.artist ??
                                  (jamState.isHost
                                      ? 'Pick a track below to start'
                                      : 'Hosted by ${jamState.hostName}'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.plusJakartaSans(
                                color: const Color(0xFF6E707C),
                                fontSize: 12.5,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                            const SizedBox(height: 10),

                            // Overlapping Participant Avatars + Heart Burst Trigger
                            Row(
                              children: [
                                _OverlappingAvatarStack(
                                  participants: jamState.participants,
                                ),
                                const SizedBox(width: 6),
                                GestureDetector(
                                  onTap: () => ref
                                      .read(jamSessionProvider.notifier)
                                      .triggerEmojiReaction('❤️'),
                                  child: const Text(
                                    '❤️',
                                    style: TextStyle(fontSize: 15),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),

                            // Split Light Pill (Listeners count | Copy Invite)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 9,
                                vertical: 7,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFFEBEBF0),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Row(
                                children: [
                                  const Icon(
                                    Icons.people_alt_outlined,
                                    size: 13,
                                    color: Color(0xFF555763),
                                  ),
                                  const SizedBox(width: 4),
                                  Expanded(
                                    child: Text(
                                      'Listeners (${jamState.participants.length} / ${jamState.maxParticipants})',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: GoogleFonts.plusJakartaSans(
                                        color: const Color(0xFF23242B),
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                  Container(
                                    width: 1,
                                    height: 12,
                                    margin: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                    ),
                                    color: const Color(0xFFD0D1DA),
                                  ),
                                  GestureDetector(
                                    onTap: () =>
                                        _copyRoomCode(jamState.roomCode),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        const Icon(
                                          Icons.copy_rounded,
                                          size: 12,
                                          color: Color(0xFF454752),
                                        ),
                                        const SizedBox(width: 3),
                                        Text(
                                          'Invite',
                                          style: GoogleFonts.plusJakartaSans(
                                            color: const Color(0xFF23242B),
                                            fontSize: 10.5,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),

                  // Scrubber + Host Controls (or Guest Read-Only Lock Pill)
                  SliderTheme(
                    data: SliderTheme.of(context).copyWith(
                      trackHeight: 3,
                      thumbShape: RoundSliderThumbShape(
                        enabledThumbRadius: jamState.isHost ? 5.5 : 0,
                      ),
                      overlayShape: SliderComponentShape.noOverlay,
                      activeTrackColor: const Color(0xFF111116),
                      inactiveTrackColor: const Color(0xFFD8D8E0),
                      disabledActiveTrackColor: const Color(0xFF111116),
                      disabledInactiveTrackColor: const Color(0xFFD8D8E0),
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
                              ref.read(jamSessionProvider.notifier).hostSeekTo(
                                    Duration(milliseconds: v.round()),
                                  );
                            }
                          : null,
                    ),
                  ),
                  const SizedBox(height: 6),

                  if (jamState.isHost)
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          onPressed: () => ref
                              .read(jamSessionProvider.notifier)
                              .hostSkipPrevious(),
                          icon: const Icon(
                            Icons.skip_previous_rounded,
                            size: 26,
                            color: Color(0xFF111116),
                          ),
                        ),
                        const SizedBox(width: 12),
                        GestureDetector(
                          onTap: () => ref
                              .read(jamSessionProvider.notifier)
                              .hostPlayPause(),
                          child: Container(
                            width: 44,
                            height: 44,
                            decoration: const BoxDecoration(
                              shape: BoxShape.circle,
                              color: Color(0xFF111116),
                            ),
                            child: Icon(
                              playerPlaying
                                  ? Icons.pause_rounded
                                  : Icons.play_arrow_rounded,
                              color: Colors.white,
                              size: 24,
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          onPressed: () => ref
                              .read(jamSessionProvider.notifier)
                              .hostSkipNext(),
                          icon: const Icon(
                            Icons.skip_next_rounded,
                            size: 26,
                            color: Color(0xFF111116),
                          ),
                        ),
                      ],
                    )
                  else
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 7,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFEBEBF0),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Icon(
                            Icons.lock_clock_rounded,
                            size: 14,
                            color: Color(0xFF343640),
                          ),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              'Host controls playback • Your audio stays synced',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.plusJakartaSans(
                                color: const Color(0xFF343640),
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 18),

            // 4. Clean Key-Value Hairline Table (like Skipass status / Pass duration / Accommodation)
            _MetadataRow(
              label: 'Sync status',
              value: jamState.driftSummary,
              highlightWarning: jamState.hostDisconnected ||
                  jamState.connectionStatus == JamConnectionStatus.reconnecting,
            ),
            _MetadataRow(
              label: 'Room code',
              value: jamState.roomCode,
              onTap: () => _copyRoomCode(jamState.roomCode),
              trailingIcon: Icons.copy_rounded,
            ),
            _MetadataRow(
              label: 'Host deck',
              value:
                  '${jamState.isHost ? 'You' : jamState.hostName} • ${jamState.transportMode.shortLabel}',
              showBottomDivider: false,
            ),
            const SizedBox(height: 14),

            // 5. Left-Accent Bar Live Chat & Emoji Callout (matching Senso-ji quote callout in Reference 1)
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    width: 3.5,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      latestChat != null
                          ? '${latestChat.senderName}: ${latestChat.message}'
                          : 'Send a live note or tap a reaction below — everyone in ${jamState.roomName} sees it instantly.',
                      style: GoogleFonts.plusJakartaSans(
                        color: Colors.white.withValues(alpha: 0.78),
                        fontSize: 12.5,
                        height: 1.4,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),

            // Compact Reaction Strip + Inline Chat Input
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
                          color: const Color(0xFF14141A),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.10),
                          ),
                        ),
                        child:
                            Text(emoji, style: const TextStyle(fontSize: 15)),
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _chatCtrl,
                    style: const TextStyle(color: Colors.white, fontSize: 13),
                    onSubmitted: (val) {
                      if (val.trim().isEmpty) return;
                      ref
                          .read(jamSessionProvider.notifier)
                          .sendChatMessage(val);
                      _chatCtrl.clear();
                    },
                    decoration: _inputDecoration(
                      hint: 'Message the room...',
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
                    backgroundColor: Colors.white,
                    foregroundColor: const Color(0xFF0A0A0E),
                  ),
                  icon: const Icon(Icons.arrow_upward_rounded, size: 18),
                ),
              ],
            ),
            const SizedBox(height: 24),

            // 6. Numbered Vertical Timeline Queue (matching "Visit Log" 1 — 2 in Reference 1)
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Shared Queue',
                  style: GoogleFonts.plusJakartaSans(
                    color: Colors.white,
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.queue_music_rounded,
                      size: 15,
                      color: Color(0xFF7B7D8A),
                    ),
                    const SizedBox(width: 5),
                    Text(
                      '${jamState.sharedQueue.length} tracks',
                      style: GoogleFonts.plusJakartaSans(
                        color: const Color(0xFF7B7D8A),
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 14),

            if (jamState.sharedQueue.isEmpty)
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: const Color(0xFF141419),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.08),
                  ),
                ),
                child: Center(
                  child: Text(
                    'No tracks queued yet — tap "Add Song" below.',
                    style: GoogleFonts.plusJakartaSans(
                      color: const Color(0xFF8A8C99),
                      fontSize: 12.5,
                    ),
                  ),
                ),
              )
            else
              for (int i = 0; i < jamState.sharedQueue.length; i++)
                _TimelineQueueRow(
                  index: i + 1,
                  isLast: i == jamState.sharedQueue.length - 1,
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
          ],
        ),

        // Floating White Pill CTA at bottom ("Open Skipass" style in Reference 1)
        Positioned(
          left: 0,
          right: 0,
          bottom: 136 + bottomPadding,
          child: Center(
            child: PressBounce(
              onTap: _openSongQueuePicker,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 22,
                  vertical: 12,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFFF5F5F8),
                  borderRadius: BorderRadius.circular(26),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.52),
                      blurRadius: 20,
                      offset: const Offset(0, 8),
                    ),
                  ],
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.add_rounded,
                      size: 18,
                      color: Color(0xFF0C0C10),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      'Add Song',
                      style: GoogleFonts.plusJakartaSans(
                        color: const Color(0xFF0C0C10),
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _lightCardPlaceholder() {
    return Container(
      color: const Color(0xFFE2E2EA),
      child: const Icon(
        Icons.music_note_rounded,
        color: Color(0xFF6E707E),
        size: 34,
      ),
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
        fontSize: 12.5,
      ),
      prefixIcon: Icon(
        icon,
        size: 17,
        color: Colors.white.withValues(alpha: 0.62),
      ),
      filled: true,
      fillColor: Colors.white.withValues(alpha: 0.06),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.10)),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.10)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.42)),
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
// Supporting Visual Components
// -----------------------------------------------------------------------------

class _SubtleGridPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.white.withValues(alpha: 0.065)
      ..strokeWidth = 0.7;
    const step = 22.0;
    for (double x = 0; x < size.width; x += step) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
    }
    for (double y = 0; y < size.height; y += step) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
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
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 8),
          decoration: BoxDecoration(
            color: selected
                ? Colors.white.withValues(alpha: 0.16)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 15,
                color: selected
                    ? Colors.white
                    : Colors.white.withValues(alpha: 0.60),
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.plusJakartaSans(
                    color: selected
                        ? Colors.white
                        : Colors.white.withValues(alpha: 0.65),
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

class _QueueStripThumb extends StatelessWidget {
  final MusicTrack track;
  final bool isFocused;

  const _QueueStripThumb({
    required this.track,
    required this.isFocused,
  });

  @override
  Widget build(BuildContext context) {
    final w = isFocused ? 58.0 : 46.0;
    final h = isFocused ? 72.0 : 56.0;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      width: w,
      height: h,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(13),
        border: Border.all(
          color: isFocused
              ? Colors.white
              : Colors.white.withValues(alpha: 0.14),
          width: isFocused ? 1.8 : 1.0,
        ),
      ),
      child: Opacity(
        opacity: isFocused ? 1.0 : 0.55,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(11.5),
          child: track.coverUrl.isNotEmpty
              ? CachedNetworkImage(
                  imageUrl: track.coverUrl,
                  fit: BoxFit.cover,
                  errorWidget: (_, __, ___) =>
                      Container(color: const Color(0xFF1A1A22)),
                )
              : Container(
                  color: const Color(0xFF1A1A22),
                  child: const Icon(
                    Icons.music_note_rounded,
                    color: Colors.white54,
                    size: 18,
                  ),
                ),
        ),
      ),
    );
  }
}

class _OverlappingAvatarStack extends StatelessWidget {
  final List<JamParticipant> participants;

  const _OverlappingAvatarStack({required this.participants});

  @override
  Widget build(BuildContext context) {
    final visible = participants.take(5).toList();
    if (visible.isEmpty) return const SizedBox.shrink();

    const size = 26.0;
    const overlap = 18.0;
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
                  color: const Color(0xFF20212A),
                  border: Border.all(
                    color: const Color(0xFFF7F7FA),
                    width: 2,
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
          fontSize: 10.5,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}

class _MetadataRow extends StatelessWidget {
  final String label;
  final String value;
  final bool showBottomDivider;
  final bool highlightWarning;
  final VoidCallback? onTap;
  final IconData? trailingIcon;

  const _MetadataRow({
    required this.label,
    required this.value,
    this.showBottomDivider = true,
    this.highlightWarning = false,
    this.onTap,
    this.trailingIcon,
  });

  @override
  Widget build(BuildContext context) {
    final row = Padding(
      padding: const EdgeInsets.symmetric(vertical: 11),
      child: Row(
        children: [
          Text(
            label,
            style: GoogleFonts.plusJakartaSans(
              color: const Color(0xFF7B7D8A),
              fontSize: 13,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                Flexible(
                  child: Text(
                    value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.right,
                    style: GoogleFonts.plusJakartaSans(
                      color: highlightWarning ? Colors.amber : Colors.white,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (trailingIcon != null) ...[
                  const SizedBox(width: 6),
                  Icon(
                    trailingIcon,
                    size: 13,
                    color: Colors.white70,
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );

    return Column(
      children: [
        if (onTap != null)
          InkWell(onTap: onTap, child: row)
        else
          row,
        if (showBottomDivider)
          Divider(
            height: 1,
            thickness: 0.7,
            color: Colors.white.withValues(alpha: 0.09),
          ),
      ],
    );
  }
}

class _TimelineQueueRow extends StatelessWidget {
  final int index;
  final bool isLast;
  final JamQueueItem item;
  final bool isNowPlaying;
  final bool canRemove;
  final VoidCallback onUpvote;
  final VoidCallback onRemove;

  const _TimelineQueueRow({
    required this.index,
    required this.isLast,
    required this.item,
    required this.isNowPlaying,
    required this.canRemove,
    required this.onUpvote,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Left numbered timeline node + vertical connector
          SizedBox(
            width: 32,
            child: Column(
              children: [
                Container(
                  width: 28,
                  height: 28,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: isNowPlaying
                        ? Colors.white
                        : const Color(0xFF191920),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.14),
                    ),
                  ),
                  child: Text(
                    '$index',
                    style: GoogleFonts.plusJakartaSans(
                      color: isNowPlaying
                          ? const Color(0xFF0A0A0E)
                          : Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (!isLast)
                  Expanded(
                    child: Container(
                      width: 1.2,
                      margin: const EdgeInsets.symmetric(vertical: 4),
                      color: Colors.white.withValues(alpha: 0.12),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 10),

          // Dark Rounded Queue Card (matching "Chez Vrony" card in Reference 1)
          Expanded(
            child: Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFF15151B),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: isNowPlaying
                      ? Colors.white.withValues(alpha: 0.28)
                      : Colors.white.withValues(alpha: 0.07),
                ),
              ),
              child: Row(
                children: [
                  _TrackArtworkBox(coverUrl: item.track.coverUrl, size: 54),
                  const SizedBox(width: 12),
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
                          item.track.artist,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.plusJakartaSans(
                            color: const Color(0xFF7D7F8D),
                            fontSize: 11.5,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            Container(
                              width: 18,
                              height: 18,
                              alignment: Alignment.center,
                              decoration: const BoxDecoration(
                                shape: BoxShape.circle,
                                color: Color(0xFF282936),
                              ),
                              child: Text(
                                item.addedBy.isNotEmpty
                                    ? item.addedBy[0].toUpperCase()
                                    : '?',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                item.addedBy,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.plusJakartaSans(
                                  color: Colors.white70,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  InkWell(
                    onTap: onUpvote,
                    borderRadius: BorderRadius.circular(10),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.arrow_upward_rounded,
                            size: 13,
                            color: Colors.white,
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
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: 'Remove',
                      onPressed: onRemove,
                      icon: const Icon(
                        Icons.close_rounded,
                        size: 16,
                        color: Color(0xFF8A8C99),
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

class _ErrorBanner extends StatelessWidget {
  final String message;
  final VoidCallback onDismiss;
  const _ErrorBanner({required this.message, required this.onDismiss});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.liveCoral.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.liveCoral.withValues(alpha: 0.48)),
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
      color: const Color(0xFF22222B),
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
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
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
