import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../core/widgets/press_bounce.dart';
import '../../data/models/music_track.dart';
import '../../data/playback/local_library_service.dart';
import '../../data/playback/melo_audio_handler.dart';
import '../../data/youtube/youtube_music_service.dart';

/// Clean Playlist Detail Screen:
/// - Stacked album art header, playlist title, song count
/// - Edit title/description, Reorder tracks (`ReorderableListView`), Add YouTube songs, Play all, Delete playlist.
class PlaylistDetailScreen extends ConsumerStatefulWidget {
  final String playlistId;

  const PlaylistDetailScreen({
    super.key,
    required this.playlistId,
  });

  @override
  ConsumerState<PlaylistDetailScreen> createState() =>
      _PlaylistDetailScreenState();
}

class _PlaylistDetailScreenState extends ConsumerState<PlaylistDetailScreen> {
  bool _isReordering = false;

  void _openAddSongsPicker(BuildContext context, String playlistId) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _PlaylistSongPickerSheet(playlistId: playlistId),
    );
  }

  void _showEditPlaylistDialog(
    BuildContext context, {
    required String playlistId,
    required String initialTitle,
    required String initialDescription,
  }) {
    final titleCtrl = TextEditingController(text: initialTitle);
    final descCtrl = TextEditingController(text: initialDescription);

    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: const Color(0xFF14141C),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Edit Playlist',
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
                  labelText: 'Title',
                  labelStyle: GoogleFonts.plusJakartaSans(
                    color: const Color(0xFF8A8A96),
                  ),
                  filled: true,
                  fillColor: const Color(0xFF1C1D27),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: descCtrl,
                style: GoogleFonts.plusJakartaSans(color: Colors.white),
                decoration: InputDecoration(
                  labelText: 'Description (optional)',
                  labelStyle: GoogleFonts.plusJakartaSans(
                    color: const Color(0xFF8A8A96),
                  ),
                  filled: true,
                  fillColor: const Color(0xFF1C1D27),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Align(
                alignment: Alignment.centerRight,
                child: PressBounce(
                  onTap: () {
                    ref.read(libraryProvider.notifier).updatePlaylistDetails(
                          playlistId,
                          title: titleCtrl.text,
                          description: descCtrl.text,
                        );
                    Navigator.of(ctx).pop();
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      'Save',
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
    final playerState = ref.watch(meloPlayerProvider);
    final playerCtrl = ref.read(meloPlayerProvider.notifier);

    final playlist = libState.userPlaylists
        .where((p) => p.id == widget.playlistId)
        .firstOrNull;

    if (playlist == null) {
      return Scaffold(
        backgroundColor: const Color(0xFF09090C),
        body: SafeArea(
          child: Center(
            child: Text(
              'Playlist deleted',
              style: GoogleFonts.plusJakartaSans(color: Colors.white70),
            ),
          ),
        ),
      );
    }

    final tracks = playlist.tracks;
    final coverUrl = playlist.coverUrl.isNotEmpty
        ? playlist.coverUrl
        : (tracks.isNotEmpty ? tracks.first.coverUrl : '');

    return Scaffold(
      backgroundColor: const Color(0xFF09090C),
      body: SafeArea(
        child: CustomScrollView(
          physics: const BouncingScrollPhysics(),
          slivers: [
            // Top Bar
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
                      onTap: () => _showEditPlaylistDialog(
                        context,
                        playlistId: playlist.id,
                        initialTitle: playlist.title,
                        initialDescription: playlist.description,
                      ),
                      child: Container(
                        width: 38,
                        height: 38,
                        decoration: const BoxDecoration(
                          shape: BoxShape.circle,
                          color: Color(0xFF171720),
                        ),
                        child: const Icon(
                          Icons.edit_outlined,
                          color: Colors.white70,
                          size: 18,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    if (tracks.length > 1) ...[
                      PressBounce(
                        onTap: () {
                          HapticFeedback.selectionClick();
                          setState(() => _isReordering = !_isReordering);
                        },
                        child: Container(
                          width: 38,
                          height: 38,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: _isReordering
                                ? Colors.white
                                : const Color(0xFF171720),
                          ),
                          child: Icon(
                            Icons.swap_vert_rounded,
                            color: _isReordering
                                ? const Color(0xFF09090C)
                                : Colors.white70,
                            size: 20,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                    ],
                    PressBounce(
                      onTap: () {
                        libCtrl.deletePlaylist(playlist.id);
                        Navigator.of(context).maybePop();
                      },
                      child: Container(
                        width: 38,
                        height: 38,
                        decoration: const BoxDecoration(
                          shape: BoxShape.circle,
                          color: Color(0xFF171720),
                        ),
                        child: const Icon(
                          Icons.delete_outline_rounded,
                          color: Colors.white70,
                          size: 19,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),

            // Stacked Cover + Title + Add/Play Actions (Image 4 Center Phone)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(22, 8, 22, 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: SizedBox(
                        width: 210,
                        height: 218,
                        child: Stack(
                          alignment: Alignment.bottomCenter,
                          children: [
                            Positioned(
                              top: 0,
                              child: Container(
                                width: 174,
                                height: 174,
                                decoration: BoxDecoration(
                                  color: Colors.white.withOpacity(0.06),
                                  borderRadius: BorderRadius.circular(22),
                                ),
                              ),
                            ),
                            Positioned(
                              top: 8,
                              child: Container(
                                width: 190,
                                height: 190,
                                decoration: BoxDecoration(
                                  color: Colors.white.withOpacity(0.10),
                                  borderRadius: BorderRadius.circular(24),
                                ),
                              ),
                            ),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(24),
                              child: coverUrl.isNotEmpty
                                  ? CachedNetworkImage(
                                      imageUrl: coverUrl,
                                      width: 202,
                                      height: 202,
                                      fit: BoxFit.cover,
                                      errorWidget: (_, __, ___) =>
                                          _emptyCover(),
                                    )
                                  : _emptyCover(),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 22),
                    Text(
                      playlist.title,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 24,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                        letterSpacing: -0.4,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        const Icon(
                          Icons.music_note_rounded,
                          size: 15,
                          color: Color(0xFF8E8E9B),
                        ),
                        const SizedBox(width: 5),
                        Text(
                          '${tracks.length} Songs',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 13,
                            color: const Color(0xFF8E8E9B),
                          ),
                        ),
                        const Spacer(),
                        // + Add Songs Button
                        PressBounce(
                          onTap: () => _openAddSongsPicker(context, playlist.id),
                          child: Container(
                            width: 44,
                            height: 44,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: const Color(0xFF181822),
                              border: Border.all(
                                color: Colors.white.withOpacity(0.12),
                              ),
                            ),
                            child: const Icon(
                              Icons.add_rounded,
                              color: Colors.white,
                              size: 22,
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        // Play All Button
                        PressBounce(
                          onTap: () {
                            if (tracks.isNotEmpty) {
                              playerCtrl.playTrack(
                                tracks.first,
                                newQueue: tracks,
                              );
                            } else {
                              _openAddSongsPicker(context, playlist.id);
                            }
                          },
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
                  ],
                ),
              ),
            ),

            if (tracks.isEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(22, 26, 22, 60),
                  child: PressBounce(
                    onTap: () => _openAddSongsPicker(context, playlist.id),
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 22),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: const Color(0xFF14141C),
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(
                          color: Colors.white.withOpacity(0.08),
                        ),
                      ),
                      child: Text(
                        '+ Add Songs from YouTube',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                ),
              )
            else if (_isReordering)
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(22, 0, 22, 80),
                sliver: SliverReorderableList(
                  itemCount: tracks.length,
                  onReorder: (oldIdx, newIdx) {
                    HapticFeedback.mediumImpact();
                    libCtrl.reorderPlaylistTracks(playlist.id, oldIdx, newIdx);
                  },
                  itemBuilder: (context, index) {
                    final track = tracks[index];
                    return ReorderableDragStartListener(
                      key: ValueKey<String>('reorder_${playlist.id}_${track.id}'),
                      index: index,
                      child: Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFF14151E),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: Colors.white.withOpacity(0.08),
                          ),
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.drag_handle_rounded,
                              color: Color(0xFF8E92A4),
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
                                      fontWeight: FontWeight.w600,
                                      color: Colors.white,
                                    ),
                                  ),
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
                              onPressed: () => libCtrl.removeTrackFromPlaylist(
                                playlist.id,
                                track.id,
                              ),
                              icon: const Icon(
                                Icons.remove_circle_outline_rounded,
                                color: Color(0xFF8E8E9B),
                                size: 20,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              )
            else
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(22, 0, 22, 80),
                sliver: SliverList(
                  delegate: SliverChildBuilderDelegate(
                    (context, index) {
                      final track = tracks[index];
                      final isCurrent =
                          playerState.currentTrack?.id == track.id;
                      return Dismissible(
                        key: ValueKey<String>('${playlist.id}_${track.id}'),
                        direction: DismissDirection.endToStart,
                        onDismissed: (_) {
                          libCtrl.removeTrackFromPlaylist(
                            playlist.id,
                            track.id,
                          );
                        },
                        background: Container(
                          alignment: Alignment.centerRight,
                          padding: const EdgeInsets.only(right: 16),
                          decoration: BoxDecoration(
                            color: const Color(0xFF5A1D24),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const Icon(
                            Icons.remove_circle_outline_rounded,
                            color: Colors.white,
                          ),
                        ),
                        child: PressBounce(
                          onTap: () => playerCtrl.playTrack(
                            track,
                            newQueue: tracks,
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 9),
                            child: Row(
                              children: [
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(10),
                                  child: track.coverUrl.isNotEmpty
                                      ? CachedNetworkImage(
                                          imageUrl: track.coverUrl,
                                          width: 48,
                                          height: 48,
                                          fit: BoxFit.cover,
                                        )
                                      : Container(
                                          width: 48,
                                          height: 48,
                                          color: const Color(0xFF1B1B24),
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
                                          fontSize: 14.5,
                                          fontWeight: isCurrent
                                              ? FontWeight.w700
                                              : FontWeight.w600,
                                          color: Colors.white,
                                        ),
                                      ),
                                      const SizedBox(height: 3),
                                      Text(
                                        '${track.formattedDuration}  •  ${track.channelName}',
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
                                  tooltip: 'Remove from playlist',
                                  onPressed: () {
                                    HapticFeedback.lightImpact();
                                    libCtrl.removeTrackFromPlaylist(
                                      playlist.id,
                                      track.id,
                                    );
                                  },
                                  icon: const Icon(
                                    Icons.remove_circle_outline_rounded,
                                    color: Color(0xFF8E8E9B),
                                    size: 20,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                    childCount: tracks.length,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _emptyCover() {
    return Container(
      width: 202,
      height: 202,
      color: const Color(0xFF1A1A24),
      child: const Icon(
        Icons.queue_music_rounded,
        size: 56,
        color: Colors.white54,
      ),
    );
  }
}

class _PlaylistSongPickerSheet extends ConsumerStatefulWidget {
  final String playlistId;

  const _PlaylistSongPickerSheet({required this.playlistId});

  @override
  ConsumerState<_PlaylistSongPickerSheet> createState() =>
      _PlaylistSongPickerSheetState();
}

class _PlaylistSongPickerSheetState
    extends ConsumerState<_PlaylistSongPickerSheet> {
  final TextEditingController _searchCtrl = TextEditingController();
  Timer? _debounce;
  List<MusicTrack> _searchResults = const [];
  bool _loading = false;

  @override
  void dispose() {
    _debounce?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  void _onSearch(String query) {
    _debounce?.cancel();
    final trimmed = query.trim();
    if (trimmed.isEmpty) {
      setState(() {
        _searchResults = const [];
        _loading = false;
      });
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 320), () async {
      if (!mounted) return;
      setState(() => _loading = true);
      try {
        final results = await ref
            .read(youtubeMusicServiceProvider)
            .search(trimmed, limit: 20);
        if (!mounted) return;
        setState(() {
          _searchResults = results
              .where((t) => t.source == TrackSource.youtube)
              .toList();
          _loading = false;
        });
      } catch (_) {
        if (!mounted) return;
        setState(() => _loading = false);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final libState = ref.watch(libraryProvider);
    final libCtrl = ref.read(libraryProvider.notifier);
    final trending = (ref.watch(youtubeTrendingProvider).valueOrNull ??
            const <MusicTrack>[])
        .where((t) => t.source == TrackSource.youtube)
        .toList();

    final playlist = libState.userPlaylists
        .where((p) => p.id == widget.playlistId)
        .firstOrNull;
    final existingIds =
        playlist?.tracks.map((t) => t.id).toSet() ?? const <String>{};

    final query = _searchCtrl.text.trim();
    final pool = query.isNotEmpty
        ? _searchResults
        : <MusicTrack>[
            ...libState.likedTracks,
            ...trending,
          ];

    // Deduplicate
    final seen = <String>{};
    final uniqueTracks = <MusicTrack>[];
    for (final t in pool) {
      if (seen.add(t.id)) uniqueTracks.add(t);
    }

    return Container(
      height: MediaQuery.of(context).size.height * 0.80,
      decoration: BoxDecoration(
        color: const Color(0xFF121218),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        border: Border(
          top: BorderSide(color: Colors.white.withOpacity(0.10)),
        ),
      ),
      child: Column(
        children: [
          const SizedBox(height: 10),
          Container(
            width: 38,
            height: 4,
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.22),
              borderRadius: BorderRadius.circular(99),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
            child: TextField(
              controller: _searchCtrl,
              onChanged: _onSearch,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 14,
                color: Colors.white,
              ),
              decoration: InputDecoration(
                prefixIcon: const Icon(
                  Icons.search_rounded,
                  color: Color(0xFF8A8A96),
                  size: 19,
                ),
                suffixIcon: _loading
                    ? const Padding(
                        padding: EdgeInsets.all(12),
                        child: SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        ),
                      )
                    : null,
                hintText: 'Search YouTube songs to add',
                hintStyle: GoogleFonts.plusJakartaSans(
                  fontSize: 13.5,
                  color: const Color(0xFF7D7D89),
                ),
                filled: true,
                fillColor: const Color(0xFF1A1A24),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ),
          Expanded(
            child: ListView.builder(
              physics: const BouncingScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
              itemCount: uniqueTracks.length,
              itemBuilder: (context, index) {
                final track = uniqueTracks[index];
                final added = existingIds.contains(track.id);
                return PressBounce(
                  onTap: () {
                    HapticFeedback.selectionClick();
                    libCtrl.toggleTrackInPlaylist(widget.playlistId, track);
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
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
                        Icon(
                          added
                              ? Icons.check_circle_rounded
                              : Icons.add_circle_outline_rounded,
                          color: added ? Colors.white : const Color(0xFF8A8A96),
                          size: 22,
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
    );
  }
}
