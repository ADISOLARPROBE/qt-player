import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../core/widgets/press_bounce.dart';
import '../../data/playback/local_library_service.dart';
import '../../data/playback/qt_audio_handler.dart';
import '../../data/youtube/youtube_music_service.dart';
import 'add_to_playlist_sheet.dart';
import 'artist_detail_screen.dart';
import 'connected_services_sheet.dart';
import 'playlist_detail_screen.dart';
import 'spotify_import_sheet.dart';
import 'youtube_playlist_detail_screen.dart';

/// Library Screen for Personal Playlists, Saved YouTube Playlists, Liked Songs, Channels, and History.
class MyMusicScreen extends ConsumerStatefulWidget {
  final String initialFilter;
  final int filterRequestSeq;
  final VoidCallback? onBackTap;

  const MyMusicScreen({
    super.key,
    this.initialFilter = 'Playlists',
    this.filterRequestSeq = 0,
    this.onBackTap,
  });

  @override
  ConsumerState<MyMusicScreen> createState() => _MyMusicScreenState();
}

class _MyMusicScreenState extends ConsumerState<MyMusicScreen> {
  late String _selectedTab;

  static const List<String> _tabs = [
    'Playlists',
    'Liked',
    'History',
    'Channels',
  ];

  @override
  void initState() {
    super.initState();
    _selectedTab = _normalizeInitial(widget.initialFilter);
  }

