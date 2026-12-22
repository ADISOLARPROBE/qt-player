import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth/auth_provider.dart';
import '../models/music_track.dart';
import '../playback/local_library_service.dart';
import 'youtube_audio_service.dart';
import 'youtube_clients.dart';

const String kYtmTrackPrefix = 'ytm:track:';
const String kYtmPlaylistPrefix = 'ytm:playlist:';

/// Paste your YouTube Data API v3 key here (or pass `--dart-define=YOUTUBE_API_KEY=...`,
/// or set it inside the app in Make It Yours -> YouTube Data API v3).
const String kYouTubeDataApiV3Key = String.fromEnvironment(
  'YOUTUBE_API_KEY',
  defaultValue: '',
);

/// One audio format returned by the YouTube InnerTube `/player` endpoint.
class YouTubeAudioFormat {
  const YouTubeAudioFormat({
    required this.itag,
    required this.mimeType,
    required this.bitrate,
    required this.contentLength,
    required this.sampleRate,
    this.url,
    this.signatureCipher,
  });

  final int itag;
  final String? url;
  final String? signatureCipher;
  final String mimeType;
  final int bitrate;
  final int contentLength;
  final int sampleRate;

  String get codec {
    final lower = mimeType.toLowerCase();
    if (lower.contains('opus')) return 'OPUS';
    if (lower.contains('mp4a') || lower.contains('aac')) return 'AAC';
    if (lower.contains('flac')) return 'FLAC';
    return 'AAC';
  }
}

/// A resolved playable YouTube Music stream bound to the client User-Agent that obtained it.
class ResolvedYouTubeStream {
  const ResolvedYouTubeStream({
    required this.videoId,
    required this.url,
    required this.userAgent,
    required this.clientName,
    required this.contentLength,
    required this.mimeType,
    required this.bitrate,
    required this.sampleRate,
    required this.expiresAtMs,
    this.isFallbackStream = false,
  });

  final String videoId;
  final String url;
  final String userAgent;
  final String clientName;
  final int contentLength;
  final String mimeType;
  final int bitrate;
  final int sampleRate;
  final int expiresAtMs;
  final bool isFallbackStream;

  Map<String, String> get headers {
    final isWebClient = clientName == 'WEB' ||
        clientName == 'MWEB' ||
        clientName == 'TVHTML5_SIMPLY_EMBEDDED_PLAYER';
    return <String, String>{
      'User-Agent': userAgent,
      if (!isFallbackStream && isWebClient) 'Origin': 'https://www.youtube.com',
      if (!isFallbackStream && isWebClient)
        'Referer': 'https://www.youtube.com/',
    };
  }

  StreamQualityInfo get qualityInfo {
    final kbps = (bitrate > 1000 ? (bitrate ~/ 1000) : bitrate).clamp(64, 512);
    final lower = mimeType.toLowerCase();
    final codec = lower.contains('opus')
        ? 'OPUS'
        : (lower.contains('flac') ? 'FLAC' : 'AAC');
    return StreamQualityInfo(
      codec: codec,
      bitrateKbps: kbps,
      bitDepth: 16,
      sampleRateHz: sampleRate > 0 ? sampleRate : 48000,
      isLossless: codec == 'FLAC',
    );
  }

  bool get isExpired =>
      DateTime.now().millisecondsSinceEpoch + (10 * 60 * 1000) >= expiresAtMs;
}

typedef YouTubeStream = ResolvedYouTubeStream;

/// Playable H.264 MP4 video stream for full-screen muted background canvas on Now Playing.
class ResolvedYouTubeVideoStream {
  const ResolvedYouTubeVideoStream({
    required this.videoId,
    required this.url,
    required this.headers,
    required this.expiresAtMs,
  });

  final String videoId;
  final String url;
  final Map<String, String> headers;
  final int expiresAtMs;

  bool get isExpired =>
      DateTime.now().millisecondsSinceEpoch + (10 * 60 * 1000) >= expiresAtMs;
}

/// Real YouTube Music playlist card returned from InnerTube `FEmusic_charts` / `FEmusic_explore` / search.
class YouTubePlaylistPreview {
  const YouTubePlaylistPreview({
    required this.browseId,
    required this.title,
    required this.subtitle,
    required this.coverUrl,
  });

  final String browseId;
  final String title;
  final String subtitle;
  final String coverUrl;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'youtubePlaylistId': browseId,
        'title': title,
        'description': subtitle,
        'coverUrl': coverUrl,
      };

  factory YouTubePlaylistPreview.fromJson(Map<String, dynamic> json) {
    return YouTubePlaylistPreview(
      browseId: (json['youtubePlaylistId'] ?? json['browseId'] ?? '').toString(),
      title: (json['title'] ?? 'YouTube Playlist').toString(),
      subtitle: (json['description'] ?? json['subtitle'] ?? 'YouTube Music').toString(),
      coverUrl: (json['coverUrl'] ?? '').toString(),
    );
  }
}

/// Real YouTube Channel / YouTuber artist model extracted from YouTube API.
class YouTubeChannelInfo {
  const YouTubeChannelInfo({
    required this.channelId,
    required this.name,
    required this.avatarUrl,
    this.bannerUrl = '',
    this.subscriberLabel = 'YouTube Channel',
    this.tracks = const <MusicTrack>[],
  });

  final String channelId;
  final String name;
  final String avatarUrl;
  final String bannerUrl;
  final String subscriberLabel;
  final List<MusicTrack> tracks;

  String get effectiveBanner => bannerUrl.isNotEmpty ? bannerUrl : avatarUrl;
}

/// Mood or genre discovery pill returned by `fetchMoodsAndGenres()`.
class MoodOrGenreItem {
  const MoodOrGenreItem({
    required this.id,
    required this.title,
    required this.params,
    required this.category,
    this.accentHex = '#C8E05B',
  });

  final String id;
  final String title;
  final String params;
  final String category;
  final String accentHex;
}

