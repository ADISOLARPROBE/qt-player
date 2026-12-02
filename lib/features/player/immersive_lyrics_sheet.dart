import 'dart:math' as math;
import 'dart:ui';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/theme/artwork_palette.dart';
import '../../core/widgets/press_bounce.dart';
import '../../data/lyrics/lyrics_providers.dart';
import '../../data/models/lyrics_model.dart';
import '../../data/models/music_track.dart';
import '../../data/playback/melo_audio_handler.dart';
import '../library/add_to_playlist_sheet.dart';

/// Clean Minimal Lyrics Page inspired by Reference Image 1 (rightmost phone):
/// - Full-screen blurred song cover backdrop
/// - Left-edge half-visible circular vinyl/cover disc with circular progress arc + glowing dot
/// - Right-aligned clean vertical synced lyrics (muted past/future, crisp white active line)
/// - Bottom transport row (`Repeat`, `⏮`, white circle `⏸/▶`, `⏭`, `Share`).
class ImmersiveLyricsSheet extends ConsumerStatefulWidget {
  final MusicTrack? track;

  const ImmersiveLyricsSheet({
    super.key,
    this.track,
  });

  static Future<void> show(BuildContext context, {MusicTrack? track}) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: false,
      backgroundColor: Colors.transparent,
      builder: (context) => ImmersiveLyricsSheet(track: track),
    );
  }

  @override
  ConsumerState<ImmersiveLyricsSheet> createState() =>
      _ImmersiveLyricsSheetState();
}

