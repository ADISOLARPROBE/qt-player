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

/// Crisp Full-Screen Now Playing Screen:
/// - Full-screen crisp YouTube video or high-res thumbnail (NO blur!)
/// - Dynamic photo-extracted ambient glow & photo-matched Like button color
/// - Rotatable semicircular dome & radial queue wheel: drag/rotate left or right to switch songs!
class NowPlayingScreen extends ConsumerStatefulWidget {
  const NowPlayingScreen({super.key});

  @override
  ConsumerState<NowPlayingScreen> createState() => _NowPlayingScreenState();
}

class _NowPlayingScreenState extends ConsumerState<NowPlayingScreen>
    with SingleTickerProviderStateMixin {
  VideoPlayerController? _videoController;
  String? _videoTrackId;
  bool _videoReady = false;
  bool _enableFullVideo = true;
  double? _dragFraction;

  /// Continuous step offset while rotating the semicircular dome wheel (`1.0` = 1 song step).
  double _wheelDragOffset = 0.0;
  int _lastNotchStep = 0;

  late final AnimationController _wheelReturnController;
  Animation<double>? _wheelReturnAnim;

  @override
  void initState() {
    super.initState();
    _wheelReturnController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 340),
    )..addListener(() {
        final anim = _wheelReturnAnim;
        if (anim != null && mounted) {
          setState(() {
            _wheelDragOffset = anim.value;
          });
        }
      });
  }

  @override
  void dispose() {
    _wheelReturnController.dispose();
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
    if (kIsWeb || !_enableFullVideo || track.source != TrackSource.youtube) {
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
      final stream = await ytm.resolveVideoStream(track.id);
      if (!mounted || _videoTrackId != track.id || stream == null) return;

      final controller = VideoPlayerController.networkUrl(
        Uri.parse(stream.url),
        httpHeaders: stream.headers,
        videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
      );
      _videoController = controller;
      await controller.initialize();
      await controller.setVolume(0.0);
      await controller.setLooping(true);

      if (!mounted || _videoTrackId != track.id) {
        unawaited(controller.dispose());
        return;
      }

      final currentPos = ref.read(meloPlayerProvider).position;
      if (currentPos > Duration.zero &&
          currentPos < controller.value.duration) {
        await controller.seekTo(currentPos);
      }
      if (ref.read(meloPlayerProvider).isPlaying) {
        await controller.play();
      }
      if (mounted) {
        setState(() => _videoReady = true);
      }
    } catch (_) {
      // Keep crisp YouTube thumbnail background when video stream is unavailable
    }
  }

  void _onWheelDragStart(DragStartDetails _) {
    _wheelReturnController.stop();
    _lastNotchStep = _wheelDragOffset.round();
  }

  void _onWheelDragUpdate(DragUpdateDetails details, int queueLength) {
    if (queueLength <= 1) return;
    // Dragging left (negative dx) rotates clockwise to next track (+offset);
    // dragging right (positive dx) rotates counter-clockwise to previous track (-offset).
    setState(() {
      _wheelDragOffset -= details.delta.dx / 56.0;
    });
    final currentNotch = _wheelDragOffset.round();
    if (currentNotch != _lastNotchStep) {
      _lastNotchStep = currentNotch;
      HapticFeedback.selectionClick();
    }
  }

  void _animateWheelBackToZero({bool useBackCurve = true}) {
    _wheelReturnController.stop();
    _wheelReturnAnim = Tween<double>(
      begin: _wheelDragOffset,
      end: 0.0,
    ).animate(
      CurvedAnimation(
        parent: _wheelReturnController,
        curve: useBackCurve ? Curves.easeOutBack : Curves.easeOutCubic,
      ),
    );
    _wheelReturnController.forward(from: 0.0);
  }

  void _onWheelDragEnd(
    DragEndDetails details,
    List<MusicTrack> queue,
    int currentIdx,
    MeloPlayerController playerCtrl,
  ) {
    if (queue.length <= 1) {
      _animateWheelBackToZero(useBackCurve: false);
      return;
    }

    var stepDelta = _wheelDragOffset.round();
    if (stepDelta == 0 && details.primaryVelocity != null) {
      if (details.primaryVelocity! < -280) {
        stepDelta = 1;
      } else if (details.primaryVelocity! > 280) {
        stepDelta = -1;
      }
    }

    _lastNotchStep = 0;

    if (stepDelta != 0) {
      HapticFeedback.mediumImpact();
      final baseIdx = currentIdx < 0 ? 0 : currentIdx;
      final targetIdx =
          ((baseIdx + stepDelta) % queue.length + queue.length) % queue.length;
      // Preserve fractional alignment when advancing queue index so the wheel settles continuously
      setState(() {
        _wheelDragOffset -= stepDelta.toDouble();
      });
      playerCtrl.playTrack(queue[targetIdx], newQueue: queue);
      _animateWheelBackToZero(useBackCurve: true);
    } else {
      _animateWheelBackToZero(useBackCurve: false);
    }
  }

  String _formatDuration(Duration d) {
    final secs = math.max(0, d.inSeconds);
    final m = secs ~/ 60;
    final s = (secs % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  void _showMoreOptions(BuildContext context, MusicTrack track) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
        decoration: BoxDecoration(
          color: const Color(0xFF13131B),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
          border: Border(
            top: BorderSide(color: Colors.white.withOpacity(0.10)),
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
                  color: Colors.white.withOpacity(0.22),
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
                label: 'Lyrics',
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
                icon: _enableFullVideo
                    ? Icons.videocam_off_outlined
                    : Icons.videocam_outlined,
                label: _enableFullVideo
                    ? 'Use Crisp Thumbnail Only'
                    : 'Enable Full-Screen YouTube Video',
                onTap: () {
                  Navigator.of(ctx).pop();
                  setState(() {
                    _enableFullVideo = !_enableFullVideo;
                    if (!_enableFullVideo) {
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
        backgroundColor: Color(0xFF09090C),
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
    final safeCurrentIdx = currentIdx < 0 ? 0 : currentIdx;

    // Preview whichever track the rotatable semicircular wheel is currently pointing at
    final previewIdx = ((safeCurrentIdx + _wheelDragOffset.round()) %
                queue.length +
            queue.length) %
        queue.length;
    final previewTrack =
        _wheelDragOffset.round() != 0 ? queue[previewIdx] : track;

    final size = MediaQuery.of(context).size;
    final domeHeight = (size.height * 0.44).clamp(334.0, 400.0);
    final vc = _videoController;

    return Scaffold(
      backgroundColor: const Color(0xFF07070A),
      body: Stack(
        fit: StackFit.expand,
        children: [
          // 1. Crisp Full-Screen Background: High-Res YouTube Thumbnail (NO BLUR)
          Positioned.fill(
            child: Hero(
              tag: 'now_playing_art',
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 360),
                child: track.coverUrl.isNotEmpty
                    ? SizedBox.expand(
                        key: ValueKey<String>(track.id),
                        child: CachedNetworkImage(
                          imageUrl: track.coverUrl,
                          fit: BoxFit.cover,
                          errorWidget: (_, __, ___) =>
                              Container(color: const Color(0xFF101016)),
                        ),
                      )
                    : Container(
                        key: ValueKey<String>(track.id),
                        color: const Color(0xFF101016),
                      ),
              ),
            ),
          ),

          // 2. Crisp Full-Screen Synced YouTube Video Layer (covers 100% of screen, NO BLUR)
          if (_videoReady && vc != null && vc.value.isInitialized)
            Positioned.fill(
              child: ClipRect(
                child: FittedBox(
                  fit: BoxFit.cover,
                  child: SizedBox(
                    width: vc.value.size.width > 0 ? vc.value.size.width : 640,
                    height:
                        vc.value.size.height > 0 ? vc.value.size.height : 360,
                    child: VideoPlayer(vc),
                  ),
                ),
              ),
            ),

          // 3. Clean Photo-Tinted Edge Vignette (Zero blur—preserves sharp video/photo clarity)
          Positioned.fill(
            child: IgnorePointer(
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 450),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    stops: const [0.0, 0.24, 0.58, 1.0],
                    colors: [
                      Colors.black.withOpacity(0.46),
                      Colors.transparent,
                      palette.dominantColor.withOpacity(0.32),
                      const Color(0xFF07060A).withOpacity(0.94),
                    ],
                  ),
                ),
              ),
            ),
          ),

          // 4. Rotatable Semicircular Queue Wheel + Glowing Dome Surface
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: domeHeight + 126,
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onHorizontalDragStart: _onWheelDragStart,
              onHorizontalDragUpdate: (d) =>
                  _onWheelDragUpdate(d, queue.length),
              onHorizontalDragEnd: (d) =>
                  _onWheelDragEnd(d, queue, safeCurrentIdx, playerCtrl),
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  // Radial Queue Spokes (`01`, `02`, `03`...) seated cleanly ABOVE the Dome Rim
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: domeHeight + 6,
                    height: 112,
                    child: _RotatableRadialQueueArc(
                      queue: queue,
                      currentIndex: safeCurrentIdx,
                      dragOffset: _wheelDragOffset,
                      accentColor: palette.accentColor,
                      onSelectTrack: (selected) {
                        HapticFeedback.mediumImpact();
                        playerCtrl.playTrack(selected, newQueue: queue);
                        _animateWheelBackToZero(useBackCurve: true);
                      },
                    ),
                  ),

                  // Semicircular Glowing Dome with Rotating Rim Dial Ticks
                  Positioned(
                    left: -size.width * 0.16,
                    right: -size.width * 0.16,
                    bottom: -domeHeight * 0.14,
                    height: domeHeight * 1.14,
                    child: CustomPaint(
                      foregroundPainter: _DomeRotaryTicksPainter(
                        rotationRadians:
                            -_wheelDragOffset * (18 * math.pi / 180),
                        accentColor: palette.accentColor,
                      ),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 450),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.vertical(
                            top: Radius.elliptical(
                              size.width * 0.68,
                              domeHeight * 0.62,
                            ),
                          ),
                          gradient: RadialGradient(
                            center: const Alignment(0.0, -0.35),
                            radius: 0.95,
                            colors: [
                              Color.lerp(
                                palette.ambientTopColor,
                                const Color(0xFF1A1216),
                                0.44,
                              )!.withOpacity(0.92),
                              Color.lerp(
                                palette.dominantColor,
                                const Color(0xFF0C0A0F),
                                0.68,
                              )!.withOpacity(0.97),
                              const Color(0xFF09080C),
                            ],
                            stops: const [0.0, 0.56, 1.0],
                          ),
                          border: Border(
                            top: BorderSide(
                              color: palette.accentColor.withOpacity(0.36),
                              width: 1.3,
                            ),
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: palette.accentColor.withOpacity(0.20),
                              blurRadius: 32,
                              spreadRadius: 1,
                              offset: const Offset(0, -6),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),

          // 5. Top Bar + Bottom Dome Foreground Controls (clear gap below top rim & ticks)
          SafeArea(
            child: Column(
              children: [
                // Top Bar: Circular `←` + "Now Playing" + Circular `⋮`
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 8, 18, 0),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      PressBounce(
                        onTap: () => Navigator.of(context).maybePop(),
                        child: const _CircleActionButton(
                          icon: Icons.arrow_back_rounded,
                        ),
                      ),
                      Text(
                        'Now Playing',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          color: Colors.white,
                          letterSpacing: -0.2,
                        ),
                      ),
                      PressBounce(
                        onTap: () => _showMoreOptions(context, track),
                        child: const _CircleActionButton(
                          icon: Icons.more_vert_rounded,
                        ),
                      ),
                    ],
                  ),
                ),

                const Spacer(),

                // Dome Content with guaranteed safe scaling so text/controls never overflow bottom
                SizedBox(
                  height: domeHeight - 36,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.bottomCenter,
                      child: SizedBox(
                        width: size.width - 48,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                        // Drag-to-rotate song title + channel area (100% unobstructed)
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onHorizontalDragStart: _onWheelDragStart,
                          onHorizontalDragUpdate: (d) =>
                              _onWheelDragUpdate(d, queue.length),
                          onHorizontalDragEnd: (d) => _onWheelDragEnd(
                            d,
                            queue,
                            safeCurrentIdx,
                            playerCtrl,
                          ),
                          child: AnimatedSwitcher(
                            duration: const Duration(milliseconds: 220),
                            transitionBuilder: (child, anim) => FadeTransition(
                              opacity: anim,
                              child: SlideTransition(
                                position: Tween<Offset>(
                                  begin: const Offset(0, 0.14),
                                  end: Offset.zero,
                                ).animate(anim),
                                child: child,
                              ),
                            ),
                            child: Column(
                              key: ValueKey<String>(previewTrack.id),
                              children: [
                                Text(
                                  previewTrack.title.toUpperCase(),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  textAlign: TextAlign.center,
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 16.5,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 1.0,
                                    color: Colors.white,
                                  ),
                                ),
                                const SizedBox(height: 4),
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
                                    previewTrack.channelName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    textAlign: TextAlign.center,
                                    style: GoogleFonts.plusJakartaSans(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w500,
                                      letterSpacing: 0.4,
                                      color: Colors.white.withOpacity(0.74),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),

                        const SizedBox(height: 14),

                        // Sculpted Dark Capsule + Softly Glowing Play Orb
                        Stack(
                          alignment: Alignment.center,
                          children: [
                            Container(
                              width: 242,
                              height: 68,
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 24),
                              decoration: BoxDecoration(
                                color: Colors.black.withOpacity(0.48),
                                borderRadius: BorderRadius.circular(36),
                                border: Border.all(
                                  color: Colors.white.withOpacity(0.08),
                                ),
                              ),
                              child: Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  PressBounce(
                                    onTap: playerCtrl.skipPrevious,
                                    child: const Padding(
                                      padding: EdgeInsets.all(8),
                                      child: Icon(
                                        Icons.skip_previous_rounded,
                                        color: Colors.white,
                                        size: 26,
                                      ),
                                    ),
                                  ),
                                  PressBounce(
                                    onTap: playerCtrl.skipNext,
                                    child: const Padding(
                                      padding: EdgeInsets.all(8),
                                      child: Icon(
                                        Icons.skip_next_rounded,
                                        color: Colors.white,
                                        size: 26,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),

                            // Center Glowing Ring + Crisp White Play/Pause Circle
                            PressBounce(
                              onTap: playerCtrl.togglePlayPause,
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 400),
                                width: 84,
                                height: 84,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: Colors.black.withOpacity(0.55),
                                  border: Border.all(
                                    color:
                                        palette.accentColor.withOpacity(0.68),
                                    width: 1.6,
                                  ),
                                  boxShadow: [
                                    BoxShadow(
                                      color:
                                          palette.accentColor.withOpacity(0.32),
                                      blurRadius: 22,
                                      spreadRadius: 1,
                                    ),
                                  ],
                                ),
                                child: Container(
                                  width: 58,
                                  height: 58,
                                  alignment: Alignment.center,
                                  decoration: const BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: Colors.white,
                                  ),
                                  child: playerState.isBuffering
                                      ? const SizedBox(
                                          width: 22,
                                          height: 22,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2.2,
                                            color: Color(0xFF09090C),
                                          ),
                                        )
                                      : Icon(
                                          playerState.isPlaying
                                              ? Icons.pause_rounded
                                              : Icons.play_arrow_rounded,
                                          color: const Color(0xFF09090C),
                                          size: 30,
                                        ),
                                ),
                              ),
                            ),
                          ],
                        ),

                        const SizedBox(height: 16),

                        // Subtle Action Row (Photo-Tinted Like, Playlist Add, Equalizer, Lyrics)
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                          children: [
                            PressBounce(
                              onTap: () {
                                HapticFeedback.lightImpact();
                                libCtrl.toggleLike(track);
                              },
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 260),
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  boxShadow: isLiked
                                      ? [
                                          BoxShadow(
                                            color: palette.accentColor
                                                .withOpacity(0.40),
                                            blurRadius: 14,
                                          ),
                                        ]
                                      : null,
                                ),
                                child: Icon(
                                  isLiked
                                      ? Icons.favorite_rounded
                                      : Icons.favorite_border_rounded,
                                  size: 21,
                                  color: isLiked
                                      ? palette.accentColor
                                      : Colors.white70,
                                ),
                              ),
                            ),
                            PressBounce(
                              onTap: () =>
                                  AddToPlaylistSheet.show(context, track),
                              child: const Padding(
                                padding: EdgeInsets.all(8),
                                child: Icon(
                                  Icons.playlist_add_rounded,
                                  size: 22,
                                  color: Colors.white70,
                                ),
                              ),
                            ),
                            PressBounce(
                              onTap: () => AudioLabEqSheet.show(context),
                              child: const Padding(
                                padding: EdgeInsets.all(8),
                                child: Icon(
                                  Icons.tune_rounded,
                                  size: 20,
                                  color: Colors.white70,
                                ),
                              ),
                            ),
                            PressBounce(
                              onTap: () => ImmersiveLyricsSheet.show(
                                context,
                                track: track,
                              ),
                              child: const Padding(
                                padding: EdgeInsets.all(8),
                                child: Icon(
                                  Icons.lyrics_outlined,
                                  size: 20,
                                  color: Colors.white70,
                                ),
                              ),
                            ),
                          ],
                        ),

                        const SizedBox(height: 8),

                        // Timestamps + Clean Glowing Seek Bar
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              _formatDuration(displayedPos),
                              style: GoogleFonts.jetBrainsMono(
                                fontSize: 11,
                                color: Colors.white.withOpacity(0.76),
                              ),
                            ),
                            Text(
                              _formatDuration(effectiveDuration),
                              style: GoogleFonts.jetBrainsMono(
                                fontSize: 11,
                                color: Colors.white.withOpacity(0.76),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        _GlowingLinearSeekBar(
                          progress: progress,
                          accentColor: palette.accentColor,
                          onSeekUpdate: (f) =>
                              setState(() => _dragFraction = f),
                          onSeekCommit: (f) {
                            final ms =
                                (f * effectiveDuration.inMilliseconds).round();
                            setState(() => _dragFraction = null);
                            playerCtrl.seek(Duration(milliseconds: ms));
                            final activeVc = _videoController;
                            if (_videoReady && activeVc != null) {
                              unawaited(
                                activeVc.seekTo(Duration(milliseconds: ms)),
                              );
                            }
                          },
                        ),
                        const SizedBox(height: 8),
                      ],
                    ),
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