/// Ported from Qt (`YouTubeMusic.kt`).
/// Handles anonymous InnerTube search, trending/moods discovery, visitorData token learning,
/// and cascading multi-client stream resolution (`VISIONOS` -> `ANDROID_VR` -> `ANDROID` ->
/// `TVHTML5_SIMPLY_EMBEDDED` -> `IOS` -> `MWEB` -> `WEB`) with automatic offline/rate-limit
/// fallback to `MusicTrack.demoTracks` royalty-free HTTPS audio streams.
class YouTubeMusicService {
  YouTubeMusicService({Dio? dio})
      : _dio = dio ??
            Dio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 8),
                receiveTimeout: const Duration(seconds: 12),
                sendTimeout: const Duration(seconds: 8),
                validateStatus: (status) => status != null && status < 500,
              ),
            );

  final Dio _dio;

  static const String _musicApiKey = 'AIzaSyBxBKQJuo74WabUNbeoX_ITdp9ddrUcVzg';
  static const String _musicClientVersion = '1.20250101.01.00';
  static const String _songsFilter = 'EgWKAQIIAWoKEAoQAxAEEAkQBQ==';
  static const String _videosFilter = 'EgWKAQIQAWoKEAoQAxAEEAkQBQ==';
  static const String _browserAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36';
  static const int _defaultLifetimeMs = 5 * 60 * 60 * 1000;
  static const int _minBlockMs = 15000;
  static const int _maxBlockMs = 120000;

  static const List<String> _royaltyFreeFallbackStreams = <String>[
    'https://www.soundhelix.com/examples/mp3/SoundHelix-Song-1.mp3',
    'https://www.soundhelix.com/examples/mp3/SoundHelix-Song-2.mp3',
    'https://www.soundhelix.com/examples/mp3/SoundHelix-Song-3.mp3',
    'https://www.soundhelix.com/examples/mp3/SoundHelix-Song-4.mp3',
    'https://www.soundhelix.com/examples/mp3/SoundHelix-Song-6.mp3',
    'https://www.soundhelix.com/examples/mp3/SoundHelix-Song-8.mp3',
  ];

  static const String _dailyTopMusicVideosIndiaPlaylistId =
      'VLPL4fGSI1pDJn5oibdgJt8Hy0-dr2B7kSs2';
  static const String _top100MusicVideosIndiaPlaylistId =
      'VLPL4fGSI1pDJn40WjZ6utkIuj2rNg-7iGsq';

  String? _visitorData;
  String _dataApiV3Key = kYouTubeDataApiV3Key;
  int _blockedUntilEpochMs = 0;
  int _blockLengthMs = _minBlockMs;
  List<MusicTrack>? _cachedIndiaDailyVideos;
  int _indiaDailyFetchedAtMs = 0;
  final Map<String, ResolvedYouTubeStream> _streamCache =
      <String, ResolvedYouTubeStream>{};
  final Map<String, ResolvedYouTubeVideoStream> _videoStreamCache =
      <String, ResolvedYouTubeVideoStream>{};
  int? _cachedSignatureTimestamp;

  /// Current anonymous InnerTube `visitorData` token learned from `responseContext`.
  String? get visitorData => _visitorData;

  /// Active YouTube Data API v3 key (used for search & music charts when configured).
  String get dataApiV3Key => _dataApiV3Key;

  /// Updates the YouTube Data API v3 key at runtime.
  void setDataApiV3Key(String key) {
    _dataApiV3Key = key.trim();
  }

  /// Extracts a bare 11-character YouTube video ID from `ytm:track:xxx` or URL.
  static String extractVideoId(String trackOrVideoId) {
    final trimmed = trackOrVideoId.trim();
    if (trimmed.startsWith(kYtmTrackPrefix)) {
      return trimmed.substring(kYtmTrackPrefix.length);
    }
    final uri = Uri.tryParse(trimmed);
    if (uri != null && uri.host.contains('youtu')) {
      final v = uri.queryParameters['v'];
      if (v != null && v.isNotEmpty) return v;
      if (uri.pathSegments.isNotEmpty) return uri.pathSegments.last;
    }
    return trimmed;
  }

  /// Learns `visitorData` from InnerTube `responseContext` to keep `/player` requests unblocked.
  void _learnVisitor(Map<String, dynamic> response) {
    final ctx = response['responseContext'];
    if (ctx is Map<String, dynamic>) {
      final rawToken = ctx['visitorData']?.toString() ?? '';
      if (rawToken.isNotEmpty) {
        final decoded = Uri.decodeComponent(rawToken);
        if (decoded.isNotEmpty && decoded != _visitorData) {
          _visitorData = decoded;
        }
      }
    }
  }

  /// Fetches live YouTube search autocomplete suggestions for [query].
  Future<List<String>> fetchSearchSuggestions(String query) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const <String>[];

    try {
      final res = await _dio.get<dynamic>(
        'https://suggestqueries-clients6.youtube.com/complete/search',
        queryParameters: <String, dynamic>{
          'client': 'youtube',
          'ds': 'yt',
          'q': trimmed,
        },
        options: Options(
          headers: <String, String>{'User-Agent': _browserAgent},
          responseType: ResponseType.plain,
        ),
      );
      final raw = res.data?.toString() ?? '';
      // Response is JSONP: window.google.ac.h(["query",[["suggestion1",0,...],...]])
      final start = raw.indexOf('(');
      final end = raw.lastIndexOf(')');
      if (start >= 0 && end > start) {
        final jsonStr = raw.substring(start + 1, end);
        final decoded = jsonDecode(jsonStr);
        if (decoded is List && decoded.length > 1 && decoded[1] is List) {
          final suggestions = <String>[];
          for (final item in decoded[1] as List<dynamic>) {
            if (item is List && item.isNotEmpty) {
              final text = item[0]?.toString().trim() ?? '';
              if (text.isNotEmpty) suggestions.add(text);
            }
          }
          if (suggestions.isNotEmpty) {
            return suggestions.take(6).toList();
          }
        }
      }
    } catch (_) {
      // Ignore network errors and return empty suggestions
    }
    return const <String>[];
  }

  /// Searches YouTube Music's anonymous `WEB_REMIX` catalogue (`songs` + official `videos`),
  /// merging results and falling back to filtered `MusicTrack.demoTracks` if offline or blocked.
  Future<List<MusicTrack>> search(
    String query, {
    int limit = 25,
  }) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) {
      return List<MusicTrack>.from(MusicTrack.demoTracks.take(limit));
    }

    final localDemoMatches = _filterDemoTracks(trimmed);

    // 1. Use official YouTube Data API v3 if an API key is configured
    if (_dataApiV3Key.isNotEmpty) {
      try {
        final v3Tracks = await _searchDataApiV3(trimmed, limit: limit);
        if (v3Tracks.isNotEmpty) {
          final combined = <MusicTrack>[
            ...v3Tracks,
            ...localDemoMatches.where(
              (local) => !v3Tracks.any(
                (remote) =>
                    _matchingKey(local.title) == _matchingKey(remote.title),
              ),
            ),
          ];
          return combined.take(limit).toList();
        }
      } catch (_) {
        // Fall through to InnerTube cascade
      }
    }

    try {
      final songsFuture = _musicRequest(
        'search',
        <String, dynamic>{
          'query': trimmed,
          'params': _songsFilter,
        },
      );
      final videosFuture = _musicRequest(
        'search',
        <String, dynamic>{
          'query': trimmed,
          'params': _videosFilter,
        },
      ).catchError((_) => <String, dynamic>{});

      final results = await Future.wait<Map<String, dynamic>>(
        <Future<Map<String, dynamic>>>[songsFuture, videosFuture],
      );

      var songTracks = _parseTrackRows(results[0]);
      final videoTracks = _parseTrackRows(results[1]);
      var merged = _mergeVideoUploads(songTracks, videoTracks);

      // Fallback to unfiltered InnerTube search if filtered song/video shelves returned empty
      if (merged.isEmpty) {
        final unfiltered = await _musicRequest(
          'search',
          <String, dynamic>{'query': trimmed},
        ).catchError((_) => <String, dynamic>{});
        songTracks = _parseTrackRows(unfiltered);
        merged = _mergeVideoUploads(songTracks, const <MusicTrack>[]);
      }

      if (merged.isNotEmpty) {
        final combined = <MusicTrack>[
          ...merged,
          ...localDemoMatches.where(
            (local) => !merged.any(
              (remote) =>
                  _matchingKey(local.title) == _matchingKey(remote.title),
            ),
          ),
        ];
        return combined.take(limit).toList();
      }
    } catch (_) {
      // Fall through to local matches if offline or blocked
    }

    return localDemoMatches.take(limit).toList();
  }

  /// Fetches trending & category tracks from YouTube Music `FEmusic_charts` / `FEmusic_explore`
  /// or search, with instant fallback to `MusicTrack.demoTracks`.
  Future<List<MusicTrack>> fetchTrending({
    String category = 'All',
    int limit = 20,
  }) async {
    if (_dataApiV3Key.isNotEmpty) {
      try {
        final v3Trending = await _fetchTrendingDataApiV3(
          category: category,
          limit: limit,
        );
        if (v3Trending.isNotEmpty) {
          return v3Trending.take(limit).toList();
        }
      } catch (_) {
        // Fall through to InnerTube browse/search
      }
    }

    try {
      final normalizedCat = category.trim().toLowerCase();
      List<MusicTrack> parsed = const <MusicTrack>[];

      if (normalizedCat == 'all' || normalizedCat == 'trending') {
        parsed = await fetchDailyTopMusicVideosIndia(limit: limit);

        if (parsed.isEmpty) {
          final exploreRes = await _musicRequest(
            'browse',
            <String, dynamic>{'browseId': 'FEmusic_explore'},
            gl: 'IN',
          ).catchError((_) => <String, dynamic>{});
          parsed = _parseTrackRows(exploreRes);
        }

        if (parsed.isEmpty) {
          final searchRes = await _musicRequest(
            'search',
            <String, dynamic>{
              'query': 'daily top music videos india hits',
              'params': _songsFilter,
            },
            gl: 'IN',
          ).catchError((_) => <String, dynamic>{});
          parsed = _parseTrackRows(searchRes);
        }
      } else if (normalizedCat == 'new release' ||
          normalizedCat == 'new releases') {
        final newRes = await _musicRequest(
          'browse',
          <String, dynamic>{'browseId': 'FEmusic_new_releases'},
        ).catchError((_) => <String, dynamic>{});
        parsed = _parseTrackRows(newRes);

        if (parsed.isEmpty) {
          final searchRes = await _musicRequest(
            'search',
            <String, dynamic>{
              'query': 'new music releases hits songs',
              'params': _songsFilter,
            },
          ).catchError((_) => <String, dynamic>{});
          parsed = _parseTrackRows(searchRes);
        }
      } else {
        final catRes = await _musicRequest(
          'search',
          <String, dynamic>{
            'query': '$category chill electronic ambient hits',
            'params': _songsFilter,
          },
        );
        parsed = _parseTrackRows(catRes);
      }

      if (parsed.isNotEmpty) {
        return parsed.take(limit).toList();
      }
    } catch (_) {
      // Fallback to demo tracks below
    }

    final demos = List<MusicTrack>.from(MusicTrack.demoTracks);
    if (category.isNotEmpty &&
        category.toLowerCase() != 'all' &&
        category.toLowerCase() != 'trending') {
      final filtered = demos
          .where(
            (t) =>
                t.genre.toLowerCase().contains(category.toLowerCase()) ||
                t.title.toLowerCase().contains(category.toLowerCase()),
          )
          .toList();
      if (filtered.isNotEmpty) return filtered.take(limit).toList();
    }
    return demos.take(limit).toList();
  }

  /// Fetches Moods & Genres from YouTube Music (`FEmusic_moods_and_genres`)
  /// with curated glass mood pills matching `SPEC.md` (`Synthwave`, `Lo-fi`, `Ambient`, `Drill`, `Neo-soul`, etc.).
  Future<List<MoodOrGenreItem>> fetchMoodsAndGenres() async {
    const curatedDefaults = <MoodOrGenreItem>[
      MoodOrGenreItem(
        id: 'ambient',
        title: 'Ambient',
        params: 'ggMPOg1uX21vb2RfYW1iaWVudA%3D%3D',
        category: 'Moods',
        accentHex: '#D5A8F8',
      ),
      MoodOrGenreItem(
        id: 'synthwave',
        title: 'Synthwave',
        params: 'ggMPOg1uX3N5bnRod2F2ZQ%3D%3D',
        category: 'Genres',
        accentHex: '#C8E05B',
      ),
      MoodOrGenreItem(
        id: 'lofi',
        title: 'Lo-fi',
        params: 'ggMPOg1uX21vb2RfbG9maQ%3D%3D',
        category: 'Moods',
        accentHex: '#8FE3BC',
      ),
      MoodOrGenreItem(
        id: 'neosoul',
        title: 'Neo-soul',
        params: 'ggMPOg1uX25lb19zb3Vs',
        category: 'Genres',
        accentHex: '#B8B5FF',
      ),
      MoodOrGenreItem(
        id: 'drill',
        title: 'Drill',
        params: 'ggMPOg1uX2RyaWxs',
        category: 'Genres',
        accentHex: '#FF4F79',
      ),
      MoodOrGenreItem(
        id: 'easylistening',
        title: 'Easy Listening',
        params: 'ggMPOg1uX2Vhc3lfbGlzdGVuaW5n',
        category: 'Moods',
        accentHex: '#D5A8F8',
      ),
      MoodOrGenreItem(
        id: 'originalpiano',
        title: 'Original Piano',
        params: 'ggMPOg1uX3BpYW5v',
        category: 'Moods',
        accentHex: '#8FE3BC',
      ),
      MoodOrGenreItem(
        id: 'electronic',
        title: 'Electronic',
        params: 'ggMPOg1uX2VsZWN0cm9uaWM%3D',
        category: 'Genres',
        accentHex: '#C8E05B',
      ),
    ];

    try {
      final response = await _musicRequest(
        'browse',
        <String, dynamic>{'browseId': 'FEmusic_moods_and_genres'},
      );
      final items = <MoodOrGenreItem>[];
      _walkJson(response, (node) {
        final navButton = node['musicNavigationButtonRenderer'];
        if (navButton is Map<String, dynamic>) {
          final runs = navButton['buttonText']?['runs'];
          final title = (runs is List && runs.isNotEmpty)
              ? runs.first['text']?.toString() ?? ''
              : '';
          final clickCmd = navButton['clickCommand']?['browseEndpoint'];
          final params = clickCmd?['params']?.toString() ?? '';
          final browseId = clickCmd?['browseId']?.toString() ?? '';
          if (title.isNotEmpty && (params.isNotEmpty || browseId.isNotEmpty)) {
            items.add(
              MoodOrGenreItem(
                id: title.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '_'),
                title: title,
                params: params.isNotEmpty ? params : browseId,
                category: 'Explore',
              ),
            );
          }
        }
      });
      if (items.isNotEmpty) {
        return <MoodOrGenreItem>[
          ...curatedDefaults,
          ...items.where(
            (item) => !curatedDefaults.any(
              (c) => c.title.toLowerCase() == item.title.toLowerCase(),
            ),
          ),
        ].take(16).toList();
      }
    } catch (_) {
      // Return curated default moods & genres
    }
    return curatedDefaults;
  }

  /// Returns a valid non-expired cached stream immediately without any network call.
  ResolvedYouTubeStream? peekCachedStream(
    String videoIdOrTrackId, {
    int? maxBitrateBps,
  }) {
    final videoId = extractVideoId(videoIdOrTrackId);
    final cacheKey =
        maxBitrateBps == null ? videoId : '$videoId|$maxBitrateBps';
    final cached = _streamCache[cacheKey];
    if (cached != null && !cached.isExpired && !cached.isFallbackStream) {
      return cached;
    }
    return null;
  }

  /// Resolves a playable audio stream for [videoIdOrTrackId] by cascading across
  /// `YouTubeClient.values` (`VISIONOS` -> `ANDROID_VR` -> `ANDROID` ->
  /// `TVHTML5_SIMPLY_EMBEDDED` -> `IOS` -> `MWEB` -> `WEB`).
  ///
  /// If offline, rate-limited, or playing a built-in demo track ID, automatically
  /// falls back to the track's HTTPS stream URL or a working royalty-free stream
  /// when [allowFallbackStream] is `true`.
  Future<ResolvedYouTubeStream> resolveStream(
    String videoIdOrTrackId, {
    int? maxBitrateBps,
    Set<String> excludedClients = const <String>{},
    bool allowFallbackStream = true,
  }) async {
    final videoId = extractVideoId(videoIdOrTrackId);
    final cacheKey =
        maxBitrateBps == null ? videoId : '$videoId|$maxBitrateBps';

    if (excludedClients.isEmpty) {
      final cached = _streamCache[cacheKey];
      if (cached != null && !cached.isExpired) {
        return cached;
      }
    }

    // If this matches a demo track with a direct HTTPS stream URL, keep it ready
    final matchingDemo = _findMatchingDemoTrack(videoIdOrTrackId);
    final isValidYoutubeId = _youtubeVideoIdPattern.hasMatch(videoId);

    final clients = YouTubeClient.values
        .where((c) => !excludedClients.contains(c.clientName))
        .toList();

    if (isValidYoutubeId && clients.isNotEmpty && !_isCurrentlyRateLimited()) {
      final initialVisitor = _visitorData;
      try {
        final resolved = await _tryCascadeClients(
          videoId: videoId,
          clients: clients,
          maxBitrateBps: maxBitrateBps,
        );
        if (resolved != null) {
          _streamCache[cacheKey] = resolved;
          return resolved;
        }
      } catch (_) {
        // Retry once with a freshly minted visitorData token as Qt does
        final freshVisitor = (_visitorData != null && _visitorData != initialVisitor)
            ? _visitorData
            : await _mintVisitorData();
        if (freshVisitor != null && freshVisitor != initialVisitor) {
          _visitorData = freshVisitor;
          try {
            final retried = await _tryCascadeClients(
              videoId: videoId,
              clients: clients,
              maxBitrateBps: maxBitrateBps,
            );
            if (retried != null) {
              _streamCache[cacheKey] = retried;
              return retried;
            }
          } catch (_) {
            // Fall through to demo stream fallback
          }
        }
      }
    }

    if (!allowFallbackStream) {
      throw StateError('No real YouTube audio stream available for $videoId');
    }

    // Automatic fallback to demoTrack streamUrl or deterministic royalty-free HTTPS stream
    final fallbackUrl = (matchingDemo != null &&
            matchingDemo.streamUrl.startsWith('http'))
        ? matchingDemo.streamUrl
        : _royaltyFreeFallbackStreams[
            videoId.hashCode.abs() % _royaltyFreeFallbackStreams.length];

    final fallbackStream = ResolvedYouTubeStream(
      videoId: videoId,
      url: fallbackUrl,
      userAgent: YouTubeClient.visionOs.userAgent,
      clientName: 'VISIONOS_FALLBACK',
      contentLength: -1,
      mimeType: 'audio/mpeg',
      bitrate: 320000,
      sampleRate: 44100,
      expiresAtMs:
          DateTime.now().millisecondsSinceEpoch + _defaultLifetimeMs,
      isFallbackStream: true,
    );
    _streamCache[cacheKey] = fallbackStream;
    return fallbackStream;
  }

  /// Convenience helper to resolve a `MusicTrack` directly to a playable stream + headers.
  Future<ResolvedYouTubeStream> resolveTrackStream(
    MusicTrack track, {
    int? maxBitrateBps,
  }) {
    return resolveStream(
      track.id,
      maxBitrateBps: maxBitrateBps,
    );
  }

  void clearStreamCache([String? videoId]) {
    if (videoId == null) {
      _streamCache.clear();
    } else {
      final clean = extractVideoId(videoId);
      _streamCache.removeWhere(
        (key, _) => key == clean || key.startsWith('$clean|'),
      );
    }
  }

  /// Renews the anonymous visitorData token after a CDN 403 refusal.
  Future<void> renewIdentity() async {
    _visitorData = null;
    final token = await _mintVisitorData();
    if (token != null && token.isNotEmpty) {
      _visitorData = token;
    }
  }

  Future<ResolvedYouTubeStream?> _tryCascadeClients({
    required String videoId,
    required List<YouTubeClient> clients,
    int? maxBitrateBps,
  }) async {
    for (final client in clients) {
      int? sigTimestamp;
      if (client.sendsSignatureTimestamp) {
        sigTimestamp = _cachedSignatureTimestamp;
      }

      try {
        final response = await _playerRequest(
          videoId: videoId,
          client: client,
          signatureTimestamp: sigTimestamp,
        );
        _learnVisitor(response);

        final playability = response['playabilityStatus'];
        final status = (playability is Map<String, dynamic>)
            ? (playability['status']?.toString() ?? '')
            : '';
        if (status != 'OK') continue;

        final formats = _parseAudioFormats(response)
            .where((f) => f.url != null && f.url!.isNotEmpty)
            .toList();
        if (formats.isEmpty) continue;

        final ordered = _preferredFormatOrder(formats, maxBitrateBps);
        final best = ordered.first;
        final streamUrl = best.url!;
        final expireParam = Uri.tryParse(streamUrl)?.queryParameters['expire'];
        final expiresAtMs = (expireParam != null &&
                int.tryParse(expireParam) != null)
            ? int.parse(expireParam) * 1000
            : (DateTime.now().millisecondsSinceEpoch + _defaultLifetimeMs);

        return ResolvedYouTubeStream(
          videoId: videoId,
          url: streamUrl,
          userAgent: client.userAgent,
          clientName: client.clientName,
          contentLength: best.contentLength,
          mimeType: best.mimeType,
          bitrate: best.bitrate,
          sampleRate: best.sampleRate,
          expiresAtMs: expiresAtMs,
        );
      } catch (_) {
        continue;
      }
    }
    return null;
  }

  Future<Map<String, dynamic>> _playerRequest({
    required String videoId,
    required YouTubeClient client,
    int? signatureTimestamp,
  }) async {
    final response = await _dio.post<dynamic>(
      client.playerUrl,
      data: client.playerBodyMap(
        videoId: videoId,
        signatureTimestamp: signatureTimestamp,
        visitorData: _visitorData,
      ),
      options: Options(
        headers: client.requestHeaders(visitorData: _visitorData),
        responseType: ResponseType.json,
      ),
    );

    if (response.statusCode != 200 || response.data == null) {
      throw Exception('InnerTube player HTTP ${response.statusCode}');
    }
    if (response.data is Map<String, dynamic>) {
      return response.data as Map<String, dynamic>;
    }
    if (response.data is String) {
      return jsonDecode(response.data as String) as Map<String, dynamic>;
    }
    throw Exception('Invalid InnerTube player response payload');
  }

  Future<Map<String, dynamic>> _musicRequest(
    String endpoint,
    Map<String, dynamic> body, {
    String gl = 'IN',
  }) async {
    if (_isCurrentlyRateLimited()) {
      throw Exception('YouTube Music rate-limit cooldown active');
    }

    try {
      final result = await _musicRequestOnce(
        endpoint,
        Map<String, dynamic>.from(body),
        gl: gl,
      );
      _blockLengthMs = _minBlockMs;
      return result;
    } on _YouTubeHttpException catch (err) {
      if (err.statusCode != 403 && err.statusCode != 429) rethrow;
      // Clear anonymous identity and retry once
      _visitorData = null;
      try {
        final result = await _musicRequestOnce(
          endpoint,
          Map<String, dynamic>.from(body),
          gl: gl,
        );
        _blockLengthMs = _minBlockMs;
        return result;
      } on _YouTubeHttpException catch (again) {
        if (again.statusCode == 403 || again.statusCode == 429) {
          final now = DateTime.now().millisecondsSinceEpoch;
          if (now >= _blockedUntilEpochMs) {
            _blockedUntilEpochMs = now + _blockLengthMs;
            _blockLengthMs = (_blockLengthMs * 2).clamp(_minBlockMs, _maxBlockMs);
          }
        }
        rethrow;
      }
    }
  }

  Future<Map<String, dynamic>> _musicRequestOnce(
    String endpoint,
    Map<String, dynamic> body, {
    String gl = 'IN',
  }) async {
    if (_visitorData == null || _visitorData!.isEmpty) {
      final minted = await _mintVisitorData();
      if (minted != null && minted.isNotEmpty) {
        _visitorData = minted;
      }
    }

    final clientContext = <String, dynamic>{
      'clientName': 'WEB_REMIX',
      'clientVersion': _musicClientVersion,
      'hl': 'en',
      'gl': gl,
      if (_visitorData != null && _visitorData!.isNotEmpty)
        'visitorData': _visitorData,
    };
    body['context'] = <String, dynamic>{'client': clientContext};

    final headers = <String, String>{
      'Content-Type': 'application/json',
      'Origin': 'https://music.youtube.com',
      'Referer': 'https://music.youtube.com/',
      'User-Agent': _browserAgent,
      'X-Goog-Api-Format-Version': '1',
      if (_visitorData != null && _visitorData!.isNotEmpty)
        'X-Goog-Visitor-Id': _visitorData!,
    };

    final url =
        'https://music.youtube.com/youtubei/v1/$endpoint?prettyPrint=false&key=$_musicApiKey';

    final response = await _dio.post<dynamic>(
      url,
      data: body,
      options: Options(
        headers: headers,
        responseType: ResponseType.json,
      ),
    );

    final statusCode = response.statusCode ?? 0;
    if (statusCode < 200 || statusCode >= 300 || response.data == null) {
      throw _YouTubeHttpException(statusCode);
    }

    final Map<String, dynamic> jsonMap;
    if (response.data is Map<String, dynamic>) {
      jsonMap = response.data as Map<String, dynamic>;
    } else if (response.data is String) {
      jsonMap = jsonDecode(response.data as String) as Map<String, dynamic>;
    } else {
      throw const _YouTubeHttpException(500);
    }

    _learnVisitor(jsonMap);
    return jsonMap;
  }

  Future<String?> _mintVisitorData() async {
    try {
      final body = <String, dynamic>{
        'context': <String, dynamic>{
          'client': <String, dynamic>{
            'clientName': 'WEB',
            'clientVersion': YouTubeClient.web.clientVersion,
            'hl': 'en',
            'gl': 'US',
          },
        },
      };
      final response = await _dio.post<dynamic>(
        'https://www.youtube.com/youtubei/v1/visitor_id?prettyPrint=false',
        data: body,
        options: Options(
          headers: <String, String>{
            'Content-Type': 'application/json',
            'User-Agent': YouTubeClient.web.userAgent,
          },
        ),
      );
      final data = response.data;
      if (data is Map<String, dynamic>) {
        final raw = data['responseContext']?['visitorData']?.toString();
        if (raw != null && raw.isNotEmpty) {
          return Uri.decodeComponent(raw);
        }
      }
    } catch (_) {
      return null;
    }
    return null;
  }

  bool _isCurrentlyRateLimited() =>
      DateTime.now().millisecondsSinceEpoch < _blockedUntilEpochMs;

  static List<YouTubeAudioFormat> _parseAudioFormats(
    Map<String, dynamic> response,
  ) {
    final streamingData = response['streamingData'];
    if (streamingData is! Map<String, dynamic>) return const <YouTubeAudioFormat>[];

    final rawList = <dynamic>[
      if (streamingData['adaptiveFormats'] is List)
        ...(streamingData['adaptiveFormats'] as List<dynamic>),
      if (streamingData['formats'] is List)
        ...(streamingData['formats'] as List<dynamic>),
    ];

    final formats = <YouTubeAudioFormat>[];
    for (final item in rawList) {
      if (item is! Map<String, dynamic>) continue;
      final mimeType = item['mimeType']?.toString() ?? '';
      if (!mimeType.startsWith('audio/')) continue;

      final url = item['url']?.toString();
      final cipher = (item['signatureCipher'] ?? item['cipher'])?.toString();
      final itag = (item['itag'] is num)
          ? (item['itag'] as num).toInt()
          : (int.tryParse(item['itag']?.toString() ?? '0') ?? 0);
      final bitrate = (item['bitrate'] is num)
          ? (item['bitrate'] as num).toInt()
          : (int.tryParse(item['bitrate']?.toString() ?? '0') ?? 128000);
      final contentLength =
          int.tryParse(item['contentLength']?.toString() ?? '-1') ?? -1;
      final sampleRate =
          int.tryParse(item['audioSampleRate']?.toString() ?? '48000') ?? 48000;

      formats.add(
        YouTubeAudioFormat(
          itag: itag,
          url: (url != null && url.isNotEmpty) ? url : null,
          signatureCipher: (cipher != null && cipher.isNotEmpty) ? cipher : null,
          mimeType: mimeType,
          bitrate: bitrate,
          contentLength: contentLength,
          sampleRate: sampleRate,
        ),
      );
    }
    return formats;
  }

  static final RegExp _youtubeVideoIdPattern = RegExp(r'^[a-zA-Z0-9_-]{11}$');

  static List<YouTubeAudioFormat> _preferredFormatOrder(
    List<YouTubeAudioFormat> formats,
    int? ceilingBps,
  ) {
    int codecPriority(YouTubeAudioFormat f) {
      final lower = f.mimeType.toLowerCase();
      // Prefer AAC-LC (mp4a.40.2) / MP4 audio first for universal Android hardware MediaCodec compatibility
      if (lower.contains('mp4a.40.2')) return 3;
      if (lower.contains('mp4a')) return 2;
      if (lower.contains('opus')) return 1;
      return 0;
    }

    final sorted = List<YouTubeAudioFormat>.from(formats)
      ..sort((a, b) {
        final aHasLength = a.contentLength > 0 ? 1 : 0;
        final bHasLength = b.contentLength > 0 ? 1 : 0;
        if (aHasLength != bHasLength) return bHasLength.compareTo(aHasLength);
        final aCodec = codecPriority(a);
        final bCodec = codecPriority(b);
        if (aCodec != bCodec) return bCodec.compareTo(aCodec);
        return b.bitrate.compareTo(a.bitrate);
      });

    if (ceilingBps == null) return sorted;
    final fits =
        sorted.where((f) => f.bitrate > 0 && f.bitrate <= ceilingBps).toList();
    final over = sorted
        .where((f) => f.bitrate <= 0 || f.bitrate > ceilingBps)
        .toList()
      ..sort((a, b) => a.bitrate.compareTo(b.bitrate));
    return <YouTubeAudioFormat>[...fits, ...over];
  }

  static final RegExp _durationPattern = RegExp(r'^\d{1,2}(:\d{2}){1,2}$');
  static final RegExp _countTextPattern =
      RegExp(r'^[\d.,]+[KMB]?\s+(?:plays|views)$', caseSensitive: false);
  static const Set<String> _typeLabels = <String>{
    'Song',
    'Video',
    'Episode',
    'Single',
  };

  List<MusicTrack> _parseTrackRows(Map<String, dynamic> response) {
    final rows = <MusicTrack>[];
    final seenIds = <String>{};

    _walkJson(response, (node) {
      final renderer = node['musicResponsiveListItemRenderer'];
      if (renderer is Map<String, dynamic>) {
        final track = _parseTrackRow(renderer, rows.length);
        if (track != null && seenIds.add(track.id)) {
          rows.add(track);
        }
      }
    });
    return rows;
  }

  MusicTrack? _parseTrackRow(Map<String, dynamic> renderer, int index) {
    final flexColumns = renderer['flexColumns'];
    if (flexColumns is! List || flexColumns.isEmpty) return null;

    final firstRuns = _runsOf(flexColumns[0]);
    if (firstRuns == null || firstRuns.isEmpty) return null;
    final firstRun = firstRuns.first;
    if (firstRun is! Map<String, dynamic>) return null;

    final title = firstRun['text']?.toString().trim() ?? '';
    if (title.isEmpty) return null;

    final watchVideoId =
        firstRun['navigationEndpoint']?['watchEndpoint']?['videoId']?.toString();
    final itemVideoId = renderer['playlistItemData']?['videoId']?.toString();
    final videoId = (watchVideoId != null && watchVideoId.isNotEmpty)
        ? watchVideoId
        : ((itemVideoId != null && itemVideoId.isNotEmpty) ? itemVideoId : null);
    if (videoId == null) return null;

    final groups = <List<Map<String, dynamic>>>[];
    for (var col = 1; col < flexColumns.length; col++) {
      final runs = _runsOf(flexColumns[col]);
      if (runs == null) continue;
      var current = <Map<String, dynamic>>[];
      for (final r in runs) {
        if (r is! Map<String, dynamic>) continue;
        if (r['text']?.toString() == ' • ') {
          if (current.isNotEmpty) groups.add(current);
          current = <Map<String, dynamic>>[];
        } else {
          current.add(r);
        }
      }
      if (current.isNotEmpty) groups.add(current);
    }

    final texts = groups
        .map((g) => g.map((r) => r['text']?.toString() ?? '').join().trim())
        .toList();

    String? durationText;
    for (final t in texts.reversed) {
      if (_durationPattern.hasMatch(t)) {
        durationText = t;
        break;
      }
    }
    if (durationText == null) {
      final fixedCols = renderer['fixedColumns'];
      if (fixedCols is List && fixedCols.isNotEmpty) {
        final fixedRuns = fixedCols.first['musicResponsiveListItemFixedColumnRenderer']
            ?['text']?['runs'];
        if (fixedRuns is List && fixedRuns.isNotEmpty) {
          final candidate = fixedRuns.first['text']?.toString() ?? '';
          if (_durationPattern.hasMatch(candidate)) {
            durationText = candidate;
          }
        }
      }
    }

    var albumIndex = -1;
    for (var i = 0; i < groups.length; i++) {
      final isAlbum = groups[i].any((run) => _pageType(run) == 'MUSIC_PAGE_TYPE_ALBUM');
      if (isAlbum) {
        albumIndex = i;
        break;
      }
    }

    String artist = '';
    String channelId = '';
    for (var i = 0; i < texts.length; i++) {
      final text = texts[i];
      if (text.isEmpty ||
          _durationPattern.hasMatch(text) ||
          i == albumIndex ||
          (i == 0 && _typeLabels.contains(text)) ||
          _countTextPattern.hasMatch(text)) {
        continue;
      }
      artist = text;
      for (final run in groups[i]) {
        final browseId = run['navigationEndpoint']?['browseEndpoint']
                ?['browseId']
            ?.toString();
        if (browseId != null && browseId.startsWith('UC')) {
          channelId = browseId;
          break;
        }
      }
      break;
    }
    if (artist.isEmpty) artist = 'YouTube Channel';

    final thumbnails = renderer['thumbnail']?['musicThumbnailRenderer']
        ?['thumbnail']?['thumbnails'];
    String? rawThumbUrl;
    if (thumbnails is List && thumbnails.isNotEmpty) {
      final last = thumbnails.last;
      if (last is Map<String, dynamic>) {
        rawThumbUrl = last['url']?.toString();
      }
    }

    final coverUrl = _largestYouTubeImage(rawThumbUrl, videoId);
    final durationMs = durationText != null ? _parseDurationMs(durationText) : 210000;

    return MusicTrack(
      id: '$kYtmTrackPrefix$videoId',
      title: title,
      artist: artist,
      channelId: channelId,
      channelTitle: artist,
      album: albumIndex >= 0 ? texts[albumIndex] : artist,
      duration: Duration(milliseconds: durationMs > 0 ? durationMs : 210000),
      coverUrl: coverUrl,
      streamUrl: '$kYtmTrackPrefix$videoId',
      source: TrackSource.youtube,
      genre: 'YouTube',
      qualityInfo: const StreamQualityInfo(
        codec: 'OPUS',
        bitrateKbps: 160,
        bitDepth: 16,
        sampleRateHz: 48000,
        isLossless: false,
      ),
    );
  }

  static List<dynamic>? _runsOf(dynamic column) {
    if (column is! Map<String, dynamic>) return null;
    final runs = column['musicResponsiveListItemFlexColumnRenderer']?['text']
        ?['runs'];
    return runs is List ? runs : null;
  }

  static String? _pageType(Map<String, dynamic> run) {
    return run['navigationEndpoint']?['browseEndpoint']
            ?['browseEndpointContextSupportedConfigs']
            ?['browseEndpointContextMusicConfig']?['pageType']
        ?.toString();
  }

  static int _parseDurationMs(String text) {
    final parts = text.split(':');
    var totalSeconds = 0;
    for (final part in parts) {
      totalSeconds = totalSeconds * 60 + (int.tryParse(part) ?? 0);
    }
    return totalSeconds * 1000;
  }

  static String _largestYouTubeImage(String? url, String videoId) {
    if (url == null || url.isEmpty) {
      return 'https://i.ytimg.com/vi/$videoId/hqdefault.jpg';
    }
    if (url.contains('googleusercontent.com') || url.contains('ggpht.com')) {
      return url.replaceAll(RegExp(r'=w\d+-h\d+.*$'), '=w544-h544-l90-rj');
    }
    return url;
  }

  static void _walkJson(
    dynamic node,
    void Function(Map<String, dynamic> map) visit,
  ) {
    if (node is Map<String, dynamic>) {
      visit(node);
      for (final value in node.values) {
        _walkJson(value, visit);
      }
    } else if (node is List) {
      for (final item in node) {
        _walkJson(item, visit);
      }
    }
  }

  static List<MusicTrack> _mergeVideoUploads(
    List<MusicTrack> songs,
    List<MusicTrack> videos,
  ) {
    if (videos.isEmpty) return songs;
    final artists = songs.map((s) => _matchingKey(s.artist)).toSet();
    final ids = songs.map((s) => s.id).toSet();
    final keys = songs
        .map((s) => '${_matchingKey(s.title)}|${_matchingKey(s.artist)}')
        .toSet();

    final kept = <int, MusicTrack>{};
    for (var rank = 0; rank < videos.length; rank++) {
      final video = videos[rank];
      final known =
          songs.isEmpty || artists.contains(_matchingKey(video.artist));
      final key = '${_matchingKey(video.title)}|${_matchingKey(video.artist)}';
      if (known && !ids.contains(video.id) && keys.add(key)) {
        kept[rank] = video;
      }
    }
    if (kept.isEmpty) return songs;

    final merged = <MusicTrack>[];
    final maxLen = songs.length > videos.length ? songs.length : videos.length;
    for (var rank = 0; rank < maxLen; rank++) {
      if (rank < songs.length) merged.add(songs[rank]);
      final k = kept[rank];
      if (k != null) merged.add(k);
    }
    return merged;
  }

  static String _matchingKey(String input) {
    return input
        .toLowerCase()
        .replaceAll(RegExp(r'[(\[][^)\]]*[)\]]'), ' ')
        .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
        .trim();
  }

  static List<MusicTrack> _filterDemoTracks(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return List<MusicTrack>.from(MusicTrack.demoTracks);
    return MusicTrack.demoTracks.where((track) {
      return track.title.toLowerCase().contains(q) ||
          track.artist.toLowerCase().contains(q) ||
          track.album.toLowerCase().contains(q) ||
          track.genre.toLowerCase().contains(q);
    }).toList();
  }

  // YouTube Data API v3 -------------------------------------------------------

  Future<List<MusicTrack>> _searchDataApiV3(
    String query, {
    int limit = 25,
  }) async {
    final res = await _dio.get<dynamic>(
      'https://www.googleapis.com/youtube/v3/search',
      queryParameters: <String, dynamic>{
        'part': 'snippet',
        'type': 'video',
        'videoCategoryId': '10',
        'maxResults': limit.clamp(1, 50),
        'q': query,
        'key': _dataApiV3Key,
      },
    );
    final data = res.data;
    if (data is! Map<String, dynamic>) return const <MusicTrack>[];
    final items = data['items'];
    if (items is! List) return const <MusicTrack>[];

    final videoIds = <String>[];
    final parsed = <MusicTrack>[];

    for (final raw in items) {
      if (raw is! Map<String, dynamic>) continue;
      final idMap = raw['id'];
      final snippet = raw['snippet'];
      final videoId = idMap is Map<String, dynamic>
          ? idMap['videoId']?.toString() ?? ''
          : '';
      if (videoId.isEmpty || snippet is! Map<String, dynamic>) continue;

      videoIds.add(videoId);
      final title = _unescapeHtml(snippet['title']?.toString() ?? 'Unknown');
      final rawChannel = _unescapeHtml(
        snippet['channelTitle']?.toString() ?? 'YouTube Channel',
      );
      final channel = rawChannel.replaceAll(' - Topic', '').trim();
      final channelId = snippet['channelId']?.toString() ?? '';
      final coverUrl = _pickV3Thumbnail(snippet['thumbnails'], videoId);

      parsed.add(
        MusicTrack(
          id: '$kYtmTrackPrefix$videoId',
          title: title,
          artist: channel,
          channelId: channelId,
          channelTitle: rawChannel,
          album: channel,
          duration: const Duration(minutes: 3, seconds: 20),
          coverUrl: coverUrl,
          streamUrl: '$kYtmTrackPrefix$videoId',
          source: TrackSource.youtube,
          genre: 'YouTube',
          qualityInfo: const StreamQualityInfo(
            codec: 'AAC',
            bitrateKbps: 256,
            sampleRateHz: 44100,
          ),
        ),
      );
    }

    if (videoIds.isEmpty) return parsed;
    return _enrichVideoDurationsV3(parsed, videoIds);
  }

  Future<List<MusicTrack>> _fetchTrendingDataApiV3({
    String category = 'All',
    int limit = 20,
  }) async {
    final cat = category.trim().toLowerCase();
    if (cat != 'all' && cat != 'trending' && cat != 'top charts') {
      return _searchDataApiV3('$category music', limit: limit);
    }

    final res = await _dio.get<dynamic>(
      'https://www.googleapis.com/youtube/v3/videos',
      queryParameters: <String, dynamic>{
        'part': 'snippet,contentDetails',
        'chart': 'mostPopular',
        'videoCategoryId': '10',
        'maxResults': limit.clamp(1, 50),
        'key': _dataApiV3Key,
      },
    );
    final data = res.data;
    if (data is! Map<String, dynamic>) return const <MusicTrack>[];
    final items = data['items'];
    if (items is! List) return const <MusicTrack>[];

    final tracks = <MusicTrack>[];
    for (final raw in items) {
      if (raw is! Map<String, dynamic>) continue;
      final videoId = raw['id']?.toString() ?? '';
      final snippet = raw['snippet'];
      if (videoId.isEmpty || snippet is! Map<String, dynamic>) continue;

      final contentDetails = raw['contentDetails'];
      final isoDuration = contentDetails is Map<String, dynamic>
          ? contentDetails['duration']?.toString() ?? ''
          : '';
      final duration = _parseIso8601Duration(isoDuration);

      final rawChannel = _unescapeHtml(
        snippet['channelTitle']?.toString() ?? 'YouTube Channel',
      );
      final cleanChannel = rawChannel.replaceAll(' - Topic', '').trim();
      final channelId = snippet['channelId']?.toString() ?? '';

      tracks.add(
        MusicTrack(
          id: '$kYtmTrackPrefix$videoId',
          title: _unescapeHtml(snippet['title']?.toString() ?? 'Unknown'),
          artist: cleanChannel,
          channelId: channelId,
          channelTitle: rawChannel,
          album: cleanChannel,
          duration: duration ?? const Duration(minutes: 3, seconds: 20),
          coverUrl: _pickV3Thumbnail(snippet['thumbnails'], videoId),
          streamUrl: '$kYtmTrackPrefix$videoId',
          source: TrackSource.youtube,
          genre: 'Trending',
          qualityInfo: const StreamQualityInfo(
            codec: 'AAC',
            bitrateKbps: 256,
            sampleRateHz: 44100,
          ),
        ),
      );
    }
    return tracks;
  }

  Future<List<MusicTrack>> _enrichVideoDurationsV3(
    List<MusicTrack> tracks,
    List<String> videoIds,
  ) async {
    try {
      final res = await _dio.get<dynamic>(
        'https://www.googleapis.com/youtube/v3/videos',
        queryParameters: <String, dynamic>{
          'part': 'contentDetails',
          'id': videoIds.take(50).join(','),
          'key': _dataApiV3Key,
        },
      );
      final data = res.data;
      if (data is! Map<String, dynamic>) return tracks;
      final items = data['items'];
      if (items is! List) return tracks;

      final durations = <String, Duration>{};
      for (final raw in items) {
        if (raw is! Map<String, dynamic>) continue;
        final id = raw['id']?.toString() ?? '';
        final cd = raw['contentDetails'];
        final iso = cd is Map<String, dynamic>
            ? cd['duration']?.toString() ?? ''
            : '';
        final parsed = _parseIso8601Duration(iso);
        if (id.isNotEmpty && parsed != null) {
          durations[id] = parsed;
        }
      }

      return tracks.map((t) {
        final vid = extractVideoId(t.id);
        final dur = durations[vid];
        return dur != null ? t.copyWith(duration: dur) : t;
      }).toList();
    } catch (_) {
      return tracks;
    }
  }

  static String _pickV3Thumbnail(dynamic thumbnails, String videoId) {
    if (thumbnails is Map<String, dynamic>) {
      for (final key in const ['maxres', 'high', 'medium', 'default']) {
        final entry = thumbnails[key];
        if (entry is Map<String, dynamic>) {
          final url = entry['url']?.toString() ?? '';
          if (url.isNotEmpty) return url;
        }
      }
    }
    return 'https://i.ytimg.com/vi/$videoId/hqdefault.jpg';
  }

  static Duration? _parseIso8601Duration(String iso) {
    final match = RegExp(r'PT(?:(\d+)H)?(?:(\d+)M)?(?:(\d+)S)?').firstMatch(iso);
    if (match == null) return null;
    final h = int.tryParse(match.group(1) ?? '0') ?? 0;
    final m = int.tryParse(match.group(2) ?? '0') ?? 0;
    final s = int.tryParse(match.group(3) ?? '0') ?? 0;
    final dur = Duration(hours: h, minutes: m, seconds: s);
    return dur > Duration.zero ? dur : null;
  }

  static String _unescapeHtml(String input) {
    return input
        .replaceAll('&amp;', '&')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>');
  }

  /// Extracts real YouTubers / YouTube Channels from [seedTracks] (or fetches trending first)
  /// and enriches avatars/subscriber counts from the YouTube Data API v3 when available.
  Future<List<YouTubeChannelInfo>> fetchRecommendedChannels({
    List<MusicTrack>? seedTracks,
    int limit = 16,
  }) async {
    final tracks = (seedTracks != null && seedTracks.isNotEmpty)
        ? seedTracks
        : await fetchTrending(category: 'All', limit: 25);

    final grouped = <String, List<MusicTrack>>{};
    final channelIds = <String, String>{};

    for (final t in tracks) {
      if (t.source != TrackSource.youtube) continue;
      final name = t.channelName.trim();
      if (name.isEmpty) continue;
      final key = t.channelId.isNotEmpty ? t.channelId : name.toLowerCase();
      grouped.putIfAbsent(key, () => <MusicTrack>[]).add(t);
      if (t.channelId.isNotEmpty) {
        channelIds[key] = t.channelId;
      }
    }

    final avatarById = <String, String>{};
    final bannerById = <String, String>{};
    final subsById = <String, String>{};

    if (_dataApiV3Key.isNotEmpty && channelIds.isNotEmpty) {
      try {
        final ids = channelIds.values.toSet().take(40).join(',');
        final res = await _dio.get<dynamic>(
          'https://www.googleapis.com/youtube/v3/channels',
          queryParameters: <String, dynamic>{
            'part': 'snippet,statistics,brandingSettings',
            'id': ids,
            'key': _dataApiV3Key,
          },
        );
        final data = res.data;
        if (data is Map<String, dynamic> && data['items'] is List) {
          for (final raw in data['items'] as List<dynamic>) {
            if (raw is! Map<String, dynamic>) continue;
            final cid = raw['id']?.toString() ?? '';
            if (cid.isEmpty) continue;
            final thumbs = raw['snippet']?['thumbnails'];
            if (thumbs is Map<String, dynamic>) {
              final url = (thumbs['high']?['url'] ??
                      thumbs['medium']?['url'] ??
                      thumbs['default']?['url'])
                  ?.toString();
              if (url != null && url.isNotEmpty) {
                avatarById[cid] = url;
              }
            }
            final banner = raw['brandingSettings']?['image']
                    ?['bannerExternalUrl']
                ?.toString();
            if (banner != null && banner.isNotEmpty) {
              bannerById[cid] = '$banner=w1060-fcrop64=1,00005a57ffffa5a8-k-c0xffffffff-no-nd-rj';
            }
            final subsRaw =
                int.tryParse(raw['statistics']?['subscriberCount']?.toString() ?? '');
            if (subsRaw != null && subsRaw > 0) {
              subsById[cid] = '${_formatCompactCount(subsRaw)} subscribers';
            }
          }
        }
      } catch (_) {}
    }

    final channels = <YouTubeChannelInfo>[];
    grouped.forEach((key, chTracks) {
      final first = chTracks.first;
      final cid = first.channelId;
      final cleanName = first.artist.isNotEmpty ? first.artist : first.channelName;
      channels.add(
        YouTubeChannelInfo(
          channelId: cid,
          name: cleanName,
          avatarUrl: avatarById[cid] ?? first.coverUrl,
          bannerUrl: bannerById[cid] ?? first.coverUrl,
          subscriberLabel: subsById[cid] ?? 'YouTube Channel',
          tracks: chTracks,
        ),
      );
    });

    return channels.take(limit).toList();
  }

  /// Fetches uploaded music/songs for a specific YouTube Channel (`channelId` or `channelName`).
  Future<List<MusicTrack>> fetchChannelTracks({
    String channelId = '',
    required String channelName,
    int limit = 25,
  }) async {
    if (_dataApiV3Key.isNotEmpty && channelId.startsWith('UC')) {
      try {
        final res = await _dio.get<dynamic>(
          'https://www.googleapis.com/youtube/v3/search',
          queryParameters: <String, dynamic>{
            'part': 'snippet',
            'channelId': channelId,
            'type': 'video',
            'order': 'viewCount',
            'maxResults': limit.clamp(1, 50),
            'key': _dataApiV3Key,
          },
        );
        final data = res.data;
        if (data is Map<String, dynamic> && data['items'] is List) {
          final videoIds = <String>[];
          final parsed = <MusicTrack>[];
          for (final raw in data['items'] as List<dynamic>) {
            if (raw is! Map<String, dynamic>) continue;
            final videoId = raw['id']?['videoId']?.toString() ?? '';
            final snippet = raw['snippet'];
            if (videoId.isEmpty || snippet is! Map<String, dynamic>) continue;
            videoIds.add(videoId);
            final rawCh = _unescapeHtml(
              snippet['channelTitle']?.toString() ?? channelName,
            );
            final cleanCh = rawCh.replaceAll(' - Topic', '').trim();
            parsed.add(
              MusicTrack(
                id: '$kYtmTrackPrefix$videoId',
                title: _unescapeHtml(snippet['title']?.toString() ?? 'Unknown'),
                artist: cleanCh,
                channelId: channelId,
                channelTitle: rawCh,
                album: cleanCh,
                duration: const Duration(minutes: 3, seconds: 20),
                coverUrl: _pickV3Thumbnail(snippet['thumbnails'], videoId),
                streamUrl: '$kYtmTrackPrefix$videoId',
                source: TrackSource.youtube,
                genre: 'YouTube',
              ),
            );
          }
          if (parsed.isNotEmpty) {
            return await _enrichVideoDurationsV3(parsed, videoIds);
          }
        }
      } catch (_) {}
    }

    return search(channelName, limit: limit);
  }

  static const List<String> _infiniteFeedQueries = <String>[
    'top global music hits official',
    'new music releases official video',
    'trending pop r&b songs',
    'chill electronic synthwave songs',
    'viral hits songs playlist',
    'hip hop melodic rap hits',
    'indie alternative pop songs',
    'late night drive music hits',
    'edm dance house hits',
    'acoustic chill songs',
  ];

  /// Fetches tracks directly from YouTube Music's "Daily Top Music Videos - India" chart.
  Future<List<MusicTrack>> fetchDailyTopMusicVideosIndia({
    int limit = 100,
    bool forceRefresh = false,
  }) async {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final cached = _cachedIndiaDailyVideos;
    if (!forceRefresh &&
        cached != null &&
        cached.isNotEmpty &&
        (nowMs - _indiaDailyFetchedAtMs) < 15 * 60 * 1000) {
      return cached.take(limit).toList();
    }

    String targetBrowseId = _dailyTopMusicVideosIndiaPlaylistId;
    try {
      final charts = await _musicRequest(
        'browse',
        <String, dynamic>{'browseId': 'FEmusic_charts'},
        gl: 'IN',
      );
      _walkJson(charts, (node) {
        final twoRow = node['musicTwoRowItemRenderer'];
        if (twoRow is Map<String, dynamic>) {
          final runs = twoRow['title']?['runs'];
          final title = (runs is List)
              ? runs.map((r) => r['text']?.toString() ?? '').join().toLowerCase()
              : '';
          final bid = twoRow['navigationEndpoint']?['browseEndpoint']
                  ?['browseId']
              ?.toString();
          if (bid != null &&
              bid.isNotEmpty &&
              title.contains('daily top music videos') &&
              title.contains('india')) {
            targetBrowseId = bid;
          }
        }
      });
    } catch (_) {
      // Continue using known Daily Top Music Videos - India playlist browseId
    }

    try {
      final playlistRes = await _musicRequest(
        'browse',
        <String, dynamic>{'browseId': targetBrowseId},
        gl: 'IN',
      );
      final parsed = _parseTrackRows(playlistRes);
      if (parsed.isNotEmpty) {
        _cachedIndiaDailyVideos = parsed;
        _indiaDailyFetchedAtMs = nowMs;
        return parsed.take(limit).toList();
      }
    } catch (_) {}

    try {
      final top100Res = await _musicRequest(
        'browse',
        <String, dynamic>{'browseId': _top100MusicVideosIndiaPlaylistId},
        gl: 'IN',
      );
      final parsed = _parseTrackRows(top100Res);
      if (parsed.isNotEmpty) {
        _cachedIndiaDailyVideos = parsed;
        _indiaDailyFetchedAtMs = nowMs;
        return parsed.take(limit).toList();
      }
    } catch (_) {}

    return const <MusicTrack>[];
  }

  /// Fetches World Trending / Global Top Songs for the Home cover-flow carousel.
  Future<List<MusicTrack>> fetchWorldTrending({int limit = 20}) async {
    String? globalChartBrowseId;
    try {
      final charts = await _musicRequest(
        'browse',
        <String, dynamic>{'browseId': 'FEmusic_charts'},
        gl: 'US',
      );
      _walkJson(charts, (node) {
        if (globalChartBrowseId != null) return;
        final twoRow = node['musicTwoRowItemRenderer'];
        if (twoRow is Map<String, dynamic>) {
          final runs = twoRow['title']?['runs'];
          final title = (runs is List)
              ? runs.map((r) => r['text']?.toString() ?? '').join().toLowerCase()
              : '';
          final bid = twoRow['navigationEndpoint']?['browseEndpoint']
                  ?['browseId']
              ?.toString();
          if (bid != null &&
              bid.isNotEmpty &&
              (title.contains('top 100 songs global') ||
                  (title.contains('daily top music videos') &&
                      title.contains('global')) ||
                  title.contains('trending 20'))) {
            globalChartBrowseId = bid;
          }
        }
      });
    } catch (_) {}

    if (globalChartBrowseId != null && globalChartBrowseId!.isNotEmpty) {
      try {
        final playlistRes = await _musicRequest(
          'browse',
          <String, dynamic>{'browseId': globalChartBrowseId!},
          gl: 'US',
        );
        final parsed = _parseTrackRows(playlistRes)
            .where((t) => t.source == TrackSource.youtube)
            .toList();
        if (parsed.isNotEmpty) {
          return parsed.take(limit).toList();
        }
      } catch (_) {}
    }

    // Fallback to global top trending songs search
    try {
      final searched = await search('global top 50 trending songs official', limit: limit);
      return searched
          .where((t) => t.source == TrackSource.youtube)
          .take(limit)
          .toList();
    } catch (_) {
      return const <MusicTrack>[];
    }
  }

  /// Fetches real YouTube Music playlists from `FEmusic_charts` and `FEmusic_explore` (`gl: 'IN'`).
  Future<List<YouTubePlaylistPreview>> fetchFeaturedYouTubePlaylists({
    int limit = 14,
  }) async {
    final seenIds = <String>{};
    final playlists = <YouTubePlaylistPreview>[];

    void collectPlaylists(Map<String, dynamic> root) {
      _walkJson(root, (node) {
        if (playlists.length >= limit) return;
        final twoRow = node['musicTwoRowItemRenderer'];
        if (twoRow is! Map<String, dynamic>) return;

        final browseId = twoRow['navigationEndpoint']?['browseEndpoint']
                ?['browseId']
            ?.toString();
        if (browseId == null || !browseId.startsWith('VL')) return;
        if (!seenIds.add(browseId)) return;

        final titleRuns = twoRow['title']?['runs'];
        final title = (titleRuns is List)
            ? titleRuns
                .map((r) => r['text']?.toString() ?? '')
                .join()
                .trim()
            : '';
        if (title.isEmpty) return;

        final subRuns = twoRow['subtitle']?['runs'];
        final subtitle = (subRuns is List)
            ? subRuns
                .map((r) => r['text']?.toString() ?? '')
                .join()
                .trim()
            : 'YouTube Music Playlist';

        final thumbs = twoRow['thumbnailRenderer']?['musicThumbnailRenderer']
            ?['thumbnail']?['thumbnails'];
        String cover = '';
        if (thumbs is List && thumbs.isNotEmpty) {
          final last = thumbs.last;
          if (last is Map<String, dynamic>) {
            cover = last['url']?.toString() ?? '';
          }
        }

        playlists.add(
          YouTubePlaylistPreview(
            browseId: browseId,
            title: title,
            subtitle: subtitle.isEmpty ? 'YouTube Music' : subtitle,
            coverUrl: cover,
          ),
        );
      });
    }

    try {
      final results = await Future.wait<Map<String, dynamic>>([
        _musicRequest(
          'browse',
          <String, dynamic>{'browseId': 'FEmusic_charts'},
          gl: 'IN',
        ).catchError((_) => <String, dynamic>{}),
        _musicRequest(
          'browse',
          <String, dynamic>{'browseId': 'FEmusic_explore'},
          gl: 'IN',
        ).catchError((_) => <String, dynamic>{}),
      ]);
      collectPlaylists(results[0]);
      if (playlists.length < limit) {
        collectPlaylists(results[1]);
      }
    } catch (_) {}

    return playlists.take(limit).toList();
  }

  /// Fetches the live tracks inside a real YouTube Music playlist (`VLPL...` or `PL...`).
  Future<List<MusicTrack>> fetchYouTubePlaylistTracks(
    String browseOrPlaylistId, {
    int limit = 100,
  }) async {
    final trimmed = browseOrPlaylistId.trim();
    if (trimmed.isEmpty) return const <MusicTrack>[];
    final normalizedBrowseId =
        trimmed.startsWith('VL') ? trimmed : 'VL$trimmed';

    try {
      final res = await _musicRequest(
        'browse',
        <String, dynamic>{'browseId': normalizedBrowseId},
        gl: 'IN',
      );
      final tracks = _parseTrackRows(res);
      return tracks.take(limit).toList();
    } catch (_) {
      return const <MusicTrack>[];
    }
  }

  /// Queries YouTube Music's own `next` (`RDAMVM<videoId>`) Radio/Up-Next recommendation engine
  /// for a given seed song, returning tracks suggested by YouTube Music's algorithm.
  Future<List<MusicTrack>> fetchUpNextRadioSuggestions(
    String seedVideoIdOrTrackId, {
    int limit = 15,
  }) async {
    final vid = extractVideoId(seedVideoIdOrTrackId);
    if (vid.isEmpty) return const <MusicTrack>[];

    try {
      final res = await _musicRequest(
        'next',
        <String, dynamic>{
          'videoId': vid,
          'playlistId': 'RDAMVM$vid',
          'isAudioOnly': true,
        },
        gl: 'IN',
      );
      final parsed = _parsePlaylistPanelTracks(res)
          .where((t) => extractVideoId(t.id) != vid)
          .toList();
      if (parsed.isNotEmpty) {
        return parsed.take(limit).toList();
      }
    } catch (_) {}

    return const <MusicTrack>[];
  }

  /// Builds dynamic Home song suggestions using YouTube Music's Radio (`RDAMVM`) algorithm
  /// seeded from the user's recently played and liked songs.
  /// Automatically adapts as the user's listening changes.
  Future<List<MusicTrack>> fetchPersonalizedSuggestions({
    required List<String> seedVideoIds,
    String? fallbackQuery,
    int limit = 20,
  }) async {
    final cleanSeeds = <String>[];
    final seenSeeds = <String>{};
    for (final raw in seedVideoIds) {
      final vid = extractVideoId(raw);
      if (vid.isNotEmpty && seenSeeds.add(vid)) {
        cleanSeeds.add(vid);
        if (cleanSeeds.length >= 3) break;
      }
    }

    if (cleanSeeds.isEmpty) {
      if (fallbackQuery != null && fallbackQuery.trim().isNotEmpty) {
        final searched = await search(fallbackQuery.trim(), limit: limit);
        final ytOnly =
            searched.where((t) => t.source == TrackSource.youtube).toList();
        if (ytOnly.isNotEmpty) return ytOnly.take(limit).toList();
      }
      return fetchDailyTopMusicVideosIndia(limit: limit);
    }

    // Query YouTube Music's RDAMVM Radio algorithm in parallel across recent listening seeds
    final perSeedLists = await Future.wait<List<MusicTrack>>(
      cleanSeeds.map((vid) => fetchUpNextRadioSuggestions(vid, limit: 12)),
    );

    final combined = <MusicTrack>[];
    final seenTrackIds = <String>{};
    final maxLen = perSeedLists.fold<int>(
      0,
      (prev, list) => list.length > prev ? list.length : prev,
    );

    // Interleave recommendations across recent seeds so variety stays high
    for (int i = 0; i < maxLen; i++) {
      for (final list in perSeedLists) {
        if (i < list.length) {
          final track = list[i];
          final vid = extractVideoId(track.id);
          if (!seenSeeds.contains(vid) && seenTrackIds.add(track.id)) {
            combined.add(track);
            if (combined.length >= limit) {
              return combined;
            }
          }
        }
      }
    }

    return combined;
  }

  List<MusicTrack> _parsePlaylistPanelTracks(Map<String, dynamic> root) {
    final tracks = <MusicTrack>[];
    final seenIds = <String>{};

    _walkJson(root, (node) {
      final panel = node['playlistPanelVideoRenderer'];
      if (panel is! Map<String, dynamic>) return;

      final videoId = panel['videoId']?.toString().trim() ?? '';
      if (videoId.isEmpty || !seenIds.add(videoId)) return;

      final titleRuns = panel['title']?['runs'];
      final title = (titleRuns is List)
          ? titleRuns.map((r) => r['text']?.toString() ?? '').join().trim()
          : '';
      if (title.isEmpty) return;

      String artist = 'YouTube Music';
      String channelId = '';
      final longRuns = panel['longBylineText']?['runs'];
      final shortRuns = panel['shortBylineText']?['runs'];
      final artistRuns = (longRuns is List && longRuns.isNotEmpty)
          ? longRuns
          : (shortRuns is List ? shortRuns : null);
      if (artistRuns != null && artistRuns.isNotEmpty) {
        final first = artistRuns.first;
        if (first is Map) {
          final name = first['text']?.toString().trim() ?? '';
          if (name.isNotEmpty) artist = name;
          final bid = first['navigationEndpoint']?['browseEndpoint']
                  ?['browseId']
              ?.toString();
          if (bid != null && bid.isNotEmpty) channelId = bid;
        }
      }

      String durationText = '';
      final lengthRuns = panel['lengthText']?['runs'];
      if (lengthRuns is List && lengthRuns.isNotEmpty) {
        durationText =
            lengthRuns.map((r) => r['text']?.toString() ?? '').join().trim();
      } else if (panel['lengthText']?['simpleText'] != null) {
        durationText = panel['lengthText']['simpleText'].toString().trim();
      }

      String coverUrl = '';
      final thumbs = panel['thumbnail']?['thumbnails'];
      if (thumbs is List && thumbs.isNotEmpty) {
        final last = thumbs.last;
        if (last is Map && last['url'] != null) {
          coverUrl = last['url'].toString();
        }
      }

      tracks.add(
        MusicTrack.youtube(
          videoId: videoId,
          title: title,
          artist: artist,
          duration: _parseDurationText(durationText),
          coverUrl: coverUrl,
          channelId: channelId,
          channelTitle: artist,
          genre: 'Suggested',
        ),
      );
    });

    return tracks;
  }

  static Duration _parseDurationText(String raw) {
    final parts = raw.trim().split(':').map(int.tryParse).toList();
    if (parts.any((p) => p == null)) return const Duration(minutes: 3, seconds: 15);
    if (parts.length == 2) {
      return Duration(minutes: parts[0]!, seconds: parts[1]!);
    }
    if (parts.length == 3) {
      return Duration(hours: parts[0]!, minutes: parts[1]!, seconds: parts[2]!);
    }
    return const Duration(minutes: 3, seconds: 15);
  }

  /// Fetches paginated batches from Daily Top Music Videos - India for infinite scrolling on Home.
  Future<List<MusicTrack>> fetchRecommendationPage(
    int page, {
    int limit = 15,
  }) async {
    final dailyChart = await fetchDailyTopMusicVideosIndia(limit: 100);
    if (dailyChart.isNotEmpty) {
      final start = page <= 0
          ? 0
          : (page == 1 ? limit : 25 + (page - 2) * limit);
      if (start < dailyChart.length) {
        return dailyChart.skip(start).take(limit).toList();
      }
    }

    if (page <= 0) {
      final initial = await fetchTrending(category: 'All', limit: limit);
      return initial.where((t) => t.source == TrackSource.youtube).toList();
    }

    final query =
        _infiniteFeedQueries[(page - 1).abs() % _infiniteFeedQueries.length];
    final results = await search(query, limit: limit);
    return results.where((t) => t.source == TrackSource.youtube).toList();
  }

  /// Pre-resolves audio streams silently in the background so tapping a track plays immediately.
  Future<void> prefetchTrackStreams(Iterable<MusicTrack> tracks) async {
    for (final track in tracks.take(4)) {
      if (track.source != TrackSource.youtube) continue;
      try {
        await resolveStream(track.id);
      } catch (_) {}
    }
  }

  /// Resolves a progressive or adaptive H.264 `video/mp4` stream (`<= 720p`) from InnerTube
  /// so `NowPlayingScreen` can display the real YouTube video full-screen behind soft blur/glow.
  Future<ResolvedYouTubeVideoStream?> resolveVideoStream(
    String videoIdOrTrackId,
  ) async {
    final videoId = extractVideoId(videoIdOrTrackId);
    if (videoId.isEmpty || _isCurrentlyRateLimited()) return null;

    final cached = _videoStreamCache[videoId];
    if (cached != null && !cached.isExpired) {
      return cached;
    }

    const preferredClients = <YouTubeClient>[
      YouTubeClient.visionOs,
      YouTubeClient.androidVr,
      YouTubeClient.ios,
      YouTubeClient.android,
    ];

    for (final client in preferredClients) {
      try {
        final response = await _playerRequest(
          videoId: videoId,
          client: client,
        );
        _learnVisitor(response);

        final playability = response['playabilityStatus'];
        final status = (playability is Map<String, dynamic>)
            ? (playability['status']?.toString() ?? '')
            : '';
        if (status != 'OK') continue;

        final streamingData = response['streamingData'];
        if (streamingData is! Map<String, dynamic>) continue;

        final candidates = <Map<String, dynamic>>[];
        if (streamingData['formats'] is List) {
          for (final f in streamingData['formats'] as List<dynamic>) {
            if (f is Map<String, dynamic>) candidates.add(f);
          }
        }
        if (streamingData['adaptiveFormats'] is List) {
          for (final f in streamingData['adaptiveFormats'] as List<dynamic>) {
            if (f is Map<String, dynamic>) candidates.add(f);
          }
        }

        String? bestUrl;
        int bestHeight = 0;

        for (final item in candidates) {
          final mime = item['mimeType']?.toString().toLowerCase() ?? '';
          // Stick to MP4/AVC so Android hardware MediaCodec plays smoothly with zero frame drops
          if (!mime.startsWith('video/mp4')) continue;
          if (mime.contains('av01')) continue;

          final url = item['url']?.toString() ?? '';
          if (url.isEmpty) continue;

          final height = (item['height'] is num)
              ? (item['height'] as num).toInt()
              : (int.tryParse(item['height']?.toString() ?? '360') ?? 360);
          if (height > 720) continue;

          if (bestUrl == null || height > bestHeight) {
            bestUrl = url;
            bestHeight = height;
          }
        }

        if (bestUrl != null && bestUrl.isNotEmpty) {
          final expireParam = Uri.tryParse(bestUrl)?.queryParameters['expire'];
          final expiresAtMs =
              (expireParam != null && int.tryParse(expireParam) != null)
                  ? int.parse(expireParam) * 1000
                  : (DateTime.now().millisecondsSinceEpoch + _defaultLifetimeMs);

          final resolved = ResolvedYouTubeVideoStream(
            videoId: videoId,
            url: bestUrl,
            headers: <String, String>{'User-Agent': client.userAgent},
            expiresAtMs: expiresAtMs,
          );
          _videoStreamCache[videoId] = resolved;
          return resolved;
        }
      } catch (_) {
        continue;
      }
    }
    return null;
  }

  static String _formatCompactCount(int value) {
    if (value >= 1000000) {
      return '${(value / 1000000).toStringAsFixed(1)}M';
    }
    if (value >= 1000) {
      return '${(value / 1000).toStringAsFixed(1)}K';
    }
    return value.toString();
  }

  static MusicTrack? _findMatchingDemoTrack(String videoIdOrTrackId) {
    final clean = extractVideoId(videoIdOrTrackId).toLowerCase();
    for (final track in MusicTrack.demoTracks) {
      if (track.id.toLowerCase() == videoIdOrTrackId.toLowerCase() ||
          extractVideoId(track.id).toLowerCase() == clean) {
        return track;
      }
    }
    return null;
  }
}

