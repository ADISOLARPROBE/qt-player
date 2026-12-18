import 'dart:convert';

import 'package:dio/dio.dart';

import '../models/music_track.dart';
import '../youtube/youtube_audio_service.dart';
import '../youtube/youtube_music_service.dart';

class SpotifyTrackStub {
  final String title;
  final String artist;
  final Duration duration;

  const SpotifyTrackStub({
    required this.title,
    required this.artist,
    this.duration = Duration.zero,
  });
}

class SpotifyPlaylistPayload {
  final String playlistId;
  final String title;
  final String description;
  final String coverUrl;
  final List<SpotifyTrackStub> tracks;

  const SpotifyPlaylistPayload({
    required this.playlistId,
    required this.title,
    required this.description,
    required this.coverUrl,
    required this.tracks,
  });
}

class SpotifyImportException implements Exception {
  final String message;
  const SpotifyImportException(this.message);

  @override
  String toString() => message;
}

/// Parses a public Spotify playlist link via Spotify's public embed page
/// (no API key or OAuth login required) and matches each song on YouTube Music.
class SpotifyImportService {
  SpotifyImportService({Dio? dio})
      : _dio = dio ??
            Dio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 12),
                receiveTimeout: const Duration(seconds: 18),
                headers: const <String, String>{
                  'User-Agent':
                      'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Mobile Safari/537.36',
                  'Accept-Language': 'en-US,en;q=0.9',
                },
                validateStatus: (status) => status != null && status < 500,
              ),
            );

  final Dio _dio;

  /// Extracts a Spotify playlist ID from any share URL, embed URL, URI, or bare ID.
  static String? extractPlaylistId(String rawInput) {
    final trimmed = rawInput.trim();
    if (trimmed.isEmpty) return null;

    final uriMatch = RegExp(
      r'spotify:playlist:([a-zA-Z0-9]{15,30})',
      caseSensitive: false,
    ).firstMatch(trimmed);
    if (uriMatch != null) return uriMatch.group(1);

    final urlMatch = RegExp(
      r'open\.spotify\.com/(?:intl-[a-z]{2}/)?(?:embed/)?playlist/([a-zA-Z0-9]{15,30})',
      caseSensitive: false,
    ).firstMatch(trimmed);
    if (urlMatch != null) return urlMatch.group(1);

    // Accept bare Spotify Playlist IDs (typically 22 alphanumeric characters)
    final bareIdMatch = RegExp(r'^([a-zA-Z0-9]{15,30})$').firstMatch(trimmed);
    if (bareIdMatch != null) return bareIdMatch.group(1);

    return null;
  }

  /// Resolves `spotify.link` / `spotify.app.link` mobile share redirects to a canonical Spotify URL.
  Future<String?> _resolveShortSpotifyLink(String rawInput) async {
    final trimmed = rawInput.trim();
    if (!RegExp(
      r'^https?://(?:spotify\.link|spotify\.app\.link)/',
      caseSensitive: false,
    ).hasMatch(trimmed)) {
      return null;
    }
    try {
      final res = await _dio.get<String>(
        trimmed,
        options: Options(
          followRedirects: true,
          maxRedirects: 5,
          responseType: ResponseType.plain,
        ),
      );
      final resolvedUri = res.realUri.toString();
      final fromUri = extractPlaylistId(resolvedUri);
      if (fromUri != null) return fromUri;
      final body = res.data ?? '';
      return extractPlaylistId(body);
    } catch (_) {
      return null;
    }
  }

  /// Fetches playlist metadata and track stubs from Spotify's public embed page.
  Future<SpotifyPlaylistPayload> fetchPlaylist(String urlOrId) async {
    var playlistId = extractPlaylistId(urlOrId);
    playlistId ??= await _resolveShortSpotifyLink(urlOrId);
    if (playlistId == null) {
      throw const SpotifyImportException(
        'Paste a valid Spotify playlist link or ID (e.g. https://open.spotify.com/playlist/... or 37i9dQZF1DX...).',
      );
    }

    final embedUrl = 'https://open.spotify.com/embed/playlist/$playlistId';
    final Response<String> response;
    try {
      response = await _dio.get<String>(
        embedUrl,
        options: Options(responseType: ResponseType.plain),
      );
    } catch (_) {
      throw const SpotifyImportException(
        'Could not reach Spotify. Check your internet connection and try again.',
      );
    }

    if (response.statusCode == 404) {
      throw const SpotifyImportException(
        'Playlist not found. Make sure the Spotify playlist is set to Public.',
      );
    }
    if (response.statusCode != 200 || response.data == null) {
      throw const SpotifyImportException(
        'Could not read this Spotify playlist. Make sure it is Public.',
      );
    }

    final html = response.data!;
    final parsed = _parseNextDataPayload(playlistId, html);
    if (parsed == null || parsed.tracks.isEmpty) {
      throw const SpotifyImportException(
        'No tracks found in this playlist. Make sure the playlist is Public and not empty.',
      );
    }

    if (parsed.title.isEmpty || parsed.coverUrl.isEmpty) {
      final oembed = await _fetchOEmbedFallback(playlistId);
      if (oembed != null) {
        return SpotifyPlaylistPayload(
          playlistId: parsed.playlistId,
          title: parsed.title.isNotEmpty ? parsed.title : oembed.title,
          description: parsed.description,
          coverUrl: parsed.coverUrl.isNotEmpty ? parsed.coverUrl : oembed.cover,
          tracks: parsed.tracks,
        );
      }
    }

    return parsed;
  }

  /// Matches Spotify track stubs to playable [MusicTrack] items using [YouTubeAudioService.matchTrack]
  /// (duration + official-audio scoring) with fallback to [YouTubeMusicService.search].
  /// Stores metadata + `matchedVideoId` without persisting any expiring stream URLs.
  Future<List<MusicTrack>> matchTracksOnYouTube({
    required List<SpotifyTrackStub> stubs,
    required YouTubeAudioService youtubeAudioService,
    required YouTubeMusicService youtubeService,
    String defaultCoverUrl = '',
    int maxTracks = 50,
    void Function(int completed, int total, String currentTitle)? onProgress,
  }) async {
    final bounded = stubs.take(maxTracks).toList();
    final total = bounded.length;
    final matched = <MusicTrack>[];
    final seenIds = <String>{};
    int completed = 0;

    const batchSize = 4;
    for (int i = 0; i < total; i += batchSize) {
      final end = (i + batchSize < total) ? i + batchSize : total;
      final batch = bounded.sublist(i, end);

      final results = await Future.wait<MusicTrack?>(
        batch.map((stub) async {
          try {
            final videoId = await youtubeAudioService.matchTrack(
              title: stub.title,
              artist: stub.artist,
              expectedDuration:
                  stub.duration > Duration.zero ? stub.duration : null,
            );
            return MusicTrack.matched(
              id: 'spotify_$videoId',
              title: stub.title,
              artist: stub.artist,
              duration: stub.duration > Duration.zero
                  ? stub.duration
                  : const Duration(minutes: 3, seconds: 15),
              coverUrl: 'https://i.ytimg.com/vi/$videoId/hqdefault.jpg',
              matchedVideoId: videoId,
            );
          } catch (_) {
            final query = '${stub.title} ${stub.artist}'.trim();
            try {
              final found = await youtubeService.search(query, limit: 2);
              return found.firstWhere(
                (t) => t.source == TrackSource.youtube,
                orElse: () =>
                    found.isNotEmpty ? found.first : throw StateError('empty'),
              );
            } catch (_) {
              return null;
            }
          }
        }),
      );

      for (int j = 0; j < batch.length; j++) {
        completed++;
        final item = results[j];
        if (item != null && seenIds.add(item.id)) {
          matched.add(
            item.coverUrl.isEmpty && defaultCoverUrl.isNotEmpty
                ? item.copyWith(coverUrl: defaultCoverUrl)
                : item,
          );
        }
        onProgress?.call(completed, total, batch[j].title);
      }
    }

    return matched;
  }

  SpotifyPlaylistPayload? _parseNextDataPayload(String playlistId, String html) {
    final match = RegExp(
      r'<script\s+id="__NEXT_DATA__"\s+type="application/json"[^>]*>(.*?)</script>',
      dotAll: true,
    ).firstMatch(html);
    if (match == null) return null;

    final rawJson = match.group(1);
    if (rawJson == null || rawJson.isEmpty) return null;

    try {
      final decoded = jsonDecode(rawJson);
      if (decoded is! Map<String, dynamic>) return null;

      final entity = decoded['props']?['pageProps']?['state']?['data']?['entity'];
      if (entity is! Map<String, dynamic>) return null;

      final title = (entity['name'] ?? entity['title'] ?? '').toString().trim();
      final subtitle = (entity['subtitle'] ?? '').toString().trim();

      String coverUrl = '';
      final visualImages = entity['visualIdentity']?['image'];
      if (visualImages is List && visualImages.isNotEmpty) {
        final last = visualImages.last;
        if (last is Map && last['url'] != null) {
          coverUrl = last['url'].toString();
        }
      }
      if (coverUrl.isEmpty) {
        final coverSources = entity['coverArt']?['sources'];
        if (coverSources is List && coverSources.isNotEmpty) {
          final first = coverSources.first;
          if (first is Map && first['url'] != null) {
            coverUrl = first['url'].toString();
          }
        }
      }

      final rawTracks = entity['trackList'];
      final tracks = <SpotifyTrackStub>[];
      if (rawTracks is List) {
        for (final item in rawTracks) {
          if (item is! Map) continue;
          final tTitle = (item['title'] ?? '').toString().trim();
          final tArtist = (item['subtitle'] ?? '').toString().replaceAll('\u00A0', ' ').trim();
          if (tTitle.isEmpty) continue;
          final durMs = (item['duration'] is num) ? (item['duration'] as num).toInt() : 0;
          tracks.add(
            SpotifyTrackStub(
              title: tTitle,
              artist: tArtist,
              duration: Duration(milliseconds: durMs),
            ),
          );
        }
      }

      return SpotifyPlaylistPayload(
        playlistId: playlistId,
        title: title.isNotEmpty ? title : 'Spotify Playlist',
        description: subtitle.isNotEmpty
            ? 'Imported from Spotify • $subtitle'
            : 'Imported from Spotify',
        coverUrl: coverUrl,
        tracks: tracks,
      );
    } catch (_) {
      return null;
    }
  }

  Future<({String title, String cover})?> _fetchOEmbedFallback(
    String playlistId,
  ) async {
    try {
      final res = await _dio.get<Map<String, dynamic>>(
        'https://open.spotify.com/oembed',
        queryParameters: <String, dynamic>{
          'url': 'https://open.spotify.com/playlist/$playlistId',
        },
      );
      final data = res.data;
      if (res.statusCode == 200 && data != null) {
        return (
          title: (data['title'] ?? '').toString().trim(),
          cover: (data['thumbnail_url'] ?? '').toString().trim(),
        );
      }
    } catch (_) {}
    return null;
  }
}
