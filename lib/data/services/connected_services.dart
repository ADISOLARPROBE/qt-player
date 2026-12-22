import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

import '../models/music_track.dart';
import '../playback/local_library_service.dart';
import '../spotify/spotify_import_service.dart';
import '../youtube/youtube_audio_service.dart';
import '../youtube/youtube_music_service.dart';

class ConnectedServicesState {
  final String spotifyHandle;
  final String spotifyDisplayLabel;
  final bool spotifyConnected;
  final int spotifyPlaylistsSynced;
  final String? spotifyLastError;
  final bool spotifySyncing;

  final String youtubeHandle;
  final String youtubeDisplayLabel;
  final bool youtubeConnected;
  final int youtubePlaylistsSynced;
  final String? youtubeLastError;
  final bool youtubeSyncing;

  final DateTime? lastSyncedAt;

  const ConnectedServicesState({
    this.spotifyHandle = '',
    this.spotifyDisplayLabel = '',
    this.spotifyConnected = false,
    this.spotifyPlaylistsSynced = 0,
    this.spotifyLastError,
    this.spotifySyncing = false,
    this.youtubeHandle = '',
    this.youtubeDisplayLabel = '',
    this.youtubeConnected = false,
    this.youtubePlaylistsSynced = 0,
    this.youtubeLastError,
    this.youtubeSyncing = false,
    this.lastSyncedAt,
  });

  bool get anyConnected => spotifyConnected || youtubeConnected;

  ConnectedServicesState copyWith({
    String? spotifyHandle,
    String? spotifyDisplayLabel,
    bool? spotifyConnected,
    int? spotifyPlaylistsSynced,
    String? spotifyLastError,
    bool clearSpotifyError = false,
    bool? spotifySyncing,
    String? youtubeHandle,
    String? youtubeDisplayLabel,
    bool? youtubeConnected,
    int? youtubePlaylistsSynced,
    String? youtubeLastError,
    bool clearYoutubeError = false,
    bool? youtubeSyncing,
    DateTime? lastSyncedAt,
  }) {
    return ConnectedServicesState(
      spotifyHandle: spotifyHandle ?? this.spotifyHandle,
      spotifyDisplayLabel: spotifyDisplayLabel ?? this.spotifyDisplayLabel,
      spotifyConnected: spotifyConnected ?? this.spotifyConnected,
      spotifyPlaylistsSynced:
          spotifyPlaylistsSynced ?? this.spotifyPlaylistsSynced,
      spotifyLastError: clearSpotifyError
          ? null
          : (spotifyLastError ?? this.spotifyLastError),
      spotifySyncing: spotifySyncing ?? this.spotifySyncing,
      youtubeHandle: youtubeHandle ?? this.youtubeHandle,
      youtubeDisplayLabel: youtubeDisplayLabel ?? this.youtubeDisplayLabel,
      youtubeConnected: youtubeConnected ?? this.youtubeConnected,
      youtubePlaylistsSynced:
          youtubePlaylistsSynced ?? this.youtubePlaylistsSynced,
      youtubeLastError: clearYoutubeError
          ? null
          : (youtubeLastError ?? this.youtubeLastError),
      youtubeSyncing: youtubeSyncing ?? this.youtubeSyncing,
      lastSyncedAt: lastSyncedAt ?? this.lastSyncedAt,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'spotifyHandle': spotifyHandle,
        'spotifyDisplayLabel': spotifyDisplayLabel,
        'spotifyConnected': spotifyConnected,
        'spotifyPlaylistsSynced': spotifyPlaylistsSynced,
        'youtubeHandle': youtubeHandle,
        'youtubeDisplayLabel': youtubeDisplayLabel,
        'youtubeConnected': youtubeConnected,
        'youtubePlaylistsSynced': youtubePlaylistsSynced,
        'lastSyncedAt': lastSyncedAt?.toIso8601String(),
      };

  factory ConnectedServicesState.fromJson(Map<String, dynamic> json) {
    return ConnectedServicesState(
      spotifyHandle: (json['spotifyHandle'] ?? '').toString(),
      spotifyDisplayLabel: (json['spotifyDisplayLabel'] ?? '').toString(),
      spotifyConnected: json['spotifyConnected'] == true,
      spotifyPlaylistsSynced:
          (json['spotifyPlaylistsSynced'] as num?)?.toInt() ?? 0,
      youtubeHandle: (json['youtubeHandle'] ?? '').toString(),
      youtubeDisplayLabel: (json['youtubeDisplayLabel'] ?? '').toString(),
      youtubeConnected: json['youtubeConnected'] == true,
      youtubePlaylistsSynced:
          (json['youtubePlaylistsSynced'] as num?)?.toInt() ?? 0,
      lastSyncedAt: DateTime.tryParse((json['lastSyncedAt'] ?? '').toString()),
    );
  }
}

/// Manages zero-API-key connections to a user's public Spotify profile/playlists
/// and YouTube Music channel/playlists, syncing them into QT Player's library
/// and feeding recommendation seeds into the Home feed.
class ConnectedServicesNotifier extends StateNotifier<ConnectedServicesState> {
  ConnectedServicesNotifier(this._ref) : super(_loadFromHive());

