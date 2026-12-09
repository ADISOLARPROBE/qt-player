import 'dart:async';
import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:video_player/video_player.dart';

import '../../core/theme/artwork_palette.dart';
import '../../core/widgets/press_bounce.dart';
import '../../data/models/music_track.dart';
import '../../data/playback/local_library_service.dart';
import '../../data/playback/melo_audio_handler.dart';
import '../../data/youtube/youtube_music_service.dart';
import '../library/add_to_playlist_sheet.dart';
import '../library/artist_detail_screen.dart';
import 'audio_lab_eq_sheet.dart';
import 'immersive_lyrics_sheet.dart';

/// Minimal Pitch-Dark Full-Screen Music Player inspired by the clean 3-card square cover
/// + tactile dark pill transport reference aesthetic:
/// - Pitch-black `#060608` canvas with warm artwork-reactive radial glow
/// - Swipeable 3-card rounded square cover / synced video stage (adjacent queue tracks peek on sides)
/// - Crisp centered title & artist + sleek minimal scrubber
/// - Tactile dark circle + pill transport row (`⏪   [ ▶ / ⏸ ]   ⏩`) + quick Lyrics, EQ & Queue pills
class NowPlayingScreen extends ConsumerStatefulWidget {
  const NowPlayingScreen({super.key});

  @override
  ConsumerState<NowPlayingScreen> createState() => _NowPlayingScreenState();
}

class _NowPlayingScreenState extends ConsumerState<NowPlayingScreen> {
  VideoPlayerController? _videoController;
  String? _videoTrackId;
  bool _videoReady = false;
  bool _enableVideoCanvas = false;
  double? _dragFraction;
  double _swipeDx = 0.0;

  @override
  void dispose() {
    _disposeVideo();
    super.dispose();
  }

  void _disposeVideo() {
    final old = _videoController;
    _videoController = null;
    _videoReady = false;
    if (old != null) {
      unawaited(old.dispose());
    }
  }

  Future<void> _syncBackgroundVideo(MusicTrack track, bool isPlaying) async {
    if (kIsWeb || !_enableVideoCanvas || track.source != TrackSource.youtube) {
      if (_videoTrackId != null) {
        _videoTrackId = null;
        if (mounted) setState(_disposeVideo);
      }
      return;
    }

    if (_videoTrackId == track.id) {
      final vc = _videoController;
      if (vc != null && _videoReady) {
        if (isPlaying && !vc.value.isPlaying) {
          unawaited(vc.play());
        } else if (!isPlaying && vc.value.isPlaying) {
          unawaited(vc.pause());
        }
      }
      return;
    }

    _videoTrackId = track.id;
    _disposeVideo();

    try {
      final ytm = ref.read(youtubeMusicServiceProvider);
      final resolved = await ytm.resolveVideoStream(track.id);
      if (!mounted || _videoTrackId != track.id || resolved == null) return;

      final controller = VideoPlayerController.networkUrl(
        Uri.parse(resolved.url),
        httpHeaders: resolved.headers,
        videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
      );
      _videoController = controller;
      await controller.initialize();
      if (!mounted || _videoTrackId != track.id) {
        await controller.dispose();
        return;
      }
      await controller.setVolume(0);
      await controller.setLooping(true);
      final currentPos = ref.read(meloPlayerProvider).position;
      await controller.seekTo(currentPos);
      if (ref.read(meloPlayerProvider).isPlaying) {
        await controller.play();
      }
      setState(() => _videoReady = true);
    } catch (_) {
      // Cleanly fall back to crisp square album cover
    }
  }

