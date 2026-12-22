import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

import '../models/music_track.dart';

/// Error categories raised by [YouTubeAudioService] for clean UI & playback handling.
enum YouTubeAudioErrorKind {
  networkTimeout,
  videoUnavailable,
  restrictedOrBlocked,
  rateLimited,
  noPlayableAudioStream,
  matchNotFound,
  unknown,
}

/// Typed exception describing why YouTube search, matching, or stream resolution failed.
class YouTubeAudioException implements Exception {
  final YouTubeAudioErrorKind kind;
  final String message;
  final Object? cause;

  const YouTubeAudioException({
    required this.kind,
    required this.message,
    this.cause,
  });

  bool get isRetryable =>
      kind == YouTubeAudioErrorKind.networkTimeout ||
      kind == YouTubeAudioErrorKind.rateLimited ||
      kind == YouTubeAudioErrorKind.unknown;

  @override
  String toString() => 'YouTubeAudioException($kind): $message';
}

/// Ephemeral resolved audio stream cached strictly in memory with an expiration timestamp.
@immutable
class ResolvedYouTubeAudioStream {
  final String videoId;
  final String streamUrl;
  final Map<String, String> headers;
  final String container;
  final String codec;
  final int bitrateKbps;
  final DateTime expiresAt;

  const ResolvedYouTubeAudioStream({
    required this.videoId,
    required this.streamUrl,
    required this.headers,
    required this.container,
    required this.codec,
    required this.bitrateKbps,
    required this.expiresAt,
  });

  bool isExpired([DateTime? now]) {
    final clock = now ?? DateTime.now();
    return !clock.isBefore(expiresAt);
  }

  StreamQualityInfo get qualityInfo => StreamQualityInfo(
        codec: codec,
        bitrateKbps: bitrateKbps,
        bitDepth: 16,
        sampleRateHz: 48000,
        isLossless: false,
      );
}

/// Isolated pure-Dart YouTube audio service responsible for:
/// 1. Searching YouTube videos and returning normalized [MusicTrack] items.
/// 2. Matching external metadata (title, artist, expected duration) to the best YouTube `videoId`.
/// 3. Resolving compatible audio-only stream URLs with an in-memory TTL cache and transient retry.
class YouTubeAudioService {
  YouTubeAudioService({
    YoutubeExplode? client,
    this.defaultStreamTtl = const Duration(minutes: 45),
    this.requestTimeout = const Duration(seconds: 7),
  })  : _yt = client ?? YoutubeExplode(),
        _ownsClient = client == null;

  final YoutubeExplode _yt;
  final bool _ownsClient;
  final Duration defaultStreamTtl;
  final Duration requestTimeout;

  final Map<String, ResolvedYouTubeAudioStream> _streamCache =
      <String, ResolvedYouTubeAudioStream>{};
  final Map<String, Future<ResolvedYouTubeAudioStream>> _inFlightResolutions =
      <String, Future<ResolvedYouTubeAudioStream>>{};
  final Map<String, String> _matchedVideoIdCache = <String, String>{};

  bool _isDisposed = false;

  static const int _maxStreamCacheEntries = 96;

  /// Searches YouTube videos by text query and returns normalized [MusicTrack] items.
  Future<List<MusicTrack>> searchTracks(
    String query, {
    int limit = 20,
  }) async {
    _ensureActive();
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const <MusicTrack>[];

    final searchList = await _withRetry<VideoSearchList>(
      () => _yt.search.search(trimmed).timeout(requestTimeout),
    );

    final tracks = <MusicTrack>[];
    final seenIds = <String>{};

    for (final video in searchList) {
      if (tracks.length >= limit) break;
      if (video.isLive) continue;
      final vid = video.id.value;
      if (vid.isEmpty || !seenIds.add(vid)) continue;

      final artwork = video.thumbnails.highResUrl.isNotEmpty
          ? video.thumbnails.highResUrl
          : video.thumbnails.standardResUrl;

      tracks.add(
        MusicTrack.youtube(
          videoId: vid,
          title: _cleanDisplayTitle(video.title),
          artist: _cleanChannelAuthor(video.author),
          duration: video.duration ?? Duration.zero,
          coverUrl: artwork,
          channelId: video.channelId.value,
          channelTitle: _cleanChannelAuthor(video.author),
        ),
      );
    }

    return tracks;
  }