class _YouTubeHttpException implements Exception {
  const _YouTubeHttpException(this.statusCode);
  final int statusCode;
}

final youtubeMusicServiceProvider = Provider<YouTubeMusicService>((ref) {
  return YouTubeMusicService();
});

final youtubeTrendingProvider = FutureProvider<List<MusicTrack>>((ref) async {
  final ytm = ref.read(youtubeMusicServiceProvider);
  // Bounded curated collection of 50-100 songs (capped at 80) — no infinite scrolling
  final dailyIndia = await ytm.fetchTrending(category: 'All', limit: 80);

  final seen = <String>{};
  final combined = <MusicTrack>[];
  for (final t in dailyIndia) {
    if (t.source == TrackSource.youtube && seen.add(t.id)) {
      combined.add(t);
    }
  }

  if (combined.isEmpty) {
    return dailyIndia.take(80).toList();
  }

  // Warm the primary YouTubeAudioService TTL cache for visible top & center tracks
  final midIdx = (combined.take(12).length) ~/ 2;
  final warmTargets = <MusicTrack>[
    ...combined.take(4),
    combined[midIdx.clamp(0, combined.length - 1)],
  ];
  unawaited(
    ref.read(youtubeAudioServiceProvider).prefetchAudioStreams(
          warmTargets,
          maxTracks: 5,
          maxConcurrency: 3,
        ),
  );
  return combined.take(80).toList();
});

