import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../core/theme/app_colors.dart';
import '../../core/widgets/press_bounce.dart';
import '../../data/models/music_track.dart';
import '../../data/playback/local_library_service.dart';
import '../../data/playback/melo_audio_handler.dart';
import '../../data/youtube/youtube_music_service.dart';
import 'add_to_playlist_sheet.dart';

/// Kronos-inspired YouTube Channel / Artist Detail Screen.
/// Fetches real videos/songs from the YouTuber's YouTube channel.
class ArtistDetailScreen extends ConsumerStatefulWidget {
  final String channelId;
  final String artistName;
  final String artistImageUrl;
  final String avatarUrl;
  final String bio;
  final List<String> genres;
  final String monthlyListeners;
  final double rating;
  final List<MusicTrack>? artistTracks;

  const ArtistDetailScreen({
    super.key,
    this.channelId = '',
    required this.artistName,
    required this.artistImageUrl,
    this.avatarUrl = '',
    this.bio = '',
    this.genres = const ['YOUTUBE CHANNEL'],
    this.monthlyListeners = 'YouTube Channel',
    this.rating = 5.0,
    this.artistTracks,
  });

  @override
  ConsumerState<ArtistDetailScreen> createState() => _ArtistDetailScreenState();
}

class _ArtistDetailScreenState extends ConsumerState<ArtistDetailScreen> {
  List<MusicTrack> _channelTracks = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    if (widget.artistTracks != null && widget.artistTracks!.isNotEmpty) {
      _channelTracks = List<MusicTrack>.from(widget.artistTracks!);
    }
    _fetchChannelUploads();
  }

  Future<void> _fetchChannelUploads() async {
    try {
      final ytm = ref.read(youtubeMusicServiceProvider);
      final fetched = await ytm.fetchChannelTracks(
        channelId: widget.channelId,
        channelName: widget.artistName,
        limit: 25,
      );
      if (!mounted) return;
      if (fetched.isNotEmpty) {
        setState(() {
          _channelTracks = fetched;
          _isLoading = false;
        });
      } else {
        setState(() => _isLoading = false);
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final playerState = ref.watch(meloPlayerProvider);
    final playerCtrl = ref.read(meloPlayerProvider.notifier);
    final libState = ref.watch(libraryProvider);
    final libCtrl = ref.read(libraryProvider.notifier);

    final heroHeight = (MediaQuery.of(context).size.height * 0.42).clamp(
      280.0,
      390.0,
    );
    final effectiveAvatar =
        widget.avatarUrl.isNotEmpty ? widget.avatarUrl : widget.artistImageUrl;

    return Scaffold(
      backgroundColor: const Color(0xFF09090C),
      body: CustomScrollView(
        physics: const BouncingScrollPhysics(),
        slivers: [
          // 1. Full-Bleed Channel Banner / Hero fading into #09090C
          SliverToBoxAdapter(
            child: SizedBox(
              height: heroHeight,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (widget.artistImageUrl.isNotEmpty)
                    CachedNetworkImage(
                      imageUrl: widget.artistImageUrl,
                      fit: BoxFit.cover,
                      errorWidget: (_, __, ___) => Container(
                        color: const Color(0xFF15151D),
                      ),
                    )
                  else
                    Container(color: const Color(0xFF15151D)),

                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        stops: const [0.0, 0.35, 0.76, 1.0],
                        colors: [
                          Colors.black.withOpacity(0.42),
                          Colors.transparent,
                          const Color(0xFF09090C).withOpacity(0.88),
                          const Color(0xFF09090C),
                        ],
                      ),
                    ),
                  ),

                  // Top Back Button
                  SafeArea(
                    bottom: false,
                    child: Align(
                      alignment: Alignment.topLeft,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(18, 10, 18, 0),
                        child: PressBounce(
                          onTap: () => Navigator.of(context).maybePop(),
                          child: Container(
                            width: 40,
                            height: 40,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: Colors.black.withOpacity(0.45),
                              border: Border.all(
                                color: Colors.white.withOpacity(0.14),
                              ),
                            ),
                            child: const Icon(
                              Icons.arrow_back_rounded,
                              size: 20,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),

                  // Bottom Channel Avatar + YouTuber Name + Tag (Image 1 4th phone)
                  Positioned(
                    left: 18,
                    right: 18,
                    bottom: 8,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (effectiveAvatar.isNotEmpty)
                          Container(
                            width: 56,
                            height: 56,
                            margin: const EdgeInsets.only(bottom: 10),
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: Colors.white.withOpacity(0.85),
                                width: 1.5,
                              ),
                            ),
                            child: ClipOval(
                              child: CachedNetworkImage(
                                imageUrl: effectiveAvatar,
                                fit: BoxFit.cover,
                                errorWidget: (_, __, ___) => Container(
                                  color: const Color(0xFF1A1A22),
                                  child: const Icon(
                                    Icons.person_rounded,
                                    color: Colors.white70,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        Text(
                          widget.artistName,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 28,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.6,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            Text(
                              widget.monthlyListeners,
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 12.5,
                                color: const Color(0xFF8E8E9A),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(5),
                                border: Border.all(
                                  color: Colors.white.withOpacity(0.22),
                                ),
                              ),
                              child: Text(
                                'YOUTUBE CHANNEL',
                                style: GoogleFonts.jetBrainsMono(
                                  fontSize: 9.5,
                                  letterSpacing: 0.6,
                                  color: const Color(0xFFB8B8C4),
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
          ),

          // 2. Play All / Shuffle Action Row
          if (_channelTracks.isNotEmpty)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(18, 12, 18, 18),
                child: Row(
                  children: [
                    PressBounce(
                      onTap: () => playerCtrl.playTrack(
                        _channelTracks.first,
                        newQueue: _channelTracks,
                      ),
                      child: Container(
                        height: 40,
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.play_arrow_rounded,
                              size: 20,
                              color: Color(0xFF09090C),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              'Play Channel',
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: const Color(0xFF09090C),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    PressBounce(
                      onTap: () => playerCtrl.shuffleAll(_channelTracks),
                      child: Container(
                        height: 40,
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        decoration: BoxDecoration(
                          color: const Color(0xFF17171F),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: Colors.white.withOpacity(0.08),
                          ),
                        ),
                        child: const Icon(
                          Icons.shuffle_rounded,
                          size: 18,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),

          // 3. Numbered 01, 02, 03 Channel Tracklist (Image 1 2nd phone)
          if (_isLoading && _channelTracks.isEmpty)
            const SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.symmetric(vertical: 42),
                child: Center(
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                ),
              ),
            )
          else if (_channelTracks.isEmpty)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  'No uploads found for this channel.',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 13.5,
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
            )
          else
            SliverList(
              delegate: SliverChildBuilderDelegate(
                (context, index) {
                  final track = _channelTracks[index];
                  final isCurrent = playerState.currentTrack?.id == track.id;
                  final isLiked = libState.isTrackLiked(track.id);

                  return PressBounce(
                    onTap: () => playerCtrl.playTrack(
                      track,
                      newQueue: _channelTracks,
                    ),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 11,
                      ),
                      decoration: BoxDecoration(
                        border: Border(
                          bottom: BorderSide(
                            color: Colors.white.withOpacity(0.05),
                          ),
                        ),
                      ),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 26,
                            child: Text(
                              (index + 1).toString().padLeft(2, '0'),
                              style: GoogleFonts.jetBrainsMono(
                                fontSize: 12,
                                color: isCurrent
                                    ? Colors.white
                                    : const Color(0xFF6E6E7A),
                              ),
                            ),
                          ),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: CachedNetworkImage(
                              imageUrl: track.coverUrl,
                              width: 42,
                              height: 42,
                              fit: BoxFit.cover,
                              errorWidget: (_, __, ___) => Container(
                                width: 42,
                                height: 42,
                                color: const Color(0xFF191922),
                                child: const Icon(
                                  Icons.music_note_rounded,
                                  size: 18,
                                  color: Colors.white54,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  track.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w600,
                                    color: isCurrent
                                        ? Colors.white
                                        : const Color(0xFFEDEDFA),
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  track.channelName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 11.5,
                                    color: const Color(0xFF8A8A96),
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
                                  ? Colors.white
                                  : const Color(0xFF6E6E7A),
                            ),
                          ),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            onPressed: () =>
                                AddToPlaylistSheet.show(context, track),
                            icon: const Icon(
                              Icons.playlist_add_rounded,
                              size: 20,
                              color: Color(0xFF8E8E9B),
                            ),
                          ),
                          Text(
                            track.formattedDuration,
                            style: GoogleFonts.jetBrainsMono(
                              fontSize: 11.5,
                              color: const Color(0xFF8A8A96),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
                childCount: _channelTracks.length,
              ),
            ),

          const SliverToBoxAdapter(child: SizedBox(height: 110)),
        ],
      ),
    );
  }
}