  String _formatDuration(Duration d) {
    final secs = math.max(0, d.inSeconds);
    final m = secs ~/ 60;
    final s = (secs % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  void _showUpNextSheet(
    BuildContext context,
    List<MusicTrack> queue,
    String activeId,
    MeloPlayerController playerCtrl,
  ) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) => Container(
        height: MediaQuery.of(ctx).size.height * 0.62,
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
        decoration: BoxDecoration(
          color: const Color(0xFF111116),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
          border: Border(
            top: BorderSide(color: Colors.white.withValues(alpha: 0.10)),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 38,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.white24,
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'Up Next (${queue.length})',
              style: GoogleFonts.plusJakartaSans(
                color: Colors.white,
                fontSize: 17,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 10),
            Expanded(
              child: ListView.builder(
                physics: const BouncingScrollPhysics(),
                itemCount: queue.length,
                itemBuilder: (_, idx) {
                  final item = queue[idx];
                  final active = item.id == activeId;
                  return ListTile(
                    contentPadding: EdgeInsets.zero,
                    onTap: () {
                      Navigator.of(ctx).pop();
                      playerCtrl.playTrack(item, newQueue: queue);
                    },
                    leading: ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: SizedBox(
                        width: 46,
                        height: 46,
                        child: item.coverUrl.isNotEmpty
                            ? CachedNetworkImage(
                                imageUrl: item.coverUrl,
                                fit: BoxFit.cover,
                                errorWidget: (_, __, ___) =>
                                    Container(color: const Color(0xFF1D1D26)),
                              )
                            : Container(color: const Color(0xFF1D1D26)),
                      ),
                    ),
                    title: Text(
                      item.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.plusJakartaSans(
                        color: Colors.white,
                        fontSize: 13.5,
                        fontWeight: active ? FontWeight.w800 : FontWeight.w600,
                      ),
                    ),
                    subtitle: Text(
                      item.channelName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.plusJakartaSans(
                        color: const Color(0xFF7D7F8E),
                        fontSize: 11.5,
                      ),
                    ),
                    trailing: active
                        ? const Icon(
                            Icons.equalizer_rounded,
                            color: Colors.white,
                            size: 18,
                          )
                        : Text(
                            item.formattedDuration,
                            style: GoogleFonts.jetBrainsMono(
                              color: const Color(0xFF7D7F8E),
                              fontSize: 11,
                            ),
                          ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showMoreOptions(BuildContext context, MusicTrack track) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
        decoration: BoxDecoration(
          color: const Color(0xFF13131A),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
          border: Border(
            top: BorderSide(color: Colors.white.withValues(alpha: 0.10)),
          ),
        ),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 38,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.22),
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
              const SizedBox(height: 16),
              _SheetOptionRow(
                icon: Icons.playlist_add_rounded,
                label: 'Add to Playlist',
                onTap: () {
                  Navigator.of(ctx).pop();
                  AddToPlaylistSheet.show(context, track);
                },
              ),
              _SheetOptionRow(
                icon: Icons.lyrics_outlined,
                label: 'Immersive Lyrics',
                onTap: () {
                  Navigator.of(ctx).pop();
                  ImmersiveLyricsSheet.show(context, track: track);
                },
              ),
              _SheetOptionRow(
                icon: Icons.tune_rounded,
                label: 'Equalizer & Studio DSP',
                onTap: () {
                  Navigator.of(ctx).pop();
                  AudioLabEqSheet.show(context);
                },
              ),
              _SheetOptionRow(
                icon: _enableVideoCanvas
                    ? Icons.album_outlined
                    : Icons.videocam_outlined,
                label: _enableVideoCanvas
                    ? 'Switch to Album Cover Art'
                    : 'Play Synced Music Video Canvas',
                onTap: () {
                  Navigator.of(ctx).pop();
                  setState(() {
                    _enableVideoCanvas = !_enableVideoCanvas;
                    if (!_enableVideoCanvas) {
                      _videoTrackId = null;
                      _disposeVideo();
                    }
                  });
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final playerState = ref.watch(meloPlayerProvider);
    final playerCtrl = ref.read(meloPlayerProvider.notifier);
    final libState = ref.watch(libraryProvider);
    final libCtrl = ref.read(libraryProvider.notifier);
    final palette = ref.watch(artworkPaletteProvider);

    final track = playerState.currentTrack;
    if (track == null) {
      return const Scaffold(
        backgroundColor: Color(0xFF060608),
        body: SizedBox.shrink(),
      );
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _syncBackgroundVideo(track, playerState.isPlaying);
      }
    });

    final isLiked = libState.isTrackLiked(track.id);
    final effectiveDuration = playerState.duration.inMilliseconds > 0
        ? playerState.duration
        : track.duration;
    final rawProgress = effectiveDuration.inMilliseconds > 0
        ? (playerState.position.inMilliseconds /
                effectiveDuration.inMilliseconds)
            .clamp(0.0, 1.0)
        : 0.0;
    final progress = _dragFraction ?? rawProgress;
    final displayedPos = _dragFraction != null
        ? Duration(
            milliseconds:
                (_dragFraction! * effectiveDuration.inMilliseconds).round(),
          )
        : playerState.position;

    final queue = playerState.queue.isNotEmpty
        ? playerState.queue
        : <MusicTrack>[track];
    final currentIdx = queue.indexWhere((t) => t.id == track.id);
    final safeIdx = currentIdx < 0 ? 0 : currentIdx;
    final prevTrack =
        queue.length > 1 ? queue[(safeIdx - 1 + queue.length) % queue.length] : null;
    final nextTrack =
        queue.length > 1 ? queue[(safeIdx + 1) % queue.length] : null;

    final screenSize = MediaQuery.of(context).size;
    final coverSize = (screenSize.height * 0.34).clamp(200.0, 296.0);
    final sideCoverSize = coverSize * 0.78;
    final vc = _videoController;

    return Scaffold(
      backgroundColor: const Color(0xFF060608),
      body: Stack(
        fit: StackFit.expand,
        children: [
          // Warm diffused artwork-reactive glow on pitch-black background
          Positioned(
            top: screenSize.height * 0.08,
            left: -40,
            right: -40,
            height: coverSize + 180,
            child: IgnorePointer(
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 500),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: palette.ambientTopColor.withValues(alpha: 0.30),
                      blurRadius: 120,
                      spreadRadius: 24,
                    ),
                  ],
                ),
              ),
            ),
          ),

          SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Column(
                children: [
                  const SizedBox(height: 8),
                  // 1. Minimal Top Bar: Circular `←` + Disc Pill + Circular `⋮`
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      PressBounce(
                        onTap: () => Navigator.of(context).maybePop(),
                        child: const _CircleIconBtn(
                          icon: Icons.arrow_back_rounded,
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 7,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFF15151C),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.08),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.album_rounded,
                              size: 15,
                              color: Colors.white70,
                            ),
                            const SizedBox(width: 7),
                            Text(
                              'Now Playing',
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: Colors.white,
                              ),
                            ),
                          ],
                        ),
                      ),
                      PressBounce(
                        onTap: () => _showMoreOptions(context, track),
                        child: const _CircleIconBtn(
                          icon: Icons.more_vert_rounded,
                        ),
                      ),
                    ],
                  ),

