import 'dart:collection';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/music_track.dart';

/// Where a looping motion cover came from (`CanvasSource` in Melo).
enum CanvasSource {
  apple('Apple Music Motion'),
  spotify('Spotify Canvas'),
  community('Community Canvas');

  const CanvasSource(this.label);
  final String label;
}

/// A looping motion video cover standing in for static album artwork (`CanvasArtwork` in Melo).
class CanvasArtwork {
  const CanvasArtwork({
    required this.url,
    this.fallbackUrl,
    this.portraitUrl,
    this.title,
    this.artist,
    this.album,
    this.source = CanvasSource.community,
  });

  final String url;
  final String? fallbackUrl;
  final String? portraitUrl;
  final String? title;
  final String? artist;
  final String? album;
  final CanvasSource source;

  /// Verifies that the returned motion cover matches the requested track's title & artist.
  bool matches({
    required String wantTitle,
    required String wantArtist,
    String? wantAlbum,
  }) {
    final titleOk = title == null ||
        wantTitle.trim().isEmpty ||
        CanvasRepository.normalizeForMatch(title!) ==
            CanvasRepository.normalizeForMatch(wantTitle);

    final wantedArtists = CanvasRepository.splitArtists(wantArtist);
    final creditedArtists = CanvasRepository.splitArtists(artist ?? '');
    final artistOk = artist == null ||
        wantArtist.trim().isEmpty ||
        (wantedArtists.isNotEmpty &&
            creditedArtists.isNotEmpty &&
            wantedArtists.every(creditedArtists.contains));

    final albumOk = album == null ||
        album!.trim().isEmpty ||
        wantAlbum == null ||
        wantAlbum.trim().isEmpty ||
        CanvasRepository.normalizeForMatch(album!) ==
            CanvasRepository.normalizeForMatch(wantAlbum);

    return titleOk && artistOk && albumOk;
  }
}