  /// Matches metadata (`title`, `artist`, optional `expectedDuration`) to the best YouTube `videoId`.
  /// Prefers official audio / topic / lyric uploads while filtering out Shorts, full albums, and long mixes.
  Future<String> matchTrack({
    required String title,
    required String artist,
    Duration? expectedDuration,
  }) async {
    _ensureActive();
    final cleanTitle = title.trim();
    final cleanArtist = artist.trim();
    if (cleanTitle.isEmpty) {
      throw const YouTubeAudioException(
        kind: YouTubeAudioErrorKind.matchNotFound,
        message: 'Cannot match a track with an empty title.',
      );
    }

    final cacheKey =
        '${cleanTitle.toLowerCase()}|${cleanArtist.toLowerCase()}|${expectedDuration?.inSeconds ?? 0}';
    final cachedId = _matchedVideoIdCache[cacheKey];
    if (cachedId != null && cachedId.isNotEmpty) {
      return cachedId;
    }

    final primaryQuery = cleanArtist.isNotEmpty
        ? '$cleanTitle $cleanArtist official audio'
        : '$cleanTitle official audio';

    var candidates = await _withRetry<VideoSearchList>(
      () => _yt.search.search(primaryQuery).timeout(requestTimeout),
    );

    String? bestId = _pickBestCandidate(
      candidates,
      title: cleanTitle,
      artist: cleanArtist,
      expectedDuration: expectedDuration,
    );

    if (bestId == null && cleanArtist.isNotEmpty) {
      final fallbackQuery = '$cleanTitle $cleanArtist';
      candidates = await _withRetry<VideoSearchList>(
        () => _yt.search.search(fallbackQuery).timeout(requestTimeout),
      );
      bestId = _pickBestCandidate(
        candidates,
        title: cleanTitle,
        artist: cleanArtist,
        expectedDuration: expectedDuration,
      );
    }

    if (bestId == null || bestId.isEmpty) {
      throw YouTubeAudioException(
        kind: YouTubeAudioErrorKind.matchNotFound,
        message: 'Could not find a playable YouTube match for "$cleanTitle".',
      );
    }

    _matchedVideoIdCache[cacheKey] = bestId;
    return bestId;
  }

  /// Resolves a playable audio-only stream URL for [rawVideoIdOrTrackId] using an in-memory TTL cache.
  Future<ResolvedYouTubeAudioStream> resolveAudioStream(
    String rawVideoIdOrTrackId, {
    bool forceRefresh = false,
    Set<String> excludedContainers = const <String>{},
  }) async {
    _ensureActive();
    final videoId =
        MusicTrack.extractCanonicalVideoId(rawVideoIdOrTrackId) ??
            rawVideoIdOrTrackId.trim();
    if (videoId.isEmpty) {
      throw const YouTubeAudioException(
        kind: YouTubeAudioErrorKind.videoUnavailable,
        message: 'Invalid YouTube video ID.',
      );
    }

    _evictExpiredEntries();

    if (!forceRefresh && excludedContainers.isEmpty) {
      final cached = _streamCache[videoId];
      if (cached != null && !cached.isExpired()) {
        return cached;
      }
      final active = _inFlightResolutions[videoId];
      if (active != null) {
        return active;
      }
    } else if (forceRefresh) {
      _streamCache.remove(videoId);
    }

    final future = _resolveFreshStream(
      videoId,
      excludedContainers: excludedContainers,
    );
    if (excludedContainers.isEmpty) {
      _inFlightResolutions[videoId] = future;
    }

    try {
      final resolved = await future;
      _putCache(videoId, resolved);
      return resolved;
    } finally {
      _inFlightResolutions.remove(videoId);
    }
  }

