import 'dart:math' as math;
import 'dart:ui';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/artwork_palette.dart';
import '../../core/widgets/avatar_image.dart';
import '../../core/widgets/press_bounce.dart';
import '../../data/models/music_track.dart';
import '../../data/playback/local_library_service.dart';
import '../../data/playback/melo_audio_handler.dart';
import '../../data/youtube/youtube_music_service.dart';
import '../library/add_to_playlist_sheet.dart';
import '../library/artist_detail_screen.dart';
import '../library/unified_search_screen.dart';
import '../library/youtube_playlist_detail_screen.dart';
import '../player/audio_lab_eq_sheet.dart';

class HomeScreen extends ConsumerStatefulWidget {
  final VoidCallback? onOpenSearch;
  final VoidCallback? onOpenLikedSongs;
  final VoidCallback? onOpenJamParty;
  final VoidCallback? onSeeAllPlaylists;
  final VoidCallback? onOpenProfile;

  const HomeScreen({
    super.key,
    this.onOpenSearch,
    this.onOpenLikedSongs,
    this.onOpenJamParty,
    this.onSeeAllPlaylists,
    this.onOpenProfile,
  });

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  final ScrollController _scrollController = ScrollController();

  String _selectedTab = 'All';
  int _curatedPageIndex = 0;
  static const int _songsPerPage = 20;