  @override
  void didUpdateWidget(covariant MyMusicScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.filterRequestSeq != widget.filterRequestSeq ||
        oldWidget.initialFilter != widget.initialFilter) {
      setState(() {
        _selectedTab = _normalizeInitial(widget.initialFilter);
      });
    }
  }

  String _normalizeInitial(String raw) {
    final lower = raw.toLowerCase();
    if (lower.contains('channel') || lower.contains('artist')) {
      return 'Channels';
    }
    if (lower.contains('history') || lower.contains('recent')) {
      return 'History';
    }
    if (lower.contains('like')) return 'Liked';
    return 'Playlists';
  }

  void _showCreatePlaylistDialog(BuildContext context) {
    final titleCtrl = TextEditingController();
    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: const Color(0xFF14141B),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'New Playlist',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                ),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: titleCtrl,
                autofocus: true,
                style: GoogleFonts.plusJakartaSans(color: Colors.white),
                decoration: InputDecoration(
                  hintText: 'Playlist name',
                  hintStyle: GoogleFonts.plusJakartaSans(
                    color: const Color(0xFF7D7D89),
                  ),
                  filled: true,
                  fillColor: const Color(0xFF1D1D26),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Align(
                alignment: Alignment.centerRight,
                child: PressBounce(
                  onTap: () {
                    ref
                        .read(libraryProvider.notifier)
                        .createPlaylist(titleCtrl.text, '');
                    Navigator.of(ctx).pop();
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      'Create',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFF09090C),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final libState = ref.watch(libraryProvider);
    final libCtrl = ref.read(libraryProvider.notifier);
    final playerState = ref.watch(qtPlayerProvider);
    final playerCtrl = ref.read(qtPlayerProvider.notifier);
    final channelsAsync = ref.watch(youtubeChannelsProvider);
    final channels = channelsAsync.valueOrNull ?? const <YouTubeChannelInfo>[];

    return SafeArea(
      bottom: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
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
                  const SizedBox(width: 12),
                ],
                Expanded(
                  child: Row(
                    children: [
                      Flexible(
                        child: Text(
                          _selectedTab == 'Channels' ? 'Channels' : 'Library',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 26,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.6,
                            color: Colors.white,
                          ),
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
                if (_selectedTab == 'Playlists') ...[
                  PressBounce(
                    onTap: () => SpotifyImportSheet.show(context),
                    child: Container(
                      key: const Key('spotify_import_button'),
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: const Color(0xFF141418),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: const Color(0xFF1DB954).withValues(alpha: 0.45),
                        ),
                      ),
                      child: const Icon(
                        Icons.link_rounded,
                        size: 19,
                        color: Color(0xFF1DB954),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  PressBounce(
                    onTap: () => _showCreatePlaylistDialog(context),
                    child: Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(
                        Icons.add_rounded,
                        size: 20,
                        color: Color(0xFF09090C),
                      ),
                    ),
                  ),
                ]
                else if (_selectedTab == 'History' &&
                    libState.listeningHistory.isNotEmpty)
                  PressBounce(
                    onTap: () {
                      libCtrl.clearListeningHistory();
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 7,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFF1A1B24),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: Colors.white.withOpacity(0.10),
                        ),
                      ),
                      child: Text(
                        'Clear All',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFFF87171),
                        ),
                      ),
                    ),
                  ),
                const SizedBox(width: 8),
                PressBounce(
                  onTap: () => libCtrl.syncWithCloud(),
                  child: Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: const Color(0xFF17171F),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: libState.pendingOutboxCount > 0
                            ? const Color(0xFFFBBF24).withOpacity(0.5)
                            : Colors.white.withOpacity(0.08),
                      ),
                    ),
                    child: libState.isSyncingCloud
                        ? const Padding(
                            padding: EdgeInsets.all(9),
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : Icon(
                            libState.pendingOutboxCount > 0
                                ? Icons.cloud_upload_outlined
                                : Icons.cloud_done_outlined,
                            size: 18,
                            color: libState.pendingOutboxCount > 0
                                ? const Color(0xFFFBBF24)
                                : const Color(0xFF8FE3BC),
                          ),
                  ),
                ),
              ],
            ),
          ),

          // Kronos Filter Tabs (white active pill)
          SizedBox(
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
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: selected ? Colors.white : const Color(0xFF141418),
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

          const SizedBox(height: 16),

          // Body per active tab
          Expanded(
            child: _buildTabContent(
              context: context,
              libState: libState,
              libCtrl: libCtrl,
              playerState: playerState,
              playerCtrl: playerCtrl,
              channels: channels,
              isLoadingChannels: channelsAsync.isLoading,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTabContent({
    required BuildContext context,
    required LibraryState libState,
    required LocalLibraryNotifier libCtrl,
    required PlayerUiState playerState,
    required QtPlayerController playerCtrl,
    required List<YouTubeChannelInfo> channels,
    required bool isLoadingChannels,
  }) {
    if (_selectedTab == 'Channels') {
      if (isLoadingChannels && channels.isEmpty) {
        return const Center(
          child: CircularProgressIndicator(
            strokeWidth: 2,
            color: Colors.white,
          ),
        );
      }
      if (channels.isEmpty) {
        return Center(
          child: Text(
            'No YouTube channels loaded yet',
            style: GoogleFonts.plusJakartaSans(
              fontSize: 13.5,
              color: const Color(0xFF8A8A96),
            ),
          ),
        );
      }
      return GridView.builder(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(18, 4, 18, 170),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 2,
          mainAxisSpacing: 14,
          crossAxisSpacing: 14,
          childAspectRatio: 0.86,
        ),
        itemCount: channels.length,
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
                    monthlyListeners: ch.subscriberLabel,
                    artistTracks: ch.tracks,
                  ),
                ),
              );
            },
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xFF13131A),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: Colors.white.withOpacity(0.06)),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  ClipOval(
                    child: CachedNetworkImage(
                      imageUrl: ch.avatarUrl,
                      width: 84,
                      height: 84,
                      fit: BoxFit.cover,
                      errorWidget: (_, __, ___) => Container(
                        width: 84,
                        height: 84,
                        color: const Color(0xFF1E1E28),
                        child: const Icon(
                          Icons.person_rounded,
                          size: 34,
                          color: Colors.white70,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    ch.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    ch.subscriberLabel,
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
          );
        },
      );
    }

    if (_selectedTab == 'Playlists') {
      final playlists = libState.userPlaylists;
      final savedYt = libState.savedYoutubePlaylists;
      if (playlists.isEmpty && savedYt.isEmpty) {
        return Center(
          child: PressBounce(
            onTap: () => _showCreatePlaylistDialog(context),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
              decoration: BoxDecoration(
                color: const Color(0xFF15151D),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: Colors.white.withOpacity(0.08)),
              ),
              child: Text(
                '+ Create Playlist',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: Colors.white,
                ),
              ),
            ),
          ),
        );
      }
      return ListView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(18, 0, 18, 175),
        children: [
          PressBounce(
            onTap: () => ConnectedServicesSheet.show(context),
            child: Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: const Color(0xFF141418),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: const Color(0xFFFF2D3B).withValues(alpha: 0.32),
                ),
              ),
              child: Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: const Color(0xFFFF2D3B).withValues(alpha: 0.14),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.hub_rounded,
                      color: Color(0xFFFF2D3B),
                      size: 19,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Connect Spotify & YouTube Music',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Sync playlists & personalized Home recommendations',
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
                  const Icon(
                    Icons.chevron_right_rounded,
                    color: Color(0xFF8A8E9E),
                  ),
                ],
              ),
            ),
          ),
          PressBounce(
            onTap: () => SpotifyImportSheet.show(context),
            child: Container(
              margin: const EdgeInsets.only(bottom: 16),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: const Color(0xFF141418),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: const Color(0xFF1DB954).withValues(alpha: 0.35),
                ),
              ),
              child: Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: const Color(0xFF1DB954).withValues(alpha: 0.16),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.graphic_eq_rounded,
                      color: Color(0xFF1DB954),
                      size: 19,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Import Spotify Playlist',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Paste a Spotify link or playlist ID to bring your songs',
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
                  const Icon(
                    Icons.chevron_right_rounded,
                    color: Color(0xFF8A8E9E),
                  ),
                ],
              ),
            ),
          ),
          if (playlists.isNotEmpty) ...[
            Text(
              'YOUR PLAYLISTS',
              style: GoogleFonts.jetBrainsMono(
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
                color: const Color(0xFF7D8192),
              ),
            ),
            const SizedBox(height: 10),
            for (final pl in playlists) ...[
              PressBounce(
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => PlaylistDetailScreen(playlistId: pl.id),
                    ),
                  );
                },
                child: Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFF13131A),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: Colors.white.withOpacity(0.06)),
                  ),
                  child: Row(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: pl.coverUrl.isNotEmpty
                            ? CachedNetworkImage(
                                imageUrl: pl.coverUrl,
                                width: 48,
                                height: 48,
                                fit: BoxFit.cover,
                                errorWidget: (_, __, ___) => Container(
                                  width: 48,
                                  height: 48,
                                  color: const Color(0xFF1E1E28),
                                  child: const Icon(
                                    Icons.queue_music_rounded,
                                    color: Colors.white70,
                                  ),
                                ),
                              )
                            : Container(
                                width: 48,
                                height: 48,
                                color: const Color(0xFF1E1E28),
                                child: const Icon(
                                  Icons.queue_music_rounded,
                                  color: Colors.white70,
                                ),
                              ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              pl.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w600,
                                color: Colors.white,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${pl.tracks.length} songs',
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 12,
                                color: const Color(0xFF8A8A96),
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (pl.tracks.isNotEmpty)
                        IconButton(
                          onPressed: () => playerCtrl.playTrack(
                            pl.tracks.first,
                            newQueue: pl.tracks,
                          ),
                          icon: const Icon(
                            Icons.play_circle_fill_rounded,
                            color: Colors.white,
                            size: 28,
                          ),
                        )
                      else
                        const Icon(
                          Icons.chevron_right_rounded,
                          color: Color(0xFF6E6E7A),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ],
          if (savedYt.isNotEmpty) ...[
            const SizedBox(height: 14),
            Text(
              'SAVED YOUTUBE PLAYLISTS',
              style: GoogleFonts.jetBrainsMono(
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
                color: const Color(0xFF7D8192),
              ),
            ),
            const SizedBox(height: 10),
            for (final ytPl in savedYt)
              PressBounce(
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) =>
                          YouTubePlaylistDetailScreen(playlist: ytPl),
                    ),
                  );
                },
                child: Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFF13131A),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: Colors.white.withOpacity(0.06)),
                  ),
                  child: Row(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: ytPl.coverUrl.isNotEmpty
                            ? CachedNetworkImage(
                                imageUrl: ytPl.coverUrl,
                                width: 48,
                                height: 48,
                                fit: BoxFit.cover,
                                errorWidget: (_, __, ___) => Container(
                                  width: 48,
                                  height: 48,
                                  color: const Color(0xFF1E1E28),
                                ),
                              )
                            : Container(
                                width: 48,
                                height: 48,
                                color: const Color(0xFF1E1E28),
                                child: const Icon(
                                  Icons.playlist_play_rounded,
                                  color: Colors.white70,
                                ),
                              ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              ytPl.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: Colors.white,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              ytPl.subtitle,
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
                        onPressed: () =>
                            libCtrl.toggleSaveYoutubePlaylist(ytPl),
                        icon: const Icon(
                          Icons.bookmark_remove_outlined,
                          size: 20,
                          color: Color(0xFF8E8E9B),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ],
      );
    }

    if (_selectedTab == 'History') {
      final history = libState.listeningHistory;
      if (history.isEmpty) {
        return Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.history_rounded,
                size: 40,
                color: Color(0xFF6E6E7A),
              ),
              const SizedBox(height: 12),
              Text(
                'No listening history yet',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 14,
                  color: const Color(0xFF8E8E9A),
                ),
              ),
            ],
          ),
        );
      }

      return ListView.builder(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(18, 0, 18, 175),
        itemCount: history.length + (libState.hasMoreHistory ? 1 : 0),
        itemBuilder: (context, index) {
          if (index == history.length) {
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: Center(
                child: PressBounce(
                  onTap: libState.isLoadingMoreHistory
                      ? () {}
                      : libCtrl.loadMoreListeningHistory,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFF171822),
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: Colors.white.withOpacity(0.1)),
                    ),
                    child: libState.isLoadingMoreHistory
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : Text(
                            'Load Older History (${libState.historyTotal - history.length} remaining)',
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: Colors.white,
                            ),
                          ),
                  ),
                ),
              ),
            );
          }

          final entry = history[index];
          final track = entry.track;
          final isCurrent = playerState.currentTrack?.id == track.id;
          final localTime = entry.playedAt.toLocal();
          final hh = localTime.hour.toString().padLeft(2, '0');
          final mm = localTime.minute.toString().padLeft(2, '0');

          return PressBounce(
            onTap: () => playerCtrl.playTrack(
              track,
              newQueue: history.map((h) => h.track).toList(),
            ),
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 10),
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(color: Colors.white.withOpacity(0.05)),
                ),
              ),
              child: Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: track.coverUrl.isNotEmpty
                        ? CachedNetworkImage(
                            imageUrl: track.coverUrl,
                            width: 44,
                            height: 44,
                            fit: BoxFit.cover,
                            errorWidget: (_, __, ___) => Container(
                              width: 44,
                              height: 44,
                              color: const Color(0xFF1E1E28),
                            ),
                          )
                        : Container(
                            width: 44,
                            height: 44,
                            color: const Color(0xFF1E1E28),
                            child: const Icon(
                              Icons.music_note_rounded,
                              color: Colors.white54,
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
                            fontSize: 14,
                            fontWeight:
                                isCurrent ? FontWeight.w700 : FontWeight.w600,
                            color: isCurrent
                                ? const Color(0xFF26B7E8)
                                : Colors.white,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${track.channelName} • $hh:$mm',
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
                    onPressed: () =>
                        libCtrl.removeListeningHistoryEntry(entry.id),
                    icon: const Icon(
                      Icons.close_rounded,
                      size: 18,
                      color: Color(0xFF7D8192),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      );
    }

    final tracks = libState.likedTracks;

    if (tracks.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.favorite_border_rounded,
                size: 38,
                color: Color(0xFF6E6E7A),
              ),
              const SizedBox(height: 12),
              Text(
                'No liked songs yet',
                textAlign: TextAlign.center,
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 14,
                  color: const Color(0xFF8E8E9A),
                ),
              ),
            ],
          ),
        ),
      );
    }

    // Numbered Kronos Tracklist (01, 02, 03...)
    return ListView.builder(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(18, 0, 18, 170),
      itemCount: tracks.length,
      itemBuilder: (context, index) {
        final track = tracks[index];
        final isCurrent = playerState.currentTrack?.id == track.id;
        final isLiked = libState.isTrackLiked(track.id);

        return PressBounce(
          onTap: () => playerCtrl.playTrack(track, newQueue: tracks),
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 11),
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(color: Colors.white.withOpacity(0.05)),
              ),
            ),
            child: Row(
              children: [
                SizedBox(
                  width: 28,
                  child: Text(
                    (index + 1).toString().padLeft(2, '0'),
                    style: GoogleFonts.jetBrainsMono(
                      fontSize: 12,
                      color: isCurrent ? Colors.white : const Color(0xFF6E6E7A),
                    ),
                  ),
                ),
                if (track.coverUrl.isNotEmpty) ...[
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: CachedNetworkImage(
                      imageUrl: track.coverUrl,
                      width: 42,
                      height: 42,
                      fit: BoxFit.cover,
                    ),
                  ),
                  const SizedBox(width: 12),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        track.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        track.channelName,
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
                    color: isLiked ? Colors.white : const Color(0xFF6E6E7A),
                  ),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  onPressed: () => AddToPlaylistSheet.show(context, track),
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
    );
  }
}