  final Ref _ref;
  static const String _boxName = 'qt_profile_box';
  static const String _stateKey = 'connected_services_state';

  final Dio _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 10),
      receiveTimeout: const Duration(seconds: 14),
      headers: const <String, String>{
        'User-Agent':
            'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Mobile Safari/537.36',
        'Accept-Language': 'en-US,en;q=0.9',
      },
      validateStatus: (status) => status != null && status < 500,
    ),
  );

  static ConnectedServicesState _loadFromHive() {
    try {
      if (!Hive.isBoxOpen(_boxName)) return const ConnectedServicesState();
      final raw = Hive.box<dynamic>(_boxName).get(_stateKey)?.toString();
      if (raw == null || raw.isEmpty) return const ConnectedServicesState();
      final map = jsonDecode(raw);
      if (map is Map<String, dynamic>) {
        return ConnectedServicesState.fromJson(map);
      }
    } catch (_) {}
    return const ConnectedServicesState();
  }

  void _persist() {
    try {
      if (!Hive.isBoxOpen(_boxName)) return;
      Hive.box<dynamic>(_boxName).put(_stateKey, jsonEncode(state.toJson()));
    } catch (_) {}
  }

  /// Extracts a Spotify user ID from a profile URL, URI, or bare ID.
  static String? extractSpotifyUserId(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    final uriMatch = RegExp(
      r'spotify:user:([a-zA-Z0-9._-]+)',
      caseSensitive: false,
    ).firstMatch(trimmed);
    if (uriMatch != null) return uriMatch.group(1);

    final urlMatch = RegExp(
      r'open\.spotify\.com/(?:intl-[a-z]{2}/)?user/([a-zA-Z0-9._-]+)',
      caseSensitive: false,
    ).firstMatch(trimmed);
    if (urlMatch != null) return urlMatch.group(1);

    if (!trimmed.contains('/') &&
        !trimmed.contains(' ') &&
        SpotifyImportService.extractPlaylistId(trimmed) == null &&
        trimmed.length >= 2) {
      return trimmed;
    }
    return null;
  }

  /// Extracts a YouTube playlist ID from a URL (`?list=...`) or bare `PL...` ID.
  static String? extractYouTubePlaylistId(String raw) {
    final trimmed = raw.trim();
    final listMatch = RegExp(
      r'[?&]list=([a-zA-Z0-9_-]{10,})',
      caseSensitive: false,
    ).firstMatch(trimmed);
    if (listMatch != null) return listMatch.group(1);

    if (RegExp(r'^(?:PL|UU|OLAK5uy_|RD)[a-zA-Z0-9_-]{10,}$').hasMatch(trimmed)) {
      return trimmed;
    }
    return null;
  }

  /// Connects Spotify by accepting a **playlist URL/ID** OR a **public profile URL/user ID**.
  /// Returns a user-facing summary message.
  Future<String> connectSpotify(String input) async {
    final trimmed = input.trim();
    if (trimmed.isEmpty) {
      throw const SpotifyImportException(
        'Paste a Spotify profile link, playlist link, or username.',
      );
    }

    state = state.copyWith(
      spotifySyncing: true,
      clearSpotifyError: true,
    );

    try {
      final importer = SpotifyImportService();
      final ytAudio = _ref.read(youtubeAudioServiceProvider);
      final ytService = _ref.read(youtubeMusicServiceProvider);
      final libCtrl = _ref.read(libraryProvider.notifier);

      final directPlaylistId = SpotifyImportService.extractPlaylistId(trimmed);
      final isShortLink = RegExp(
        r'^https?://(?:spotify\.link|spotify\.app\.link)/',
        caseSensitive: false,
      ).hasMatch(trimmed);

      if (directPlaylistId != null || isShortLink) {
        final payload = await importer.fetchPlaylist(trimmed);
        final matched = await importer.matchTracksOnYouTube(
          stubs: payload.tracks,
          youtubeAudioService: ytAudio,
          youtubeService: ytService,
          defaultCoverUrl: payload.coverUrl,
          maxTracks: 40,
        );
        if (matched.isNotEmpty) {
          final existing = _ref
              .read(libraryProvider)
              .userPlaylists
              .where((p) => p.title.toLowerCase() == payload.title.toLowerCase())
              .toList();
          final pl = existing.isNotEmpty
              ? existing.first
              : libCtrl.createPlaylist(payload.title, payload.description);
          for (final t in matched) {
            libCtrl.addTrackToPlaylist(pl.id, t);
          }
        }
        state = state.copyWith(
          spotifyHandle: trimmed,
          spotifyDisplayLabel: payload.title,
          spotifyConnected: true,
          spotifyPlaylistsSynced: state.spotifyPlaylistsSynced + 1,
          spotifySyncing: false,
          lastSyncedAt: DateTime.now(),
        );
        _persist();
        _ref.invalidate(youtubePersonalizedSuggestionsProvider);
        return 'Synced "${payload.title}" (${matched.length} songs).';
      }

      // Otherwise treat input as a public Spotify user profile link / ID
      final userId = extractSpotifyUserId(trimmed);
      if (userId == null) {
        throw const SpotifyImportException(
          'Enter a valid Spotify playlist link, profile link, or user ID.',
        );
      }

      final playlistIds = await _discoverPublicSpotifyPlaylists(userId);
      int syncedCount = 0;
      int totalSongs = 0;
      for (final pid in playlistIds.take(4)) {
        try {
          final payload = await importer.fetchPlaylist(pid);
          final matched = await importer.matchTracksOnYouTube(
            stubs: payload.tracks,
            youtubeAudioService: ytAudio,
            youtubeService: ytService,
            defaultCoverUrl: payload.coverUrl,
            maxTracks: 25,
          );
          if (matched.isNotEmpty) {
            final existing = _ref
                .read(libraryProvider)
                .userPlaylists
                .where(
                  (p) => p.title.toLowerCase() == payload.title.toLowerCase(),
                )
                .toList();
            final pl = existing.isNotEmpty
                ? existing.first
                : libCtrl.createPlaylist(payload.title, payload.description);
            for (final t in matched) {
              libCtrl.addTrackToPlaylist(pl.id, t);
            }
            syncedCount++;
            totalSongs += matched.length;
          }
        } catch (_) {}
      }

      state = state.copyWith(
        spotifyHandle: userId,
        spotifyDisplayLabel: '@$userId',
        spotifyConnected: true,
        spotifyPlaylistsSynced:
            syncedCount > 0 ? syncedCount : state.spotifyPlaylistsSynced,
        spotifySyncing: false,
        lastSyncedAt: DateTime.now(),
      );
      _persist();
      _ref.invalidate(youtubePersonalizedSuggestionsProvider);

      if (syncedCount == 0) {
        return 'Connected @$userId! No public playlists were exposed on that profile — paste any playlist link below to import it directly.';
      }
      return 'Connected @$userId and synced $syncedCount playlists ($totalSongs songs).';
    } catch (e) {
      final msg = e is SpotifyImportException
          ? e.message
          : 'Could not sync Spotify right now. Check the link and try again.';
      state = state.copyWith(
        spotifySyncing: false,
        spotifyLastError: msg,
      );
      rethrow;
    }
  }

  Future<List<String>> _discoverPublicSpotifyPlaylists(String userId) async {
    try {
      final res = await _dio.get<String>(
        'https://open.spotify.com/user/$userId/playlists',
        options: Options(responseType: ResponseType.plain),
      );
      final html = res.data ?? '';
      final matches = RegExp(
        r'/playlist/([a-zA-Z0-9]{22})',
      ).allMatches(html);
      final ids = <String>{};
      for (final m in matches) {
        final id = m.group(1);
        if (id != null && id.isNotEmpty) ids.add(id);
      }
      return ids.toList();
    } catch (_) {
      return const <String>[];
    }
  }

  /// Connects YouTube Music by accepting a **playlist URL/ID** OR a **channel `@handle` / URL**.
  /// Uses `youtube_explode_dart` directly (no API key required).
  Future<String> connectYouTubeMusic(String input) async {
    final trimmed = input.trim();
    if (trimmed.isEmpty) {
      throw Exception(
        'Paste a YouTube Music playlist link or @handle (e.g. @username).',
      );
    }

    state = state.copyWith(
      youtubeSyncing: true,
      clearYoutubeError: true,
    );

    final yt = YoutubeExplode();
    try {
      final libCtrl = _ref.read(libraryProvider.notifier);
      final playlistId = extractYouTubePlaylistId(trimmed);

      if (playlistId != null) {
        final pl = await yt.playlists
            .get(playlistId)
            .timeout(const Duration(seconds: 12));
        final videos = await yt.playlists
            .getVideos(pl.id)
            .take(40)
            .toList()
            .timeout(const Duration(seconds: 18));

        final tracks = videos
            .map(
              (v) => MusicTrack.youtube(
                videoId: v.id.value,
                title: v.title,
                artist: v.author,
                duration: v.duration ?? const Duration(minutes: 3, seconds: 20),
                coverUrl: v.thumbnails.highResUrl,
              ),
            )
            .toList();

        if (tracks.isNotEmpty) {
          final existing = _ref
              .read(libraryProvider)
              .userPlaylists
              .where((p) => p.title.toLowerCase() == pl.title.toLowerCase())
              .toList();
          final localPl = existing.isNotEmpty
              ? existing.first
              : libCtrl.createPlaylist(
                  pl.title,
                  'Synced from YouTube Music',
                );
          for (final t in tracks) {
            libCtrl.addTrackToPlaylist(localPl.id, t);
          }

          final preview = YouTubePlaylistPreview(
            browseId: 'VL${pl.id.value}',
            title: pl.title,
            subtitle: '${tracks.length} songs • YouTube Music',
            coverUrl: tracks.first.coverUrl,
          );
          if (!_ref
              .read(libraryProvider)
              .isYoutubePlaylistSaved(preview.browseId)) {
            libCtrl.toggleSaveYoutubePlaylist(preview);
          }
        }

        state = state.copyWith(
          youtubeHandle: trimmed,
          youtubeDisplayLabel: pl.title,
          youtubeConnected: true,
          youtubePlaylistsSynced: state.youtubePlaylistsSynced + 1,
          youtubeSyncing: false,
          lastSyncedAt: DateTime.now(),
        );
        _persist();
        _ref.invalidate(youtubePersonalizedSuggestionsProvider);
        return 'Synced "${pl.title}" (${tracks.length} songs).';
      }

      // Otherwise treat input as a YouTube handle / channel URL / ID
      Channel channel;
      if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
        if (trimmed.contains('/@')) {
          final handleMatch =
              RegExp(r'/@([^/?#]+)').firstMatch(trimmed)?.group(1) ?? trimmed;
          channel = await yt.channels
              .getByHandle('@$handleMatch')
              .timeout(const Duration(seconds: 12));
        } else {
          final cidMatch = RegExp(r'/channel/(UC[a-zA-Z0-9_-]{20,})')
              .firstMatch(trimmed)
              ?.group(1);
          if (cidMatch != null) {
            channel = await yt.channels
                .get(cidMatch)
                .timeout(const Duration(seconds: 12));
          } else {
            channel = await yt.channels
                .getByUsername(trimmed.split('/').last)
                .timeout(const Duration(seconds: 12));
          }
        }
      } else if (trimmed.startsWith('@')) {
        channel = await yt.channels
            .getByHandle(trimmed)
            .timeout(const Duration(seconds: 12));
      } else if (trimmed.startsWith('UC') && trimmed.length >= 20) {
        channel =
            await yt.channels.get(trimmed).timeout(const Duration(seconds: 12));
      } else {
        channel = await yt.channels
            .getByHandle('@$trimmed')
            .timeout(const Duration(seconds: 12));
      }

      // Grab up to 20 recent uploads from the channel to seed recommendations & playlist
      final uploads = await yt.channels
          .getUploads(channel.id)
          .take(20)
          .toList()
          .timeout(const Duration(seconds: 15));

      if (uploads.isNotEmpty) {
        final plTitle = '${channel.title} • YouTube Mix';
        final existing = _ref
            .read(libraryProvider)
            .userPlaylists
            .where((p) => p.title.toLowerCase() == plTitle.toLowerCase())
            .toList();
        final localPl = existing.isNotEmpty
            ? existing.first
            : libCtrl.createPlaylist(
                plTitle,
                'Synced from YouTube Music (${channel.title})',
              );
        for (final v in uploads) {
          libCtrl.addTrackToPlaylist(
            localPl.id,
            MusicTrack.youtube(
              videoId: v.id.value,
              title: v.title,
              artist: v.author,
              duration: v.duration ?? const Duration(minutes: 3, seconds: 20),
              coverUrl: v.thumbnails.highResUrl,
            ),
          );
        }
      }

      state = state.copyWith(
        youtubeHandle: trimmed,
        youtubeDisplayLabel: channel.title,
        youtubeConnected: true,
        youtubePlaylistsSynced: state.youtubePlaylistsSynced + 1,
        youtubeSyncing: false,
        lastSyncedAt: DateTime.now(),
      );
      _persist();
      _ref.invalidate(youtubePersonalizedSuggestionsProvider);
      return 'Connected ${channel.title} (${uploads.length} songs synced).';
    } catch (_) {
      const msg =
          'Could not read that YouTube Music link or handle. Make sure it is public.';
      state = state.copyWith(
        youtubeSyncing: false,
        youtubeLastError: msg,
      );
      throw Exception(msg);
    } finally {
      yt.close();
    }
  }

  void disconnectSpotify() {
    state = state.copyWith(
      spotifyHandle: '',
      spotifyDisplayLabel: '',
      spotifyConnected: false,
      spotifyPlaylistsSynced: 0,
      clearSpotifyError: true,
    );
    _persist();
  }

  void disconnectYouTubeMusic() {
    state = state.copyWith(
      youtubeHandle: '',
      youtubeDisplayLabel: '',
      youtubeConnected: false,
      youtubePlaylistsSynced: 0,
      clearYoutubeError: true,
    );
    _persist();
  }
}

final connectedServicesProvider =
    StateNotifierProvider<ConnectedServicesNotifier, ConnectedServicesState>(
  (ref) => ConnectedServicesNotifier(ref),
);
