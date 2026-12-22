import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../core/utils/platform_bridge.dart';
import '../../core/widgets/press_bounce.dart';
import '../../data/models/music_track.dart';
import '../../data/playback/local_library_service.dart';
import '../../data/playback/qt_audio_handler.dart';
import '../../data/youtube/youtube_audio_service.dart';
import '../../data/youtube/youtube_music_service.dart';
import 'add_to_playlist_sheet.dart';
import 'artist_detail_screen.dart';

/// Unified Search Screen for Online YouTube Tracks, Local Device Files, and Channels.
class UnifiedSearchScreen extends ConsumerStatefulWidget {
  final String initialQuery;
  final int queryRequestSeq;

  const UnifiedSearchScreen({
    super.key,
    this.initialQuery = '',
    this.queryRequestSeq = 0,
  });

  @override
  ConsumerState<UnifiedSearchScreen> createState() =>
      _UnifiedSearchScreenState();
}

class _UnifiedSearchScreenState extends ConsumerState<UnifiedSearchScreen> {
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _focusNode = FocusNode();
  Timer? _debounce;
  bool _isVoiceListening = false;

  String _selectedTab = 'All';
  bool _isSearchingRemote = false;
  String? _searchErrorMessage;
  List<MusicTrack> _remoteResults = [];
  List<String> _suggestions = [];

  static const List<String> _tabs = [
    'All',
    'YouTube',
    'Local',
    'Channels',
  ];

  @override
  void initState() {
    super.initState();
    final initial = widget.initialQuery.trim();
    if (initial.isNotEmpty) {
      _searchController.text = initial;
      Future.microtask(() {
        if (mounted) {
          _performOnlineSearch(initial, fetchSuggestions: true);
        }
      });
    }
  }