  static const List<String> _tabs = [
    'All',
    'Top Videos',
    'Playlists',
    'Curated',
    'Channels',
  ];

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _openSearch(BuildContext context) {
    if (widget.onOpenSearch != null) {
      widget.onOpenSearch!();
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => const Scaffold(
          backgroundColor: Color(0xFF09090C),
          body: UnifiedSearchScreen(),
        ),
      ),
    );
  }

  void _openYouTubePlaylist(
    BuildContext context,
    YouTubePlaylistPreview playlist,
  ) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => YouTubePlaylistDetailScreen(playlist: playlist),
      ),
    );
  }

  void _openChannelDetail(
    BuildContext context, {
    required String channelId,
    required String channelName,
    required String avatarUrl,
    String bannerUrl = '',
    String subscriberLabel = 'YouTube Channel',
    List<MusicTrack>? seedTracks,
  }) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ArtistDetailScreen(
          channelId: channelId,
          artistName: channelName,
          artistImageUrl: bannerUrl.isNotEmpty ? bannerUrl : avatarUrl,
          avatarUrl: avatarUrl,
          monthlyListeners: subscriberLabel,
          artistTracks: seedTracks,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final trendingAsync = ref.watch(youtubeTrendingProvider);
    final playlistsAsync = ref.watch(youtubePlaylistsProvider);
    final channelsAsync = ref.watch(youtubeChannelsProvider);

    // Granular selectors prevent rebuilding HomeScreen on every 500ms playback position tick
    final currentTrackId = ref.watch(
      meloPlayerProvider.select((s) => s.currentTrack?.id),
    );
    final isPlayingNow = ref.watch(
      meloPlayerProvider.select((s) => s.isPlaying),
    );
    final userAvatarUrl = ref.watch(
      libraryProvider.select((s) => s.userAvatarUrl),
    );
    final recentlyPlayed = ref.watch(
      libraryProvider.select((s) => s.recentlyPlayed),
    );
    final likedTracks = ref.watch(
      libraryProvider.select((s) => s.likedTracks),
    );
    final savedYtPlaylists = ref.watch(
      libraryProvider.select((s) => s.savedYoutubePlaylists),
    );

    final libCtrl = ref.read(libraryProvider.notifier);
    final playerCtrl = ref.read(meloPlayerProvider.notifier);

    final likedIdSet = likedTracks.map((t) => t.id).toSet();
    final savedYtIdSet = savedYtPlaylists.map((p) => p.browseId).toSet();

    // Bounded curated collection of 50-100 songs (max 80, zero infinite scroll)
    final curatedPool = (trendingAsync.valueOrNull ?? const <MusicTrack>[])
        .where((t) => t.source == TrackSource.youtube)
        .take(80)
        .toList();

    final carouselPool = curatedPool.take(12).toList();
    final dailyTopVideos = curatedPool.take(15).toList();
    final ytPlaylists =
        playlistsAsync.valueOrNull ?? const <YouTubePlaylistPreview>[];
    final channels = channelsAsync.valueOrNull ?? const <YouTubeChannelInfo>[];

    final totalPages = curatedPool.isEmpty
        ? 1
        : ((curatedPool.length + _songsPerPage - 1) ~/ _songsPerPage);
    final safePage =
        _curatedPageIndex.clamp(0, math.max(0, totalPages - 1)).toInt();
    final pageStart = safePage * _songsPerPage;
    final pageSongs = curatedPool.skip(pageStart).take(_songsPerPage).toList();

    // Jump Back In / Recent 6 pills
    final recentSeen = <String>{};
    final recentPills = <MusicTrack>[];
    for (final t in [...recentlyPlayed, ...curatedPool]) {
      if (recentSeen.add(t.id)) {
        recentPills.add(t);
        if (recentPills.length >= 6) break;
      }
    }

    return SafeArea(
      bottom: false,
      child: CustomScrollView(
        controller: _scrollController,
        physics: const BouncingScrollPhysics(
          parent: AlwaysScrollableScrollPhysics(),
        ),
        slivers: [
          // 1. Minimal Top Bar: Search Pill + Equalizer + Profile Avatar
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 12, 18, 12),
              child: Row(
                children: [
                  Expanded(
                    child: PressBounce(
                      onTap: () => _openSearch(context),
                      child: Container(
                        height: 42,
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        decoration: BoxDecoration(
                          color: const Color(0xFF151720),
                          borderRadius: BorderRadius.circular(21),
                          border: Border.all(
                            color: Colors.white.withOpacity(0.08),
                          ),
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.search_rounded,
                              size: 18,
                              color: Color(0xFF8A8E9E),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Search Songs & Channels',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 13,
                                  color: const Color(0xFF8A8E9E),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  PressBounce(
                    onTap: () => AudioLabEqSheet.show(context),
                    child: Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: const Color(0xFF171923),
                        border: Border.all(
                          color: Colors.white.withOpacity(0.10),
                        ),
                      ),
                      child: const Icon(
                        Icons.tune_rounded,
                        size: 18,
                        color: Colors.white,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  PressBounce(
                    onTap: () => widget.onOpenProfile?.call(),
                    child: Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: const Color(0xFF171923),
                        border: Border.all(
                          color: Colors.white.withOpacity(0.12),
                        ),
                      ),
                      child: ClipOval(
                        child: AvatarImage(
                          pathOrUrl: userAvatarUrl,
                          size: 40,
                          iconSize: 19,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),

          // 2. Preserved Centered 3D Cover-Flow Carousel
          if (carouselPool.isNotEmpty)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: RepaintBoundary(
                  child: _StackedCoverFlowCarousel(
                    tracks: carouselPool,
                    activeTrackId: currentTrackId,
                    isPlayingNow: isPlayingNow,
                    onPlayTrack: (selected) => playerCtrl.playTrack(
                      selected,
                      newQueue:
                          curatedPool.isNotEmpty ? curatedPool : carouselPool,
                    ),
                  ),
                ),
              ),
            )
          else if (trendingAsync.isLoading)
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
            ),

          // 3. Section Filter Pills
          SliverToBoxAdapter(
            child: SizedBox(
              height: 36,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 18),
                itemCount: _tabs.length,
                separatorBuilder: (_, __) => const SizedBox(width: 8),
                itemBuilder: (context, index) {
                  final label = _tabs[index];
                  final selected = _selectedTab == label;
                  return PressBounce(
                    onTap: () => setState(() => _selectedTab = label),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 180),
                      padding: const EdgeInsets.symmetric(horizontal: 15),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color:
                            selected ? Colors.white : const Color(0xFF171923),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        label,
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 12.5,
                          fontWeight:
                              selected ? FontWeight.w700 : FontWeight.w500,
                          color: selected
                              ? const Color(0xFF09090C)
                              : const Color(0xFF8E92A4),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),

          const SliverToBoxAdapter(child: SizedBox(height: 20)),

          // 4. "Recent" 2-Column Pill Grid
          if (_selectedTab == 'All' && recentPills.isNotEmpty) ...[
            const SliverToBoxAdapter(
              child: _SectionHeader(title: 'Recent'),
            ),
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              sliver: SliverGrid(
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 2,
                  mainAxisSpacing: 10,
                  crossAxisSpacing: 10,
                  childAspectRatio: 3.05,
                ),
                delegate: SliverChildBuilderDelegate(
                  (context, index) {
                    final track = recentPills[index];
                    final isCurrent = track.id == currentTrackId;
                    return PressBounce(
                      onTap: () => playerCtrl.playTrack(
                        track,
                        newQueue: recentPills,
                      ),
                      child: Container(
                        padding: const EdgeInsets.fromLTRB(6, 5, 10, 5),
                        decoration: BoxDecoration(
                          color: isCurrent
                              ? const Color(0xFF1D2434)
                              : const Color(0xFF171A24),
                          borderRadius: BorderRadius.circular(28),
                          border: Border.all(
                            color: isCurrent
                                ? const Color(0xFF26B7E8).withOpacity(0.45)
                                : Colors.white.withOpacity(0.06),
                          ),
                        ),
                        child: Row(
                          children: [
                            ClipOval(
                              child: track.coverUrl.isNotEmpty
                                  ? CachedNetworkImage(
                                      imageUrl: track.coverUrl,
                                      width: 40,
                                      height: 40,
                                      fit: BoxFit.cover,
                                      errorWidget: (_, __, ___) =>
                                          _circlePlaceholder(),
                                    )
                                  : _circlePlaceholder(),
                            ),
                            const SizedBox(width: 9),
                            Expanded(
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    track.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: GoogleFonts.plusJakartaSans(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w700,
                                      color: Colors.white,
                                    ),
                                  ),
                                  Text(
                                    track.channelName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: GoogleFonts.plusJakartaSans(
                                      fontSize: 10.5,
                                      color: const Color(0xFF8A8E9E),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                  childCount: recentPills.length,
                ),
              ),
            ),
            const SliverToBoxAdapter(child: SizedBox(height: 24)),
          ],

          // 5. Dedicated "Daily Top Music Videos" Widescreen Showcase (Limited & Organized)
          if ((_selectedTab == 'All' || _selectedTab == 'Top Videos') &&
              dailyTopVideos.isNotEmpty) ...[
            SliverToBoxAdapter(
              child: _SectionHeader(
                title: 'Daily Top Music Videos',
                subtitle: 'Trending across India • Top ${dailyTopVideos.length}',
                actionLabel: 'Play all',
                onSeeAll: () => playerCtrl.playTrack(
                  dailyTopVideos.first,
                  newQueue: dailyTopVideos,
                ),
              ),
            ),
            SliverToBoxAdapter(
              child: SizedBox(
                height: 196,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  physics: const BouncingScrollPhysics(),
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  itemCount: dailyTopVideos.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 14),
                  itemBuilder: (context, index) {
                    final videoTrack = dailyTopVideos[index];
                    final isCurrent = videoTrack.id == currentTrackId;
                    return _DailyVideoCard(
                      rank: index + 1,
                      track: videoTrack,
                      isCurrent: isCurrent,
                      onTap: () => playerCtrl.playTrack(
                        videoTrack,
                        newQueue: dailyTopVideos,
                      ),
                    );
                  },
                ),
              ),
            ),
            const SliverToBoxAdapter(child: SizedBox(height: 24)),
          ],

          // 6. Real YouTube Playlists Discovery Section
          if ((_selectedTab == 'All' || _selectedTab == 'Playlists') &&
              (ytPlaylists.isNotEmpty || playlistsAsync.isLoading)) ...[
            const SliverToBoxAdapter(
              child: _SectionHeader(
                title: 'Featured YouTube Playlists',
                subtitle: 'Live charts & regional mixes',
              ),
            ),
            if (ytPlaylists.isEmpty && playlistsAsync.isLoading)
              const SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.symmetric(vertical: 24),
                  child: Center(
                    child: SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white70,
                      ),
                    ),
                  ),
                ),
              )
            else
              SliverToBoxAdapter(
                child: SizedBox(
                  height: 198,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    physics: const BouncingScrollPhysics(),
                    padding: const EdgeInsets.symmetric(horizontal: 18),
                    itemCount: ytPlaylists.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 14),
                    itemBuilder: (context, index) {
                      final pl = ytPlaylists[index];
                      final isSaved = savedYtIdSet.contains(pl.browseId);
                      return _YouTubePlaylistCard(
                        playlist: pl,
                        isSaved: isSaved,
                        onTap: () => _openYouTubePlaylist(context, pl),
                        onToggleSave: () =>
                            libCtrl.toggleSaveYoutubePlaylist(pl),
                      );
                    },
                  ),
                ),
              ),
            const SliverToBoxAdapter(child: SizedBox(height: 24)),
          ],

          // 7. Bounded Curated Collection (50–100 Songs, Paginated in Pages of 20 — Zero Infinite Scroll)
          if (_selectedTab == 'All' || _selectedTab == 'Curated') ...[
            SliverToBoxAdapter(
              child: _SectionHeader(
                title: 'Curated Top Songs',
                subtitle: curatedPool.isNotEmpty
                    ? 'Showing ${pageStart + 1}–${pageStart + pageSongs.length} of ${curatedPool.length} songs'
                    : null,
              ),
            ),
            if (curatedPool.isEmpty && !trendingAsync.isLoading)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(18, 8, 18, 18),
                  child: Text(
                    'Connect to the internet to load curated YouTube songs.',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 13,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
              )
            else if (pageSongs.isNotEmpty) ...[
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  child: _PickedForYouContainer(
                    tracks: pageSongs,
                    startRank: pageStart + 1,
                    currentTrackId: currentTrackId,
                    likedIdSet: likedIdSet,
                    onPlay: (t) =>
                        playerCtrl.playTrack(t, newQueue: curatedPool),
                    onLike: libCtrl.toggleLike,
                    onAddPlaylist: (t) => AddToPlaylistSheet.show(context, t),
                  ),
                ),
              ),
              if (totalPages > 1)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(18, 14, 18, 0),
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: List.generate(totalPages, (idx) {
                          final start = idx * _songsPerPage + 1;
                          final end = math.min(
                            (idx + 1) * _songsPerPage,
                            curatedPool.length,
                          );
                          final active = idx == safePage;
                          return Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: PressBounce(
                              onTap: () =>
                                  setState(() => _curatedPageIndex = idx),
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 180),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 8,
                                ),
                                decoration: BoxDecoration(
                                  color: active
                                      ? Colors.white
                                      : const Color(0xFF171923),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: Colors.white.withOpacity(0.08),
                                  ),
                                ),
                                child: Text(
                                  '$start–$end',
                                  style: GoogleFonts.jetBrainsMono(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                    color: active
                                        ? const Color(0xFF09090C)
                                        : const Color(0xFF9EA2B3),
                                  ),
                                ),
                              ),
                            ),
                          );
                        }),
                      ),
                    ),
                  ),
                ),
            ],
            const SliverToBoxAdapter(child: SizedBox(height: 24)),
          ],

          // 8. "Channels for you" Horizontal Cards
          if ((_selectedTab == 'All' || _selectedTab == 'Channels') &&
              channels.isNotEmpty) ...[
            SliverToBoxAdapter(
              child: _SectionHeader(
                title: 'Channels for you',
                actionLabel: 'See all',
                onSeeAll: widget.onSeeAllPlaylists,
              ),
            ),
            SliverToBoxAdapter(
              child: SizedBox(
                height: 178,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  physics: const BouncingScrollPhysics(),
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  itemCount: channels.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 14),
                  itemBuilder: (context, index) {
                    final ch = channels[index];
                    return PressBounce(
                      onTap: () => _openChannelDetail(
                        context,
                        channelId: ch.channelId,
                        channelName: ch.name,
                        avatarUrl: ch.avatarUrl,
                        bannerUrl: ch.effectiveBanner,
                        subscriberLabel: ch.subscriberLabel,
                        seedTracks: ch.tracks,
                      ),
                      child: SizedBox(
                        width: 142,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(14),
                              child: CachedNetworkImage(
                                imageUrl: ch.effectiveBanner,
                                width: 142,
                                height: 112,
                                fit: BoxFit.cover,
                                errorWidget: (_, __, ___) => Container(
                                  width: 142,
                                  height: 112,
                                  color: const Color(0xFF1D202C),
                                  child: const Icon(
                                    Icons.person_rounded,
                                    color: Colors.white70,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              ch.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                                color: Colors.white,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              ch.tracks.isNotEmpty
                                  ? '${ch.tracks.first.title} • ${ch.subscriberLabel}'
                                  : ch.subscriberLabel,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 11,
                                color: const Color(0xFF8A8E9E),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ],

          const SliverToBoxAdapter(child: SizedBox(height: 175)),
        ],
      ),
    );
  }

  Widget _circlePlaceholder() {
    return Container(
      width: 40,
      height: 40,
      color: const Color(0xFF212430),
      child: const Icon(
        Icons.music_note_rounded,
        color: Colors.white54,
        size: 18,
      ),
    );
  }
}

class _DailyVideoCard extends StatelessWidget {
  final int rank;
  final MusicTrack track;
  final bool isCurrent;
  final VoidCallback onTap;

  const _DailyVideoCard({
    required this.rank,
    required this.track,
    required this.isCurrent,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return PressBounce(
      onTap: onTap,
      child: SizedBox(
        width: 226,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: SizedBox(
                width: 226,
                height: 130,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (track.coverUrl.isNotEmpty)
                      CachedNetworkImage(
                        imageUrl: track.coverUrl,
                        fit: BoxFit.cover,
                        errorWidget: (_, __, ___) =>
                            Container(color: const Color(0xFF1A1D29)),
                      )
                    else
                      Container(color: const Color(0xFF1A1D29)),
                    DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Colors.black.withOpacity(0.18),
                            Colors.black.withOpacity(0.65),
                          ],
                        ),
                      ),
                    ),
                    Positioned(
                      top: 8,
                      left: 8,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: isCurrent
                              ? const Color(0xFF26B7E8)
                              : Colors.black.withOpacity(0.72),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          '#$rank',
                          style: GoogleFonts.jetBrainsMono(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: isCurrent
                                ? const Color(0xFF09090C)
                                : Colors.white,
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      bottom: 8,
                      right: 8,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withOpacity(0.76),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          track.formattedDuration,
                          style: GoogleFonts.jetBrainsMono(
                            fontSize: 10,
                            fontWeight: FontWeight.w600,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      bottom: 8,
                      left: 8,
                      child: Container(
                        width: 30,
                        height: 30,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: Colors.white.withOpacity(0.92),
                        ),
                        child: Icon(
                          isCurrent
                              ? Icons.equalizer_rounded
                              : Icons.play_arrow_rounded,
                          size: 18,
                          color: const Color(0xFF09090C),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              track.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
                color: isCurrent ? const Color(0xFF26B7E8) : Colors.white,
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
    );
  }
}

class _YouTubePlaylistCard extends StatelessWidget {
  final YouTubePlaylistPreview playlist;
  final bool isSaved;
  final VoidCallback onTap;
  final VoidCallback onToggleSave;

  const _YouTubePlaylistCard({
    required this.playlist,
    required this.isSaved,
    required this.onTap,
    required this.onToggleSave,
  });

  @override
  Widget build(BuildContext context) {
    return PressBounce(
      onTap: onTap,
      child: SizedBox(
        width: 148,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: SizedBox(
                width: 148,
                height: 140,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (playlist.coverUrl.isNotEmpty)
                      CachedNetworkImage(
                        imageUrl: playlist.coverUrl,
                        fit: BoxFit.cover,
                        errorWidget: (_, __, ___) => Container(
                          color: const Color(0xFF1A1D29),
                          child: const Icon(
                            Icons.queue_music_rounded,
                            color: Colors.white54,
                            size: 36,
                          ),
                        ),
                      )
                    else
                      Container(
                        color: const Color(0xFF1A1D29),
                        child: const Icon(
                          Icons.queue_music_rounded,
                          color: Colors.white54,
                          size: 36,
                        ),
                      ),
                    Positioned(
                      top: 8,
                      right: 8,
                      child: GestureDetector(
                        onTap: onToggleSave,
                        child: Container(
                          width: 30,
                          height: 30,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: Colors.black.withOpacity(0.68),
                          ),
                          child: Icon(
                            isSaved
                                ? Icons.bookmark_rounded
                                : Icons.bookmark_border_rounded,
                            size: 16,
                            color: isSaved
                                ? const Color(0xFF26B7E8)
                                : Colors.white,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              playlist.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: Colors.white,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              playlist.subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 11,
                color: const Color(0xFF8A8E9E),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PickedForYouContainer extends StatelessWidget {
  final List<MusicTrack> tracks;
  final int startRank;
  final String? currentTrackId;
  final Set<String> likedIdSet;
  final ValueChanged<MusicTrack> onPlay;
  final ValueChanged<MusicTrack> onLike;
  final ValueChanged<MusicTrack> onAddPlaylist;

  const _PickedForYouContainer({
    required this.tracks,
    required this.startRank,
    required this.currentTrackId,
    required this.likedIdSet,
    required this.onPlay,
    required this.onLike,
    required this.onAddPlaylist,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 10, 8),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        gradient: LinearGradient(
          begin: Alignment.bottomLeft,
          end: Alignment.topRight,
          colors: [
            const Color(0xFF19323C).withOpacity(0.55),
            const Color(0xFF141720),
            const Color(0xFF13151E),
          ],
          stops: const [0.0, 0.48, 1.0],
        ),
        border: Border.all(
          color: Colors.white.withOpacity(0.08),
        ),
      ),
      child: Column(
        children: [
          for (int i = 0; i < tracks.length; i++)
            _PickedSongTile(
              rank: startRank + i,
              track: tracks[i],
              isCurrent: tracks[i].id == currentTrackId,
              isLiked: likedIdSet.contains(tracks[i].id),
              onPlay: () => onPlay(tracks[i]),
              onLike: () => onLike(tracks[i]),
              onAddPlaylist: () => onAddPlaylist(tracks[i]),
            ),
        ],
      ),
    );
  }
}

class _PickedSongTile extends StatelessWidget {
  final int rank;
  final MusicTrack track;
  final bool isCurrent;
  final bool isLiked;
  final VoidCallback onPlay;
  final VoidCallback onLike;
  final VoidCallback onAddPlaylist;

  const _PickedSongTile({
    required this.rank,
    required this.track,
    required this.isCurrent,
    required this.isLiked,
    required this.onPlay,
    required this.onLike,
    required this.onAddPlaylist,
  });

  @override
  Widget build(BuildContext context) {
    return PressBounce(
      onTap: onPlay,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 7),
        child: Row(
          children: [
            SizedBox(
              width: 24,
              child: Text(
                '$rank',
                style: GoogleFonts.jetBrainsMono(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: isCurrent
                      ? const Color(0xFF26B7E8)
                      : const Color(0xFF6F7486),
                ),
              ),
            ),
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: track.coverUrl.isNotEmpty
                  ? CachedNetworkImage(
                      imageUrl: track.coverUrl,
                      width: 46,
                      height: 46,
                      fit: BoxFit.cover,
                      errorWidget: (_, __, ___) => _thumbPlaceholder(),
                    )
                  : _thumbPlaceholder(),
            ),
            const SizedBox(width: 11),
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
                      fontWeight: isCurrent ? FontWeight.w700 : FontWeight.w600,
                      color: isCurrent ? const Color(0xFF26B7E8) : Colors.white,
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
            Text(
              track.formattedDuration,
              style: GoogleFonts.jetBrainsMono(
                fontSize: 11,
                color: const Color(0xFF8A8E9E),
              ),
            ),
            const SizedBox(width: 8),
            GestureDetector(
              onTap: onPlay,
              child: Container(
                width: 28,
                height: 28,
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  color: Color(0xFF26B7E8),
                ),
                child: Icon(
                  isCurrent ? Icons.pause_rounded : Icons.play_arrow_rounded,
                  size: 18,
                  color: const Color(0xFF09090C),
                ),
              ),
            ),
            const SizedBox(width: 2),
            IconButton(
              visualDensity: VisualDensity.compact,
              constraints: const BoxConstraints(minWidth: 28, minHeight: 30),
              padding: EdgeInsets.zero,
              onPressed: onLike,
              icon: Icon(
                isLiked
                    ? Icons.favorite_rounded
                    : Icons.favorite_border_rounded,
                size: 18,
                color: isLiked
                    ? const Color(0xFF26B7E8)
                    : Colors.white.withOpacity(0.70),
              ),
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              constraints: const BoxConstraints(minWidth: 24, minHeight: 30),
              padding: EdgeInsets.zero,
              onPressed: onAddPlaylist,
              icon: Icon(
                Icons.more_vert_rounded,
                size: 18,
                color: Colors.white.withOpacity(0.65),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _thumbPlaceholder() {
    return Container(
      width: 46,
      height: 46,
      color: const Color(0xFF1F222E),
      child: const Icon(
        Icons.music_note_rounded,
        color: Colors.white54,
        size: 18,
      ),
    );
  }
}

/// 5-Card Centered 3D Perspective Cover-Flow Carousel with modular wrap-around.
class _StackedCoverFlowCarousel extends StatefulWidget {
  final List<MusicTrack> tracks;
  final String? activeTrackId;
  final bool isPlayingNow;
  final ValueChanged<MusicTrack> onPlayTrack;

  const _StackedCoverFlowCarousel({
    required this.tracks,
    required this.activeTrackId,
    required this.isPlayingNow,
    required this.onPlayTrack,
  });

  @override
  State<_StackedCoverFlowCarousel> createState() =>
      _StackedCoverFlowCarouselState();
}

class _StackedCoverFlowCarouselState extends State<_StackedCoverFlowCarousel>
    with SingleTickerProviderStateMixin {
  late final AnimationController _snapController;
  Animation<double>? _snapAnim;
  double _virtualPage = 10000.0;
  double _dragStartPage = 10000.0;
  int _lastHapticPage = 10000;

  @override
  void initState() {
    super.initState();
    final mid = widget.tracks.isEmpty ? 0 : widget.tracks.length ~/ 2;
    _virtualPage = 10000.0 + mid;
    _lastHapticPage = _virtualPage.round();
    _snapController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 340),
    )..addListener(() {
        final anim = _snapAnim;
        if (anim != null && mounted) {
          setState(() {
            _virtualPage = anim.value;
          });
        }
      });
  }

  @override
  void dispose() {
    _snapController.dispose();
    super.dispose();
  }

  int _modIndex(int raw, int len) => ((raw % len) + len) % len;

  void _snapToVirtualPage(int target, {bool withHaptic = true}) {
    if (withHaptic) {
      HapticFeedback.mediumImpact();
    }
    _snapController.stop();
    _snapAnim = Tween<double>(
      begin: _virtualPage,
      end: target.toDouble(),
    ).animate(
      CurvedAnimation(
        parent: _snapController,
        curve: Curves.easeOutCubic,
      ),
    );
    _lastHapticPage = target;
    _snapController.forward(from: 0.0);
  }

  @override
  Widget build(BuildContext context) {
    if (widget.tracks.isEmpty) return const SizedBox.shrink();

    final count = widget.tracks.length;
    final baseRound = _virtualPage.round();
    final activeTrack = widget.tracks[_modIndex(baseRound, count)];
    final activePalette = ArtworkPaletteExtractor.extractFromSeed(
      '${activeTrack.id}_${activeTrack.title}',
    );

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onHorizontalDragStart: (_) {
        _snapController.stop();
        _dragStartPage = _virtualPage;
        _lastHapticPage = _virtualPage.round();
      },
      onHorizontalDragUpdate: (details) {
        setState(() {
          _virtualPage -= details.delta.dx / 128.0;
        });
        final rounded = _virtualPage.round();
        if (rounded != _lastHapticPage) {
          _lastHapticPage = rounded;
          HapticFeedback.selectionClick();
        }
      },
      onHorizontalDragEnd: (details) {
        var target = _virtualPage.round();
        final velocity = details.primaryVelocity ?? 0.0;
        if (velocity < -240) {
          final flickSteps =
              ((-velocity) / 900.0).ceil().clamp(1, count >= 5 ? 2 : 1);
          target = math.max(target, _dragStartPage.floor() + flickSteps);
        } else if (velocity > 240) {
          final flickSteps =
              (velocity / 900.0).ceil().clamp(1, count >= 5 ? 2 : 1);
          target = math.min(target, _dragStartPage.ceil() - flickSteps);
        }
        final didChangeTrack = target != _dragStartPage.round();
        _snapToVirtualPage(target, withHaptic: didChangeTrack);
      },
      child: SizedBox(
        height: 266,
        width: double.infinity,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            const cardW = 186.0;
            const cardH = 242.0;
            final centerX = (width - cardW) / 2;

            final slots = <int>[];
            final centerInt = _virtualPage.round();
            final maxSide = count >= 5 ? 2 : (count >= 3 ? 1 : 0);
            for (int v = centerInt - maxSide; v <= centerInt + maxSide; v++) {
              slots.add(v);
            }
            slots.sort((a, b) {
              final dA = (a - _virtualPage).abs();
              final dB = (b - _virtualPage).abs();
              return dB.compareTo(dA);
            });

            return Stack(
              alignment: Alignment.center,
              clipBehavior: Clip.none,
              children: [
                Positioned(
                  width: 250,
                  height: 200,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 360),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(
                          color:
                              activePalette.ambientTopColor.withOpacity(0.32),
                          blurRadius: 68,
                          spreadRadius: 14,
                        ),
                      ],
                    ),
                  ),
                ),
                for (final vIdx in slots)
                  _buildPerspectiveCard(
                    virtualIndex: vIdx,
                    track: widget.tracks[_modIndex(vIdx, count)],
                    centerX: centerX,
                    cardW: cardW,
                    cardH: cardH,
                  ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildPerspectiveCard({
    required int virtualIndex,
    required MusicTrack track,
    required double centerX,
    required double cardW,
    required double cardH,
  }) {
    final delta = virtualIndex - _virtualPage;
    final absDelta = delta.abs();

    final sign = delta < 0 ? -1.0 : 1.0;
    final spread = absDelta <= 1.0
        ? absDelta * 76.0
        : 76.0 + (absDelta - 1.0) * 52.0;
    final dx = centerX + sign * spread;

    final scale = (1.0 - absDelta * 0.13).clamp(0.68, 1.0);
    final rotateY = (-delta * 0.24).clamp(-0.48, 0.48);
    final opacity = (1.0 - absDelta * 0.18).clamp(0.42, 1.0);
    final arcDropY = absDelta * 5.0;
    final isCenter = absDelta < 0.35;
    final isPlayingCard =
        widget.activeTrackId == track.id && widget.isPlayingNow;

    final matrix = Matrix4.identity()
      ..setEntry(3, 2, 0.0015)
      ..translate(0.0, arcDropY)
      ..rotateY(rotateY)
      ..scale(scale, scale);

    return Positioned(
      left: dx,
      top: (266 - cardH) / 2,
      width: cardW,
      height: cardH,
      child: GestureDetector(
        onTap: () {
          if (isCenter) {
            widget.onPlayTrack(track);
          } else {
            _snapToVirtualPage(virtualIndex);
            widget.onPlayTrack(track);
          }
        },
        child: Opacity(
          opacity: opacity,
          child: Transform(
            alignment: Alignment.center,
            transform: matrix,
            child: _CoverFlowGlassCard(
              track: track,
              isCenter: isCenter,
              isPlayingCard: isPlayingCard,
            ),
          ),
        ),
      ),
    );
  }
}

class _CoverFlowGlassCard extends StatelessWidget {
  final MusicTrack track;
  final bool isCenter;
  final bool isPlayingCard;

  const _CoverFlowGlassCard({
    required this.track,
    required this.isCenter,
    required this.isPlayingCard,
  });

  @override
  Widget build(BuildContext context) {
    final seedPalette = ArtworkPaletteExtractor.extractFromSeed(
      '${track.id}_${track.title}',
    );

    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: isPlayingCard
              ? const Color(0xFF26B7E8).withOpacity(0.75)
              : Colors.white.withOpacity(isCenter ? 0.32 : 0.18),
          width: isCenter ? 1.4 : 1.0,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(isCenter ? 0.52 : 0.34),
            blurRadius: isCenter ? 26 : 16,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(21),
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (track.coverUrl.isNotEmpty)
              CachedNetworkImage(
                imageUrl: track.coverUrl,
                fit: BoxFit.cover,
                placeholder: (_, __) =>
                    Container(color: const Color(0xFF1A1A22)),
                errorWidget: (_, __, ___) => Container(
                  color: const Color(0xFF1A1A22),
                  child: const Icon(
                    Icons.music_note_rounded,
                    color: Colors.white54,
                    size: 40,
                  ),
                ),
              )
            else
              Container(
                color: const Color(0xFF1A1A22),
                child: const Icon(
                  Icons.music_note_rounded,
                  color: Colors.white54,
                  size: 40,
                ),
              ),
            if (isCenter)
              Positioned(
                top: 10,
                right: 10,
                child: Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.black.withOpacity(0.55),
                    border: Border.all(color: Colors.white24),
                  ),
                  child: Icon(
                    isPlayingCard
                        ? Icons.graphic_eq_rounded
                        : Icons.play_arrow_rounded,
                    size: 17,
                    color: isPlayingCard
                        ? const Color(0xFF26B7E8)
                        : Colors.white,
                  ),
                ),
              ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: 68,
              child: ClipRect(
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          seedPalette.dominantColor.withOpacity(0.58),
                          const Color(0xFF1D1D24).withOpacity(0.86),
                        ],
                      ),
                      border: Border(
                        top: BorderSide(
                          color: Colors.white.withOpacity(0.14),
                          width: 0.8,
                        ),
                      ),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          track.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                            letterSpacing: -0.2,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          track.channelName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w500,
                            color: Colors.white.withOpacity(0.76),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  final String title;
  final String? subtitle;
  final String actionLabel;
  final VoidCallback? onSeeAll;

  const _SectionHeader({
    required this.title,
    this.subtitle,
    this.actionLabel = 'See more',
    this.onSeeAll,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 0, 18, 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 17.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.3,
                    color: Colors.white,
                  ),
                ),
                if (subtitle != null && subtitle!.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    subtitle!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 11.5,
                      color: const Color(0xFF8A8E9E),
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (onSeeAll != null) ...[
            const SizedBox(width: 10),
            GestureDetector(
              onTap: onSeeAll,
              child: Text(
                actionLabel,
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: const Color(0xFF26B7E8),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
