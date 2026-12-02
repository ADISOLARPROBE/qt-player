import 'dart:async';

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
import 'artist_detail_screen.dart';

/// Minimal Kronos Search Screen for YouTube Songs, YouTube Channels, and Local Music.
class UnifiedSearchScreen extends ConsumerStatefulWidget {
  const UnifiedSearchScreen({super.key});

  @override
  ConsumerState<UnifiedSearchScreen> createState() =>
      _UnifiedSearchScreenState();
}

class _UnifiedSearchScreenState extends ConsumerState<UnifiedSearchScreen> {
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _focusNode = FocusNode();
  Timer? _debounce;

  String _selectedTab = 'All';
  bool _isSearchingRemote = false;
  List<MusicTrack> _remoteResults = [];
  List<String> _suggestions = [];

  static const List<String> _tabs = [
    'All',
    'YouTube',
    'Channels',
  ];

  @override
  void dispose() {
    _debounce?.cancel();
    _searchController.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _onQueryChanged(String value) {
    setState(() {});
    _debounce?.cancel();
    final trimmed = value.trim();
    if (trimmed.isEmpty) {
      setState(() {
        _remoteResults = [];
        _suggestions = [];
        _isSearchingRemote = false;
      });
      return;
    }

    _debounce = Timer(const Duration(milliseconds: 300), () async {
      if (!mounted) return;
      setState(() => _isSearchingRemote = true);
      try {
        final ytm = ref.read(youtubeMusicServiceProvider);
        final futures = await Future.wait<dynamic>([
          ytm.fetchSearchSuggestions(trimmed),
          ytm.search(trimmed, limit: 25),
        ]);
        if (!mounted) return;
        setState(() {
          _suggestions = futures[0] as List<String>;
          _remoteResults = (futures[1] as List<MusicTrack>)
              .where((t) => t.source == TrackSource.youtube)
              .toList();
          _isSearchingRemote = false;
        });
        if (trimmed.length >= 3 && _remoteResults.isNotEmpty) {
          ref.read(libraryProvider.notifier).recordSearchQuery(trimmed);
        }
      } catch (_) {
        if (!mounted) return;
        setState(() => _isSearchingRemote = false);
      }
    });
  }

  Future<void> _applySuggestion(String suggestion) async {
    _searchController.text = suggestion;
    _searchController.selection = TextSelection.collapsed(
      offset: suggestion.length,
    );
    _focusNode.unfocus();
    setState(() {
      _suggestions = [];
      _isSearchingRemote = true;
    });
    try {
      final ytm = ref.read(youtubeMusicServiceProvider);
      final results = await ytm.search(suggestion, limit: 25);
      if (!mounted) return;
      setState(() {
        _remoteResults = results
            .where((t) => t.source == TrackSource.youtube)
            .toList();
        _isSearchingRemote = false;
      });
      ref.read(libraryProvider.notifier).recordSearchQuery(suggestion);
    } catch (_) {
      if (!mounted) return;
      setState(() => _isSearchingRemote = false);
    }
  }

  List<YouTubeChannelInfo> _extractMatchingChannels(List<MusicTrack> tracks) {
    final seen = <String>{};
    final result = <YouTubeChannelInfo>[];
    for (final t in tracks) {
      if (t.source != TrackSource.youtube) continue;
      final key =
          t.channelId.isNotEmpty ? t.channelId : t.channelName.toLowerCase();
      if (key.isEmpty || !seen.add(key)) continue;
      result.add(
        YouTubeChannelInfo(
          channelId: t.channelId,
          name: t.channelName,
          avatarUrl: t.coverUrl,
          bannerUrl: t.coverUrl,
          tracks: tracks
              .where((x) =>
                  (t.channelId.isNotEmpty && x.channelId == t.channelId) ||
                  x.channelName.toLowerCase() == t.channelName.toLowerCase())
              .toList(),
        ),
      );
    }
    return result;
  }

  @override
  Widget build(BuildContext context) {
    final playerState = ref.watch(meloPlayerProvider);
    final playerCtrl = ref.read(meloPlayerProvider.notifier);
    final libState = ref.watch(libraryProvider);
    final libCtrl = ref.read(libraryProvider.notifier);
    final trendingTracks = (ref.watch(youtubeTrendingProvider).valueOrNull ??
            const <MusicTrack>[])
        .where((t) => t.source == TrackSource.youtube)
        .toList();

    final query = _searchController.text.trim();
    final ytPool = query.isEmpty ? trendingTracks : _remoteResults;
    final channels = _extractMatchingChannels(ytPool);
    final visibleTracks = ytPool;

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Search Input Pill
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 12, 18, 12),
              child: Row(
                children: [
                  if (Navigator.of(context).canPop()) ...[
                    PressBounce(
                      onTap: () => Navigator.of(context).maybePop(),
                      child: Container(
                        width: 38,
                        height: 38,
                        decoration: const BoxDecoration(
                          shape: BoxShape.circle,
                          color: Color(0xFF17171F),
                        ),
                        child: const Icon(
                          Icons.arrow_back_rounded,
                          size: 19,
                          color: Colors.white,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                  ],
                  Expanded(
                    child: Container(
                      height: 44,
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      decoration: BoxDecoration(
                        color: const Color(0xFF16161D),
                        borderRadius: BorderRadius.circular(22),
                        border: Border.all(
                          color: Colors.white.withOpacity(0.08),
                        ),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.search_rounded,
                            size: 18,
                            color: Color(0xFF8A8A96),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: TextField(
                              controller: _searchController,
                              focusNode: _focusNode,
                              onChanged: _onQueryChanged,
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 14,
                                color: Colors.white,
                              ),
                              cursorColor: Colors.white,
                              decoration: InputDecoration(
                                hintText: 'Search Songs & Channels',
                                hintStyle: GoogleFonts.plusJakartaSans(
                                  fontSize: 14,
                                  color: const Color(0xFF7D7D89),
                                ),
                                border: InputBorder.none,
                                isDense: true,
                                contentPadding: EdgeInsets.zero,
                              ),
                            ),
                          ),
                          if (_isSearchingRemote)
                            const SizedBox(
                              width: 15,
                              height: 15,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          else if (query.isNotEmpty)
                            GestureDetector(
                              onTap: () {
                                _searchController.clear();
                                _onQueryChanged('');
                              },
                              child: const Icon(
                                Icons.close_rounded,
                                size: 18,
                                color: Color(0xFF8A8A96),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),

            // Persistent Recent Search History (shown when search bar is empty)
            if (query.isEmpty && libState.searchHistory.isNotEmpty) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Recent Searches',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                    GestureDetector(
                      onTap: libCtrl.clearSearchHistory,
                      child: Text(
                        'Clear',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFF8A8E9E),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(
                height: 34,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  itemCount: libState.searchHistory.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 8),
                  itemBuilder: (context, index) {
                    final item = libState.searchHistory[index];
                    return Container(
                      padding: const EdgeInsets.only(left: 12, right: 6),
                      decoration: BoxDecoration(
                        color: const Color(0xFF171720),
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(
                          color: Colors.white.withOpacity(0.08),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          GestureDetector(
                            onTap: () => _applySuggestion(item.query),
                            child: Text(
                              item.query,
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 12,
                                color: Colors.white,
                              ),
                            ),
                          ),
                          const SizedBox(width: 4),
                          GestureDetector(
                            onTap: () =>
                                libCtrl.removeSearchHistoryItem(item.id),
                            child: const Icon(
                              Icons.close_rounded,
                              size: 14,
                              color: Color(0xFF7D8192),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 12),
            ],

            // Live YouTube Autocomplete Suggestions
            if (_suggestions.isNotEmpty) ...[
              SizedBox(
                height: 32,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  itemCount: _suggestions.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 8),
                  itemBuilder: (context, index) {
                    final s = _suggestions[index];
                    return PressBounce(
                      onTap: () => _applySuggestion(s),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: const Color(0xFF17171E),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: Colors.white.withOpacity(0.07),
                          ),
                        ),
                        child: Text(
                          s,
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 12,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 12),
            ],

            // Kronos Filter Tabs
            SizedBox(
              height: 34,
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
                            selected ? Colors.white : const Color(0xFF17171E),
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
                              : const Color(0xFF8E8E99),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),

            const SizedBox(height: 14),

            // Results
            Expanded(
              child: _selectedTab == 'Channels'
                  ? ListView.separated(
                      physics: const BouncingScrollPhysics(),
                      padding: const EdgeInsets.fromLTRB(18, 0, 18, 170),
                      itemCount: channels.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 10),
                      itemBuilder: (context, index) {
                        final ch = channels[index];
                        return PressBounce(
                          onTap: () {
                            Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => ArtistDetailScreen(
                                  channelId: ch.channelId,
                                  artistName: ch.name,
                                  artistImageUrl: ch.effectiveBanner,
                                  avatarUrl: ch.avatarUrl,
                                  artistTracks: ch.tracks,
                                ),
                              ),
                            );
                          },
                          child: Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: const Color(0xFF13131A),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Row(
                              children: [
                                ClipOval(
                                  child: CachedNetworkImage(
                                    imageUrl: ch.avatarUrl,
                                    width: 44,
                                    height: 44,
                                    fit: BoxFit.cover,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        ch.name,
                                        style: GoogleFonts.plusJakartaSans(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w600,
                                          color: Colors.white,
                                        ),
                                      ),
                                      Text(
                                        'YouTube Channel',
                                        style: GoogleFonts.plusJakartaSans(
                                          fontSize: 11.5,
                                          color: const Color(0xFF8A8A96),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const Icon(
                                  Icons.chevron_right_rounded,
                                  color: Color(0xFF6E6E7A),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    )
                  : ListView.builder(
                      physics: const BouncingScrollPhysics(),
                      padding: const EdgeInsets.fromLTRB(18, 0, 18, 170),
                      itemCount: visibleTracks.length,
                      itemBuilder: (context, index) {
                        final track = visibleTracks[index];
                        final isCurrent =
                            playerState.currentTrack?.id == track.id;
                        final isLiked = libState.isTrackLiked(track.id);

                        return PressBounce(
                          onTap: () {
                            if (query.isNotEmpty) {
                              libCtrl.recordSearchQuery(query, track: track);
                            }
                            playerCtrl.playTrack(
                              track,
                              newQueue: visibleTracks,
                            );
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(vertical: 9),
                            decoration: BoxDecoration(
                              border: Border(
                                bottom: BorderSide(
                                  color: Colors.white.withOpacity(0.05),
                                ),
                              ),
                            ),
                            child: Row(
                              children: [
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(8),
                                  child: track.coverUrl.isNotEmpty
                                      ? CachedNetworkImage(
                                          imageUrl: track.coverUrl,
                                          width: 46,
                                          height: 46,
                                          fit: BoxFit.cover,
                                        )
                                      : Container(
                                          width: 46,
                                          height: 46,
                                          color: const Color(0xFF1A1A22),
                                          child: const Icon(
                                            Icons.music_note_rounded,
                                            color: Colors.white54,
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
                                          fontSize: 14,
                                          fontWeight: isCurrent
                                              ? FontWeight.w700
                                              : FontWeight.w600,
                                          color: Colors.white,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        track.source == TrackSource.local
                                            ? '${track.artist} • Local'
                                            : track.channelName,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: GoogleFonts.plusJakartaSans(
                                          fontSize: 12,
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
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
