import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../core/widgets/press_bounce.dart';
import '../../data/playback/local_library_service.dart';
import '../../data/playback/qt_audio_handler.dart';
import 'now_playing_screen.dart';

/// Consistent dark monochrome mini-player bar docked cleanly above the bottom navigation bar.
/// Uses granular `.select(...)` selectors so 500ms position ticks only repaint the progress line.
class CapsuleMiniPlayer extends ConsumerWidget {
  final VoidCallback? onTap;
  final VoidCallback? onOpenJam;

  const CapsuleMiniPlayer({
    super.key,
    this.onTap,
    this.onOpenJam,
  });

  void _openNowPlaying(BuildContext context) {
    if (onTap != null) {
      onTap!();
      return;
    }
    Navigator.of(context).push(
      PageRouteBuilder<void>(
        transitionDuration: const Duration(milliseconds: 280),
        reverseTransitionDuration: const Duration(milliseconds: 220),
        pageBuilder: (context, animation, secondaryAnimation) {
          return const NowPlayingScreen();
        },
        transitionsBuilder: (context, animation, secondaryAnimation, child) {
          final curved = CurvedAnimation(
            parent: animation,
            curve: Curves.easeOutQuart,
            reverseCurve: Curves.easeInCubic,
          );
          return FadeTransition(
            opacity: curved,
            child: SlideTransition(
              position: Tween<Offset>(
                begin: const Offset(0, 0.07),
                end: Offset.zero,
              ).animate(curved),
              child: child,
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final track = ref.watch(qtPlayerProvider.select((s) => s.currentTrack));
    final isPlaying = ref.watch(qtPlayerProvider.select((s) => s.isPlaying));
    final isBuffering =
        ref.watch(qtPlayerProvider.select((s) => s.isBuffering));
    final isResolving =
        ref.watch(qtPlayerProvider.select((s) => s.isResolvingStream));
    final playbackError =
        ref.watch(qtPlayerProvider.select((s) => s.playbackError));
    final playerCtrl = ref.read(qtPlayerProvider.notifier);

    if (track == null) return const SizedBox.shrink();

    final isLoading = isResolving || isBuffering;
    final hasError = playbackError != null && playbackError.isNotEmpty;

    final isLiked = ref.watch(
      libraryProvider.select((s) => s.isTrackLiked(track.id)),
    );

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _openNowPlaying(context),
      onHorizontalDragEnd: (details) {
        final vx = details.primaryVelocity ?? 0;
        if (vx < -250) {
          playerCtrl.skipNext();
        } else if (vx > 250) {
          playerCtrl.skipPrevious();
        }
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: Container(
            height: 58,
            decoration: BoxDecoration(
              color: const Color(0xFF151519),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.08),
                width: 1,
              ),
            ),
            child: Stack(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(9, 7, 10, 8),
                  child: Row(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: track.coverUrl.isNotEmpty
                            ? CachedNetworkImage(
                                imageUrl: track.coverUrl,
                                width: 42,
                                height: 42,
                                fit: BoxFit.cover,
                                errorWidget: (_, __, ___) =>
                                    _LocalCoverPlaceholder(),
                              )
                            : _LocalCoverPlaceholder(),
                      ),
                      const SizedBox(width: 11),
                      Expanded(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              track.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 13.5,
                                height: 1.15,
                                fontWeight: FontWeight.w700,
                                color: Colors.white,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              hasError
                                  ? 'Stream error • Tap retry'
                                  : isResolving
                                      ? 'Resolving stream...'
                                      : track.channelName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 11.5,
                                height: 1.15,
                                fontWeight: FontWeight.w500,
                                color: hasError
                                    ? const Color(0xFFFF6B6B)
                                    : const Color(0xFF828490),
                              ),
                            ),
                          ],
                        ),
                      ),
                      PressBounce(
                        onTap: () => ref
                            .read(libraryProvider.notifier)
                            .toggleLike(track),
                        child: Padding(
                          padding: const EdgeInsets.all(6),
                          child: Icon(
                            isLiked
                                ? Icons.favorite_rounded
                                : Icons.favorite_border_rounded,
                            size: 20,
                            color: isLiked
                                ? const Color(0xFFFF2D3B)
                                : Colors.white70,
                          ),
                        ),
                      ),
                      PressBounce(
                        onTap: hasError
                            ? playerCtrl.retryCurrentTrack
                            : playerCtrl.togglePlayPause,
                        child: Padding(
                          padding: const EdgeInsets.all(6),
                          child: isLoading
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : Icon(
                                  hasError
                                      ? Icons.refresh_rounded
                                      : isPlaying
                                          ? Icons.pause_rounded
                                          : Icons.play_arrow_rounded,
                                  size: 24,
                                  color: hasError
                                      ? const Color(0xFFFF2D3B)
                                      : Colors.white,
                                ),
                        ),
                      ),
                      PressBounce(
                        onTap: playerCtrl.skipNext,
                        child: const Padding(
                          padding: EdgeInsets.all(4),
                          child: Icon(
                            Icons.skip_next_rounded,
                            size: 20,
                            color: Colors.white70,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: _MiniPlayerProgressBar(),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MiniPlayerProgressBar extends ConsumerWidget {
  const _MiniPlayerProgressBar();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final progress = ref.watch(
      qtPlayerProvider.select((s) {
        final durMs = s.duration.inMilliseconds > 0
            ? s.duration.inMilliseconds
            : (s.currentTrack?.duration.inMilliseconds ?? 0);
        if (durMs <= 0) return 0.0;
        return (s.position.inMilliseconds / durMs).clamp(0.0, 1.0);
      }),
    );

    return FractionallySizedBox(
      alignment: Alignment.centerLeft,
      widthFactor: progress,
      child: Container(
        height: 2,
        color: const Color(0xFFFF2D3B),
      ),
    );
  }
}

class _LocalCoverPlaceholder extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      width: 42,
      height: 42,
      color: const Color(0xFF202026),
      child: const Icon(
        Icons.music_note_rounded,
        size: 19,
        color: Colors.white70,
      ),
    );
  }
}
