import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_flutter/hive_flutter.dart';

import '../auth/auth_api_client.dart';
import '../models/music_track.dart';
import '../models/playlist_model.dart';
import '../youtube/youtube_music_service.dart';
import 'equalizer_manager.dart';
import 'qt_audio_handler.dart';

/// Profile model representing a YouTuber / YouTube Channel.
@immutable
class ArtistProfile {
  final String id;
  final String channelId;
  final String name;
  final String avatarUrl;
  final String heroUrl;
  final int backdropColorHex;
  final String monthlyListeners;
  final String followersCount;
  final List<String> genres;
  final String bio;
  final bool isVerified;

  const ArtistProfile({
    required this.id,
    this.channelId = '',
    required this.name,
    required this.avatarUrl,
    String? heroUrl,
    this.backdropColorHex = 0xFFFFFFFF,
    this.monthlyListeners = 'YouTube Channel',
    this.followersCount = '',
    this.genres = const ['YouTube'],
    this.bio = '',
    this.isVerified = true,
  }) : heroUrl = heroUrl ?? avatarUrl;

  String get imageUrl => avatarUrl;
  String get photoUrl => avatarUrl;
  String get coverUrl => heroUrl;
  int get accentColorHex => backdropColorHex;
  String get genre => genres.isNotEmpty ? genres.first : 'YouTube';
  String get listenerCount => monthlyListeners;
  String get subtitle => monthlyListeners;

  static const List<ArtistProfile> defaultArtists = [];
}

/// Timestamped listening history entry synced with PostgreSQL `ListeningHistory`.
@immutable
class ListeningHistoryEntry {
  final String id;
  final MusicTrack track;
  final DateTime playedAt;
  final int positionMs;

  const ListeningHistoryEntry({
    required this.id,
    required this.track,
    required this.playedAt,
    this.positionMs = 0,
  });

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'track': track.toJson(),
        'playedAt': playedAt.toIso8601String(),
        'positionMs': positionMs,
      };

  factory ListeningHistoryEntry.fromJson(Map<String, dynamic> json) {
    final trackRaw = json['track'];
    return ListeningHistoryEntry(
      id: (json['id'] ?? '').toString(),
      track: trackRaw is Map<dynamic, dynamic>
          ? MusicTrack.fromJson(Map<String, dynamic>.from(trackRaw))
          : MusicTrack.demoTracks.first,
      playedAt: DateTime.tryParse((json['playedAt'] ?? '').toString()) ??
          DateTime.now(),
      positionMs: (json['positionMs'] as num?)?.toInt() ?? 0,
    );
  }
}

/// Persistent search history entry synced with PostgreSQL `SearchHistory`.
@immutable
class SearchHistoryItem {
  final String id;
  final String query;
  final MusicTrack? track;
  final DateTime searchedAt;

  const SearchHistoryItem({
    required this.id,
    required this.query,
    this.track,
    required this.searchedAt,
  });

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'query': query,
        if (track != null) 'track': track!.toJson(),
        'searchedAt': searchedAt.toIso8601String(),
      };

  factory SearchHistoryItem.fromJson(Map<String, dynamic> json) {
    final rawTrack = json['track'];
    return SearchHistoryItem(
      id: (json['id'] ?? json['query'] ?? '').toString(),
      query: (json['query'] ?? '').toString(),
      track: rawTrack is Map<dynamic, dynamic>
          ? MusicTrack.fromJson(Map<String, dynamic>.from(rawTrack))
          : null,
      searchedAt: DateTime.tryParse((json['searchedAt'] ?? '').toString()) ??
          DateTime.now(),
    );
  }
}

/// Queued offline mutation stored in Hive outbox until acknowledged by `/api/sync/batch`.
@immutable
class PendingSyncMutation {
  final String id;
  final String type;
  final Map<String, dynamic> payload;
  final String createdAt;

  const PendingSyncMutation({
    required this.id,
    required this.type,
    required this.payload,
    required this.createdAt,
  });

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'type': type,
        'payload': payload,
        'createdAt': createdAt,
      };

  factory PendingSyncMutation.fromJson(Map<String, dynamic> json) {
    final rawPayload = json['payload'];
    return PendingSyncMutation(
      id: (json['id'] ?? '').toString(),
      type: (json['type'] ?? '').toString(),
      payload: rawPayload is Map<dynamic, dynamic>
          ? Map<String, dynamic>.from(rawPayload)
          : <String, dynamic>{},
      createdAt:
          (json['createdAt'] ?? DateTime.now().toIso8601String()).toString(),
    );
  }
}

/// Unified Library & Cloud-Synchronized User Data State.
@immutable
class LibraryState {
  final List<MusicTrack> likedTracks;
  final List<PlaylistModel> userPlaylists;
  final List<YouTubePlaylistPreview> savedYoutubePlaylists;
  final List<MusicTrack> downloadedTracks;
  final List<MusicTrack> localDeviceTracks;
  final List<MusicTrack> speedDialTracks;
  final List<MusicTrack> recentlyPlayed;
  final List<ListeningHistoryEntry> listeningHistory;
  final int historyPage;
  final int historyTotal;
  final bool hasMoreHistory;
  final bool isLoadingMoreHistory;
  final List<SearchHistoryItem> searchHistory;
  final List<ArtistProfile> artistsList;
  final bool hasCreatedAccount;
  final String userDisplayName;
  final String userBio;
  final String userAvatarUrl;
  final bool isSyncingCloud;
  final int pendingOutboxCount;
  final String? syncError;