  /// Returns a valid cached stream synchronously if present and unexpired.
  ResolvedYouTubeAudioStream? peekCachedStream(String rawVideoIdOrTrackId) {
    final videoId =
        MusicTrack.extractCanonicalVideoId(rawVideoIdOrTrackId) ??
            rawVideoIdOrTrackId.trim();
    final cached = _streamCache[videoId];
    if (cached == null) return null;
    if (cached.isExpired()) {
      _streamCache.remove(videoId);
      return null;
    }
    return cached;
  }

  /// Invalidates a cached stream entry (e.g. after an HTTP 403 mid-queue failure).
  void invalidateCache(String rawVideoIdOrTrackId) {
    final videoId =
        MusicTrack.extractCanonicalVideoId(rawVideoIdOrTrackId) ??
            rawVideoIdOrTrackId.trim();
    _streamCache.remove(videoId);
  }

  /// Pre-resolves multiple tracks into the in-memory TTL cache in small parallel batches
  /// so tapping any visible song on Home starts playback near-instantly.
  Future<void> prefetchAudioStreams(
    Iterable<MusicTrack> tracks, {
    int maxTracks = 6,
    int maxConcurrency = 3,
  }) async {
    if (_isDisposed) return;
    final targets = <String>[];
    final seen = <String>{};
    for (final t in tracks) {
      if (t.isLocalTrack) continue;
      final vid = t.youtubeVideoId;
      if (vid == null || vid.isEmpty || !seen.add(vid)) continue;
      if (peekCachedStream(vid) != null) continue;
      targets.add(vid);
      if (targets.length >= maxTracks) break;
    }
    if (targets.isEmpty) return;

    final step = maxConcurrency < 1 ? 1 : maxConcurrency;
    for (int i = 0; i < targets.length; i += step) {
      if (_isDisposed) return;
      final end = (i + step < targets.length) ? i + step : targets.length;
      final batch = targets.sublist(i, end);
      await Future.wait<void>(
        batch.map((vid) async {
          try {
            await resolveAudioStream(vid);
          } catch (_) {
            // Silent background warm-up
          }
        }),
      );
    }
  }

  /// Clears all in-memory stream and match caches.
  void clearCache() {
    _streamCache.clear();
    _matchedVideoIdCache.clear();
  }

  /// Closes the underlying [YoutubeExplode] HTTP client.
  void dispose() {
    if (_isDisposed) return;
    _isDisposed = true;
    _streamCache.clear();
    _inFlightResolutions.clear();
    if (_ownsClient) {
      _yt.close();
    }
  }

  Future<ResolvedYouTubeAudioStream> _resolveFreshStream(
    String videoId, {
    required Set<String> excludedContainers,
  }) async {
    // Fast path: single client without downloading the full HTML watch page (~4-8x faster)
    StreamManifest? manifest;
    Object? lastError;

    try {
      manifest = await _yt.videos.streamsClient
          .getManifest(
            videoId,
            ytClients: const <YoutubeApiClient>[
              YoutubeApiClient.androidSdkless,
            ],
            requireWatchPage: false,
          )
          .timeout(const Duration(seconds: 6));
    } catch (err) {
      lastError = err;
    }

    // Fallback path: alternate clients (still fast, skipping watch page first)
    if (manifest == null || manifest.audioOnly.isEmpty) {
      try {
        manifest = await _yt.videos.streamsClient
            .getManifest(
              videoId,
              ytClients: <YoutubeApiClient>[
                YoutubeApiClient.androidVr,
                YoutubeApiClient.ios,
              ],
              requireWatchPage: false,
            )
            .timeout(requestTimeout);
      } catch (err) {
        lastError = err;
      }
    }

    // Final attempt with watch page enabled for signature-protected videos
    manifest ??= await _withRetry<StreamManifest>(
      () => _yt.videos.streamsClient
          .getManifest(
            videoId,
            ytClients: <YoutubeApiClient>[
              YoutubeApiClient.androidSdkless,
              YoutubeApiClient.ios,
            ],
            requireWatchPage: true,
          )
          .timeout(requestTimeout),
    );

    final chosen = _selectBestAudioStream(
      manifest,
      excludedContainers: excludedContainers,
    );
    if (chosen == null) {
      if (lastError != null) {
        throw _mapException(lastError);
      }
      throw const YouTubeAudioException(
        kind: YouTubeAudioErrorKind.noPlayableAudioStream,
        message: 'No compatible audio stream found for this track.',
      );
    }

    final urlStr = chosen.url.toString();
    final expiresAt = _computeExpiry(chosen.url);
    final containerName = chosen.container.name.toLowerCase();
    final codecLabel = _normalizeCodecLabel(chosen.audioCodec, containerName);
    final bitrateKbps = (chosen.bitrate.bitsPerSecond / 1000).round().clamp(48, 512);

    return ResolvedYouTubeAudioStream(
      videoId: videoId,
      streamUrl: urlStr,
      headers: const <String, String>{
        'User-Agent':
            'com.google.android.youtube/20.10.38 (Linux; U; Android 11) gzip',
      },
      container: containerName,
      codec: codecLabel,
      bitrateKbps: bitrateKbps,
      expiresAt: expiresAt,
    );
  }

