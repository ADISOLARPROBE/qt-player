import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../core/widgets/press_bounce.dart';
import '../../data/models/music_track.dart';
import '../../data/playback/local_library_service.dart';

/// Clean bottom sheet to add or remove a song across user playlists,
/// or create a new playlist with the song added automatically.
class AddToPlaylistSheet extends ConsumerStatefulWidget {
  final MusicTrack track;

  const AddToPlaylistSheet({
    super.key,
    required this.track,
  });

  static Future<void> show(BuildContext context, MusicTrack track) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => AddToPlaylistSheet(track: track),
    );
  }

  @override
  ConsumerState<AddToPlaylistSheet> createState() => _AddToPlaylistSheetState();
}

class _AddToPlaylistSheetState extends ConsumerState<AddToPlaylistSheet> {
  final TextEditingController _nameController = TextEditingController();
  bool _creatingNew = false;

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  void _createAndAdd() {
    final name = _nameController.text.trim();
    final libCtrl = ref.read(libraryProvider.notifier);
    final created = libCtrl.createPlaylist(
      name.isEmpty ? 'My Playlist' : name,
      '',
    );
    libCtrl.addTrackToPlaylist(created.id, widget.track);
    HapticFeedback.mediumImpact();
    _nameController.clear();
    setState(() => _creatingNew = false);
  }

  @override
  Widget build(BuildContext context) {
    final libState = ref.watch(libraryProvider);
    final libCtrl = ref.read(libraryProvider.notifier);
    final playlists = libState.userPlaylists;

    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: Container(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.72,
        ),
        decoration: BoxDecoration(
          color: const Color(0xFF121218),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          border: Border(
            top: BorderSide(color: Colors.white.withOpacity(0.10)),
          ),
        ),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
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
              const SizedBox(height: 16),

              // Track Header + New Playlist toggle
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: widget.track.coverUrl.isNotEmpty
                          ? CachedNetworkImage(
                              imageUrl: widget.track.coverUrl,
                              width: 46,
                              height: 46,
                              fit: BoxFit.cover,
                              errorWidget: (_, __, ___) => _fallbackBox(),
                            )
                          : _fallbackBox(),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Add to Playlist',
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            widget.track.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 12.5,
                              color: const Color(0xFF8E8E9B),
                            ),
                          ),
                        ],
                      ),
                    ),
                    PressBounce(
                      onTap: () => setState(() => _creatingNew = !_creatingNew),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          '+ New',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: const Color(0xFF09090C),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              if (_creatingNew) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 14, 20, 4),
                  child: Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _nameController,
                          autofocus: true,
                          onSubmitted: (_) => _createAndAdd(),
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 14,
                            color: Colors.white,
                          ),
                          decoration: InputDecoration(
                            hintText: 'Playlist title',
                            hintStyle: GoogleFonts.plusJakartaSans(
                              color: const Color(0xFF7D7D89),
                            ),
                            filled: true,
                            fillColor: const Color(0xFF1B1B24),
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 11,
                            ),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide: BorderSide.none,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      PressBounce(
                        onTap: _createAndAdd,
                        child: Container(
                          height: 42,
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          alignment: Alignment.center,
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
                    ],
                  ),
                ),
              ],

              const SizedBox(height: 14),

              if (playlists.isEmpty && !_creatingNew)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
                  child: PressBounce(
                    onTap: () => setState(() => _creatingNew = true),
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: const Color(0xFF191922),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: Colors.white.withOpacity(0.08),
                        ),
                      ),
                      child: Text(
                        'Create your first playlist',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                )
              else
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    physics: const BouncingScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
                    itemCount: playlists.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (context, index) {
                      final pl = playlists[index];
                      final contains =
                          pl.tracks.any((t) => t.id == widget.track.id);
                      return PressBounce(
                        onTap: () {
                          HapticFeedback.selectionClick();
                          libCtrl.toggleTrackInPlaylist(pl.id, widget.track);
                        },
                        child: Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: const Color(0xFF181821),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: contains
                                  ? Colors.white.withOpacity(0.28)
                                  : Colors.white.withOpacity(0.06),
                            ),
                          ),
                          child: Row(
                            children: [
                              ClipRRect(
                                borderRadius: BorderRadius.circular(9),
                                child: pl.coverUrl.isNotEmpty
                                    ? CachedNetworkImage(
                                        imageUrl: pl.coverUrl,
                                        width: 44,
                                        height: 44,
                                        fit: BoxFit.cover,
                                        errorWidget: (_, __, ___) =>
                                            _fallbackBox(),
                                      )
                                    : _fallbackBox(),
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
                              Icon(
                                contains
                                    ? Icons.check_circle_rounded
                                    : Icons.add_circle_outline_rounded,
                                color: contains
                                    ? Colors.white
                                    : const Color(0xFF8A8A96),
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
        ),
      ),
    );
  }

  Widget _fallbackBox() {
    return Container(
      width: 44,
      height: 44,
      color: const Color(0xFF22222E),
      child: const Icon(
        Icons.queue_music_rounded,
        color: Colors.white70,
        size: 20,
      ),
    );
  }
}
