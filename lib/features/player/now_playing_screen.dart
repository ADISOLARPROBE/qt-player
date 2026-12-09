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
import '../../data/playback/melo_audio_handler.dart';
import '../../data/youtube/youtube_music_service.dart';
import '../library/add_to_playlist_sheet.dart';
import '../library/artist_detail_screen.dart';
import 'audio_lab_eq_sheet.dart';
import 'immersive_lyrics_sheet.dart';

/// Clean N-Music inspired Full-Screen Now Playing view:
/// - Pure matte black `#08080A` canvas
/// - Large rounded square artwork (or optional synced YouTube video canvas)
/// - Left-aligned title with signature red dot `.` + artist, right-aligned red heart
/// - Clean white progress slider + 5-control row with solid white circular play/pause button
/// - 4 circular action buttons (`Lyrics`, `Equalizer`, `Playlist`, `More`)
/// - Docked bottom `Up Next` preview card that opens the full queue sheet.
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
      final currentPos = ref.read(meloPlayerProvider).position;
      await controller.seekTo(currentPos);
      if (ref.read(meloPlayerProvider).isPlaying) {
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
        height: MediaQuery.of(ctx).size.height * 0.64,
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
        decoration: BoxDecoration(
          color: const Color(0xFF111115),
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

  void _showMoreOptions(BuildContext context, MusicTrack track) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
        decoration: BoxDecoration(
          color: const Color(0xFF121216),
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
    final playerState = ref.watch(meloPlayerProvider);
    final playerCtrl = ref.read(meloPlayerProvider.notifier);
    final libState = ref.watch(libraryProvider);
    final libCtrl = ref.read(libraryProvider.notifier);

    final track = playerState.currentTrack;
    if (track == null) {
      return const Scaffold(
        backgroundColor: Color(0xFF08080A),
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
    final nextTrack =
        queue.length > 1 ? queue[(safeIdx + 1) % queue.length] : track;

    final screenSize = MediaQuery.of(context).size;
    final coverSize =
        math.min(screenSize.width - 44, (screenSize.height * 0.34).clamp(185.0, 310.0));
    final vc = _videoController;

    return Scaffold(
      backgroundColor: const Color(0xFF08080A),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Column(
            children: [
              const SizedBox(height: 6),
              // 1. Minimal Top Bar (`←` | "Now Playing" | `⋮`)
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    onPressed: () => Navigator.of(context).maybePop(),
                    icon: const Icon(
                      Icons.arrow_back_rounded,
                      color: Colors.white,
                      size: 23,
                    ),
                  ),
                  Flexible(
                    child: Text(
                      'Now Playing',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: Colors.white,
                      ),
                    ),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    onPressed: () => _showMoreOptions(context, track),
                    icon: const Icon(
                      Icons.more_vert_rounded,
                      color: Colors.white,
                      size: 22,
                    ),
                  ),
                ],
              ),

              const Spacer(),

              // 2. Large Rounded Square Cover Art / Synced Video Stage
              GestureDetector(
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
                child: Container(
                  width: coverSize,
                  height: coverSize,
                  decoration: BoxDecoration(
                    color: const Color(0xFF141418),
                    borderRadius: BorderRadius.circular(22),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.08),
                    ),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(21),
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

              const Spacer(),

              // 3. Left-Aligned Title with Red Period `.` + Artist | Right Red Heart
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        RichText(
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          text: TextSpan(
                            children: [
                              TextSpan(
                                text: track.title,
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 21,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: -0.4,
                                  color: Colors.white,
                                ),
                              ),
                              TextSpan(
                                text: '.',
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 22,
                                  fontWeight: FontWeight.w800,
                                  color: const Color(0xFFFF2D3B),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 3),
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
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w500,
                              color: const Color(0xFF828490),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  PressBounce(
                    onTap: () => libCtrl.toggleLike(track),
                    child: Icon(
                      isLiked
                          ? Icons.favorite_rounded
                          : Icons.favorite_border_rounded,
                      size: 25,
                      color: isLiked
                          ? const Color(0xFFFF2D3B)
                          : Colors.white70,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),

              // 4. Clean White Scrubber + Timestamps
              SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  trackHeight: 2.8,
                  thumbShape: const RoundSliderThumbShape(
                    enabledThumbRadius: 5.5,
                  ),
                  overlayShape: SliderComponentShape.noOverlay,
                  activeTrackColor: Colors.white,
                  inactiveTrackColor: const Color(0xFF24242C),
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
              const SizedBox(height: 5),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    _formatDuration(displayedPos),
                    style: GoogleFonts.jetBrainsMono(
                      fontSize: 11,
                      color: const Color(0xFF7D7F8C),
                    ),
                  ),
                  Text(
                    _formatDuration(effectiveDuration),
                    style: GoogleFonts.jetBrainsMono(
                      fontSize: 11,
                      color: const Color(0xFF7D7F8C),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),

              // 5. Classic 5-Control Transport Row (White Circle Play/Pause)
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    onPressed: playerCtrl.toggleShuffle,
                    icon: Icon(
                      Icons.shuffle_rounded,
                      size: 21,
                      color: playerState.isShuffleEnabled
                          ? Colors.white
                          : const Color(0xFF6B6D78),
                    ),
                  ),
                  IconButton(
                    onPressed: playerCtrl.skipPrevious,
                    icon: const Icon(
                      Icons.skip_previous_rounded,
                      size: 32,
                      color: Colors.white,
                    ),
                  ),
                  PressBounce(
                    onTap: playerCtrl.togglePlayPause,
                    child: Container(
                      width: 60,
                      height: 60,
                      decoration: const BoxDecoration(
                        shape: BoxShape.circle,
                        color: Colors.white,
                      ),
                      alignment: Alignment.center,
                      child: playerState.isBuffering
                          ? const SizedBox(
                              width: 22,
                              height: 22,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.2,
                                color: Color(0xFF08080A),
                              ),
                            )
                          : Icon(
                              playerState.isPlaying
                                  ? Icons.pause_rounded
                                  : Icons.play_arrow_rounded,
                              size: 32,
                              color: const Color(0xFF08080A),
                            ),
                    ),
                  ),
                  IconButton(
                    onPressed: playerCtrl.skipNext,
                    icon: const Icon(
                      Icons.skip_next_rounded,
                      size: 32,
                      color: Colors.white,
                    ),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    onPressed: playerCtrl.cycleRepeatMode,
                    icon: Icon(
                      playerState.repeatMode == RepeatModeState.one
                          ? Icons.repeat_one_rounded
                          : Icons.repeat_rounded,
                      size: 21,
                      color: playerState.repeatMode != RepeatModeState.off
                          ? Colors.white
                          : const Color(0xFF6B6D78),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),

              // 6. 4 Circular Dark Action Buttons (`Lyrics`, `Equalizer`, `Playlist`, `More`)
              Row(
                children: [
                  Expanded(
                    child: _CircularActionItem(
                      icon: Icons.lyrics_outlined,
                      label: 'Lyrics',
                      onTap: () =>
                          ImmersiveLyricsSheet.show(context, track: track),
                    ),
                  ),
                  Expanded(
                    child: _CircularActionItem(
                      icon: Icons.tune_rounded,
                      label: 'Equalizer',
                      onTap: () => AudioLabEqSheet.show(context),
                    ),
                  ),
                  Expanded(
                    child: _CircularActionItem(
                      icon: Icons.playlist_add_rounded,
                      label: 'Playlist',
                      onTap: () => AddToPlaylistSheet.show(context, track),
                    ),
                  ),
                  Expanded(
                    child: _CircularActionItem(
                      icon: Icons.more_horiz_rounded,
                      label: 'More',
                      onTap: () => _showMoreOptions(context, track),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),

              // 7. Bottom "Up Next" Preview Card (Reference 2 Center Phone)
              PressBounce(
                onTap: () =>
                    _showUpNextSheet(context, queue, track.id, playerCtrl),
                child: Container(
                  padding: const EdgeInsets.fromLTRB(14, 10, 12, 12),
                  decoration: BoxDecoration(
                    color: const Color(0xFF141418),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.07),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Center(
                        child: Container(
                          width: 28,
                          height: 3,
                          decoration: BoxDecoration(
                            color: Colors.white24,
                            borderRadius: BorderRadius.circular(99),
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Up Next',
                        style: GoogleFonts.plusJakartaSans(
                          color: Colors.white,
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: SizedBox(
                              width: 40,
                              height: 40,
                              child: nextTrack.coverUrl.isNotEmpty
                                  ? CachedNetworkImage(
                                      imageUrl: nextTrack.coverUrl,
                                      fit: BoxFit.cover,
                                      errorWidget: (_, __, ___) => Container(
                                        color: const Color(0xFF202028),
                                      ),
                                    )
                                  : Container(color: const Color(0xFF202028)),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  nextTrack.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.plusJakartaSans(
                                    color: Colors.white,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                Text(
                                  nextTrack.channelName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.plusJakartaSans(
                                    color: const Color(0xFF7D7F8C),
                                    fontSize: 11.5,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Container(
                            width: 32,
                            height: 32,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: Colors.white.withValues(alpha: 0.08),
                            ),
                            child: const Icon(
                              Icons.playlist_play_rounded,
                              color: Colors.white,
                              size: 18,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }

  Widget _coverPlaceholder() {
    return Container(
      color: const Color(0xFF16161C),
      child: const Icon(
        Icons.music_note_rounded,
        color: Colors.white54,
        size: 52,
      ),
    );
  }
}

class _CircularActionItem extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _CircularActionItem({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return PressBounce(
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: const Color(0xFF16161B),
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.07),
              ),
            ),
            child: Icon(icon, color: Colors.white, size: 19),
          ),
          const SizedBox(height: 5),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.plusJakartaSans(
              color: const Color(0xFF8C8E9B),
              fontSize: 10.5,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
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