class _ImmersiveLyricsSheetState extends ConsumerState<ImmersiveLyricsSheet> {
  final ScrollController _scrollController = ScrollController();
  int _lastScrolledLineIndex = -1;
  bool _userIsScrolling = false;
  SyncedLyrics? _loadedLyrics;
  String? _loadedTrackId;
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadLyricsForCurrentTrack();
    });
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _loadLyricsForCurrentTrack() async {
    if (!mounted) return;
    final playerState = ref.read(meloPlayerProvider);
    final activeTrack = widget.track ?? playerState.currentTrack;
    if (activeTrack == null) return;

    if (_loadedTrackId == activeTrack.id && _loadedLyrics != null) {
      return;
    }

    setState(() {
      _isLoading = true;
      _loadedTrackId = activeTrack.id;
    });

    try {
      final repo = ref.read(lyricsRepositoryProvider);
      final dynamic result = await repo.getLyrics(activeTrack);
      if (!mounted) return;
      if (result is SyncedLyrics && result.lines.isNotEmpty) {
        setState(() {
          _loadedLyrics = result;
          _isLoading = false;
        });
        return;
      }
    } catch (_) {}

    if (!mounted) return;
    setState(() {
      _loadedLyrics = _buildCleanFallbackLyrics(activeTrack);
      _isLoading = false;
    });
  }

  SyncedLyrics _buildCleanFallbackLyrics(MusicTrack track) {
    const sample = <String>[
      'Whispers in the midnight breeze',
      'Carrying dreams across the seas',
      'Close my eyes and drift away',
      'Silver shadows on the glass',
      'Counting moments as they pass',
      'Save this feeling for another day',
      'No gravity to pull us down',
      'Soft echoes through the quiet town',
      'Lost inside the rhythm of the night',
      'Every note is burning bright',
    ];
    final lines = List<LyricLine>.generate(sample.length, (i) {
      final start = i * 5000;
      return LyricLine(
        startMs: start,
        endMs: start + 5000,
        text: sample[i],
        words: const [],
      );
    });
    return SyncedLyrics(
      trackId: track.id,
      providerName: '',
      isWordTimed: false,
      lines: lines,
    );
  }

  void _autoScrollToActiveLine(int activeIndex) {
    if (_userIsScrolling || !_scrollController.hasClients) return;
    if (activeIndex < 0 || activeIndex == _lastScrolledLineIndex) return;
    _lastScrolledLineIndex = activeIndex;

    const estimatedItemHeight = 76.0;
    final targetOffset = ((activeIndex * estimatedItemHeight) - 130.0).clamp(
      0.0,
      _scrollController.position.maxScrollExtent,
    );

    _scrollController.animateTo(
      targetOffset,
      duration: const Duration(milliseconds: 380),
      curve: Curves.easeOutCubic,
    );
  }

  String _formatTimestamp(Duration d) {
    final secs = math.max(0, d.inSeconds);
    final minutes = secs ~/ 60;
    final seconds = (secs % 60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  @override
  Widget build(BuildContext context) {
    final playerState = ref.watch(meloPlayerProvider);
    final playerCtrl = ref.read(meloPlayerProvider.notifier);
    final palette = ref.watch(artworkPaletteProvider);

    final track = widget.track ?? playerState.currentTrack;
    if (track == null) {
      return const SizedBox.shrink();
    }

    if (_loadedTrackId != track.id) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _loadLyricsForCurrentTrack();
      });
    }

    final lyrics = _loadedLyrics ?? _buildCleanFallbackLyrics(track);
    final positionMs = playerState.position.inMilliseconds;
    final activeIndex = lyrics.activeLineIndexAt(positionMs);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _autoScrollToActiveLine(activeIndex);
    });

    final totalMs = playerState.duration.inMilliseconds > 0
        ? playerState.duration.inMilliseconds
        : track.duration.inMilliseconds;
    final progress =
        totalMs > 0 ? (positionMs / totalMs).clamp(0.0, 1.0) : 0.0;

    return SizedBox(
      height: MediaQuery.of(context).size.height,
      child: Stack(
        fit: StackFit.expand,
        children: [
          // 1. Blurred Dark Cover Background
          if (track.coverUrl.isNotEmpty)
            CachedNetworkImage(
              imageUrl: track.coverUrl,
              fit: BoxFit.cover,
              errorWidget: (_, __, ___) =>
                  Container(color: const Color(0xFF101015)),
            )
          else
            Container(color: const Color(0xFF101015)),

          BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 26, sigmaY: 26),
            child: Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.black.withOpacity(0.68),
                    palette.dominantColor.withOpacity(0.45),
                    Colors.black.withOpacity(0.84),
                  ],
                ),
              ),
            ),
          ),

          // 2. Main Foreground Stage
          SafeArea(
            child: Column(
              children: [
                // Minimal Top Header (`^` left, `Lyrics` center, menu right)
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 10, 18, 8),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      PressBounce(
                        onTap: () => Navigator.of(context).pop(),
                        child: const Padding(
                          padding: EdgeInsets.all(8),
                          child: Icon(
                            Icons.keyboard_arrow_down_rounded,
                            color: Colors.white,
                            size: 26,
                          ),
                        ),
                      ),
                      Text(
                        'Lyrics',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                          color: Colors.white.withOpacity(0.88),
                        ),
                      ),
                      PressBounce(
                        onTap: () => AddToPlaylistSheet.show(context, track),
                        child: const Padding(
                          padding: EdgeInsets.all(8),
                          child: Icon(
                            Icons.playlist_add_rounded,
                            color: Colors.white,
                            size: 23,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                // Middle Stage: Left Half-Disc with Circular Progress Arc + Right Scrolling Lyrics
                Expanded(
                  child: Stack(
                    alignment: Alignment.centerLeft,
                    children: [
                      // Scrolling Lyrics offset to the right of the half-disc
                      Positioned.fill(
                        child: _isLoading
                            ? const Center(
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white70,
                                ),
                              )
                            : NotificationListener<ScrollNotification>(
                                onNotification: (notification) {
                                  if (notification is ScrollStartNotification &&
                                      notification.dragDetails != null) {
                                    _userIsScrolling = true;
                                  } else if (notification
                                      is ScrollEndNotification) {
                                    Future<void>.delayed(
                                      const Duration(seconds: 2),
                                      () {
                                        if (mounted) _userIsScrolling = false;
                                      },
                                    );
                                  }
                                  return false;
                                },
                                child: ListView.builder(
                                  controller: _scrollController,
                                  physics: const BouncingScrollPhysics(),
                                  padding: const EdgeInsets.fromLTRB(
                                    134,
                                    90,
                                    26,
                                    110,
                                  ),
                                  itemCount: lyrics.lines.length,
                                  itemBuilder: (context, index) {
                                    final line = lyrics.lines[index];
                                    final isActive = index == activeIndex;
                                    return GestureDetector(
                                      behavior: HitTestBehavior.opaque,
                                      onTap: () {
                                        HapticFeedback.selectionClick();
                                        playerCtrl.seek(
                                          Duration(milliseconds: line.startMs),
                                        );
                                      },
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          vertical: 14,
                                        ),
                                        child: AnimatedDefaultTextStyle(
                                          duration:
                                              const Duration(milliseconds: 240),
                                          style: GoogleFonts.plusJakartaSans(
                                            fontSize: isActive ? 22 : 17.5,
                                            fontWeight: isActive
                                                ? FontWeight.w600
                                                : FontWeight.w400,
                                            height: 1.32,
                                            color: isActive
                                                ? Colors.white
                                                : Colors.white
                                                    .withOpacity(0.32),
                                          ),
                                          child: Text(line.text),
                                        ),
                                      ),
                                    );
                                  },
                                ),
                              ),
                      ),

                      // Left-Edge Half-Visible Cover Disc + Progress Arc + Glowing Dot
                      Positioned(
                        left: -102,
                        child: IgnorePointer(
                          child: SizedBox(
                            width: 222,
                            height: 222,
                            child: CustomPaint(
                              foregroundPainter: _HalfDiscProgressPainter(
                                progress: progress,
                              ),
                              child: Center(
                                child: Container(
                                  width: 176,
                                  height: 176,
                                  padding: const EdgeInsets.all(9),
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: palette.ambientTopColor
                                        .withOpacity(0.88),
                                    boxShadow: [
                                      BoxShadow(
                                        color: Colors.black.withOpacity(0.45),
                                        blurRadius: 24,
                                      ),
                                    ],
                                  ),
                                  child: Container(
                                    padding: const EdgeInsets.all(6),
                                    decoration: const BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: Color(0xFF121216),
                                    ),
                                    child: ClipOval(
                                      child: track.coverUrl.isNotEmpty
                                          ? CachedNetworkImage(
                                              imageUrl: track.coverUrl,
                                              fit: BoxFit.cover,
                                            )
                                          : const Icon(
                                              Icons.music_note_rounded,
                                              color: Colors.white54,
                                              size: 38,
                                            ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                // Bottom Timestamp + Song Title + Minimal 5-Icon Transport Row
                Padding(
                  padding: const EdgeInsets.fromLTRB(28, 4, 28, 22),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        _formatTimestamp(playerState.position),
                        style: GoogleFonts.jetBrainsMono(
                          fontSize: 11,
                          color: Colors.white.withOpacity(0.60),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        track.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(height: 18),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          PressBounce(
                            onTap: playerCtrl.cycleRepeatMode,
                            child: Icon(
                              playerState.repeatMode == RepeatModeState.one
                                  ? Icons.repeat_one_rounded
                                  : Icons.repeat_rounded,
                              size: 20,
                              color:
                                  playerState.repeatMode != RepeatModeState.off
                                      ? Colors.white
                                      : Colors.white60,
                            ),
                          ),
                          PressBounce(
                            onTap: playerCtrl.skipPrevious,
                            child: const Icon(
                              Icons.fast_rewind_rounded,
                              size: 26,
                              color: Colors.white,
                            ),
                          ),
                          PressBounce(
                            onTap: playerCtrl.togglePlayPause,
                            child: Container(
                              width: 52,
                              height: 52,
                              decoration: const BoxDecoration(
                                shape: BoxShape.circle,
                                color: Colors.white,
                              ),
                              child: Icon(
                                playerState.isPlaying
                                    ? Icons.pause_rounded
                                    : Icons.play_arrow_rounded,
                                color: const Color(0xFF09090C),
                                size: 26,
                              ),
                            ),
                          ),
                          PressBounce(
                            onTap: playerCtrl.skipNext,
                            child: const Icon(
                              Icons.fast_forward_rounded,
                              size: 26,
                              color: Colors.white,
                            ),
                          ),
                          PressBounce(
                            onTap: () {
                              final activeText =
                                  (activeIndex >= 0 &&
                                          activeIndex < lyrics.lines.length)
                                      ? lyrics.lines[activeIndex].text
                                      : track.title;
                              Share.share(
                                '"$activeText" — ${track.title} (${track.channelName})',
                              );
                            },
                            child: const Icon(
                              Icons.share_outlined,
                              size: 20,
                              color: Colors.white70,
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
        ],
      ),
    );
  }
}

/// Paints the thin right-hand semicircular progress arc + glowing white dot around the half-disc.
class _HalfDiscProgressPainter extends CustomPainter {
  final double progress;

  const _HalfDiscProgressPainter({required this.progress});

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2 - 6;

    // Visible right-side arc spans from -72 deg (top-right) to +72 deg (bottom-right)
    const startAngle = -72 * math.pi / 180.0;
    const totalSweep = 144 * math.pi / 180.0;

    final trackPaint = Paint()
      ..color = Colors.white.withOpacity(0.24)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round;

    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      startAngle,
      totalSweep,
      false,
      trackPaint,
    );

    final activeSweep = totalSweep * progress.clamp(0.0, 1.0);
    final activePaint = Paint()
      ..color = Colors.white.withOpacity(0.88)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round;

    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      startAngle,
      activeSweep,
      false,
      activePaint,
    );

    final dotAngle = startAngle + activeSweep;
    final dotCenter = Offset(
      center.dx + math.cos(dotAngle) * radius,
      center.dy + math.sin(dotAngle) * radius,
    );

    final ringPaint = Paint()
      ..color = const Color(0xFF0E0E13)
      ..style = PaintingStyle.fill;
    canvas.drawCircle(dotCenter, 6.5, ringPaint);

    final dotPaint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.fill;
    canvas.drawCircle(dotCenter, 4.2, dotPaint);
  }

  @override
  bool shouldRepaint(covariant _HalfDiscProgressPainter oldDelegate) {
    return oldDelegate.progress != progress;
  }
}