  const LibraryState({
    required this.likedTracks,
    required this.userPlaylists,
    this.savedYoutubePlaylists = const [],
    required this.downloadedTracks,
    this.localDeviceTracks = const [],
    required this.speedDialTracks,
    required this.recentlyPlayed,
    this.listeningHistory = const [],
    this.historyPage = 1,
    this.historyTotal = 0,
    this.hasMoreHistory = false,
    this.isLoadingMoreHistory = false,
    this.searchHistory = const [],
    this.artistsList = const [],
    this.hasCreatedAccount = false,
    this.userDisplayName = 'Listener',
    this.userBio = 'Music Lover',
    this.userAvatarUrl = '',
    this.isSyncingCloud = false,
    this.pendingOutboxCount = 0,
    this.syncError,
  });

  List<MusicTrack> get allTracks {
    final seen = <String>{};
    final result = <MusicTrack>[];
    for (final t in [
      ...likedTracks,
      ...recentlyPlayed,
    ]) {
      if (seen.add(t.id)) {
        result.add(t);
      }
    }
    return result;
  }

  bool isTrackLiked(String trackId) =>
      likedTracks.any((t) => t.id == trackId);

  bool isYoutubePlaylistSaved(String browseId) =>
      savedYoutubePlaylists.any((p) => p.browseId == browseId);

  bool isTrackDownloaded(String trackId) =>
      downloadedTracks.any((t) => t.id == trackId);

  bool isTrackInSpeedDial(String trackId) =>
      speedDialTracks.any((t) => t.id == trackId);

  LibraryState copyWith({
    List<MusicTrack>? likedTracks,
    List<PlaylistModel>? userPlaylists,
    List<YouTubePlaylistPreview>? savedYoutubePlaylists,
    List<MusicTrack>? downloadedTracks,
    List<MusicTrack>? localDeviceTracks,
    List<MusicTrack>? speedDialTracks,
    List<MusicTrack>? recentlyPlayed,
    List<ListeningHistoryEntry>? listeningHistory,
    int? historyPage,
    int? historyTotal,
    bool? hasMoreHistory,
    bool? isLoadingMoreHistory,
    List<SearchHistoryItem>? searchHistory,
    List<ArtistProfile>? artistsList,
    bool? hasCreatedAccount,
    String? userDisplayName,
    String? userBio,
    String? userAvatarUrl,
    bool? isSyncingCloud,
    int? pendingOutboxCount,
    String? syncError,
    bool clearSyncError = false,
  }) {
    return LibraryState(
      likedTracks: likedTracks ?? this.likedTracks,
      userPlaylists: userPlaylists ?? this.userPlaylists,
      savedYoutubePlaylists:
          savedYoutubePlaylists ?? this.savedYoutubePlaylists,
      downloadedTracks: downloadedTracks ?? this.downloadedTracks,
      localDeviceTracks: localDeviceTracks ?? this.localDeviceTracks,
      speedDialTracks: speedDialTracks ?? this.speedDialTracks,
      recentlyPlayed: recentlyPlayed ?? this.recentlyPlayed,
      listeningHistory: listeningHistory ?? this.listeningHistory,
      historyPage: historyPage ?? this.historyPage,
      historyTotal: historyTotal ?? this.historyTotal,
      hasMoreHistory: hasMoreHistory ?? this.hasMoreHistory,
      isLoadingMoreHistory: isLoadingMoreHistory ?? this.isLoadingMoreHistory,
      searchHistory: searchHistory ?? this.searchHistory,
      artistsList: artistsList ?? this.artistsList,
      hasCreatedAccount: hasCreatedAccount ?? this.hasCreatedAccount,
      userDisplayName: userDisplayName ?? this.userDisplayName,
      userBio: userBio ?? this.userBio,
      userAvatarUrl: userAvatarUrl ?? this.userAvatarUrl,
      isSyncingCloud: isSyncingCloud ?? this.isSyncingCloud,
      pendingOutboxCount: pendingOutboxCount ?? this.pendingOutboxCount,
      syncError: clearSyncError ? null : (syncError ?? this.syncError),
    );
  }
}

class LocalLibraryNotifier extends StateNotifier<LibraryState> {
  final Ref? _ref;
  final math.Random _random = math.Random();
  static const String _profileBoxName = 'qt_profile_box';

  String? _activeUserId;
  AuthApiClient? _apiClient;
  final List<PendingSyncMutation> _outbox = <PendingSyncMutation>[];
  bool _isFlushingOutbox = false;
  Timer? _retryTimer;
  Timer? _prefsDebounceTimer;

  LocalLibraryNotifier([this._ref]) : super(_initialStateFromHive());