  AudioStreamInfo? _selectBestAudioStream(
    StreamManifest manifest, {
    required Set<String> excludedContainers,
  }) {
    final lowerExcluded =
        excludedContainers.map((c) => c.toLowerCase()).toSet();

    final audioOnlyCandidates = manifest.audioOnly
        .where((s) => !lowerExcluded.contains(s.container.name.toLowerCase()))
        .toList();

    if (audioOnlyCandidates.isNotEmpty) {
      // On iOS/macOS, prefer MP4/AAC (`m4a`/`mp4`) over WebM/Opus because AVPlayer
      // does not natively decode WebM containers. On Android/ExoPlayer, both MP4/AAC
      // and WebM/Opus work natively, with MP4/AAC offering universal seek stability.
      final preferMp4Strictly =
          !kIsWeb && (Platform.isIOS || Platform.isMacOS);

      final mp4Streams = audioOnlyCandidates
          .where((s) {
            final c = s.container.name.toLowerCase();
            return c == 'mp4' || c == 'm4a';
          })
          .toList()
        ..sort((a, b) => b.bitrate.compareTo(a.bitrate));

      if (preferMp4Strictly && mp4Streams.isNotEmpty) {
        return mp4Streams.first;
      }

      // Pick highest bitrate among mp4/webm, giving a slight tie-breaker preference to mp4/aac
      audioOnlyCandidates.sort((a, b) {
        final aIsMp4 = a.container.name.toLowerCase() == 'mp4';
        final bIsMp4 = b.container.name.toLowerCase() == 'mp4';
        final aScore = a.bitrate.bitsPerSecond + (aIsMp4 ? 12000 : 0);
        final bScore = b.bitrate.bitsPerSecond + (bIsMp4 ? 12000 : 0);
        return bScore.compareTo(aScore);
      });
      return audioOnlyCandidates.first;
    }

    if (manifest.audioOnly.isNotEmpty) {
      return manifest.audioOnly.withHighestBitrate();
    }

    if (manifest.muxed.isNotEmpty) {
      return manifest.muxed.withHighestBitrate();
    }

    return null;
  }

  DateTime _computeExpiry(Uri streamUri) {
    final now = DateTime.now();
    final fallback = now.add(defaultStreamTtl);
    final rawExpire = streamUri.queryParameters['expire'];
    if (rawExpire != null) {
      final epochSeconds = int.tryParse(rawExpire);
      if (epochSeconds != null && epochSeconds > 0) {
        // Subtract a 5-minute safety buffer so near-expiry URLs are refreshed proactively
        final parsed = DateTime.fromMillisecondsSinceEpoch(epochSeconds * 1000)
            .subtract(const Duration(minutes: 5));
        if (parsed.isAfter(now.add(const Duration(minutes: 1)))) {
          return parsed.isBefore(fallback) ? parsed : fallback;
        }
      }
    }
    return fallback;
  }