class _CircleActionButton extends StatelessWidget {
  final IconData icon;

  const _CircleActionButton({required this.icon});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 42,
      height: 42,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: Colors.black.withOpacity(0.38),
        border: Border.all(
          color: Colors.white.withOpacity(0.16),
        ),
      ),
      child: Icon(
        icon,
        size: 20,
        color: Colors.white,
      ),
    );
  }
}

/// Rotatable Radial Queue Wheel (`01`, `02`, `03`...) arranged along a true circular arc
/// above the semicircular dome. Smoothly rotates as [dragOffset] changes!
class _RotatableRadialQueueArc extends StatelessWidget {
  final List<MusicTrack> queue;
  final int currentIndex;
  final double dragOffset;
  final Color accentColor;
  final ValueChanged<MusicTrack> onSelectTrack;

  const _RotatableRadialQueueArc({
    required this.queue,
    required this.currentIndex,
    required this.dragOffset,
    required this.accentColor,
    required this.onSelectTrack,
  });

  @override
  Widget build(BuildContext context) {
    if (queue.isEmpty) return const SizedBox.shrink();

    final baseStep = dragOffset.floor();
    final frac = dragOffset - baseStep;

    return LayoutBuilder(
      builder: (context, constraints) {
        final centerX = constraints.maxWidth / 2;
        final pivotY = constraints.maxHeight + 178.0;
        const radius = 228.0;
        const stepDeg = 20.0;

        final items = <Widget>[];
        for (int rel = -3; rel <= 3; rel++) {
          final slotAngleDeg = (rel - frac) * stepDeg;
          if (slotAngleDeg.abs() > 54) continue;

          final rawIdx = currentIndex + baseStep + rel;
          final safeIdx =
              ((rawIdx % queue.length) + queue.length) % queue.length;
          final item = queue[safeIdx];

          final rad = (slotAngleDeg - 90.0) * math.pi / 180.0;
          final x = centerX + math.cos(rad) * radius - 34;
          final y = pivotY + math.sin(rad) * radius - 22;
          final distFromTop = slotAngleDeg.abs() / 54.0;
          final isHighlighted = slotAngleDeg.abs() < (stepDeg * 0.48);

          items.add(
            Positioned(
              left: x,
              top: y.clamp(0.0, constraints.maxHeight - 28),
              width: 68,
              child: GestureDetector(
                onTap: () => onSelectTrack(item),
                child: Transform.rotate(
                  angle: rad,
                  child: Opacity(
                    opacity: (1.0 - distFromTop * 0.58).clamp(0.28, 1.0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          (safeIdx + 1).toString().padLeft(2, '0'),
                          style: GoogleFonts.jetBrainsMono(
                            fontSize: isHighlighted ? 10.5 : 9.5,
                            fontWeight: FontWeight.w700,
                            color: isHighlighted ? accentColor : Colors.white70,
                          ),
                        ),
                        Text(
                          item.title.toUpperCase(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: isHighlighted ? 10.5 : 9.5,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
        }

        return Stack(
          clipBehavior: Clip.none,
          children: items,
        );
      },
    );
  }
}

/// Draws subtle tactile rotary dial tick marks along the curved upper rim of the dome
/// that rotate physically as the user spins the dome left or right.
class _DomeRotaryTicksPainter extends CustomPainter {
  final double rotationRadians;
  final Color accentColor;

  const _DomeRotaryTicksPainter({
    required this.rotationRadians,
    required this.accentColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final rx = size.width / 2 - 14;
    final ry = size.height * 0.54 - 10;
    final cx = size.width / 2;
    final cy = size.height * 0.54;

    const totalTicks = 36;
    for (int i = 0; i < totalTicks; i++) {
      final baseAngle = -math.pi + (i / totalTicks) * math.pi;
      // Wrap smoothly inside [-pi, 0]
      var a = baseAngle + (rotationRadians % (math.pi / 6));
      if (a < -math.pi + 0.18 || a > -0.18) continue;

      final isMajor = i % 3 == 0;
      final len = isMajor ? 7.0 : 4.0;
      final p1 = Offset(cx + math.cos(a) * rx, cy + math.sin(a) * ry);
      final p2 = Offset(
        cx + math.cos(a) * (rx - len),
        cy + math.sin(a) * (ry - len),
      );

      final isTopCenter = (a + math.pi / 2).abs() < 0.09;
      final paint = Paint()
        ..color = isTopCenter
            ? accentColor.withOpacity(0.85)
            : Colors.white.withOpacity(isMajor ? 0.24 : 0.11)
        ..strokeWidth = isTopCenter ? 2.0 : (isMajor ? 1.3 : 1.0)
        ..strokeCap = StrokeCap.round;

      canvas.drawLine(p1, p2, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _DomeRotaryTicksPainter oldDelegate) {
    return oldDelegate.rotationRadians != rotationRadians ||
        oldDelegate.accentColor != accentColor;
  }
}

class _GlowingLinearSeekBar extends StatelessWidget {
  final double progress;
  final Color accentColor;
  final ValueChanged<double> onSeekUpdate;
  final ValueChanged<double> onSeekCommit;

  const _GlowingLinearSeekBar({
    required this.progress,
    required this.accentColor,
    required this.onSeekUpdate,
    required this.onSeekCommit,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth <= 0 ? 1.0 : constraints.maxWidth;
        final clamped = progress.clamp(0.0, 1.0);
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onHorizontalDragUpdate: (d) =>
              onSeekUpdate((d.localPosition.dx / width).clamp(0.0, 1.0)),
          onHorizontalDragEnd: (_) => onSeekCommit(clamped),
          onTapDown: (d) =>
              onSeekCommit((d.localPosition.dx / width).clamp(0.0, 1.0)),
          child: SizedBox(
            height: 22,
            width: width,
            child: CustomPaint(
              painter: _GlowingSeekPainter(
                progress: clamped,
                accentColor: accentColor,
              ),
            ),
          ),
        );
      },
    );
  }
}

class _GlowingSeekPainter extends CustomPainter {
  final double progress;
  final Color accentColor;

  const _GlowingSeekPainter({
    required this.progress,
    required this.accentColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final cy = size.height / 2;
    final thumbX = (size.width * progress).clamp(0.0, size.width);

    final trackPaint = Paint()
      ..color = Colors.white.withOpacity(0.22)
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(Offset(0, cy), Offset(size.width, cy), trackPaint);

    final activePaint = Paint()
      ..color = Colors.white.withOpacity(0.92)
      ..strokeWidth = 2.6
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(Offset(0, cy), Offset(thumbX, cy), activePaint);

    final glowPaint = Paint()
      ..color = accentColor.withOpacity(0.45)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6);
    canvas.drawCircle(Offset(thumbX, cy), 7, glowPaint);

    final thumbPaint = Paint()..color = const Color(0xFFF3E2DC);
    canvas.drawCircle(Offset(thumbX, cy), 5.2, thumbPaint);
  }

  @override
  bool shouldRepaint(covariant _GlowingSeekPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.accentColor != accentColor;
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
    return PressBounce(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          children: [
            Icon(icon, color: Colors.white, size: 21),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                label,
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w600,
                  color: Colors.white,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