/// Ported from Melo's `CanvasRepository.kt`, `AppleMusicCanvas.kt` & `CommunityCanvas.kt`.
/// Strips upload noise from track titles (`(Official Video)`, `| Movie Name`, `[4K]`),
/// looks up looping motion video covers across Apple Music (`editorialVideo`) and
/// Community Canvas (`https://vivimusicanvas.mkmdevilmi.workers.dev/canvas.json`)
/// with a 64-entry in-memory LRU cache and curated fallback looping motion video URLs.
class CanvasRepository {
  CanvasRepository({Dio? dio})
      : _dio = dio ??
            Dio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 5),
                receiveTimeout: const Duration(seconds: 7),
                headers: const <String, String>{
                  'User-Agent':
                      'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15',
                },
                validateStatus: (status) => status != null && status < 500,
              ),
            );

  final Dio _dio;

  static const int _maxCacheSize = 64;
  static const String _communityManifestUrl =
      'https://vivimusicanvas.mkmdevilmi.workers.dev/canvas.json';
  static const int _communityTtlMs = 30 * 60 * 1000;

  static const List<String> curatedFallbackMotionUrls = <String>[
    'https://flutter.github.io/assets-for-api-docs/assets/videos/bee.mp4',
    'https://flutter.github.io/assets-for-api-docs/assets/videos/butterfly.mp4',
  ];

  static final RegExp _noiseRegex = RegExp(
    r'\((?:from|official|lyrical|video|audio)[^)]*\)|\[[^\]]*\]|\b(?:official (?:video|audio|music video)|lyrical|full song|4k video)\b',
    caseSensitive: false,
  );

  static final RegExp _artistSeparators = RegExp(
    r'(?:\s*,\s*|\s*&\s*|\s+×\s+|\s+x\s+|\bfeat\.?\b|\bft\.?\b|\bfeaturing\b|\bwith\b)',
    caseSensitive: false,
  );

  final LinkedHashMap<String, Map<CanvasSource, CanvasArtwork>> _lruCache =
      LinkedHashMap<String, Map<CanvasSource, CanvasArtwork>>();

  List<_CommunityCanvasEntry> _communityEntries = const <_CommunityCanvasEntry>[];
  int _communityFetchedAtMs = 0;

  /// Strips upload noise such as `"(Official Video)"` or `"| Movie Name"` from a title or credit.
  static String cleanTitleNoise(String raw) {
    final beforePipe = raw.replaceAll(_noiseRegex, '').split(' | ').first;
    return beforePipe.replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  /// Folds case and punctuation so catalog spellings compare equal.
  static String normalizeForMatch(String input) {
    return input
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9\s]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  /// Splits a credit line into normalized individual artist names.
  static List<String> splitArtists(String raw) {
    return raw
        .split(_artistSeparators)
        .map(normalizeForMatch)
        .where((s) => s.isNotEmpty)
        .toList();
  }

  /// Returns cached motion covers for [track] if already looked up this session.
  Map<CanvasSource, CanvasArtwork>? getCached(MusicTrack track) {
    final key = _cacheKey(track);
    final hit = _lruCache.remove(key);
    if (hit != null) {
      // Re-insert at tail to maintain LRU ordering
      _lruCache[key] = hit;
    }
    return hit;
  }

  /// Resolves the best primary looping motion video URL for [track],
  /// guaranteeing a working looping motion video URL via curated fallbacks.
  Future<String> resolveCanvasVideoUrl(MusicTrack track) async {
    final clips = await fetchCanvasClips(track);
    final preferred = clips[CanvasSource.apple] ??
        clips[CanvasSource.spotify] ??
        clips[CanvasSource.community];
    if (preferred != null && preferred.url.isNotEmpty) {
      return preferred.portraitUrl ?? preferred.url;
    }
    if (track.canvasVideoUrl != null && track.canvasVideoUrl!.isNotEmpty) {
      return track.canvasVideoUrl!;
    }
    return curatedFallbackMotionUrls[
        track.id.hashCode.abs() % curatedFallbackMotionUrls.length];
  }

  /// Looks up looping motion covers across Apple Music and Community Canvas in parallel,
  /// storing the result in the 64-entry in-memory LRU cache (`shareClipsFor` in Melo).
  Future<Map<CanvasSource, CanvasArtwork>> fetchCanvasClips(
    MusicTrack track,
  ) async {
    final cached = getCached(track);
    if (cached != null) return cached;

    final cleanedTitle = cleanTitleNoise(track.title);
    final cleanedArtist = cleanTitleNoise(track.artist);
    final cleanedAlbum =
        track.album.trim().isNotEmpty ? cleanTitleNoise(track.album) : null;

    final results = <CanvasSource, CanvasArtwork>{};

    if (cleanedTitle.isNotEmpty && cleanedArtist.isNotEmpty) {
      final futures = await Future.wait<CanvasArtwork?>(<Future<CanvasArtwork?>>[
        _searchCommunityCanvas(cleanedTitle, cleanedArtist, cleanedAlbum),
        _searchAppleMusicPreviewCanvas(
          cleanedTitle,
          cleanedArtist,
          cleanedAlbum,
        ),
      ]);

      final communityHit = futures[0];
      final appleHit = futures[1];

      if (communityHit != null) {
        results[CanvasSource.community] = communityHit;
      }
      if (appleHit != null) {
        results[CanvasSource.apple] = appleHit;
      }
    }

    // Ensure a fallback looping motion canvas is always available
    if (results.isEmpty) {
      final fallbackUrl = (track.canvasVideoUrl != null &&
              track.canvasVideoUrl!.startsWith('http'))
          ? track.canvasVideoUrl!
          : curatedFallbackMotionUrls[
              track.id.hashCode.abs() % curatedFallbackMotionUrls.length];
      results[CanvasSource.community] = CanvasArtwork(
        url: fallbackUrl,
        portraitUrl: fallbackUrl,
        title: cleanedTitle,
        artist: cleanedArtist,
        album: cleanedAlbum,
        source: CanvasSource.community,
      );
    }

    _putInLruCache(_cacheKey(track), results);
    return results;
  }

  Future<CanvasArtwork?> _searchCommunityCanvas(
    String title,
    String artist,
    String? album,
  ) async {
    try {
      final entries = await _loadCommunityManifest();
      if (entries.isEmpty) return null;

      final wantTitle = normalizeForMatch(title);
      final wantArtist = normalizeForMatch(artist);
      final wantAlbum = album != null ? normalizeForMatch(album) : null;

      for (final entry in entries) {
        final songNorm = normalizeForMatch(entry.song);
        final artistNorm = normalizeForMatch(entry.artist);
        final albumNorm = normalizeForMatch(entry.album);

        final titleOk = songNorm.isNotEmpty &&
            (wantTitle.contains(songNorm) || songNorm.contains(wantTitle));
        final artistOk = artistNorm.isNotEmpty &&
            (wantArtist.contains(artistNorm) ||
                artistNorm.contains(wantArtist));
        final albumOk = albumNorm.isEmpty ||
            wantAlbum == null ||
            wantAlbum.isEmpty ||
            albumNorm == wantAlbum;

        if (titleOk && artistOk && albumOk && entry.url.startsWith('http')) {
          return CanvasArtwork(
            url: entry.url,
            portraitUrl: entry.url,
            title: entry.song,
            artist: entry.artist,
            album: entry.album.isNotEmpty ? entry.album : null,
            source: CanvasSource.community,
          );
        }
      }
    } catch (_) {}
    return null;
  }

  Future<CanvasArtwork?> _searchAppleMusicPreviewCanvas(
    String title,
    String artist,
    String? album,
  ) async {
    try {
      final term = '$artist $title ${album ?? ''}'.trim();
      final response = await _dio.get<dynamic>(
        'https://itunes.apple.com/search',
        queryParameters: <String, dynamic>{
          'term': term,
          'entity': 'musicVideo',
          'limit': '5',
        },
      );
      if (response.statusCode == 200 && response.data != null) {
        final map = response.data is Map<String, dynamic>
            ? response.data as Map<String, dynamic>
            : jsonDecode(response.data.toString()) as Map<String, dynamic>;
        final results = map['results'];
        if (results is List) {
          for (final item in results) {
            if (item is! Map<String, dynamic>) continue;
            final previewUrl = item['previewUrl']?.toString() ?? '';
            if (!previewUrl.startsWith('http') ||
                !previewUrl.contains('.m4v') && !previewUrl.contains('.mp4')) {
              continue;
            }
            final trackName = item['trackName']?.toString() ?? title;
            final artistName = item['artistName']?.toString() ?? artist;
            final candidate = CanvasArtwork(
              url: previewUrl,
              portraitUrl: previewUrl,
              title: trackName,
              artist: artistName,
              album: item['collectionName']?.toString(),
              source: CanvasSource.apple,
            );
            if (candidate.matches(
              wantTitle: title,
              wantArtist: artist,
              wantAlbum: album,
            )) {
              return candidate;
            }
          }
        }
      }
    } catch (_) {}
    return null;
  }

  Future<List<_CommunityCanvasEntry>> _loadCommunityManifest() async {
    final now = DateTime.now().millisecondsSinceEpoch;
    if (_communityEntries.isNotEmpty &&
        now - _communityFetchedAtMs < _communityTtlMs) {
      return _communityEntries;
    }

    try {
      final response = await _dio.get<dynamic>(_communityManifestUrl);
      _communityFetchedAtMs = now;
      if (response.statusCode == 200 && response.data != null) {
        final map = response.data is Map<String, dynamic>
            ? response.data as Map<String, dynamic>
            : jsonDecode(response.data.toString()) as Map<String, dynamic>;
        final items = map['items'];
        if (items is List) {
          final parsed = <_CommunityCanvasEntry>[];
          for (final item in items) {
            if (item is! Map<String, dynamic>) continue;
            final song = item['song']?.toString() ?? '';
            final artist = item['artist']?.toString() ?? '';
            final url = item['url']?.toString() ?? '';
            if (song.isNotEmpty && artist.isNotEmpty && url.isNotEmpty) {
              parsed.add(
                _CommunityCanvasEntry(
                  song: song,
                  artist: artist,
                  album: item['album']?.toString() ?? '',
                  url: url,
                ),
              );
            }
          }
          if (parsed.isNotEmpty) {
            _communityEntries = parsed;
          }
        }
      }
    } catch (_) {
      _communityFetchedAtMs = now;
    }
    return _communityEntries;
  }

  String _cacheKey(MusicTrack track) =>
      '${track.id}|${track.title}|${track.artist}|${track.album}';

  void _putInLruCache(
    String key,
    Map<CanvasSource, CanvasArtwork> value,
  ) {
    _lruCache.remove(key);
    _lruCache[key] = value;
    while (_lruCache.length > _maxCacheSize) {
      _lruCache.remove(_lruCache.keys.first);
    }
  }
}

class _CommunityCanvasEntry {
  const _CommunityCanvasEntry({
    required this.song,
    required this.artist,
    required this.album,
    required this.url,
  });

  final String song;
  final String artist;
  final String album;
  final String url;
}

final canvasRepositoryProvider = Provider<CanvasRepository>((ref) {
  return CanvasRepository();
});

/// Family provider to resolve the looping motion video URL for any [MusicTrack].
final trackCanvasUrlProvider =
    FutureProvider.family<String, MusicTrack>((ref, track) async {
  final repo = ref.watch(canvasRepositoryProvider);
  return repo.resolveCanvasVideoUrl(track);
});