  void _putCache(String videoId, ResolvedYouTubeAudioStream entry) {
    if (_streamCache.length >= _maxStreamCacheEntries &&
        !_streamCache.containsKey(videoId)) {
      _evictExpiredEntries();
      if (_streamCache.length >= _maxStreamCacheEntries) {
        _streamCache.remove(_streamCache.keys.first);
      }
    }
    _streamCache[videoId] = entry;
  }

  void _evictExpiredEntries() {
    final now = DateTime.now();
    _streamCache.removeWhere((_, value) => value.isExpired(now));
  }

  String? _pickBestCandidate(
    Iterable<Video> videos, {
    required String title,
    required String artist,
    Duration? expectedDuration,
  }) {
    final queryLower = '$title $artist'.toLowerCase();
    final titleTokens = _tokenize(title);
    final artistTokens = _tokenize(artist);

    String? bestVideoId;
    double bestScore = -9999.0;

    int index = 0;
    for (final video in videos) {
      if (index >= 12) break;
      index++;
      if (video.isLive) continue;

      final dur = video.duration;
      if (dur != null && dur > Duration.zero) {
        final minAllowed = (expectedDuration != null &&
                expectedDuration < const Duration(seconds: 45))
            ? const Duration(seconds: 12)
            : const Duration(seconds: 35);
        if (dur < minAllowed) continue;

        final maxAllowed = (expectedDuration != null &&
                expectedDuration > Duration.zero)
            ? expectedDuration + const Duration(seconds: 95)
            : const Duration(minutes: 14);
        if (dur > maxAllowed) continue;
      }

      final vTitleLower = video.title.toLowerCase();
      final vAuthorLower = video.author.toLowerCase();
      double score = (12 - index) * 1.2; // Slight rank preference

      // Title & artist token overlap
      for (final t in titleTokens) {
        if (vTitleLower.contains(t)) score += 6.0;
      }
      for (final a in artistTokens) {
        if (vTitleLower.contains(a) || vAuthorLower.contains(a)) {
          score += 5.0;
        }
      }

      // Official audio / Topic channel bonuses
      if (vAuthorLower.endsWith('- topic') || vAuthorLower.contains('topic')) {
        score += 12.0;
      }
      if (vTitleLower.contains('official audio')) {
        score += 10.0;
      } else if (vTitleLower.contains('audio') ||
          vTitleLower.contains('lyrics') ||
          vTitleLower.contains('lyric')) {
        score += 5.0;
      }

      // Penalize unwanted variants when not explicitly requested in the query
      for (final penaltyWord in const [
        'full album',
        '1 hour',
        'slowed',
        'reverb',
        'nightcore',
        'karaoke',
        '8d audio',
        'reaction',
        'cover',
      ]) {
        if (vTitleLower.contains(penaltyWord) &&
            !queryLower.contains(penaltyWord)) {
          score -= 18.0;
        }
      }

      // Duration similarity scoring
      if (expectedDuration != null &&
          expectedDuration > Duration.zero &&
          dur != null &&
          dur > Duration.zero) {
        final diffSec = (dur.inSeconds - expectedDuration.inSeconds).abs();
        if (diffSec <= 4) {
          score += 16.0;
        } else if (diffSec <= 12) {
          score += 10.0;
        } else if (diffSec <= 25) {
          score += 4.0;
        } else if (diffSec > 45) {
          score -= 12.0;
        }
      }

      if (score > bestScore) {
        bestScore = score;
        bestVideoId = video.id.value;
      }
    }

    return bestVideoId;
  }

  Future<T> _withRetry<T>(Future<T> Function() action) async {
    try {
      return await action();
    } catch (err) {
      final mapped = _mapException(err);
      if (!mapped.isRetryable || _isDisposed) {
        throw mapped;
      }
      await Future<void>.delayed(const Duration(milliseconds: 450));
      _ensureActive();
      try {
        return await action();
      } catch (retryErr) {
        throw _mapException(retryErr);
      }
    }
  }

