import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../core/widgets/press_bounce.dart';
import '../../data/models/music_track.dart';
import '../../data/playback/local_library_service.dart';
import '../../data/playback/melo_audio_handler.dart';
import '../../data/youtube/youtube_music_service.dart';
import 'add_to_playlist_sheet.dart';

final youtubePlaylistTracksProvider =
    FutureProvider.family<List<MusicTrack>, String>((ref, browseId) async {
  final ytm = ref.read(youtubeMusicServiceProvider);
  return ytm.fetchYouTubePlaylistTracks(browseId, limit: 100);
});

/// Detail screen for a real YouTube Music Playlist (`VLPL...` / `VLOLAK5uy...`),
/// allowing users to stream all tracks, save/bookmark the playlist to cloud storage,
/// like songs, or add songs to personal playlists.
class YouTubePlaylistDetailScreen extends ConsumerWidget {
  final YouTubePlaylistPreview playlist;

  const YouTubePlaylistDetailScreen({
    super.key,
    required this.playlist,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tracksAsync = ref.watch(youtubePlaylistTracksProvider(playlist.browseId));
    final isSaved = ref.watch(
      libraryProvider.select(
        (s) => s.isYoutubePlaylistSaved(playlist.browseId),
      ),
    );
    final currentTrackId = ref.watch(
      meloPlayerProvider.select((s) => s.currentTrack?.id),
    );
    final playerCtrl = ref.read(meloPlayerProvider.notifier);
    final libCtrl = ref.read(libraryProvider.notifier);

    return Scaffold(
      backgroundColor: const Color(0xFF09090C),
      body: SafeArea(
        child: CustomScrollView(
          physics: const BouncingScrollPhysics(),
          slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(18, 10, 18, 8),
                child: Row(
                  children: [
                    PressBounce(
                      onTap: () => Navigator.of(context).maybePop(),
                      child: Container(
                        width: 38,
                        height: 38,
                        decoration: const BoxDecoration(
                          shape: BoxShape.circle,
                          color: Color(0xFF171720),
                        ),
                        child: const Icon(
                          Icons.chevron_left_rounded,
                          color: Colors.white,
                          size: 24,
                        ),
                      ),
                    ),
                    const Spacer(),
                    PressBounce(
                      onTap: () => libCtrl.toggleSaveYoutubePlaylist(playlist),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: isSaved
                              ? Colors.white
                              : const Color(0xFF171720),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: Colors.white.withOpacity(0.14),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              isSaved
                                  ? Icons.bookmark_rounded
                                  : Icons.bookmark_border_rounded,
                              size: 16,
                              color: isSaved
                                  ? const Color(0xFF09090C)
                                  : Colors.white,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              isSaved ? 'Saved' : 'Save Playlist',
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: isSaved
                                    ? const Color(0xFF09090C)
                                    : Colors.white,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(22, 10, 22, 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(22),
                        child: playlist.coverUrl.isNotEmpty
                            ? CachedNetworkImage(
                                imageUrl: playlist.coverUrl,
                                width: 196,
                                height: 196,
                                fit: BoxFit.cover,
                                errorWidget: (_, __, ___) => _fallbackCover(),
                              )
                            : _fallbackCover(),
                      ),
                    ),
                    const SizedBox(height: 20),
                    Text(
                      playlist.title,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 23,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                        letterSpacing: -0.4,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      playlist.subtitle,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 13,
                        color: const Color(0xFF8E92A4),
                      ),
                    ),
                    const SizedBox(height: 14),
                    tracksAsync.when(
                      data: (tracks) => Row(
                        children: [
                          Text(
                            '${tracks.length} Songs • YouTube Music',
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 12.5,
                              color: const Color(0xFF8E8E9B),
                            ),
                          ),
                          const Spacer(),
                          if (tracks.isNotEmpty)
                            PressBounce(
                              onTap: () => playerCtrl.playTrack(
                                tracks.first,
                                newQueue: tracks,
                              ),
                              child: Container(
                                width: 48,
                                height: 48,
                                decoration: const BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: Colors.white,
                                ),
                                child: const Icon(
                                  Icons.play_arrow_rounded,
                                  color: Color(0xFF09090C),
                                  size: 28,
                                ),
                              ),
                            ),
                        ],
                      ),
                      loading: () => const SizedBox.shrink(),
                      error: (_, __) => const SizedBox.shrink(),
                    ),
                  ],
                ),
              ),
            ),
            tracksAsync.when(
              loading: () => const SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.symmetric(vertical: 42),
                  child: Center(
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
              error: (_, __) => SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Center(
                    child: Text(
                      'Could not load playlist tracks. Check your connection.',
                      style: GoogleFonts.plusJakartaSans(
                        color: Colors.white70,
                      ),
                    ),
                  ),
                ),
              ),
              data: (tracks) => SliverPadding(
                padding: const EdgeInsets.fromLTRB(18, 0, 18, 40),
                sliver: SliverList.builder(
                  itemCount: tracks.length,
                  itemBuilder: (context, index) {
                    final track = tracks[index];
                    final isCurrent = track.id == currentTrackId;
                    return Consumer(
                      builder: (context, itemRef, _) {
                        final isLiked = itemRef.watch(
                          libraryProvider
                              .select((s) => s.isTrackLiked(track.id)),
                        );
                        return PressBounce(
                          onTap: () => playerCtrl.playTrack(
                            track,
                            newQueue: tracks,
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 7),
                            child: Row(
                              children: [
                                SizedBox(
                                  width: 24,
                                  child: Text(
                                    '${index + 1}',
                                    style: GoogleFonts.jetBrainsMono(
                                      fontSize: 11.5,
                                      color: isCurrent
                                          ? const Color(0xFF26B7E8)
                                          : const Color(0xFF7D8194),
                                    ),
                                  ),
                                ),
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(9),
                                  child: CachedNetworkImage(
                                    imageUrl: track.coverUrl,
                                    width: 46,
                                    height: 46,
                                    fit: BoxFit.cover,
                                    errorWidget: (_, __, ___) => Container(
                                      width: 46,
                                      height: 46,
                                      color: const Color(0xFF1D1F2B),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        track.title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: GoogleFonts.plusJakartaSans(
                                          fontSize: 13.5,
                                          fontWeight: isCurrent
                                              ? FontWeight.w700
                                              : FontWeight.w600,
                                          color: isCurrent
                                              ? const Color(0xFF26B7E8)
                                              : Colors.white,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        track.channelName,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: GoogleFonts.plusJakartaSans(
                                          fontSize: 11.5,
                                          color: const Color(0xFF8A8E9E),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                IconButton(
                                  visualDensity: VisualDensity.compact,
                                  onPressed: () => libCtrl.toggleLike(track),
                                  icon: Icon(
                                    isLiked
                                        ? Icons.favorite_rounded
                                        : Icons.favorite_border_rounded,
                                    size: 18,
                                    color: isLiked
                                        ? const Color(0xFF26B7E8)
                                        : Colors.white60,
                                  ),
                                ),
                                IconButton(
                                  visualDensity: VisualDensity.compact,
                                  onPressed: () =>
                                      AddToPlaylistSheet.show(context, track),
                                  icon: const Icon(
                                    Icons.playlist_add_rounded,
                                    size: 20,
                                    color: Colors.white60,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _fallbackCover() {
    return Container(
      width: 196,
      height: 196,
      color: const Color(0xFF181922),
      child: const Icon(
        Icons.queue_music_rounded,
        size: 56,
        color: Colors.white54,
      ),
    );
  }
}