final youtubeWorldTrendingProvider = FutureProvider<List<MusicTrack>>((ref) async {
  final ytm = ref.read(youtubeMusicServiceProvider);
  final worldTracks = await ytm.fetchWorldTrending(limit: 16);
  if (worldTracks.isNotEmpty) {
    final midIdx = worldTracks.length ~/ 2;
    unawaited(
      ref.read(youtubeAudioServiceProvider).prefetchAudioStreams(
            <MusicTrack>[
              worldTracks[midIdx.clamp(0, worldTracks.length - 1)],
              ...worldTracks.take(4),
            ],
            maxTracks: 5,
            maxConcurrency: 3,
          ),
    );
  }
  return worldTracks;
});

final youtubePlaylistsProvider =
    FutureProvider<List<YouTubePlaylistPreview>>((ref) async {
  final ytm = ref.read(youtubeMusicServiceProvider);
  return ytm.fetchFeaturedYouTubePlaylists(limit: 14);
});

final youtubeChannelsProvider =
    FutureProvider<List<YouTubeChannelInfo>>((ref) async {
  final ytm = ref.read(youtubeMusicServiceProvider);
  final trending = await ref.watch(youtubeTrendingProvider.future);
  return ytm.fetchRecommendedChannels(seedTracks: trending, limit: 18);
});