  String _generateUuidV4() {
    final bytes = List<int>.generate(16, (_) => _random.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    String hex(int b) => b.toRadixString(16).padLeft(2, '0');
    final h = bytes.map(hex).join();
    return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20, 32)}';
  }

  static LibraryState _initialStateFromHive() {
    bool created = false;
    String displayName = 'Listener';
    String bio = 'Music Lover';
    String avatarUrl = '';

    try {
      if (Hive.isBoxOpen(_profileBoxName)) {
        final box = Hive.box<dynamic>(_profileBoxName);
        created = box.get('hasCreatedAccount') == true;
        final savedName = box.get('userDisplayName')?.toString();
        if (savedName != null && savedName.trim().isNotEmpty) {
          displayName = savedName.trim();
        }
        final savedBio = box.get('userBio')?.toString();
        if (savedBio != null && savedBio.trim().isNotEmpty) {
          bio = savedBio.trim();
        }
        final savedAvatar = box.get('userAvatarUrl')?.toString();
        if (savedAvatar != null) {
          avatarUrl = savedAvatar;
        }
      }
    } catch (_) {}

    return LibraryState(
      likedTracks: const [],
      userPlaylists: const [],
      downloadedTracks: const [],
      localDeviceTracks: const [],
      speedDialTracks: const [],
      recentlyPlayed: const [],
      hasCreatedAccount: created,
      userDisplayName: displayName,
      userBio: bio,
      userAvatarUrl: avatarUrl,
    );
  }

  static Future<void> initPersistence() async {
    try {
      await Hive.initFlutter();
      await Hive.openBox<dynamic>(_profileBoxName);
    } catch (_) {}
  }

  String get _cacheKey => 'user_cache_${_activeUserId ?? 'local'}';
  String get _outboxKey => 'user_outbox_${_activeUserId ?? 'local'}';

  void _saveProfileAndCacheToHive() {
    try {
      if (!Hive.isBoxOpen(_profileBoxName)) return;
      final box = Hive.box<dynamic>(_profileBoxName);
      box.put('hasCreatedAccount', state.hasCreatedAccount);
      box.put('userDisplayName', state.userDisplayName);
      box.put('userBio', state.userBio);
      box.put('userAvatarUrl', state.userAvatarUrl);

      final snapshot = <String, dynamic>{
        'favorites': state.likedTracks.map((t) => t.toJson()).toList(),
        'playlists': state.userPlaylists.map((p) => p.toJson()).toList(),
        'savedYoutubePlaylists':
            state.savedYoutubePlaylists.map((p) => p.toJson()).toList(),
        'recentlyPlayed': state.recentlyPlayed.map((t) => t.toJson()).toList(),
        'listeningHistory':
            state.listeningHistory.take(60).map((h) => h.toJson()).toList(),
        'historyTotal': state.historyTotal,
        'searchHistory':
            state.searchHistory.take(30).map((s) => s.toJson()).toList(),
      };
      box.put(_cacheKey, jsonEncode(snapshot));
      box.put(
        _outboxKey,
        jsonEncode(_outbox.map((m) => m.toJson()).toList()),
      );
    } catch (_) {}
  }

  void _restoreFromLocalUserCache(String userId) {
    try {
      if (!Hive.isBoxOpen(_profileBoxName)) return;
      final box = Hive.box<dynamic>(_profileBoxName);

      _outbox.clear();
      final rawOutbox = box.get('user_outbox_$userId')?.toString();
      if (rawOutbox != null && rawOutbox.isNotEmpty) {
        final decodedOutbox = jsonDecode(rawOutbox);
        if (decodedOutbox is List) {
          for (final item in decodedOutbox) {
            if (item is Map<dynamic, dynamic>) {
              _outbox.add(
                PendingSyncMutation.fromJson(Map<String, dynamic>.from(item)),
              );
            }
          }
        }
      }

      final rawCache = box.get('user_cache_$userId')?.toString();
      if (rawCache != null && rawCache.isNotEmpty) {
        final map = jsonDecode(rawCache) as Map<String, dynamic>;
        _applySnapshotMap(map, fromCloud: false);
      } else {
        state = state.copyWith(
          likedTracks: const [],
          userPlaylists: const [],
          savedYoutubePlaylists: const [],
          recentlyPlayed: const [],
          listeningHistory: const [],
          searchHistory: const [],
          historyPage: 1,
          historyTotal: 0,
          hasMoreHistory: false,
          pendingOutboxCount: _outbox.length,
        );
      }
    } catch (_) {}
  }

  /// Binds the authenticated user's ID and API client, restores local cache immediately,
  /// flushes any pending offline mutations, and syncs authoritative cloud data from PostgreSQL.
  Future<void> bindAuthenticatedUser({
    required String userId,
    required AuthApiClient apiClient,
  }) async {
    final changedUser = _activeUserId != userId;
    _activeUserId = userId;
    _apiClient = apiClient;

    if (changedUser) {
      _restoreFromLocalUserCache(userId);
    }

    _retryTimer?.cancel();
    _retryTimer = Timer.periodic(const Duration(seconds: 25), (_) {
      if (mounted && _outbox.isNotEmpty && _apiClient != null) {
        unawaited(syncWithCloud());
      }
    });

    await syncWithCloud();
  }

  /// Synchronizes pending offline mutations with PostgreSQL and pulls fresh cloud state.
  Future<void> syncWithCloud() async {
    final client = _apiClient;
    final userId = _activeUserId;
    if (client == null || userId == null || !mounted || _isFlushingOutbox) {
      return;
    }

    _isFlushingOutbox = true;
    state = state.copyWith(isSyncingCloud: true, clearSyncError: true);

    try {
      if (_outbox.isNotEmpty) {
        final batchPayload = _outbox.map((m) => m.toJson()).toList();
        final res = await client.dio.post<Map<String, dynamic>>(
          '/api/sync/batch',
          data: <String, dynamic>{'mutations': batchPayload},
        );
        final body = res.data;
        if (body != null) {
          final processed = (body['processedIds'] as List<dynamic>?)
                  ?.map((e) => e.toString())
                  .toSet() ??
              <String>{};
          _outbox.removeWhere((m) => processed.contains(m.id));
          if (body['snapshot'] is Map<String, dynamic>) {
            _applySnapshotMap(
              body['snapshot'] as Map<String, dynamic>,
              fromCloud: true,
            );
          }
        }
      } else {
        final res =
            await client.dio.get<Map<String, dynamic>>('/api/sync/bootstrap');
        if (res.data != null) {
          _applySnapshotMap(res.data!, fromCloud: true);
        }
      }

      if (mounted) {
        state = state.copyWith(
          isSyncingCloud: false,
          pendingOutboxCount: _outbox.length,
          clearSyncError: true,
        );
        _saveProfileAndCacheToHive();
      }
    } on DioException catch (_) {
      if (mounted) {
        state = state.copyWith(
          isSyncingCloud: false,
          pendingOutboxCount: _outbox.length,
          syncError: 'Offline mode — changes will sync automatically.',
        );
      }
    } catch (_) {
      if (mounted) {
        state = state.copyWith(
          isSyncingCloud: false,
          pendingOutboxCount: _outbox.length,
        );
      }
    } finally {
      _isFlushingOutbox = false;
    }
  }

  void _applySnapshotMap(
    Map<String, dynamic> data, {
    required bool fromCloud,
  }) {
    if (!mounted) return;
    final favsRaw = data['favorites'];
    final favs = favsRaw is List
        ? favsRaw
            .whereType<Map<dynamic, dynamic>>()
            .map((m) => MusicTrack.fromJson(Map<String, dynamic>.from(m)))
            .toList()
        : state.likedTracks;

    final playlistsRaw = data['playlists'];
    final playlists = playlistsRaw is List
        ? playlistsRaw
            .whereType<Map<dynamic, dynamic>>()
            .map(
              (m) => PlaylistModel.fromJson(
                Map<String, dynamic>.from(m),
                fallbackAuthor: state.userDisplayName,
              ),
            )
            .toList()
        : state.userPlaylists;

    final savedYtRaw = data['savedYoutubePlaylists'];
    final savedYt = savedYtRaw is List
        ? savedYtRaw
            .whereType<Map<dynamic, dynamic>>()
            .map((m) =>
                YouTubePlaylistPreview.fromJson(Map<String, dynamic>.from(m)))
            .toList()
        : state.savedYoutubePlaylists;

    final recentRaw = data['recentlyPlayed'];
    final recent = recentRaw is List
        ? recentRaw
            .whereType<Map<dynamic, dynamic>>()
            .map((m) => MusicTrack.fromJson(Map<String, dynamic>.from(m)))
            .toList()
        : state.recentlyPlayed;

    List<ListeningHistoryEntry> historyItems = state.listeningHistory;
    int historyTotal = state.historyTotal;
    final lh = data['listeningHistory'];
    if (lh is Map<dynamic, dynamic>) {
      final rawItems = lh['items'];
      if (rawItems is List) {
        historyItems = rawItems
            .whereType<Map<dynamic, dynamic>>()
            .map((m) =>
                ListeningHistoryEntry.fromJson(Map<String, dynamic>.from(m)))
            .toList();
      }
      historyTotal = (lh['total'] as num?)?.toInt() ?? historyItems.length;
    } else if (lh is List) {
      historyItems = lh
          .whereType<Map<dynamic, dynamic>>()
          .map((m) =>
              ListeningHistoryEntry.fromJson(Map<String, dynamic>.from(m)))
          .toList();
      historyTotal = (data['historyTotal'] as num?)?.toInt() ?? historyItems.length;
    }

    final searchRaw = data['searchHistory'];
    final searches = searchRaw is List
        ? searchRaw
            .whereType<Map<dynamic, dynamic>>()
            .map((m) => SearchHistoryItem.fromJson(Map<String, dynamic>.from(m)))
            .toList()
        : state.searchHistory;

    state = state.copyWith(
      likedTracks: favs,
      userPlaylists: playlists,
      savedYoutubePlaylists: savedYt,
      recentlyPlayed: recent,
      listeningHistory: historyItems,
      historyPage: 1,
      historyTotal: historyTotal,
      hasMoreHistory: historyItems.length < historyTotal,
      searchHistory: searches,
      pendingOutboxCount: _outbox.length,
    );

    if (fromCloud && data['preferences'] is Map<dynamic, dynamic>) {
      _restoreCloudPreferences(
        Map<String, dynamic>.from(data['preferences'] as Map<dynamic, dynamic>),
      );
    }
  }

  void _restoreCloudPreferences(Map<String, dynamic> prefs) {
    final ref = _ref;
    if (ref == null) return;
    try {
      final eqCtrl = ref.read(equalizerProvider.notifier);
      List<double>? parsedBands;
      if (prefs['eqBandsJson'] is String) {
        final decoded = jsonDecode(prefs['eqBandsJson'] as String);
        if (decoded is List && decoded.length == 10) {
          parsedBands = decoded.map((e) => (e as num).toDouble()).toList();
        }
      }
      eqCtrl.applyCloudPreferences(
        isEnabled: prefs['eqEnabled'] is bool ? prefs['eqEnabled'] as bool : null,
        presetName: prefs['eqPreset'] is String ? prefs['eqPreset'] as String : null,
        bandLevelsDb: parsedBands,
        bassBoostStrength: prefs['bassBoostStrength'] is num
            ? (prefs['bassBoostStrength'] as num).toInt()
            : null,
        virtualizerStrength: prefs['virtualizerStrength'] is num
            ? (prefs['virtualizerStrength'] as num).toInt()
            : null,
        loudnessGainMb: prefs['loudnessGainMb'] is num
            ? (prefs['loudnessGainMb'] as num).toInt()
            : null,
        preampDb: prefs['preampDb'] is num
            ? (prefs['preampDb'] as num).toDouble()
            : null,
        volumeNormalization: prefs['volumeNormalization'] is bool
            ? prefs['volumeNormalization'] as bool
            : null,
      );

      final playerState = ref.read(qtPlayerProvider);
      if (!playerState.isPlaying && prefs['lastTrackJson'] is String) {
        final rawTrack = jsonDecode(prefs['lastTrackJson'] as String);
        if (rawTrack is Map<String, dynamic>) {
          final restoredTrack = MusicTrack.fromJson(rawTrack);
          List<MusicTrack>? restoredQueue;
          if (prefs['lastQueueJson'] is String) {
            final rawQ = jsonDecode(prefs['lastQueueJson'] as String);
            if (rawQ is List && rawQ.isNotEmpty) {
              restoredQueue = rawQ
                  .whereType<Map<dynamic, dynamic>>()
                  .map((m) => MusicTrack.fromJson(Map<String, dynamic>.from(m)))
                  .toList();
            }
          }
          final lastPosMs = (prefs['lastPositionMs'] as num?)?.toInt() ?? 0;
          ref.read(qtPlayerProvider.notifier).restoreSavedSessionTrack(
                track: restoredTrack,
                queue: restoredQueue,
                position: Duration(milliseconds: lastPosMs.clamp(0, 3600000)),
              );
        }
      }
    } catch (_) {}
  }

  void _enqueueMutation(String type, Map<String, dynamic> payload) {
    if (_activeUserId == null) {
      _saveProfileAndCacheToHive();
      return;
    }
    _outbox.add(
      PendingSyncMutation(
        id: _generateUuidV4(),
        type: type,
        payload: payload,
        createdAt: DateTime.now().toIso8601String(),
      ),
    );
    state = state.copyWith(pendingOutboxCount: _outbox.length);
    _saveProfileAndCacheToHive();
    unawaited(syncWithCloud());
  }

  String get _lastSessionKey =>
      'last_session_${_activeUserId ?? 'local'}';

  /// Persists the last played track, queue, and position locally to Hive so
  /// reopening the app restores the mini-player immediately without auto-playing.
  void saveLastPlayedSession({
    required MusicTrack track,
    required List<MusicTrack> queue,
    required int positionMs,
  }) {
    try {
      if (!Hive.isBoxOpen(_profileBoxName)) return;
      final box = Hive.box<dynamic>(_profileBoxName);
      final sanitizedTrack = track.copyWith(
        streamUrl: track.persistedStreamLocator,
      );
      final sanitizedQueue = queue
          .take(30)
          .map((t) => t.copyWith(streamUrl: t.persistedStreamLocator).toJson())
          .toList();
      final payload = jsonEncode(<String, dynamic>{
        'track': sanitizedTrack.toJson(),
        'queue': sanitizedQueue,
        'positionMs': positionMs.clamp(0, 3600000),
      });
      box.put(_lastSessionKey, payload);
      // Also write fallback global key so pre-auth / cold launch restores cleanly
      box.put('last_session_latest', payload);
    } catch (_) {}
  }

  /// Restores the last played track from local Hive storage into `qtPlayerProvider`
  /// without auto-playing, and prefetches its YouTube stream URL silently.
  void restoreLocalLastPlayedSession() {
    final ref = _ref;
    if (ref == null) return;
    try {
      if (!Hive.isBoxOpen(_profileBoxName)) return;
      final box = Hive.box<dynamic>(_profileBoxName);
      final playerState = ref.read(qtPlayerProvider);
      if (playerState.isPlaying ||
          (playerState.hasPlaybackStarted && playerState.currentTrack != null)) {
        return;
      }

      final raw = box.get(_lastSessionKey)?.toString() ??
          box.get('last_session_latest')?.toString();
      if (raw == null || raw.isEmpty) return;

      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return;
      final rawTrack = decoded['track'];
      if (rawTrack is! Map<dynamic, dynamic>) return;

      final restoredTrack =
          MusicTrack.fromJson(Map<String, dynamic>.from(rawTrack));
      List<MusicTrack>? restoredQueue;
      final rawQueue = decoded['queue'];
      if (rawQueue is List && rawQueue.isNotEmpty) {
        restoredQueue = rawQueue
            .whereType<Map<dynamic, dynamic>>()
            .map((m) => MusicTrack.fromJson(Map<String, dynamic>.from(m)))
            .toList();
      }
      final posMs = (decoded['positionMs'] as num?)?.toInt() ?? 0;

      ref.read(qtPlayerProvider.notifier).restoreSavedSessionTrack(
            track: restoredTrack,
            queue: restoredQueue,
            position: Duration(milliseconds: posMs.clamp(0, 3600000)),
          );
    } catch (_) {}
  }

  /// Schedules a debounced cloud preferences sync (EQ, streaming quality, active queue & position).
  void schedulePreferencesSync() {
    if (_activeUserId == null || _ref == null) return;
    _prefsDebounceTimer?.cancel();
    _prefsDebounceTimer = Timer(const Duration(seconds: 2), () {
      if (!mounted || _activeUserId == null) return;
      final eq = _ref.read(equalizerProvider);
      final player = _ref.read(qtPlayerProvider);
      _enqueueMutation('UPDATE_PREFERENCES', <String, dynamic>{
        'wifiQuality': player.wifiQuality.name,
        'mobileQuality': player.mobileQuality.name,
        'eqEnabled': eq.isEnabled,
        'eqPreset': eq.activePreset,
        'eqBands': eq.bandLevelsDb,
        'bassBoostStrength': eq.bassBoostStrength,
        'virtualizerStrength': eq.virtualizerStrength,
        'loudnessGainMb': eq.loudnessGainMb,
        'preampDb': eq.preampDb,
        'volumeNormalization': eq.volumeNormalization,
        'lastQueue': player.queue.take(30).map((t) => t.toJson()).toList(),
        if (player.currentTrack != null)
          'lastTrack': player.currentTrack!.toJson(),
        'lastPositionMs': player.position.inMilliseconds,
      });
    });
  }

  void completeAccountSetup({
    required String displayName,
    String? avatarPath,
    String? bio,
  }) {
    final cleanName =
        displayName.trim().isEmpty ? 'Listener' : displayName.trim();
    state = state.copyWith(
      hasCreatedAccount: true,
      userDisplayName: cleanName,
      userAvatarUrl: avatarPath ?? state.userAvatarUrl,
      userBio:
          (bio != null && bio.trim().isNotEmpty) ? bio.trim() : state.userBio,
    );
    _saveProfileAndCacheToHive();
  }

  /// Clears active UI memory on logout WITHOUT deleting cloud user data!
  void signOutToWelcome() {
    _retryTimer?.cancel();
    _prefsDebounceTimer?.cancel();
    _activeUserId = null;
    _apiClient = null;
    _outbox.clear();
    state = const LibraryState(
      likedTracks: [],
      userPlaylists: [],
      savedYoutubePlaylists: [],
      downloadedTracks: [],
      localDeviceTracks: [],
      speedDialTracks: [],
      recentlyPlayed: [],
      listeningHistory: [],
      searchHistory: [],
      hasCreatedAccount: false,
    );
    try {
      if (Hive.isBoxOpen(_profileBoxName)) {
        Hive.box<dynamic>(_profileBoxName).put('hasCreatedAccount', false);
      }
    } catch (_) {}
  }

  void updateProfile({
    String? displayName,
    String? bio,
    String? avatarUrl,
  }) {
    state = state.copyWith(
      userDisplayName: (displayName != null && displayName.trim().isNotEmpty)
          ? displayName.trim()
          : state.userDisplayName,
      userBio: bio?.trim() ?? state.userBio,
      userAvatarUrl: avatarUrl?.trim() ?? state.userAvatarUrl,
    );
    _saveProfileAndCacheToHive();
  }

  void toggleLike(MusicTrack track) {
    final exists = state.likedTracks.any((t) => t.id == track.id);
    final updatedLiked = exists
        ? state.likedTracks.where((t) => t.id != track.id).toList()
        : [track.copyWith(isLiked: true), ...state.likedTracks];

    state = state.copyWith(likedTracks: updatedLiked);
    if (exists) {
      _enqueueMutation('UNLIKE_SONG', <String, dynamic>{'songId': track.id});
    } else {
      _enqueueMutation('LIKE_SONG', <String, dynamic>{'track': track.toJson()});
    }
  }

  void toggleSaveYoutubePlaylist(YouTubePlaylistPreview preview) {
    final exists =
        state.savedYoutubePlaylists.any((p) => p.browseId == preview.browseId);
    final updated = exists
        ? state.savedYoutubePlaylists
            .where((p) => p.browseId != preview.browseId)
            .toList()
        : [preview, ...state.savedYoutubePlaylists];

    state = state.copyWith(savedYoutubePlaylists: updated);
    if (exists) {
      _enqueueMutation('UNSAVE_YT_PLAYLIST', <String, dynamic>{
        'youtubePlaylistId': preview.browseId,
      });
    } else {
      _enqueueMutation('SAVE_YT_PLAYLIST', preview.toJson());
    }
  }

  PlaylistModel createPlaylist(String title, String description) {
    final cleanTitle = title.trim().isEmpty ? 'My Playlist' : title.trim();
    final cleanDesc = description.trim();
    final playlistUuid = _generateUuidV4();
    final cover = state.allTracks.isNotEmpty ? state.allTracks.first.coverUrl : '';

    final newPlaylist = PlaylistModel(
      id: playlistUuid,
      title: cleanTitle,
      author: state.userDisplayName,
      description: cleanDesc,
      coverUrl: cover,
      accentColorHex: 0xFFFFFFFF,
      tracks: const [],
      isCurated: false,
      likeCount: 0,
      commentCount: 0,
    );

    state = state.copyWith(
      userPlaylists: [newPlaylist, ...state.userPlaylists],
    );
    _enqueueMutation('CREATE_PLAYLIST', <String, dynamic>{
      'id': playlistUuid,
      'title': cleanTitle,
      'description': cleanDesc,
      'coverUrl': cover,
    });
    return newPlaylist;
  }

  void updatePlaylistDetails(
    String playlistId, {
    required String title,
    String? description,
  }) {
    final cleanTitle = title.trim();
    if (cleanTitle.isEmpty) return;

    final updatedList = state.userPlaylists.map((playlist) {
      if (playlist.id != playlistId) return playlist;
      return playlist.copyWith(
        title: cleanTitle,
        description: description?.trim() ?? playlist.description,
      );
    }).toList();

    state = state.copyWith(userPlaylists: updatedList);
    _enqueueMutation('UPDATE_PLAYLIST', <String, dynamic>{
      'playlistId': playlistId,
      'title': cleanTitle,
      if (description != null) 'description': description.trim(),
    });
  }

  void reorderPlaylistTracks(String playlistId, int oldIndex, int newIndex) {
    List<String>? newOrderIds;
    final updatedList = state.userPlaylists.map((playlist) {
      if (playlist.id != playlistId) return playlist;
      final copy = List<MusicTrack>.from(playlist.tracks);
      if (oldIndex < 0 || oldIndex >= copy.length) return playlist;
      var adjNew = newIndex;
      if (adjNew > oldIndex) adjNew -= 1;
      adjNew = adjNew.clamp(0, copy.length - 1);
      final moved = copy.removeAt(oldIndex);
      copy.insert(adjNew, moved);
      newOrderIds = copy.map((t) => t.id).toList();
      return playlist.copyWith(
        tracks: copy,
        coverUrl: copy.isNotEmpty ? copy.first.coverUrl : playlist.coverUrl,
      );
    }).toList();

    state = state.copyWith(userPlaylists: updatedList);
    if (newOrderIds != null) {
      _enqueueMutation('UPDATE_PLAYLIST', <String, dynamic>{
        'playlistId': playlistId,
        'orderedExternalSongIds': newOrderIds,
      });
    }
  }

  void addTrackToPlaylist(String playlistId, MusicTrack track) {
    bool didAdd = false;
    final updatedList = state.userPlaylists.map((playlist) {
      if (playlist.id != playlistId) return playlist;
      if (playlist.tracks.any((t) => t.id == track.id)) return playlist;
      didAdd = true;
      final nextTracks = [...playlist.tracks, track];
      return playlist.copyWith(
        tracks: nextTracks,
        coverUrl:
            playlist.coverUrl.isEmpty ? track.coverUrl : playlist.coverUrl,
      );
    }).toList();

    if (!didAdd) return;
    state = state.copyWith(userPlaylists: updatedList);
    _enqueueMutation('ADD_PLAYLIST_SONG', <String, dynamic>{
      'playlistId': playlistId,
      'track': track.toJson(),
    });
  }

  void removeTrackFromPlaylist(String playlistId, String trackId) {
    final updatedList = state.userPlaylists.map((playlist) {
      if (playlist.id != playlistId) return playlist;
      final nextTracks =
          playlist.tracks.where((t) => t.id != trackId).toList();
      return playlist.copyWith(tracks: nextTracks);
    }).toList();

    state = state.copyWith(userPlaylists: updatedList);
    _enqueueMutation('REMOVE_PLAYLIST_SONG', <String, dynamic>{
      'playlistId': playlistId,
      'songId': trackId,
    });
  }

  void toggleTrackInPlaylist(String playlistId, MusicTrack track) {
    final target =
        state.userPlaylists.where((p) => p.id == playlistId).firstOrNull;
    if (target == null) return;
    final alreadyIn = target.tracks.any((t) => t.id == track.id);
    if (alreadyIn) {
      removeTrackFromPlaylist(playlistId, track.id);
    } else {
      addTrackToPlaylist(playlistId, track);
    }
  }

  void deletePlaylist(String playlistId) {
    state = state.copyWith(
      userPlaylists:
          state.userPlaylists.where((p) => p.id != playlistId).toList(),
    );
    _enqueueMutation('DELETE_PLAYLIST', <String, dynamic>{
      'playlistId': playlistId,
    });
  }

  void toggleDownload(MusicTrack track) {
    final exists = state.downloadedTracks.any((t) => t.id == track.id);
    final updated = exists
        ? state.downloadedTracks.where((t) => t.id != track.id).toList()
        : [track.copyWith(isDownloaded: true), ...state.downloadedTracks];

    state = state.copyWith(downloadedTracks: updated);
  }

  void recordRecentlyPlayed(MusicTrack track, {int positionMs = 0}) {
    final now = DateTime.now();
    final updatedRecent = [
      track,
      ...state.recentlyPlayed.where((t) => t.id != track.id),
    ].take(20).toList();

    // Deduplicate rapid consecutive plays of the same song in local history too
    List<ListeningHistoryEntry> nextHistory;
    if (state.listeningHistory.isNotEmpty &&
        state.listeningHistory.first.track.id == track.id &&
        now.difference(state.listeningHistory.first.playedAt).inSeconds.abs() <
            45) {
      final first = state.listeningHistory.first;
      nextHistory = [
        ListeningHistoryEntry(
          id: first.id,
          track: track,
          playedAt: now,
          positionMs: positionMs,
        ),
        ...state.listeningHistory.skip(1),
      ];
    } else {
      nextHistory = [
        ListeningHistoryEntry(
          id: _generateUuidV4(),
          track: track,
          playedAt: now,
          positionMs: positionMs,
        ),
        ...state.listeningHistory,
      ];
    }

    state = state.copyWith(
      recentlyPlayed: updatedRecent,
      listeningHistory: nextHistory,
      historyTotal: math.max(state.historyTotal, nextHistory.length),
    );

    _enqueueMutation('RECORD_HISTORY', <String, dynamic>{
      'track': track.toJson(),
      'positionMs': positionMs,
      'playedAt': now.toIso8601String(),
    });
    schedulePreferencesSync();
  }

  Future<void> loadMoreListeningHistory() async {
    final client = _apiClient;
    if (client == null ||
        state.isLoadingMoreHistory ||
        !state.hasMoreHistory) {
      return;
    }

    final nextPage = state.historyPage + 1;
    state = state.copyWith(isLoadingMoreHistory: true);
    try {
      final res = await client.dio.get<Map<String, dynamic>>(
        '/api/sync/history',
        queryParameters: <String, dynamic>{
          'page': nextPage,
          'limit': 25,
        },
      );
      final body = res.data;
      if (body != null && body['items'] is List && mounted) {
        final incoming = (body['items'] as List)
            .whereType<Map<dynamic, dynamic>>()
            .map((m) =>
                ListeningHistoryEntry.fromJson(Map<String, dynamic>.from(m)))
            .toList();
        final existingIds = state.listeningHistory.map((e) => e.id).toSet();
        final merged = [
          ...state.listeningHistory,
          ...incoming.where((e) => existingIds.add(e.id)),
        ];
        final total = (body['total'] as num?)?.toInt() ?? merged.length;
        state = state.copyWith(
          listeningHistory: merged,
          historyPage: nextPage,
          historyTotal: total,
          hasMoreHistory: body['hasMore'] == true,
          isLoadingMoreHistory: false,
        );
        return;
      }
    } catch (_) {}
    if (mounted) {
      state = state.copyWith(isLoadingMoreHistory: false);
    }
  }

  void removeListeningHistoryEntry(String entryId) {
    final nextHistory =
        state.listeningHistory.where((h) => h.id != entryId).toList();
    final seenRecent = <String>{};
    final nextRecent = <MusicTrack>[];
    for (final h in nextHistory) {
      if (seenRecent.add(h.track.id)) {
        nextRecent.add(h.track);
        if (nextRecent.length >= 20) break;
      }
    }

    state = state.copyWith(
      listeningHistory: nextHistory,
      recentlyPlayed: nextRecent,
      historyTotal: math.max(0, state.historyTotal - 1),
    );
    _enqueueMutation('DELETE_HISTORY_ITEM', <String, dynamic>{
      'historyId': entryId,
    });
  }

  void clearListeningHistory() {
    state = state.copyWith(
      listeningHistory: const [],
      recentlyPlayed: const [],
      historyPage: 1,
      historyTotal: 0,
      hasMoreHistory: false,
    );
    _enqueueMutation('CLEAR_HISTORY', const <String, dynamic>{});
  }

  void recordSearchQuery(String query, {MusicTrack? track}) {
    final clean = query.trim();
    if (clean.length < 2) return;
    final now = DateTime.now();
    final entry = SearchHistoryItem(
      id: _generateUuidV4(),
      query: clean,
      track: track,
      searchedAt: now,
    );
    final updated = [
      entry,
      ...state.searchHistory
          .where((s) => s.query.toLowerCase() != clean.toLowerCase()),
    ].take(25).toList();

    state = state.copyWith(searchHistory: updated);
    _enqueueMutation('ADD_SEARCH_HISTORY', <String, dynamic>{
      'query': clean,
      if (track != null) 'track': track.toJson(),
    });
  }

  void removeSearchHistoryItem(String idOrQuery) {
    final updated = state.searchHistory
        .where((s) =>
            s.id != idOrQuery &&
            s.query.toLowerCase() != idOrQuery.toLowerCase())
        .toList();
    state = state.copyWith(searchHistory: updated);
    _enqueueMutation('DELETE_SEARCH_HISTORY', <String, dynamic>{
      'idOrQuery': idOrQuery,
    });
  }

  void clearSearchHistory() {
    state = state.copyWith(searchHistory: const []);
    _enqueueMutation('CLEAR_SEARCH_HISTORY', const <String, dynamic>{});
  }

  @override
  void dispose() {
    _retryTimer?.cancel();
    _prefsDebounceTimer?.cancel();
    super.dispose();
  }
}

final libraryProvider =
    StateNotifierProvider<LocalLibraryNotifier, LibraryState>((ref) {
  return LocalLibraryNotifier(ref);
});