  @override
  void didUpdateWidget(covariant UnifiedSearchScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.queryRequestSeq != oldWidget.queryRequestSeq &&
        widget.initialQuery.trim().isNotEmpty) {
      final q = widget.initialQuery.trim();
      _searchController.text = q;
      _searchController.selection = TextSelection.collapsed(offset: q.length);
      _focusNode.unfocus();
      _performOnlineSearch(q, fetchSuggestions: true);
    }
  }

  Future<void> _triggerVoiceSearch() async {
    if (_isVoiceListening) return;
    setState(() => _isVoiceListening = true);
    final spoken = await PlatformBridge.startVoiceSearch();
    if (!mounted) return;
    setState(() => _isVoiceListening = false);
    if (spoken != null && spoken.isNotEmpty) {
      _searchController.text = spoken;
      _searchController.selection =
          TextSelection.collapsed(offset: spoken.length);
      _focusNode.unfocus();
      await _performOnlineSearch(spoken, fetchSuggestions: true);
    }
  }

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
        _searchErrorMessage = null;
        _isSearchingRemote = false;
      });
      return;
    }

    _debounce = Timer(const Duration(milliseconds: 300), () async {
      await _performOnlineSearch(trimmed, fetchSuggestions: true);
    });
  }

  Future<void> _performOnlineSearch(
    String trimmed, {
    required bool fetchSuggestions,
  }) async {
    if (!mounted || trimmed.isEmpty) return;
    setState(() {
      _isSearchingRemote = true;
      _searchErrorMessage = null;
    });

    final ytAudio = ref.read(youtubeAudioServiceProvider);
    final ytm = ref.read(youtubeMusicServiceProvider);

    List<String> nextSuggestions = const <String>[];
    if (fetchSuggestions) {
      try {
        nextSuggestions = await ytm.fetchSearchSuggestions(trimmed);
      } catch (_) {}
    }

    List<MusicTrack> foundTracks = const <MusicTrack>[];
    String? errorMsg;

    try {
      foundTracks = await ytAudio.searchTracks(trimmed, limit: 25);
    } on YouTubeAudioException catch (err) {
      errorMsg = err.message;
    } catch (_) {
      errorMsg = 'Could not search YouTube right now.';
    }

    // Seamless fallback to secondary InnerTube search if primary search returned empty
    if (foundTracks.isEmpty) {
      try {
        final fallback = await ytm.search(trimmed, limit: 25);
        final ytOnly =
            fallback.where((t) => t.source == TrackSource.youtube).toList();
        if (ytOnly.isNotEmpty) {
          foundTracks = ytOnly;
          errorMsg = null;
        }
      } catch (_) {}
    }

    if (!mounted) return;
    setState(() {
      if (fetchSuggestions) {
        _suggestions = nextSuggestions;
      }
      _remoteResults = foundTracks;
      _searchErrorMessage = foundTracks.isEmpty ? errorMsg : null;
      _isSearchingRemote = false;
    });

    if (trimmed.length >= 3 && foundTracks.isNotEmpty) {
      ref.read(libraryProvider.notifier).recordSearchQuery(trimmed);
    }
  }

  Future<void> _applySuggestion(String suggestion) async {
    _searchController.text = suggestion;
    _searchController.selection = TextSelection.collapsed(
      offset: suggestion.length,
    );
    _focusNode.unfocus();
    setState(() => _suggestions = []);
    await _performOnlineSearch(suggestion.trim(), fetchSuggestions: false);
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
    final playerState = ref.watch(qtPlayerProvider);
    final playerCtrl = ref.read(qtPlayerProvider.notifier);
    final libState = ref.watch(libraryProvider);
    final libCtrl = ref.read(libraryProvider.notifier);
    final trendingTracks = (ref.watch(youtubeTrendingProvider).valueOrNull ??
            const <MusicTrack>[])
        .where((t) => t.source == TrackSource.youtube)
        .toList();

    final query = _searchController.text.trim();
    final queryLower = query.toLowerCase();
    final localMatches = query.isEmpty
        ? libState.localDeviceTracks
        : libState.localDeviceTracks
            .where(
              (t) =>
                  t.title.toLowerCase().contains(queryLower) ||
                  t.artist.toLowerCase().contains(queryLower) ||
                  t.album.toLowerCase().contains(queryLower),
            )
            .toList();

    final ytPool = query.isEmpty ? trendingTracks : _remoteResults;
    final channels = _extractMatchingChannels(ytPool);
    final List<MusicTrack> visibleTracks = switch (_selectedTab) {
      'Local' => localMatches,
      'YouTube' => ytPool,
      _ => <MusicTrack>[
          if (query.isNotEmpty) ...localMatches,
          ...ytPool,
          if (query.isEmpty) ...localMatches,
        ],
    };

    return Scaffold(
      backgroundColor: const Color(0xFF08080A),
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // N-Music Explore Header
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 10),
              child: Row(
                children: [
                  if (Navigator.of(context).canPop()) ...[
                    PressBounce(
                      onTap: () => Navigator.of(context).maybePop(),
                      child: Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: const Color(0xFF141418),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.08),
                          ),
                        ),
                        child: const Icon(
                          Icons.arrow_back_rounded,
                          size: 18,
                          color: Colors.white,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                  ],
                  Text(
                    'Explore',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 26,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.6,
                      color: Colors.white,
                    ),
                  ),
                  Text(
                    '.',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 26,
                      fontWeight: FontWeight.w800,
                      color: const Color(0xFFFF2D3B),
                    ),
                  ),
                ],
              ),
            ),

            // Search Input Pill
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 0, 18, 12),
              child: Container(
                height: 44,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                decoration: BoxDecoration(
                  color: const Color(0xFF141418),
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.08),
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
                    const SizedBox(width: 8),
                    GestureDetector(
                      onTap: _triggerVoiceSearch,
                      child: Container(
                        width: 30,
                        height: 30,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: _isVoiceListening
                              ? const Color(0xFFFF2D3B)
                              : Colors.white.withValues(alpha: 0.08),
                        ),
                        child: Icon(
                          _isVoiceListening
                              ? Icons.graphic_eq_rounded
                              : Icons.mic_rounded,
                          size: 16,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),

            // N-Music Circular Mood Chips (Trending / Romantic / Workout / Chill)
            if (query.isEmpty) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 2, 18, 14),
                child: Row(
                  children: [
                    _ExploreMoodCircle(
                      label: 'Trending',
                      icon: Icons.local_fire_department_rounded,
                      highlightRed: true,
                      onTap: () => _applySuggestion('Trending Indian Songs'),
                    ),
                    _ExploreMoodCircle(
                      label: 'Romantic',
                      icon: Icons.favorite_border_rounded,
                      onTap: () => _applySuggestion('Romantic Hindi Songs'),
                    ),
                    _ExploreMoodCircle(
                      label: 'Workout',
                      icon: Icons.fitness_center_rounded,
                      onTap: () => _applySuggestion('Workout Music'),
                    ),
                    _ExploreMoodCircle(
                      label: 'Chill',
                      icon: Icons.headphones_rounded,
                      onTap: () => _applySuggestion('Lo-fi Chill Mix'),
                    ),
                  ],
                ),
              ),
            ],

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

            // N-Music Filter Pills
            SizedBox(
              height: 35,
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
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color:
                            selected ? Colors.white : const Color(0xFF141418),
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

            const SizedBox(height: 12),

            if (_searchErrorMessage != null &&
                _selectedTab != 'Local' &&
                query.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 0, 18, 10),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(
                    color: const Color(0xFF1F1215),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: const Color(0xFFFF2D3B).withValues(alpha: 0.35),
                    ),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.wifi_off_rounded,
                        size: 17,
                        color: Color(0xFFFF2D3B),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          _searchErrorMessage!,
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 12,
                            color: Colors.white.withValues(alpha: 0.88),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      PressBounce(
                        onTap: () => _performOnlineSearch(
                          query,
                          fetchSuggestions: false,
                        ),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 11,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            'Retry',
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: const Color(0xFF08080A),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),

            if (query.isEmpty && _selectedTab != 'Channels')
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 0, 18, 6),
                child: Text(
                  'Top Charts',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 16.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.3,
                    color: Colors.white,
                  ),
                ),
              ),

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
                                if (query.isEmpty)
                                  SizedBox(
                                    width: 24,
                                    child: Text(
                                      '${index + 1}',
                                      style: GoogleFonts.jetBrainsMono(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w600,
                                        color: isCurrent
                                            ? const Color(0xFFFF2D3B)
                                            : const Color(0xFF7B7E8E),
                                      ),
                                    ),
                                  ),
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
                                          color: isCurrent
                                              ? const Color(0xFFFF2D3B)
                                              : Colors.white,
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
                                        ? const Color(0xFFFF2D3B)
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

class _ExploreMoodCircle extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool highlightRed;
  final VoidCallback onTap;

  const _ExploreMoodCircle({
    required this.label,
    required this.icon,
    required this.onTap,
    this.highlightRed = false,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: PressBounce(
        onTap: onTap,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 54,
              height: 54,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: highlightRed
                    ? const Color(0xFF211114)
                    : const Color(0xFF141418),
                border: Border.all(
                  color: highlightRed
                      ? const Color(0xFFFF2D3B).withValues(alpha: 0.35)
                      : Colors.white.withValues(alpha: 0.08),
                ),
              ),
              child: Icon(
                icon,
                size: 22,
                color: highlightRed ? const Color(0xFFFF2D3B) : Colors.white70,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: highlightRed ? Colors.white : const Color(0xFF8C8E9B),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
