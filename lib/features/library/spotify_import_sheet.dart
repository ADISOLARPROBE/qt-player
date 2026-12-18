import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../core/widgets/press_bounce.dart';
import '../../data/playback/local_library_service.dart';
import '../../data/spotify/spotify_import_service.dart';
import '../../data/youtube/youtube_audio_service.dart';
import '../../data/youtube/youtube_music_service.dart';

/// Matte-black bottom sheet allowing users to paste a public Spotify playlist URL
/// and automatically import & match all songs into their QT Player Library.
class SpotifyImportSheet extends ConsumerStatefulWidget {
  const SpotifyImportSheet({super.key});

  static Future<void> show(BuildContext context) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const SpotifyImportSheet(),
    );
  }

  @override
  ConsumerState<SpotifyImportSheet> createState() => _SpotifyImportSheetState();
}

class _SpotifyImportSheetState extends ConsumerState<SpotifyImportSheet> {
  final TextEditingController _urlCtrl = TextEditingController();
  final SpotifyImportService _importer = SpotifyImportService();

  bool _isImporting = false;
  String? _errorMessage;
  String _statusText = '';
  double _progress = 0.0;

  @override
  void dispose() {
    _urlCtrl.dispose();
    super.dispose();
  }

  Future<void> _pasteFromClipboard() async {
    HapticFeedback.selectionClick();
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim() ?? '';
    if (text.isNotEmpty && mounted) {
      setState(() {
        _urlCtrl.text = text;
        _errorMessage = null;
      });
    }
  }

  Future<void> _handleImport() async {
    if (_isImporting) return;
    FocusScope.of(context).unfocus();

    final rawUrl = _urlCtrl.text.trim();
    final isShortLink = RegExp(
      r'^https?://(?:spotify\.link|spotify\.app\.link)/',
      caseSensitive: false,
    ).hasMatch(rawUrl);
    if (SpotifyImportService.extractPlaylistId(rawUrl) == null && !isShortLink) {
      setState(() {
        _errorMessage =
            'Paste a valid Spotify playlist link or ID (e.g. 37i9dQZF1DX...).';
      });
      return;
    }

    setState(() {
      _isImporting = true;
      _errorMessage = null;
      _progress = 0.05;
      _statusText = 'Reading Spotify playlist...';
    });

    try {
      final payload = await _importer.fetchPlaylist(rawUrl);
      if (!mounted) return;

      final totalToMatch =
          payload.tracks.length > 50 ? 50 : payload.tracks.length;
      setState(() {
        _statusText =
            'Found "${payload.title}" ($totalToMatch songs). Matching audio...';
        _progress = 0.12;
      });

      final ytAudioService = ref.read(youtubeAudioServiceProvider);
      final ytService = ref.read(youtubeMusicServiceProvider);
      final matchedTracks = await _importer.matchTracksOnYouTube(
        stubs: payload.tracks,
        youtubeAudioService: ytAudioService,
        youtubeService: ytService,
        defaultCoverUrl: payload.coverUrl,
        maxTracks: 50,
        onProgress: (completed, total, title) {
          if (!mounted) return;
          setState(() {
            _progress = 0.12 + 0.85 * (completed / (total == 0 ? 1 : total));
            _statusText = 'Matched $completed / $total — $title';
          });
        },
      );

      if (!mounted) return;
      if (matchedTracks.isEmpty) {
        setState(() {
          _isImporting = false;
          _errorMessage =
              'Could not match any playable songs from this playlist.';
        });
        return;
      }

      final libCtrl = ref.read(libraryProvider.notifier);
      final playlist = libCtrl.createPlaylist(
        payload.title,
        payload.description,
      );
      for (final track in matchedTracks) {
        libCtrl.addTrackToPlaylist(playlist.id, track);
      }

      if (!mounted) return;
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          backgroundColor: const Color(0xFF141418),
          content: Text(
            'Imported "${payload.title}" (${matchedTracks.length} songs)',
            style: GoogleFonts.plusJakartaSans(color: Colors.white),
          ),
        ),
      );
    } on SpotifyImportException catch (e) {
      if (!mounted) return;
      setState(() {
        _isImporting = false;
        _errorMessage = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isImporting = false;
        _errorMessage = 'Failed to import playlist. Please try again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: Container(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 26),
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
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 38,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.white24,
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
              ),
              const SizedBox(height: 18),
              Row(
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: const Color(0xFF1DB954).withValues(alpha: 0.16),
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: const Color(0xFF1DB954).withValues(alpha: 0.45),
                      ),
                    ),
                    child: const Icon(
                      Icons.graphic_eq_rounded,
                      color: Color(0xFF1DB954),
                      size: 20,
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
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                        Text(
                          'Paste any public Spotify playlist link or ID (up to 50 songs)',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 12,
                            color: const Color(0xFF8A8E9E),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _urlCtrl,
                enabled: !_isImporting,
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 13.5,
                  color: Colors.white,
                ),
                cursorColor: Colors.white,
                onChanged: (_) {
                  if (_errorMessage != null) {
                    setState(() => _errorMessage = null);
                  }
                },
                decoration: InputDecoration(
                  hintText: 'Spotify playlist link or ID',
                  hintStyle: GoogleFonts.plusJakartaSans(
                    fontSize: 13,
                    color: const Color(0xFF6B6D78),
                  ),
                  prefixIcon: const Icon(
                    Icons.link_rounded,
                    color: Color(0xFF8A8E9E),
                    size: 19,
                  ),
                  suffixIcon: IconButton(
                    tooltip: 'Paste',
                    onPressed: _isImporting ? null : _pasteFromClipboard,
                    icon: const Icon(
                      Icons.content_paste_rounded,
                      color: Color(0xFF1DB954),
                      size: 18,
                    ),
                  ),
                  filled: true,
                  fillColor: const Color(0xFF141418),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: BorderSide(
                      color: Colors.white.withValues(alpha: 0.09),
                    ),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: const BorderSide(color: Color(0xFF1DB954)),
                  ),
                ),
              ),
              if (_errorMessage != null) ...[
                const SizedBox(height: 10),
                Text(
                  _errorMessage!,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 12,
                    color: const Color(0xFFFCA5A5),
                  ),
                ),
              ],
              if (_isImporting) ...[
                const SizedBox(height: 14),
                ClipRRect(
                  borderRadius: BorderRadius.circular(99),
                  child: LinearProgressIndicator(
                    value: _progress,
                    minHeight: 5,
                    backgroundColor: const Color(0xFF1C1D24),
                    valueColor: const AlwaysStoppedAnimation<Color>(
                      Color(0xFF1DB954),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  _statusText,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 12,
                    color: const Color(0xFF9EA2B3),
                  ),
                ),
              ],
              const SizedBox(height: 18),
              PressBounce(
                onTap: _isImporting ? () {} : _handleImport,
                child: Container(
                  width: double.infinity,
                  height: 50,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: _isImporting
                        ? const Color(0xFF1C1D24)
                        : Colors.white,
                    borderRadius: BorderRadius.circular(25),
                  ),
                  child: Text(
                    _isImporting ? 'Importing...' : 'Import Playlist',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                      color: _isImporting
                          ? const Color(0xFF8A8E9E)
                          : const Color(0xFF08080A),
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
}
