import 'dart:async';
import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:video_player/video_player.dart';

import '../../core/widgets/press_bounce.dart';
import '../../data/models/music_track.dart';
import '../../data/playback/local_library_service.dart';
import '../../data/playback/qt_audio_handler.dart';
import '../../data/youtube/youtube_music_service.dart';
import '../library/add_to_playlist_sheet.dart';
import '../library/artist_detail_screen.dart';
import 'audio_lab_eq_sheet.dart';
import 'immersive_lyrics_sheet.dart';

/// Atmospheric dark cinema & interactive waveform Now Playing screen:
/// - Pitch-black `#050507` canvas with dramatic crimson uppercase serif backdrop header
/// - Floating circular dark-glass Back (`Icons.arrow_back_rounded`) & Menu buttons
/// - Edge-vignette blended portrait/cover art (or optional synced YouTube video canvas)
/// - Centered dark artist pill + centered bold white track title
/// - Minimal crimson transport controls (`|<` • dark rounded squircle `||` • `>|`)
/// - Interactive multi-bar audio waveform scrubber with vertical crimson playhead needle,
///   split elapsed/total timestamps, and left album thumbnail
/// - Subtle bottom utility strip (`Like`, `Lyrics`, `Equalizer`, `Repeat`, `Up Next`).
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
      final currentPos = ref.read(qtPlayerProvider).position;
      await controller.seekTo(currentPos);
      if (ref.read(qtPlayerProvider).isPlaying) {
        await controller.play();
      }
      setState(() => _videoReady = true);
    } catch (_) {}
  }

  String _formatDuration(Duration d) {
    final secs = math.max(0, d.inSeconds);
    final m = secs ~/ 60;
    final s = (secs % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  String _backdropHeadingFor(MusicTrack track) {
    final album = track.album.trim();
    if (album.isNotEmpty &&
        album.toLowerCase() != 'single' &&
        album.toLowerCase() != 'youtube' &&
        album.toLowerCase() != 'youtube music' &&
        album.toLowerCase() != 'unknown album') {
      return album.toUpperCase();
    }
    final artist = track.channelName.trim();
    if (artist.isNotEmpty) {
      return artist.toUpperCase();
    }
    return track.title.toUpperCase();
  }

  List<double> _waveformBarsFor(String trackId) {
    const count = 48;
    int hash = 2166136261;
    for (final code in trackId.codeUnits) {
      hash ^= code;
      hash = (hash * 16777619) & 0x7FFFFFFF;
    }
    final rng = math.Random(hash);
    return List<double>.generate(count, (i) {
      final norm = i / (count - 1);
      // Natural song envelope (intro -> chorus swell -> bridge -> outro)
      final envelope =
          0.32 + 0.68 * math.sin(norm * math.pi).clamp(0.0, 1.0);
      final pulse = 0.42 + rng.nextDouble() * 0.58;
      return (envelope * pulse).clamp(0.16, 1.0);
    });
  }

  void _showUpNextSheet(
    BuildContext context,
    List<MusicTrack> queue,
    String activeId,
    QtPlayerController playerCtrl,
  ) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) => Container(
        height: MediaQuery.of(ctx).size.height * 0.64,
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
        decoration: BoxDecoration(
          color: const Color(0xFF0E0E12),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          border: Border(
            top: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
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
                      borderRadius: BorderRadius.circular(8),
                      child: SizedBox(
                        width: 44,
                        height: 44,
                        child: item.coverUrl.isNotEmpty
                            ? CachedNetworkImage(
                                imageUrl: item.coverUrl,
                                fit: BoxFit.cover,
                                errorWidget: (_, __, ___) =>
                                    Container(color: const Color(0xFF1B1B22)),
                              )
                            : Container(color: const Color(0xFF1B1B22)),
                      ),
                    ),
                    title: Text(
                      item.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.plusJakartaSans(
                        color: active ? const Color(0xFFFF2D3B) : Colors.white,
                        fontSize: 13.5,
                        fontWeight: active ? FontWeight.w700 : FontWeight.w600,
                      ),
                    ),
                    subtitle: Text(
                      item.channelName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.plusJakartaSans(
                        color: const Color(0xFF7D7F8C),
                        fontSize: 11.5,
                      ),
                    ),
                    trailing: active
                        ? const Icon(
                            Icons.equalizer_rounded,
                            color: Color(0xFFFF2D3B),
                            size: 18,
                          )
                        : Text(
                            item.formattedDuration,
                            style: GoogleFonts.jetBrainsMono(
                              color: const Color(0xFF7D7F8C),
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

  void _showMoreOptions(
    BuildContext context,
    MusicTrack track,
    List<MusicTrack> queue,
    QtPlayerController playerCtrl,
  ) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
        decoration: BoxDecoration(
          color: const Color(0xFF0E0E12),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          border: Border(
            top: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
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
                  color: Colors.white24,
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
                label: 'Synced Lyrics',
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
                icon: Icons.queue_music_rounded,
                label: 'Up Next Queue (${queue.length})',
                onTap: () {
                  Navigator.of(ctx).pop();
                  _showUpNextSheet(context, queue, track.id, playerCtrl);
                },
              ),
              if (track.source == TrackSource.youtube)
                _SheetOptionRow(
                  icon: _enableVideoCanvas
                      ? Icons.album_outlined
                      : Icons.videocam_outlined,
                  label: _enableVideoCanvas
                      ? 'Switch to Cover Art'
                      : 'Play Music Video Canvas',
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
    final playerState = ref.watch(qtPlayerProvider);
    final playerCtrl = ref.read(qtPlayerProvider.notifier);
    final libState = ref.watch(libraryProvider);
    final libCtrl = ref.read(libraryProvider.notifier);

    final track = playerState.currentTrack;
    if (track == null) {
      return const Scaffold(
        backgroundColor: Color(0xFF050507),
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
    final vc = _videoController;
    final waveformBars = _waveformBarsFor(track.id);
    final backdropText = _backdropHeadingFor(track);

    return Scaffold(
      backgroundColor: const Color(0xFF050507),
      body: Stack(
        fit: StackFit.expand,
        children: [
          // Subtle crimson atmospheric radial aura behind the portrait artwork
          Positioned(
            top: 70,
            left: -40,
            right: -40,
            height: 360,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: const Alignment(0, 0.05),
                    radius: 0.72,
                    colors: [
                      const Color(0xFFB81D1D).withValues(alpha: 0.20),
                      const Color(0xFF4A0A0C).withValues(alpha: 0.08),
                      Colors.transparent,
                    ],
                    stops: const [0.0, 0.55, 1.0],
                  ),
                ),
              ),
            ),
          ),

          SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Column(
                children: [
                  const SizedBox(height: 6),

                  // 1. Dramatic Crimson Serif Backdrop Wordmark + Floating Back/Menu Circles
                  SizedBox(
                    height: 54,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        Positioned.fill(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                backdropText,
                                maxLines: 1,
                                style: GoogleFonts.cinzel(
                                  fontSize: 38,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 2.2,
                                  color: const Color(0xFFD92626)
                                      .withValues(alpha: 0.88),
                                ),
                              ),
                            ),
                          ),
                        ),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            PressBounce(
                              onTap: () => Navigator.of(context).maybePop(),
                              child: Container(
                                width: 36,
                                height: 36,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: const Color(0xFF1A1415)
                                      .withValues(alpha: 0.82),
                                  border: Border.all(
                                    color: Colors.white.withValues(alpha: 0.09),
                                  ),
                                ),
                                child: const Icon(
                                  Icons.arrow_back_rounded,
                                  color: Colors.white,
                                  size: 19,
                                ),
                              ),
                            ),
                            PressBounce(
                              onTap: () => _showMoreOptions(
                                context,
                                track,
                                queue,
                                playerCtrl,
                              ),
                              child: Container(
                                width: 36,
                                height: 36,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: const Color(0xFF1A1415)
                                      .withValues(alpha: 0.82),
                                  border: Border.all(
                                    color: Colors.white.withValues(alpha: 0.09),
                                  ),
                                ),
                                child: const Icon(
                                  Icons.more_horiz_rounded,
                                  color: Colors.white70,
                                  size: 19,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 6),

                  // 2. Atmospheric Edge-Blended Portrait / Album Cover (swipe left/right to skip)
                  Expanded(
                    child: GestureDetector(
                      onHorizontalDragEnd: (d) {
                        final vx = d.primaryVelocity ?? 0;
                        if (vx < -240) {
                          HapticFeedback.lightImpact();
                          playerCtrl.skipNext();
                        } else if (vx > 240) {
                          HapticFeedback.lightImpact();
                          playerCtrl.skipPrevious();
                        }
                      },
                      child: Center(
                        child: AspectRatio(
                          aspectRatio: 1.0,
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(24),
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                if (_enableVideoCanvas &&
                                    _videoReady &&
                                    vc != null &&
                                    vc.value.isInitialized)
                                  FittedBox(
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
                                else if (track.coverUrl.isNotEmpty)
                                  CachedNetworkImage(
                                    imageUrl: track.coverUrl,
                                    fit: BoxFit.cover,
                                    errorWidget: (_, __, ___) =>
                                        _coverPlaceholder(),
                                  )
                                else
                                  _coverPlaceholder(),

                                // Top & Bottom Seamless Cinema Black Vignette Fade
                                IgnorePointer(
                                  child: DecoratedBox(
                                    decoration: BoxDecoration(
                                      gradient: LinearGradient(
                                        begin: Alignment.topCenter,
                                        end: Alignment.bottomCenter,
                                        colors: [
                                          const Color(0xFF050507)
                                              .withValues(alpha: 0.72),
                                          Colors.transparent,
                                          Colors.transparent,
                                          const Color(0xFF050507)
                                              .withValues(alpha: 0.88),
                                        ],
                                        stops: const [0.0, 0.20, 0.72, 1.0],
                                      ),
                                    ),
                                  ),
                                ),
                                // Left & Right Soft Vignette Fade
                                IgnorePointer(
                                  child: DecoratedBox(
                                    decoration: BoxDecoration(
                                      gradient: LinearGradient(
                                        begin: Alignment.centerLeft,
                                        end: Alignment.centerRight,
                                        colors: [
                                          const Color(0xFF050507)
                                              .withValues(alpha: 0.65),
                                          Colors.transparent,
                                          Colors.transparent,
                                          const Color(0xFF050507)
                                              .withValues(alpha: 0.65),
                                        ],
                                        stops: const [0.0, 0.16, 0.84, 1.0],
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
                  ),

                  const SizedBox(height: 10),

                  // 3. Centered Dark Artist Pill + Centered Bold Song Title
                  PressBounce(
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
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFF17161B),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.08),
                        ),
                      ),
                      child: Text(
                        track.channelName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: Colors.white.withValues(alpha: 0.86),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    track.title,
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 21,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.4,
                      color: Colors.white,
                    ),
                  ),
                  if (playerState.isResolvingStream) ...[
                    const SizedBox(height: 6),
                    Text(
                      'Resolving online audio stream...',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w500,
                        color: const Color(0xFF9EA2B3),
                      ),
                    ),
                  ],

                  if (playerState.hasError) ...[
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFF1F1114),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color:
                              const Color(0xFFFF3B2F).withValues(alpha: 0.38),
                        ),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.error_outline_rounded,
                            size: 17,
                            color: Color(0xFFFF3B2F),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              playerState.playbackError!,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 11.5,
                                color: Colors.white.withValues(alpha: 0.90),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          PressBounce(
                            onTap: playerCtrl.retryCurrentTrack,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Text(
                                'Retry',
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: const Color(0xFF08080A),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],

                  const SizedBox(height: 16),

                  // 4. Minimal Crimson Transport Row (`|<`   [||]   `>|`)
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      IconButton(
                        onPressed: playerCtrl.skipPrevious,
                        icon: const Icon(
                          Icons.skip_previous_rounded,
                          size: 28,
                          color: Color(0xFFE5382B),
                        ),
                      ),
                      PressBounce(
                        onTap: playerCtrl.togglePlayPause,
                        child: Container(
                          width: 50,
                          height: 50,
                          decoration: BoxDecoration(
                            color: const Color(0xFF171213),
                            borderRadius: BorderRadius.circular(15),
                            border: Border.all(
                              color: const Color(0xFFFF3B2F)
                                  .withValues(alpha: 0.18),
                            ),
                          ),
                          alignment: Alignment.center,
                          child: playerState.isLoadingAudio
                              ? const SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Color(0xFFFF3B2F),
                                  ),
                                )
                              : Icon(
                                  playerState.hasError
                                      ? Icons.refresh_rounded
                                      : playerState.isPlaying
                                          ? Icons.pause_rounded
                                          : Icons.play_arrow_rounded,
                                  size: 26,
                                  color: const Color(0xFFFF3B2F),
                                ),
                        ),
                      ),
                      IconButton(
                        onPressed: playerCtrl.skipNext,
                        icon: const Icon(
                          Icons.skip_next_rounded,
                          size: 28,
                          color: Color(0xFFE5382B),
                        ),
                      ),
                    ],
                  ),

                  const SizedBox(height: 16),

                  // 5. Split Timestamp Readout + Left Thumbnail + Interactive Waveform Scrubber
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        _formatDuration(displayedPos),
                        style: GoogleFonts.jetBrainsMono(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Container(
                        width: 1.5,
                        height: 11,
                        color: const Color(0xFFFF3B2F),
                      ),
                      const SizedBox(width: 10),
                      Text(
                        _formatDuration(effectiveDuration),
                        style: GoogleFonts.jetBrainsMono(
                          fontSize: 11,
                          fontWeight: FontWeight.w500,
                          color: const Color(0xFF626470),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      PressBounce(
                        onTap: () => _showUpNextSheet(
                          context,
                          queue,
                          track.id,
                          playerCtrl,
                        ),
                        child: Container(
                          width: 38,
                          height: 38,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: const Color(0xFFFF3B2F)
                                  .withValues(alpha: 0.28),
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: const Color(0xFFE5382B)
                                    .withValues(alpha: 0.22),
                                blurRadius: 10,
                              ),
                            ],
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(7),
                            child: track.coverUrl.isNotEmpty
                                ? CachedNetworkImage(
                                    imageUrl: track.coverUrl,
                                    fit: BoxFit.cover,
                                    errorWidget: (_, __, ___) =>
                                        Container(color: const Color(0xFF18181D)),
                                  )
                                : Container(
                                    color: const Color(0xFF18181D),
                                    child: const Icon(
                                      Icons.music_note_rounded,
                                      size: 18,
                                      color: Color(0xFFFF3B2F),
                                    ),
                                  ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: LayoutBuilder(
                          builder: (context, constraints) {
                            final width = math.max(1.0, constraints.maxWidth);
                            void updateDrag(double dx) {
                              final frac = (dx / width).clamp(0.0, 1.0);
                              setState(() => _dragFraction = frac);
                            }

                            void commitSeek(double frac) {
                              final targetMs =
                                  (frac * effectiveDuration.inMilliseconds)
                                      .round();
                              setState(() => _dragFraction = null);
                              playerCtrl.seek(
                                Duration(milliseconds: targetMs),
                              );
                            }

                            return GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTapDown: (d) {
                                final frac =
                                    (d.localPosition.dx / width).clamp(0.0, 1.0);
                                HapticFeedback.selectionClick();
                                commitSeek(frac);
                              },
                              onHorizontalDragStart: (d) =>
                                  updateDrag(d.localPosition.dx),
                              onHorizontalDragUpdate: (d) =>
                                  updateDrag(d.localPosition.dx),
                              onHorizontalDragEnd: (_) {
                                final frac = _dragFraction ?? progress;
                                commitSeek(frac);
                              },
                              onHorizontalDragCancel: () =>
                                  setState(() => _dragFraction = null),
                              child: SizedBox(
                                height: 54,
                                width: double.infinity,
                                child: CustomPaint(
                                  painter: _WaveformScrubberPainter(
                                    bars: waveformBars,
                                    progress: progress,
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ],
                  ),

                  const SizedBox(height: 14),

                  // 6. Subtle Monochrome + Signal-Red Utility Strip
                  Row(
                    children: [
                      Expanded(
                        child: _UtilityIconBtn(
                          icon: isLiked
                              ? Icons.favorite_rounded
                              : Icons.favorite_border_rounded,
                          active: isLiked,
                          onTap: () => libCtrl.toggleLike(track),
                        ),
                      ),
                      Expanded(
                        child: _UtilityIconBtn(
                          icon: Icons.lyrics_outlined,
                          onTap: () =>
                              ImmersiveLyricsSheet.show(context, track: track),
                        ),
                      ),
                      Expanded(
                        child: _UtilityIconBtn(
                          icon: Icons.tune_rounded,
                          onTap: () => AudioLabEqSheet.show(context),
                        ),
                      ),
                      Expanded(
                        child: _UtilityIconBtn(
                          icon: Icons.shuffle_rounded,
                          active: playerState.isShuffleEnabled,
                          onTap: playerCtrl.toggleShuffle,
                        ),
                      ),
                      Expanded(
                        child: _UtilityIconBtn(
                          icon: playerState.repeatMode == RepeatModeState.one
                              ? Icons.repeat_one_rounded
                              : Icons.repeat_rounded,
                          active:
                              playerState.repeatMode != RepeatModeState.off,
                          onTap: playerCtrl.cycleRepeatMode,
                        ),
                      ),
                      Expanded(
                        child: _UtilityIconBtn(
                          icon: Icons.queue_music_rounded,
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

                  const SizedBox(height: 8),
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
      color: const Color(0xFF131216),
      child: const Icon(
        Icons.music_note_rounded,
        color: Color(0xFFFF3B2F),
        size: 56,
      ),
    );
  }
}

class _WaveformScrubberPainter extends CustomPainter {
  final List<double> bars;
  final double progress;

  const _WaveformScrubberPainter({
    required this.bars,
    required this.progress,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (bars.isEmpty) return;

    final w = size.width;
    final h = size.height;
    final midY = h / 2;
    final count = bars.length;
    final step = w / count;
    final barWidth = (step * 0.48).clamp(1.6, 3.2);
    final playheadX = (progress.clamp(0.0, 1.0) * w).clamp(1.0, w - 1.0);

    final playedPaint = Paint()..color = const Color(0xFFEAECEF);
    final unplayedPaint = Paint()..color = const Color(0xFF343640);

    for (int i = 0; i < count; i++) {
      final cx = (i + 0.5) * step;
      final barH = (bars[i] * (h - 14)).clamp(4.0, h - 12);
      final rect = RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(cx, midY),
          width: barWidth,
          height: barH,
        ),
        Radius.circular(barWidth / 2),
      );
      canvas.drawRRect(
        rect,
        cx <= playheadX ? playedPaint : unplayedPaint,
      );
    }

    // Vertical glowing crimson playhead cursor line slicing through the waveform
    final glowPaint = Paint()
      ..color = const Color(0xFFFF3B2F).withValues(alpha: 0.45)
      ..strokeWidth = 4.0
      ..strokeCap = StrokeCap.round
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4);
    canvas.drawLine(
      Offset(playheadX, 1),
      Offset(playheadX, h - 1),
      glowPaint,
    );

    final needlePaint = Paint()
      ..color = const Color(0xFFFF3B2F)
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(
      Offset(playheadX, 1),
      Offset(playheadX, h - 1),
      needlePaint,
    );
  }

  @override
  bool shouldRepaint(covariant _WaveformScrubberPainter oldDelegate) {
    return oldDelegate.progress != progress || oldDelegate.bars != bars;
  }
}

class _UtilityIconBtn extends StatelessWidget {
  final IconData icon;
  final bool active;
  final VoidCallback onTap;

  const _UtilityIconBtn({
    required this.icon,
    required this.onTap,
    this.active = false,
  });

  @override
  Widget build(BuildContext context) {
    return PressBounce(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Icon(
          icon,
          size: 20,
          color: active ? const Color(0xFFFF2D3B) : const Color(0xFF757784),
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