/// Dynamic Home song suggestions powered by YouTube Music's `RDAMVM` Radio algorithm,
/// automatically re-computing whenever the user's recently played or liked tracks change.
final youtubePersonalizedSuggestionsProvider =
    FutureProvider<List<MusicTrack>>((ref) async {
  final isAuthenticated = ref.watch(
    authControllerProvider.select((s) => s.isAuthenticated),
  );
  if (!isAuthenticated) return const <MusicTrack>[];

  final ytm = ref.read(youtubeMusicServiceProvider);

  // Watch a stable seed signature of up to 4 recent/liked/playlist YouTube video IDs
  final seedSignature = ref.watch(
    libraryProvider.select((lib) {
      final seeds = <String>[];
      final seen = <String>{};
      final playlistTracks = lib.userPlaylists.expand((p) => p.tracks);
      for (final t in [
        ...lib.recentlyPlayed,
        ...lib.likedTracks,
        ...playlistTracks,
      ]) {
        final vid = t.youtubeVideoId;
        if (vid != null && vid.isNotEmpty && seen.add(vid)) {
          seeds.add(vid);
          if (seeds.length >= 4) break;
        }
      }
      final latestQuery = lib.searchHistory.isNotEmpty
          ? lib.searchHistory.first.query.trim()
          : '';
      return '${seeds.join(',')}|$latestQuery';
    }),
  );

  final parts = seedSignature.split('|');
  final seedIds = parts.first.isEmpty
      ? const <String>[]
      : parts.first.split(',').where((s) => s.isNotEmpty).toList();
  final fallbackQuery = parts.length > 1 ? parts[1] : null;

  if (seedIds.isEmpty && (fallbackQuery == null || fallbackQuery.isEmpty)) {
    return ref.watch(youtubeTrendingProvider.future);
  }

  return ytm.fetchPersonalizedSuggestions(
    seedVideoIds: seedIds,
    fallbackQuery: fallbackQuery,
    limit: 20,
  );
});
