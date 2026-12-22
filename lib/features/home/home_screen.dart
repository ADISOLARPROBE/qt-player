import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/artwork_palette.dart';
import '../../core/utils/platform_bridge.dart';
import '../../core/widgets/avatar_image.dart';
import '../../core/widgets/press_bounce.dart';
import '../../data/models/music_track.dart';
import '../../data/playback/local_library_service.dart';
import '../../data/playback/qt_audio_handler.dart';
import '../../data/youtube/youtube_music_service.dart';
import '../library/add_to_playlist_sheet.dart';
import '../library/artist_detail_screen.dart';
import '../library/unified_search_screen.dart';
import '../library/youtube_playlist_detail_screen.dart';
import '../player/audio_lab_eq_sheet.dart';

class HomeScreen extends ConsumerStatefulWidget {
  final VoidCallback? onOpenSearch;
  final ValueChanged<String>? onVoiceSearchQuery;
  final VoidCallback? onOpenLikedSongs;
  final VoidCallback? onOpenJamParty;
  final VoidCallback? onSeeAllPlaylists;
  final VoidCallback? onOpenProfile;

  const HomeScreen({
    super.key,
    this.onOpenSearch,
    this.onVoiceSearchQuery,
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

  bool _isVoiceListening = false;

  void _openSearch(BuildContext context, {String? initialQuery}) {
    final trimmed = initialQuery?.trim() ?? '';
    if (trimmed.isNotEmpty && widget.onVoiceSearchQuery != null) {
      widget.onVoiceSearchQuery!(trimmed);
      return;
    }
    if (trimmed.isEmpty && widget.onOpenSearch != null) {
      widget.onOpenSearch!();
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => Scaffold(
          backgroundColor: const Color(0xFF09090C),
          body: UnifiedSearchScreen(
            initialQuery: trimmed,
            queryRequestSeq: trimmed.isNotEmpty ? 1 : 0,
          ),
        ),
      ),
    );
  }

  Future<void> _handleVoiceSearch(BuildContext ctx) async {
    if (_isVoiceListening) return;
    setState(() => _isVoiceListening = true);
    final spoken = await PlatformBridge.startVoiceSearch();
    if (!mounted) return;
    setState(() => _isVoiceListening = false);
    if (spoken != null && spoken.isNotEmpty) {
      _openSearch(context, initialQuery: spoken);
    }
  }

  void _showAllCuratedSheet(
    BuildContext context, {
    required List<MusicTrack> curatedPool,
    required String? currentTrackId,
    required Set<String> likedIdSet,
    required QtPlayerController playerCtrl,
    required LocalLibraryNotifier libCtrl,
  }) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(ctx).height * 0.85,
        ),
        decoration: BoxDecoration(
          color: const Color(0xFF0E0E12),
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
              const SizedBox(height: 12),
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.22),
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 16, 10),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Curated Top Songs',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                    ),
                    Text(
                      '${curatedPool.length} songs',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 12,
                        color: const Color(0xFF8A8E9E),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: SingleChildScrollView(
                  physics: const BouncingScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                  child: _PickedForYouContainer(
                    tracks: curatedPool,
                    startRank: 1,
                    currentTrackId: currentTrackId,
                    likedIdSet: likedIdSet,
                    onPlay: (t) {
                      playerCtrl.playTrack(t, newQueue: curatedPool);
                      Navigator.of(ctx).pop();
                    },
                    onLike: libCtrl.toggleLike,
                    onAddPlaylist: (t) => AddToPlaylistSheet.show(ctx, t),
                  ),
                ),
              ),
            ],
          ),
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
    final worldTrendingAsync = ref.watch(youtubeWorldTrendingProvider);
    final personalizedAsync = ref.watch(youtubePersonalizedSuggestionsProvider);
    final trendingAsync = ref.watch(youtubeTrendingProvider);
    final playlistsAsync = ref.watch(youtubePlaylistsProvider);
    final channelsAsync = ref.watch(youtubeChannelsProvider);

    // Granular selectors prevent rebuilding HomeScreen on every 500ms playback position tick
    final currentTrackId = ref.watch(
      qtPlayerProvider.select((s) => s.currentTrack?.id),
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
    final playerCtrl = ref.read(qtPlayerProvider.notifier);

    final likedIdSet = likedTracks.map((t) => t.id).toSet();
    final savedYtIdSet = savedYtPlaylists.map((p) => p.browseId).toSet();

    // Bounded curated collection of 50-100 songs (max 80, zero infinite scroll)
    final curatedPool = (trendingAsync.valueOrNull ?? const <MusicTrack>[])
        .where((t) => t.source == TrackSource.youtube)
        .take(80)
        .toList();

    // Hero carousel uses World Trending songs (fallback to India curated pool when offline/loading)
    final worldPool = (worldTrendingAsync.valueOrNull ?? const <MusicTrack>[])
        .where((t) => t.source == TrackSource.youtube)
        .take(16)
        .toList();
    final carouselPool =
        worldPool.isNotEmpty ? worldPool : curatedPool.take(12).toList();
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

    // Favorite & Recently Played square covers (N-Music "Recently Played" row)
    final favSeen = <String>{};
    final favoriteShowcase = <MusicTrack>[];
    for (final t in [...recentlyPlayed, ...likedTracks, ...curatedPool]) {
      if (favSeen.add(t.id)) {
        favoriteShowcase.add(t);
        if (favoriteShowcase.length >= 8) break;
      }
    }

    // "Made for You" uses YouTube Music's RDAMVM Radio suggestions based on user's listening
    final personalizedPool =
        (personalizedAsync.valueOrNull ?? const <MusicTrack>[])
            .where((t) => t.source == TrackSource.youtube)
            .toList();
    final hasListeningSeeds =
        recentlyPlayed.isNotEmpty || likedTracks.isNotEmpty;
    final mightLikePicks = personalizedPool.isNotEmpty
        ? personalizedPool.take(12).toList()
        : curatedPool.skip(3).take(8).toList();

    return ColoredBox(
      color: const Color(0xFF08080A),
      child: SafeArea(
        bottom: false,
        child: CustomScrollView(
          controller: _scrollController,
          physics: const BouncingScrollPhysics(
            parent: AlwaysScrollableScrollPhysics(),
          ),
          slivers: [
            // 1. Clean Top Header Row: Avatar + Search Bar + Equalizer (no brand or greeting text)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(18, 10, 18, 12),
                child: Row(
                  children: [
                    PressBounce(
                      onTap: () => widget.onOpenProfile?.call(),
                      child: Container(
                        width: 38,
                        height: 38,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: const Color(0xFF141418),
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
                          height: 40,
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          decoration: BoxDecoration(
                            color: const Color(0xFF141418),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.08),
                            ),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.search_rounded,
                                size: 17,
                                color: Colors.white.withValues(alpha: 0.52),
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
                                    color: Colors.white.withValues(alpha: 0.50),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTap: () => _handleVoiceSearch(context),
                                child: Container(
                                  width: 28,
                                  height: 28,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: _isVoiceListening
                                        ? const Color(0xFFFF2D3B)
                                        : Colors.white.withValues(alpha: 0.07),
                                  ),
                                  child: Icon(
                                    _isVoiceListening
                                        ? Icons.graphic_eq_rounded
                                        : Icons.mic_rounded,
                                    size: 15,
                                    color: Colors.white.withValues(alpha: 0.88),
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
                          color: const Color(0xFF141418),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.09),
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

            // 2. N-Music Solid Pill Filter Row (White Active Pill / Charcoal Inactive Pills)
            SliverToBoxAdapter(
              child: SizedBox(
                height: 36,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  itemCount: _tabs.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 8),
                  itemBuilder: (context, index) {
                    final label = _tabs[index];
                    final selected = _selectedTab == label;
                    return PressBounce(
                      onTap: () => setState(() => _selectedTab = label),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 180),
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: selected
                              ? Colors.white
                              : const Color(0xFF141418),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: selected
                                ? Colors.white
                                : Colors.white.withValues(alpha: 0.08),
                          ),
                        ),
                        child: Text(
                          label,
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 12.5,
                            fontWeight:
                                selected ? FontWeight.w700 : FontWeight.w600,
                            color: selected
                                ? const Color(0xFF08080A)
                                : const Color(0xFF8A8C98),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),

            // 3. Pure Cover-Flow Card Stage (clean cards only — no extra controls underneath)
            if (carouselPool.isNotEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.only(top: 14, bottom: 22),
                  child: RepaintBoundary(
                    child: _StackedCoverFlowCarousel(
                      tracks: carouselPool,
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

            // 4A. "Recently Played" Square Cover Carousel (N-Music Home)
            if (_selectedTab == 'All' && favoriteShowcase.isNotEmpty) ...[
              SliverToBoxAdapter(
                child: _SectionHeader(
                  title: 'Recently Played',
                  actionLabel: 'See all',
                  onSeeAll: widget.onOpenLikedSongs,
                ),
              ),
              SliverToBoxAdapter(
                child: SizedBox(
                  height: 172,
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
              const SliverToBoxAdapter(child: SizedBox(height: 22)),
            ],

            // 4B. "Made for You" Horizontal Play Cards (YouTube Music Radio Suggestions)
            if (_selectedTab == 'All' && mightLikePicks.isNotEmpty) ...[
              SliverToBoxAdapter(
                child: _SectionHeader(
                  title: 'Made for You',
                  subtitle: hasListeningSeeds
                      ? 'Based on your listening • YouTube Music'
                      : 'YouTube Music suggestions',
                  actionLabel: 'See all',
                  onSeeAll: () => setState(() => _selectedTab = 'Curated'),
                ),
              ),
              SliverToBoxAdapter(
                child: SizedBox(
                  height: 78,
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
                          newQueue: personalizedPool.isNotEmpty
                              ? personalizedPool
                              : curatedPool,
                        ),
                      );
                    },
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

          // 7. Curated Top Songs — Horizontal rounded-square covers with bottom-left play overlay & MORE action
          if (_selectedTab == 'All' || _selectedTab == 'Curated') ...[
            SliverToBoxAdapter(
              child: _SectionHeader(
                title: 'Curated Top Songs',
                actionLabel: 'MORE',
                actionColor: const Color(0xFFFF4D6D),
                onSeeAll: curatedPool.isNotEmpty
                    ? () => _showAllCuratedSheet(
                          context,
                          curatedPool: curatedPool,
                          currentTrackId: currentTrackId,
                          likedIdSet: likedIdSet,
                          playerCtrl: playerCtrl,
                          libCtrl: libCtrl,
                        )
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
            else if (curatedPool.isNotEmpty) ...[
              SliverToBoxAdapter(
                child: SizedBox(
                  height: 162,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    physics: const BouncingScrollPhysics(),
                    padding: const EdgeInsets.symmetric(horizontal: 18),
                    itemCount: curatedPool.take(20).length,
                    separatorBuilder: (_, __) => const SizedBox(width: 12),
                    itemBuilder: (context, index) {
                      final track = curatedPool[index];
                      final isCurrent = track.id == currentTrackId;
                      return _CuratedCoverTile(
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
              if (totalPages > 1 && _selectedTab == 'Curated') ...[
                const SizedBox(height: 14),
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
        borderRadius: BorderRadius.circular(18),
        color: const Color(0xFF131317),
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.08),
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
                      color: isCurrent ? const Color(0xFFFF2D3B) : Colors.white,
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
                    ? const Color(0xFFFF2D3B)
                    : Colors.white.withValues(alpha: 0.56),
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

/// Pure 3-Card Square Rounded Cover Carousel (zero overlaid or bottom controls).
class _StackedCoverFlowCarousel extends StatefulWidget {
  final List<MusicTrack> tracks;
  final ValueChanged<MusicTrack> onPlayTrack;

  const _StackedCoverFlowCarousel({
    required this.tracks,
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
    final activeIdx = _modIndex(baseRound, count);
    final activeTrack = widget.tracks[activeIdx];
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
          _virtualPage -= details.delta.dx / 132.0;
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

class _CuratedCoverTile extends StatelessWidget {
  final MusicTrack track;
  final bool isCurrent;
  final VoidCallback onTap;

  const _CuratedCoverTile({
    required this.track,
    required this.isCurrent,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return PressBounce(
      onTap: onTap,
      child: SizedBox(
        width: 128,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: SizedBox(
                width: 128,
                height: 128,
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
                            Colors.transparent,
                            Colors.black.withValues(alpha: 0.35),
                          ],
                          stops: const [0.55, 1.0],
                        ),
                      ),
                    ),
                    Positioned(
                      left: 8,
                      bottom: 8,
                      child: Container(
                        width: 32,
                        height: 32,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: isCurrent
                              ? const Color(0xFFFF2D3B)
                              : Colors.black.withValues(alpha: 0.72),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.22),
                            width: 0.8,
                          ),
                        ),
                        child: Icon(
                          isCurrent
                              ? Icons.equalizer_rounded
                              : Icons.play_arrow_rounded,
                          size: 18,
                          color: Colors.white,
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
                fontWeight: isCurrent ? FontWeight.w700 : FontWeight.w600,
                color: isCurrent ? const Color(0xFFFF4D6D) : Colors.white,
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
  final Color? actionColor;
  final VoidCallback? onSeeAll;

  const _SectionHeader({
    required this.title,
    this.subtitle,
    this.actionLabel = 'See more',
    this.actionColor,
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
                  fontWeight: FontWeight.w700,
                  letterSpacing: actionColor != null ? 0.5 : 0.0,
                  color: actionColor ?? const Color(0xFF7D7F8E),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