                  const Spacer(flex: 2),

                  // 2. 3-Card Square Rounded Cover Stage (with adjacent queue tracks peeking on left & right)
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onHorizontalDragUpdate: (d) {
                      setState(() {
                        _swipeDx = (_swipeDx + d.delta.dx).clamp(-90.0, 90.0);
                      });
                    },
                    onHorizontalDragEnd: (d) {
                      final vx = d.primaryVelocity ?? 0;
                      final dx = _swipeDx;
                      setState(() => _swipeDx = 0.0);
                      if (vx < -240 || dx < -48) {
                        HapticFeedback.lightImpact();
                        playerCtrl.skipNext();
                      } else if (vx > 240 || dx > 48) {
                        HapticFeedback.lightImpact();
                        playerCtrl.skipPrevious();
                      }
                    },
                    child: SizedBox(
                      height: coverSize + 12,
                      width: double.infinity,
                      child: Stack(
                        alignment: Alignment.center,
                        clipBehavior: Clip.none,
                        children: [
                          if (prevTrack != null)
                            Positioned(
                              left: (screenSize.width - 40 - coverSize) / 2 -
                                  42 +
                                  (_swipeDx * 0.25),
                              child: Transform(
                                alignment: Alignment.center,
                                transform: Matrix4.identity()
                                  ..setEntry(3, 2, 0.0014)
                                  ..rotateY(0.24),
                                child: Opacity(
                                  opacity: 0.48,
                                  child: _SideSquareCover(
                                    coverUrl: prevTrack.coverUrl,
                                    size: sideCoverSize,
                                  ),
                                ),
                              ),
                            ),
                          if (nextTrack != null)
                            Positioned(
                              right: (screenSize.width - 40 - coverSize) / 2 -
                                  42 -
                                  (_swipeDx * 0.25),
                              child: Transform(
                                alignment: Alignment.center,
                                transform: Matrix4.identity()
                                  ..setEntry(3, 2, 0.0014)
                                  ..rotateY(-0.24),
                                child: Opacity(
                                  opacity: 0.48,
                                  child: _SideSquareCover(
                                    coverUrl: nextTrack.coverUrl,
                                    size: sideCoverSize,
                                  ),
                                ),
                              ),
                            ),

                          // Center Primary 1:1 Square Rounded Cover / Video Canvas
                          Transform.translate(
                            offset: Offset(_swipeDx * 0.45, 0),
                            child: Container(
                              width: coverSize,
                              height: coverSize,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(26),
                                border: Border.all(
                                  color: Colors.white.withValues(alpha: 0.14),
                                  width: 1.1,
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withValues(alpha: 0.65),
                                    blurRadius: 34,
                                    offset: const Offset(0, 18),
                                  ),
                                ],
                              ),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(25),
                                child: (_enableVideoCanvas &&
                                        _videoReady &&
                                        vc != null &&
                                        vc.value.isInitialized)
                                    ? FittedBox(
                                        fit: BoxFit.cover,
                                        child: SizedBox(
                                          width: vc.value.size.width > 0
                                              ? vc.value.size.width
                                              : 640,
                                          height: vc.value.size.height > 0
                                              ? vc.value.size.height
                                              : 360,
                                          child: VideoPlayer(vc),
                                        ),
                                      )
                                    : (track.coverUrl.isNotEmpty
                                        ? CachedNetworkImage(
                                            imageUrl: track.coverUrl,
                                            fit: BoxFit.cover,
                                            errorWidget: (_, __, ___) =>
                                                _coverPlaceholder(),
                                          )
                                        : _coverPlaceholder()),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),

                  const Spacer(flex: 2),

                  // 3. Centered Bold Track Title & Muted Artist (Reference 2 layout)
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 220),
                    child: Column(
                      key: ValueKey<String>(track.id),
                      children: [
                        Text(
                          track.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 21,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.4,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(height: 5),
                        GestureDetector(
                          onTap: () {
                            if (track.source == TrackSource.youtube) {
                              Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) => ArtistDetailScreen(
                                    channelId: track.channelId,
                                    artistName: track.channelName,
                                    artistImageUrl: track.coverUrl,
                                    avatarUrl: track.coverUrl,
                                  ),
                                ),
                              );
                            }
                          },
                          child: Text(
                            track.channelName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 14,
                              fontWeight: FontWeight.w500,
                              color: const Color(0xFF858796),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),

                  // 4. Sleek Minimal Progress Scrubber + Timestamps
                  SliderTheme(
                    data: SliderTheme.of(context).copyWith(
                      trackHeight: 3,
                      thumbShape: const RoundSliderThumbShape(
                        enabledThumbRadius: 5.5,
                      ),
                      overlayShape: SliderComponentShape.noOverlay,
                      activeTrackColor: Colors.white,
                      inactiveTrackColor: const Color(0xFF22222B),
                      thumbColor: Colors.white,
                    ),
                    child: Slider(
                      value: progress,
                      onChanged: (v) => setState(() => _dragFraction = v),
                      onChangeEnd: (v) {
                        final targetMs =
                            (v * effectiveDuration.inMilliseconds).round();
                        setState(() => _dragFraction = null);
                        playerCtrl.seek(Duration(milliseconds: targetMs));
                      },
                    ),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        _formatDuration(displayedPos),
                        style: GoogleFonts.jetBrainsMono(
                          fontSize: 11,
                          color: const Color(0xFF7B7D8C),
                        ),
                      ),
                      Text(
                        _formatDuration(effectiveDuration),
                        style: GoogleFonts.jetBrainsMono(
                          fontSize: 11,
                          color: const Color(0xFF7B7D8C),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),

                  // 5. Tactile Dark Circle + Wide Center Pill Transport Bar (Reference 2 motif)
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        onPressed: playerCtrl.toggleShuffle,
                        icon: Icon(
                          Icons.shuffle_rounded,
                          size: 20,
                          color: playerState.isShuffleEnabled
                              ? Colors.white
                              : const Color(0xFF6B6D7B),
                        ),
                      ),
                      const SizedBox(width: 8),
                      PressBounce(
                        onTap: playerCtrl.skipPrevious,
                        child: const _CircleIconBtn(
                          icon: Icons.fast_rewind_rounded,
                          size: 46,
                          iconSize: 22,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: PressBounce(
                          onTap: playerCtrl.togglePlayPause,
                          child: Container(
                            height: 50,
                            decoration: BoxDecoration(
                              color: const Color(0xFF1A1A22),
                              borderRadius: BorderRadius.circular(25),
                              border: Border.all(
                                color: Colors.white.withValues(alpha: 0.12),
                              ),
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                if (playerState.isBuffering)
                                  const SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Colors.white,
                                    ),
                                  )
                                else
                                  Icon(
                                    playerState.isPlaying
                                        ? Icons.pause_rounded
                                        : Icons.play_arrow_rounded,
                                    color: Colors.white,
                                    size: 24,
                                  ),
                                const SizedBox(width: 6),
                                Flexible(
                                  child: Text(
                                    playerState.isPlaying
                                        ? 'Playing'
                                        : 'Paused',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: GoogleFonts.plusJakartaSans(
                                      color: Colors.white,
                                      fontSize: 14,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      PressBounce(
                        onTap: playerCtrl.skipNext,
                        child: const _CircleIconBtn(
                          icon: Icons.fast_forward_rounded,
                          size: 46,
                          iconSize: 22,
                        ),
                      ),
                      const SizedBox(width: 8),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        onPressed: () => libCtrl.toggleLike(track),
                        icon: Icon(
                          isLiked
                              ? Icons.star_rounded
                              : Icons.star_outline_rounded,
                          size: 23,
                          color:
                              isLiked ? Colors.white : const Color(0xFF6B6D7B),
                        ),
                      ),
                    ],
                  ),

                  const Spacer(),

                  // 6. Compact Bottom Utility Strip: Lyrics • Studio EQ • Up Next
                  Row(
                    children: [
                      Expanded(
                        child: _BottomUtilityPill(
                          icon: Icons.lyrics_outlined,
                          label: 'Lyrics',
                          onTap: () =>
                              ImmersiveLyricsSheet.show(context, track: track),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _BottomUtilityPill(
                          icon: Icons.tune_rounded,
                          label: 'Equalizer',
                          onTap: () => AudioLabEqSheet.show(context),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _BottomUtilityPill(
                          icon: Icons.queue_music_rounded,
                          label: 'Up Next',
                          onTap: () => _showUpNextSheet(
                            context,
                            queue,
                            track.id,
                            playerCtrl,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _coverPlaceholder() {
    return Container(
      color: const Color(0xFF17171F),
      child: const Icon(
        Icons.music_note_rounded,
        color: Colors.white54,
        size: 52,
      ),
    );
  }
}

class _SideSquareCover extends StatelessWidget {
  final String coverUrl;
  final double size;

  const _SideSquareCover({
    required this.coverUrl,
    required this.size,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.10),
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(21),
        child: coverUrl.isNotEmpty
            ? CachedNetworkImage(
                imageUrl: coverUrl,
                fit: BoxFit.cover,
                errorWidget: (_, __, ___) =>
                    Container(color: const Color(0xFF16161E)),
              )
            : Container(color: const Color(0xFF16161E)),
      ),
    );
  }
}

class _CircleIconBtn extends StatelessWidget {
  final IconData icon;
  final double size;
  final double iconSize;

  const _CircleIconBtn({
    required this.icon,
    this.size = 42,
    this.iconSize = 20,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: const Color(0xFF181820),
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.09),
        ),
      ),
      child: Icon(
        icon,
        size: iconSize,
        color: Colors.white,
      ),
    );
  }
}

class _BottomUtilityPill extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _BottomUtilityPill({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return PressBounce(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: const Color(0xFF14141B),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: Colors.white.withValues(alpha: 0.07),
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 15, color: Colors.white70),
            const SizedBox(width: 5),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.plusJakartaSans(
                  color: Colors.white70,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SheetOptionRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _SheetOptionRow({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return ListTile(
      onTap: onTap,
      leading: Icon(icon, color: Colors.white, size: 22),
      title: Text(
        label,
        style: GoogleFonts.plusJakartaSans(
          color: Colors.white,
          fontSize: 14.5,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
