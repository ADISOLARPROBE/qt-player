import 'dart:math' as math;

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
  ArtworkPalette? _carouselPalette;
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

    final fallbackPalette = carouselPool.isNotEmpty
        ? ArtworkPaletteExtractor.extractFromSeed(
            '${carouselPool[carouselPool.length ~/ 2].id}_${carouselPool[carouselPool.length ~/ 2].title}',
          )
        : ArtworkPalette.defaultPalette;
    final heroPalette = _carouselPalette ?? fallbackPalette;

    // Favorite & Quick-Pick square covers (Image 2 "Favorite" section)
    final favSeen = <String>{};
    final favoriteShowcase = <MusicTrack>[];
    for (final t in [...likedTracks, ...recentlyPlayed, ...curatedPool]) {
      if (favSeen.add(t.id)) {
        favoriteShowcase.add(t);
        if (favoriteShowcase.length >= 8) break;
      }
    }

    // "You might like" horizontal tagged picks (Image 1 section)
    final mightLikePicks = curatedPool.skip(3).take(8).toList();

    return ColoredBox(
      color: const Color(0xFF060608),
      child: Stack(
        fit: StackFit.expand,
        children: [
          // Soft warm artwork-reactive glow behind the center square cover
          Positioned(
            top: -20,
            left: -40,
            right: -40,
            height: 410,
            child: IgnorePointer(
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 520),
                curve: Curves.easeOutCubic,
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: const Alignment(0, -0.08),
                    radius: 0.88,
                    colors: [
                      heroPalette.ambientTopColor.withValues(alpha: 0.28),
                      heroPalette.dominantColor.withValues(alpha: 0.14),
                      Colors.transparent,
                    ],
                    stops: const [0.0, 0.52, 1.0],
                  ),
                ),
              ),
            ),
          ),
          SafeArea(
            bottom: false,
            child: CustomScrollView(
              controller: _scrollController,
              physics: const BouncingScrollPhysics(
                parent: AlwaysScrollableScrollPhysics(),
              ),
              slivers: [
                // 1. Minimal Top Bar (Reference 2: Left Avatar • Sleek Search • Right Tune Circle)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(18, 10, 18, 8),
                    child: Row(
                      children: [
                        PressBounce(
                          onTap: () => widget.onOpenProfile?.call(),
                          child: Container(
                            width: 38,
                            height: 38,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: const Color(0xFF16161D),
                              border: Border.all(
                                color: Colors.white.withValues(alpha: 0.14),
                              ),
                            ),
                            child: ClipOval(
                              child: AvatarImage(
                                pathOrUrl: userAvatarUrl,
                                size: 38,
                                iconSize: 18,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: PressBounce(
                            onTap: () => _openSearch(context),
                            child: Container(
                              height: 38,
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 13),
                              decoration: BoxDecoration(
                                color: const Color(0xFF14141B),
                                borderRadius: BorderRadius.circular(19),
                                border: Border.all(
                                  color: Colors.white.withValues(alpha: 0.08),
                                ),
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.search_rounded,
                                    size: 17,
                                    color: Colors.white.withValues(alpha: 0.56),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      'Search Songs & Channels',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: GoogleFonts.plusJakartaSans(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w500,
                                        color: Colors.white
                                            .withValues(alpha: 0.52),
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
                            width: 38,
                            height: 38,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: const Color(0xFF17171F),
                              border: Border.all(
                                color: Colors.white.withValues(alpha: 0.10),
                              ),
                            ),
                            child: const Icon(
                              Icons.tune_rounded,
                              size: 18,
                              color: Colors.white70,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

                // 2. Faded Horizontal Typographic Category Selector (Reference 1 "Songs  Recently played  Search")
                SliverToBoxAdapter(
                  child: SizedBox(
                    height: 38,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      itemCount: _tabs.length,
                      separatorBuilder: (_, __) => const SizedBox(width: 20),
                      itemBuilder: (context, index) {
                        final label = _tabs[index];
                        final selected = _selectedTab == label;
                        return GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => setState(() => _selectedTab = label),
                          child: Center(
                            child: AnimatedDefaultTextStyle(
                              duration: const Duration(milliseconds: 180),
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: selected ? 16 : 14.5,
                                fontWeight: selected
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                                letterSpacing: -0.2,
                                color: selected
                                    ? Colors.white
                                    : const Color(0xFF565867),
                              ),
                              child: Text(label),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),

                // 3. 3-Card Square Cover Stage + External Title/Artist + "Your rhythm" Pill Transport (Reference 2)
                if (carouselPool.isNotEmpty)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.only(top: 6, bottom: 22),
                      child: RepaintBoundary(
                        child: _StackedCoverFlowCarousel(
                          tracks: carouselPool,
                          activeTrackId: currentTrackId,
                          isPlayingNow: isPlayingNow,
                          onPaletteChanged: (p) {
                            if (_carouselPalette != p && mounted) {
                              setState(() => _carouselPalette = p);
                            }
                          },
                          onTogglePause: playerCtrl.togglePlayPause,
                          onPlayTrack: (selected) => playerCtrl.playTrack(
                            selected,
                            newQueue: curatedPool.isNotEmpty
                                ? curatedPool
                                : carouselPool,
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

                // 4A. "Favorite" Dark-Framed Square Cover Carousel (Reference 2)
                if (_selectedTab == 'All' && favoriteShowcase.isNotEmpty) ...[
                  SliverToBoxAdapter(
                    child: _SectionHeader(
                      title: 'Favorite',
                      actionLabel: 'See all ›',
                      onSeeAll: widget.onOpenLikedSongs,
                    ),
                  ),
                  SliverToBoxAdapter(
                    child: SizedBox(
                      height: 174,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        physics: const BouncingScrollPhysics(),
                        padding: const EdgeInsets.symmetric(horizontal: 18),
                        itemCount: favoriteShowcase.length,
                        separatorBuilder: (_, __) => const SizedBox(width: 12),
                        itemBuilder: (context, index) {
                          final track = favoriteShowcase[index];
                          final isCurrent = track.id == currentTrackId;
                          return _FramedSquareSongCard(
                            track: track,
                            isCurrent: isCurrent,
                            onTap: () => playerCtrl.playTrack(
                              track,
                              newQueue: favoriteShowcase,
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                  const SliverToBoxAdapter(child: SizedBox(height: 24)),
                ],

                // 4B. "You might like" Horizontal Genre-Tagged Cards (Reference 1)
                if (_selectedTab == 'All' && mightLikePicks.isNotEmpty) ...[
                  SliverToBoxAdapter(
                    child: _SectionHeader(
                      title: 'You might like',
                      actionLabel: 'SEE ALL',
                      onSeeAll: () => setState(() => _selectedTab = 'Curated'),
                    ),
                  ),
                  SliverToBoxAdapter(
                    child: SizedBox(
                      height: 82,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        physics: const BouncingScrollPhysics(),
                        padding: const EdgeInsets.symmetric(horizontal: 18),
                        itemCount: mightLikePicks.length,
                        separatorBuilder: (_, __) => const SizedBox(width: 12),
                        itemBuilder: (context, index) {
                          final track = mightLikePicks[index];
                          final isCurrent = track.id == currentTrackId;
                          return _MightLikeHorizontalCard(
                            track: track,
                            isCurrent: isCurrent,
                            onTap: () => playerCtrl.playTrack(
                              track,
                              newQueue: curatedPool,
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                  const SliverToBoxAdapter(child: SizedBox(height: 26)),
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
          ),
        ],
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
            Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: isCurrent
                      ? Colors.white.withValues(alpha: 0.36)
                      : Colors.white.withValues(alpha: 0.10),
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.32),
                    blurRadius: 14,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(13),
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
                              Colors.black.withValues(alpha: 0.10),
                              Colors.black.withValues(alpha: 0.68),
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
                            vertical: 3.5,
                          ),
                          decoration: BoxDecoration(
                            color: isCurrent
                                ? Colors.white
                                : Colors.black.withValues(alpha: 0.66),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.14),
                            ),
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
                            color: Colors.black.withValues(alpha: 0.72),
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
                      if (isCurrent)
                        Positioned(
                          bottom: 8,
                          left: 8,
                          child: Container(
                            width: 28,
                            height: 28,
                            decoration: const BoxDecoration(
                              shape: BoxShape.circle,
                              color: Colors.white,
                            ),
                            child: const Icon(
                              Icons.equalizer_rounded,
                              size: 16,
                              color: Color(0xFF09090C),
                            ),
                          ),
                        ),
                    ],
                  ),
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
                color: Colors.white,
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
                            color: isSaved ? AppColors.liveCoral : Colors.white,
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
        borderRadius: BorderRadius.circular(20),
        color: Colors.white.withValues(alpha: 0.045),
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.09),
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
              child: isCurrent
                  ? const Align(
                      alignment: Alignment.centerLeft,
                      child: Icon(
                        Icons.equalizer_rounded,
                        size: 15,
                        color: Colors.white,
                      ),
                    )
                  : Text(
                      '$rank',
                      style: GoogleFonts.jetBrainsMono(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: const Color(0xFF7B8092),
                      ),
                    ),
            ),
            ClipRRect(
              borderRadius: BorderRadius.circular(9),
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
                      color: isCurrent ? AppColors.liveCoral : Colors.white,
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
            const SizedBox(width: 6),
            IconButton(
              visualDensity: VisualDensity.compact,
              constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
              padding: EdgeInsets.zero,
              onPressed: onLike,
              icon: Icon(
                isLiked
                    ? Icons.favorite_rounded
                    : Icons.favorite_border_rounded,
                size: 18,
                color: isLiked
                    ? AppColors.liveCoral
                    : Colors.white.withValues(alpha: 0.62),
              ),
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              constraints: const BoxConstraints(minWidth: 26, minHeight: 30),
              padding: EdgeInsets.zero,
              onPressed: onAddPlaylist,
              icon: Icon(
                Icons.more_horiz_rounded,
                size: 19,
                color: Colors.white.withValues(alpha: 0.58),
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

/// Reference-2-style 3-Card Pure Square Rounded Cover Stage + External Title/Artist
/// + Tactile Dark Pill Transport Bar (`⏪   [ ▶ Your rhythm ]   ⏩`).
class _StackedCoverFlowCarousel extends StatefulWidget {
  final List<MusicTrack> tracks;
  final String? activeTrackId;
  final bool isPlayingNow;
  final ValueChanged<MusicTrack> onPlayTrack;
  final VoidCallback onTogglePause;
  final ValueChanged<ArtworkPalette>? onPaletteChanged;

  const _StackedCoverFlowCarousel({
    required this.tracks,
    required this.activeTrackId,
    required this.isPlayingNow,
    required this.onPlayTrack,
    required this.onTogglePause,
    this.onPaletteChanged,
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
  int _lastNotifiedIndex = -1;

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
    WidgetsBinding.instance.addPostFrameCallback((_) => _notifyActivePalette());
  }

  @override
  void dispose() {
    _snapController.dispose();
    super.dispose();
  }

  int _modIndex(int raw, int len) => ((raw % len) + len) % len;

  void _notifyActivePalette() {
    if (!mounted || widget.tracks.isEmpty || widget.onPaletteChanged == null) {
      return;
    }
    final idx = _modIndex(_virtualPage.round(), widget.tracks.length);
    if (idx == _lastNotifiedIndex) return;
    _lastNotifiedIndex = idx;
    final t = widget.tracks[idx];
    final palette = ArtworkPaletteExtractor.extractFromSeed(
      '${t.id}_${t.title}',
    );
    widget.onPaletteChanged!(palette);
  }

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
    WidgetsBinding.instance.addPostFrameCallback((_) => _notifyActivePalette());
  }

  void _stepCarousel(int deltaSteps) {
    final nextTarget = _virtualPage.round() + deltaSteps;
    _snapToVirtualPage(nextTarget);
    final selected = widget.tracks[_modIndex(nextTarget, widget.tracks.length)];
    widget.onPlayTrack(selected);
  }

  @override
  Widget build(BuildContext context) {
    if (widget.tracks.isEmpty) return const SizedBox.shrink();

    final count = widget.tracks.length;
    final baseRound = _virtualPage.round();
    final activeIdx = _modIndex(baseRound, count);
    final activeTrack = widget.tracks[activeIdx];
    final activePalette = ArtworkPaletteExtractor.extractFromSeed(
      '${activeTrack.id}_${activeTrack.title}',
    );
    final isCenteredPlaying =
        widget.activeTrackId == activeTrack.id && widget.isPlayingNow;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // 1. 3-Card Pure Square Rounded Cover Stage
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onHorizontalDragStart: (_) {
            _snapController.stop();
            _dragStartPage = _virtualPage;
            _lastHapticPage = _virtualPage.round();
          },
          onHorizontalDragUpdate: (details) {
            setState(() {
              _virtualPage -= details.delta.dx / 132.0;
            });
            final rounded = _virtualPage.round();
            if (rounded != _lastHapticPage) {
              _lastHapticPage = rounded;
              HapticFeedback.selectionClick();
              WidgetsBinding.instance
                  .addPostFrameCallback((_) => _notifyActivePalette());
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
            height: 224,
            width: double.infinity,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final width = constraints.maxWidth;
                const cardSize = 206.0;
                final centerX = (width - cardSize) / 2;

                final slots = <int>[];
                final centerInt = _virtualPage.round();
                final maxSide = count >= 3 ? 1 : 0;
                for (int v = centerInt - maxSide;
                    v <= centerInt + maxSide;
                    v++) {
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
                    // Soft warm glow halo behind the square cover
                    Positioned(
                      width: 230,
                      height: 200,
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 420),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          boxShadow: [
                            BoxShadow(
                              color: activePalette.ambientTopColor
                                  .withValues(alpha: 0.34),
                              blurRadius: 76,
                              spreadRadius: 12,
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
                        cardSize: cardSize,
                      ),
                  ],
                );
              },
            ),
          ),
        ),
        const SizedBox(height: 12),

        // 2. Centered Track Title & Artist directly underneath the square cover
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 28),
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 200),
            child: Column(
              key: ValueKey<String>(activeTrack.id),
              children: [
                Text(
                  activeTrack.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 17.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.3,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  activeTrack.channelName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: const Color(0xFF7D7F8E),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),

        // 3. Signature Dark Circle + "Your rhythm" Pill Row (Reference 2)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              PressBounce(
                onTap: () => _stepCarousel(-1),
                child: Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: const Color(0xFF191921),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.08),
                    ),
                  ),
                  child: const Icon(
                    Icons.fast_rewind_rounded,
                    size: 19,
                    color: Colors.white,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Flexible(
                child: PressBounce(
                  onTap: () {
                    if (widget.activeTrackId == activeTrack.id) {
                      widget.onTogglePause();
                    } else {
                      widget.onPlayTrack(activeTrack);
                    }
                  },
                  child: Container(
                    height: 44,
                    constraints: const BoxConstraints(maxWidth: 196),
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    decoration: BoxDecoration(
                      color: const Color(0xFF191921),
                      borderRadius: BorderRadius.circular(22),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.09),
                      ),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          isCenteredPlaying
                              ? Icons.pause_rounded
                              : Icons.play_arrow_rounded,
                          size: 20,
                          color: Colors.white,
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            isCenteredPlaying ? 'Playing now' : 'Your rhythm',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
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
                onTap: () => _stepCarousel(1),
                child: Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: const Color(0xFF191921),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.08),
                    ),
                  ),
                  child: const Icon(
                    Icons.fast_forward_rounded,
                    size: 19,
                    color: Colors.white,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildPerspectiveCard({
    required int virtualIndex,
    required MusicTrack track,
    required double centerX,
    required double cardSize,
  }) {
    final delta = virtualIndex - _virtualPage;
    final absDelta = delta.abs();

    final sign = delta < 0 ? -1.0 : 1.0;
    final spread = absDelta * 76.0;
    final dx = centerX + sign * spread;

    final scale = (1.0 - absDelta * 0.22).clamp(0.74, 1.0);
    final rotateY = (-delta * 0.22).clamp(-0.36, 0.36);
    final opacity = (1.0 - absDelta * 0.34).clamp(0.56, 1.0);
    final arcDropY = absDelta * 6.0;
    final isCenter = absDelta < 0.35;

    final matrix = Matrix4.identity()
      ..setEntry(3, 2, 0.0014)
      ..translate(0.0, arcDropY)
      ..rotateY(rotateY)
      ..scale(scale, scale);

    return Positioned(
      left: dx,
      top: (224 - cardSize) / 2,
      width: cardSize,
      height: cardSize,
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
            ),
          ),
        ),
      ),
    );
  }
}

/// Pure 1:1 Rounded Square Album Cover Card (unobstructed artwork, zero overlays).
class _CoverFlowGlassCard extends StatelessWidget {
  final MusicTrack track;
  final bool isCenter;

  const _CoverFlowGlassCard({
    required this.track,
    required this.isCenter,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
          color: Colors.white.withValues(alpha: isCenter ? 0.18 : 0.10),
          width: 1.0,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isCenter ? 0.62 : 0.36),
            blurRadius: isCenter ? 28 : 14,
            offset: const Offset(0, 14),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(23),
        child: track.coverUrl.isNotEmpty
            ? CachedNetworkImage(
                imageUrl: track.coverUrl,
                fit: BoxFit.cover,
                placeholder: (_, __) =>
                    Container(color: const Color(0xFF181820)),
                errorWidget: (_, __, ___) => Container(
                  color: const Color(0xFF181820),
                  child: const Icon(
                    Icons.music_note_rounded,
                    color: Colors.white54,
                    size: 42,
                  ),
                ),
              )
            : Container(
                color: const Color(0xFF181820),
                child: const Icon(
                  Icons.music_note_rounded,
                  color: Colors.white54,
                  size: 42,
                ),
              ),
      ),
    );
  }
}

/// Dark-framed square album card matching the "Favorite" row in Reference 2.
class _FramedSquareSongCard extends StatelessWidget {
  final MusicTrack track;
  final bool isCurrent;
  final VoidCallback onTap;

  const _FramedSquareSongCard({
    required this.track,
    required this.isCurrent,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return PressBounce(
      onTap: onTap,
      child: SizedBox(
        width: 124,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 124,
              height: 124,
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: const Color(0xFF0E0E14),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: isCurrent
                      ? Colors.white.withValues(alpha: 0.34)
                      : Colors.white.withValues(alpha: 0.10),
                ),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: track.coverUrl.isNotEmpty
                    ? CachedNetworkImage(
                        imageUrl: track.coverUrl,
                        fit: BoxFit.cover,
                        errorWidget: (_, __, ___) =>
                            Container(color: const Color(0xFF191922)),
                      )
                    : Container(
                        color: const Color(0xFF191922),
                        child: const Icon(
                          Icons.music_note_rounded,
                          color: Colors.white54,
                        ),
                      ),
              ),
            ),
            const SizedBox(height: 8),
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
            const SizedBox(height: 2),
            Text(
              track.channelName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 11,
                color: const Color(0xFF767887),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Horizontal tagged media card matching "You might like" (`Lyk Dis / Anderson Paak / [HIP HOP]`) in Reference 1.
class _MightLikeHorizontalCard extends StatelessWidget {
  final MusicTrack track;
  final bool isCurrent;
  final VoidCallback onTap;

  const _MightLikeHorizontalCard({
    required this.track,
    required this.isCurrent,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final badgeLabel = track.genre.trim().isNotEmpty
        ? track.genre.split(',').first.trim().toUpperCase()
        : 'TOP MIX';

    return PressBounce(
      onTap: onTap,
      child: Container(
        width: 238,
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: const Color(0xFF0F0F15),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isCurrent
                ? Colors.white.withValues(alpha: 0.28)
                : Colors.white.withValues(alpha: 0.08),
          ),
        ),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: SizedBox(
                width: 64,
                height: 64,
                child: track.coverUrl.isNotEmpty
                    ? CachedNetworkImage(
                        imageUrl: track.coverUrl,
                        fit: BoxFit.cover,
                        errorWidget: (_, __, ___) =>
                            Container(color: const Color(0xFF1A1A24)),
                      )
                    : Container(
                        color: const Color(0xFF1A1A24),
                        child: const Icon(
                          Icons.music_note_rounded,
                          color: Colors.white54,
                        ),
                      ),
              ),
            ),
            const SizedBox(width: 12),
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
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    track.channelName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 11.5,
                      color: const Color(0xFF7D7F8E),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 2.5,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFF1D1D27),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      badgeLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.jetBrainsMono(
                        fontSize: 8.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.4,
                        color: const Color(0xFF9EA0B0),
                      ),
                    ),
                  ),
                ],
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
                      color: const Color(0xFF7D7F8E),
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
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: const Color(0xFF7D7F8E),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