  YouTubeAudioException _mapException(Object error) {
    if (error is YouTubeAudioException) return error;

    if (error is TimeoutException || error is SocketException) {
      return YouTubeAudioException(
        kind: YouTubeAudioErrorKind.networkTimeout,
        message: 'Network timeout while connecting to YouTube. Check your connection.',
        cause: error,
      );
    }
    if (error is RequestLimitExceededException) {
      return YouTubeAudioException(
        kind: YouTubeAudioErrorKind.rateLimited,
        message: 'YouTube rate limit reached. Please wait a moment and try again.',
        cause: error,
      );
    }
    if (error is VideoUnplayableException) {
      return YouTubeAudioException(
        kind: YouTubeAudioErrorKind.restrictedOrBlocked,
        message: 'This track is restricted, age-gated, or blocked in your region.',
        cause: error,
      );
    }
    if (error is VideoUnavailableException) {
      return YouTubeAudioException(
        kind: YouTubeAudioErrorKind.videoUnavailable,
        message: 'This YouTube track is unavailable or private.',
        cause: error,
      );
    }
    if (error is TransientFailureException) {
      return YouTubeAudioException(
        kind: YouTubeAudioErrorKind.networkTimeout,
        message: 'Temporary YouTube connection hiccup. Tap retry.',
        cause: error,
      );
    }
    if (error is YoutubeExplodeException) {
      final lower = error.message.toLowerCase();
      if (lower.contains('429') || lower.contains('rate')) {
        return YouTubeAudioException(
          kind: YouTubeAudioErrorKind.rateLimited,
          message: 'Too many requests to YouTube. Please retry shortly.',
          cause: error,
        );
      }
      if (lower.contains('403') ||
          lower.contains('age') ||
          lower.contains('sign in') ||
          lower.contains('region')) {
        return YouTubeAudioException(
          kind: YouTubeAudioErrorKind.restrictedOrBlocked,
          message: 'YouTube blocked playback for this stream.',
          cause: error,
        );
      }
      return YouTubeAudioException(
        kind: YouTubeAudioErrorKind.videoUnavailable,
        message: 'Unable to load audio stream from YouTube.',
        cause: error,
      );
    }

    return YouTubeAudioException(
      kind: YouTubeAudioErrorKind.unknown,
      message: 'Could not stream audio right now. Please try again.',
      cause: error,
    );
  }

  void _ensureActive() {
    if (_isDisposed) {
      throw const YouTubeAudioException(
        kind: YouTubeAudioErrorKind.unknown,
        message: 'Audio streaming client has already been disposed.',
      );
    }
  }

  static List<String> _tokenize(String input) {
    return input
        .toLowerCase()
        .replaceAll(RegExp(r'[^\w\s]'), ' ')
        .split(RegExp(r'\s+'))
        .where((w) => w.length >= 2)
        .toList();
  }

  static String _cleanDisplayTitle(String raw) {
    return raw
        .replaceAll(
          RegExp(
            r'\s*[\(\[]\s*(official\s+(audio|lyric\s+video|music\s+video|video)|lyrics?|hd|4k|hq)\s*[\)\]]',
            caseSensitive: false,
          ),
          '',
        )
        .trim();
  }

  static String _cleanChannelAuthor(String raw) {
    return raw
        .replaceAll(RegExp(r'\s*-\s*Topic$', caseSensitive: false), '')
        .trim();
  }

  static String _normalizeCodecLabel(String rawCodec, String container) {
    final lower = rawCodec.toLowerCase();
    if (lower.contains('opus')) return 'OPUS';
    if (lower.contains('mp4a') || lower.contains('aac')) return 'AAC';
    if (container == 'webm') return 'OPUS';
    return 'AAC';
  }
}

/// Riverpod provider managing a shared [YouTubeAudioService] lifecycle.
final youtubeAudioServiceProvider = Provider<YouTubeAudioService>((ref) {
  final service = YouTubeAudioService();
  ref.onDispose(service.dispose);
  return service;
});
