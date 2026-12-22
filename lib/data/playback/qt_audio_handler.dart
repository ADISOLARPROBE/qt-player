import 'dart:async';
import 'dart:io';
import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';

import '../../core/theme/artwork_palette.dart';
import '../addons/addon_resolver.dart';
import '../discord/discord_rpc_service.dart';
import '../models/music_track.dart';
import '../youtube/youtube_audio_service.dart';
import '../youtube/youtube_music_service.dart';
import 'equalizer_manager.dart';
import 'local_library_service.dart';
import 'system_media_notification_handler.dart';

/// Playback repeat mode (`off`, `all`, `one`).
enum RepeatModeState {
  off,
  all,
  one;

  String get label {
    switch (this) {
      case RepeatModeState.off:
        return 'Off';
      case RepeatModeState.all:
        return 'Repeat All';
      case RepeatModeState.one:
        return 'Repeat One';
    }
  }
}

/// Audio stream quality tier (`Low 96kbps`, `Normal 160kbps`, `High 320kbps AAC`, `Lossless 24-bit FLAC`).
enum AudioQualityTier {
  low96('Low 96kbps', 'AAC', 96, 16, 44100, false),
  normal160('Normal 160kbps', 'AAC', 160, 16, 44100, false),
  high320('High 320kbps AAC', 'AAC', 320, 16, 48000, false),
  losslessFlac('Lossless 24-bit FLAC', 'FLAC', 1411, 24, 96000, true);

  final String label;
  final String codec;
  final int targetBitrateKbps;
  final int bitDepth;
  final int sampleRateHz;
  final bool isLossless;

  const AudioQualityTier(
    this.label,
    this.codec,
    this.targetBitrateKbps,
    this.bitDepth,
    this.sampleRateHz,
    this.isLossless,
  );

  String get displayName => label;
  int get bitrateKbps => targetBitrateKbps;

  StreamQualityInfo toStreamQualityInfo() => StreamQualityInfo(
        codec: codec,
        bitrateKbps: targetBitrateKbps,
        bitDepth: bitDepth,
        sampleRateHz: sampleRateHz,
        isLossless: isLossless,
      );
}

/// Complete immutable UI state for QT Player's unified audio playback pipeline.
@immutable
class PlayerUiState {
  final MusicTrack? currentTrack;
  final List<MusicTrack> queue;
  final List<MusicTrack> history;
  final bool isPlaying;
  final bool isBuffering;
  final bool isResolvingStream;
  final String? playbackError;
  final bool enableAudioDiskCache;
  final Duration position;
  final Duration duration;
  final Duration bufferedPosition;
  final bool isShuffleEnabled;
  final RepeatModeState repeatMode;
  final bool isCanvasEnabled;
  final Duration? sleepTimerRemaining;
  final String sleepTimerLabel;
  final StreamQualityInfo activeStreamQuality;
  final AudioQualityTier wifiQuality;
  final AudioQualityTier mobileQuality;
  final bool directSourceAddonEnabled;
  final double playbackVolume;
  final bool hasPlaybackStarted;

  const PlayerUiState({
    required this.currentTrack,
    required this.queue,
    this.history = const [],
    this.isPlaying = false,
    this.isBuffering = false,
    this.isResolvingStream = false,
    this.playbackError,
    this.enableAudioDiskCache = false,
    this.hasPlaybackStarted = false,
    this.position = const Duration(seconds: 28),
    this.duration = const Duration(minutes: 2, seconds: 43),
    this.bufferedPosition = const Duration(minutes: 1, seconds: 25),
    this.isShuffleEnabled = false,
    this.repeatMode = RepeatModeState.off,
    this.isCanvasEnabled = false,
    this.sleepTimerRemaining,
    this.sleepTimerLabel = 'Off',
    this.activeStreamQuality = const StreamQualityInfo(
      codec: 'FLAC',
      bitrateKbps: 1411,
      bitDepth: 24,
      sampleRateHz: 96000,
      isLossless: true,
    ),
    this.wifiQuality = AudioQualityTier.losslessFlac,
    this.mobileQuality = AudioQualityTier.high320,
    this.directSourceAddonEnabled = true,
    this.playbackVolume = 1.0,
  });

  bool get isLoadingAudio => isResolvingStream || isBuffering;
  bool get hasError => playbackError != null && playbackError!.isNotEmpty;

  /// Normalized progress (`0.0..1.0`) for seek bars and mini-players.
  double get progress {
    final totalMs = duration.inMilliseconds;
    if (totalMs <= 0) return 0.0;
    return (position.inMilliseconds / totalMs).clamp(0.0, 1.0);
  }

  /// Remaining track duration (`duration - position`).
  Duration get remainingDuration {
    final diff = duration - position;
    return diff.isNegative ? Duration.zero : diff;
  }

  /// Whether a sleep timer is currently active.
  bool get hasActiveSleepTimer =>
      sleepTimerLabel != 'Off' &&
      (sleepTimerRemaining != null || sleepTimerLabel == 'End of Track');

  // Compatibility aliases so any consumer screen property access compiles cleanly
  bool get isSleepTimerActive => hasActiveSleepTimer;
  bool get directSourceStreamEnabled => directSourceAddonEnabled;
  double get volume => playbackVolume;
  bool get isShuffled => isShuffleEnabled;
  bool get shuffleEnabled => isShuffleEnabled;
  bool get canvasEnabled => isCanvasEnabled;

  PlayerUiState copyWith({
    MusicTrack? currentTrack,
    List<MusicTrack>? queue,
    List<MusicTrack>? history,
    bool? isPlaying,
    bool? isBuffering,
    bool? isResolvingStream,
    String? playbackError,
    bool clearPlaybackError = false,
    bool? enableAudioDiskCache,
    Duration? position,
    Duration? duration,
    Duration? bufferedPosition,
    bool? isShuffleEnabled,
    RepeatModeState? repeatMode,
    bool? isCanvasEnabled,
    Duration? sleepTimerRemaining,
    bool clearSleepTimerRemaining = false,
    String? sleepTimerLabel,
    StreamQualityInfo? activeStreamQuality,
    AudioQualityTier? wifiQuality,
    AudioQualityTier? mobileQuality,
    bool? directSourceAddonEnabled,
    double? playbackVolume,
    bool? hasPlaybackStarted,
  }) {
    return PlayerUiState(
      currentTrack: currentTrack ?? this.currentTrack,
      queue: queue ?? this.queue,
      history: history ?? this.history,
      isPlaying: isPlaying ?? this.isPlaying,
      isBuffering: isBuffering ?? this.isBuffering,
      isResolvingStream: isResolvingStream ?? this.isResolvingStream,
      playbackError:
          clearPlaybackError ? null : (playbackError ?? this.playbackError),
      enableAudioDiskCache: enableAudioDiskCache ?? this.enableAudioDiskCache,
      hasPlaybackStarted: hasPlaybackStarted ?? this.hasPlaybackStarted,
      position: position ?? this.position,
      duration: duration ?? this.duration,
      bufferedPosition: bufferedPosition ?? this.bufferedPosition,
      isShuffleEnabled: isShuffleEnabled ?? this.isShuffleEnabled,
      repeatMode: repeatMode ?? this.repeatMode,
      isCanvasEnabled: isCanvasEnabled ?? this.isCanvasEnabled,
      sleepTimerRemaining: clearSleepTimerRemaining
          ? null
          : (sleepTimerRemaining ?? this.sleepTimerRemaining),
      sleepTimerLabel: sleepTimerLabel ?? this.sleepTimerLabel,
      activeStreamQuality: activeStreamQuality ?? this.activeStreamQuality,
      wifiQuality: wifiQuality ?? this.wifiQuality,
      mobileQuality: mobileQuality ?? this.mobileQuality,
      directSourceAddonEnabled:
          directSourceAddonEnabled ?? this.directSourceAddonEnabled,
      playbackVolume: playbackVolume ?? this.playbackVolume,
    );
  }
}

/// Primary audio playback controller backed by `just_audio` (`AudioPlayer`),
/// unified Local + YouTube (`YouTubeAudioService`) + Metadata-Matched routing,
/// TTL stream caching with HTTP 403 auto-recovery, background next-track pre-resolution,
/// persistent shuffle queue, and Sleep Timer with smooth volume fade-out.
class QtPlayerController extends StateNotifier<PlayerUiState> {
  final Ref _ref;
  AudioPlayer? _audioPlayer;

  StreamSubscription<Duration>? _positionSub;
  StreamSubscription<Duration?>? _durationSub;
  StreamSubscription<Duration>? _bufferedSub;
  StreamSubscription<PlayerState>? _playerStateSub;

  Timer? _simulatedProgressTimer;
  Timer? _sleepTimer;
  List<MusicTrack> _originalUnshuffledQueue = const [];
  bool _sleepEndOfTrackArmed = false;
  bool _isDisposed = false;

  QtPlayerController(this._ref) : super(_createDefaultState()) {
    _originalUnshuffledQueue = List<MusicTrack>.from(state.queue);
    _bindSystemNotificationHandler();
    _initAudioPlayer();
  }

  void _bindSystemNotificationHandler() {
    final handler = systemMediaNotificationHandler;
    handler?.bindCallbacks(
      onPlay: play,
      onPause: pause,
      onSkipNext: skipNext,
      onSkipPrevious: skipPrevious,
      onSeek: seek,
    );
  }

  void _syncSystemNotification() {
    try {
      final handler = systemMediaNotificationHandler;
      if (handler != null) {
        handler.bindCallbacks(
          onPlay: play,
          onPause: pause,
          onSkipNext: skipNext,
          onSkipPrevious: skipPrevious,
          onSeek: seek,
        );
        handler.syncState(state);
      }
    } catch (_) {}
  }

  static PlayerUiState _createDefaultState() {
    const demos = MusicTrack.demoTracks;
    final initialTrack = demos.isNotEmpty ? demos.first : null;
    return PlayerUiState(
      currentTrack: initialTrack,
      queue: demos,
      history: const [],
      isPlaying: false,
      isBuffering: false,
      position: const Duration(seconds: 28),
      duration:
          initialTrack?.duration ?? const Duration(minutes: 2, seconds: 43),
      bufferedPosition: const Duration(minutes: 1, seconds: 30),
      activeStreamQuality: initialTrack?.qualityInfo ??
          const StreamQualityInfo(
            codec: 'FLAC',
            bitrateKbps: 1411,
            bitDepth: 24,
            sampleRateHz: 96000,
            isLossless: true,
          ),
    );
  }

  StreamSubscription<int?>? _audioSessionSub;
  StreamSubscription<PlaybackEvent>? _playbackEventSub;
  Future<void>? _audioSessionFuture;
  bool _audioSessionReady = false;
  int _playRequestSeq = 0;
  int _recoveredStreamRequestSeq = -1;
  String? _prefetchedNextTrackKey;
  String _lastResolvedStreamUrl = '';
  Map<String, String> _lastResolvedHeaders = const {};
  bool _usingPipeline = false;

  void _initAudioPlayer() {
    try {
      _audioSessionFuture = _configureAudioSession();
      final eqNotifier = _ref.read(equalizerProvider.notifier);
      final pipeline = eqNotifier.createAudioPipeline();
      _usingPipeline = pipeline != null;
      final player = pipeline != null
          ? AudioPlayer(audioPipeline: pipeline)
          : AudioPlayer();
      _audioPlayer = player;
      _attachPlayerListeners(player, eqNotifier: eqNotifier);
    } catch (_) {
      _usingPipeline = false;
      try {
        final plain = AudioPlayer();
        _audioPlayer = plain;
        _attachPlayerListeners(plain);
      } catch (_) {
        // Headless / widget test environments without platform audio channels fall back cleanly
        _audioPlayer = null;
      }
    }
  }

  void _attachPlayerListeners(
    AudioPlayer player, {
    EqualizerNotifier? eqNotifier,
  }) {
    _audioSessionSub?.cancel();
    _positionSub?.cancel();
    _durationSub?.cancel();
    _bufferedSub?.cancel();
    _playerStateSub?.cancel();
    _playbackEventSub?.cancel();

    unawaited(
      player
          .setAndroidAudioAttributes(
            const AndroidAudioAttributes(
              contentType: AndroidAudioContentType.music,
              flags: AndroidAudioFlags.none,
              usage: AndroidAudioUsage.media,
            ),
          )
          .catchError((_) {}),
    );

    _audioSessionSub = player.androidAudioSessionIdStream.listen(
      (sessionId) {
        if (_isDisposed || !mounted || sessionId == null) return;
        eqNotifier?.attachToAudioSession(sessionId);
      },
      onError: (_) {},
    );

    _positionSub = player.positionStream.listen(
      (pos) {
        if (_isDisposed || !mounted) return;
        if (player.playing) {
          final prevSec = state.position.inSeconds;
          state = state.copyWith(position: pos);
          if (pos.inSeconds != prevSec) {
            _syncSystemNotification();
            _maybePrefetchNextTrack(pos);
          }
        }
      },
      onError: (_) {},
    );

    _durationSub = player.durationStream.listen(
      (dur) {
        if (_isDisposed || !mounted || dur == null || dur <= Duration.zero) {
          return;
        }
        state = state.copyWith(duration: dur);
        _syncSystemNotification();
      },
      onError: (_) {},
    );

    _bufferedSub = player.bufferedPositionStream.listen(
      (buffered) {
        if (_isDisposed || !mounted) return;
        state = state.copyWith(bufferedPosition: buffered);
      },
      onError: (_) {},
    );

    _playerStateSub = player.playerStateStream.listen(
      (pState) {
        if (_isDisposed || !mounted) return;
        final buffering =
            pState.processingState == ProcessingState.loading ||
                pState.processingState == ProcessingState.buffering;

        if (pState.processingState == ProcessingState.completed) {
          _handleTrackCompleted();
          return;
        }

        if (pState.processingState == ProcessingState.ready) {
          final currentSessionId = player.androidAudioSessionId;
          if (currentSessionId != null && currentSessionId > 0) {
            eqNotifier?.attachToAudioSession(currentSessionId);
          } else {
            unawaited(eqNotifier?.syncHardwareEffects() ?? Future<void>.value());
          }
        }

        state = state.copyWith(
          isBuffering: buffering,
        );
        _syncSystemNotification();
      },
      onError: (_) {},
    );

    _playbackEventSub = player.playbackEventStream.listen(
      (_) {},
      onError: (Object error, StackTrace _) {
        if (_isDisposed || !mounted) return;
        final track = state.currentTrack;
        if (track == null || !state.isPlaying) return;
        unawaited(_handleMidPlaybackStreamError(track, error));
      },
    );
  }

  Future<void> _handleMidPlaybackStreamError(
    MusicTrack track,
    Object error,
  ) async {
    final currentSeq = _playRequestSeq;
    // 1. If DSP pipeline caused the error, fall back to a plain AudioPlayer first
    if (_usingPipeline && _lastResolvedStreamUrl.isNotEmpty) {
      final ok = await _recoverWithPlainPlayer(track);
      if (ok) return;
    }

    // 2. Expired URL / HTTP 403 mid-queue recovery: invalidate TTL cache, re-resolve once, and retry
    if (!track.isLocalTrack && _recoveredStreamRequestSeq != currentSeq) {
      _recoveredStreamRequestSeq = currentSeq;
      final vid = track.youtubeVideoId;
      final ytAudio = _ref.read(youtubeAudioServiceProvider);
      if (vid != null && vid.isNotEmpty) {
        ytAudio.invalidateCache(vid);
        state = state.copyWith(
          isResolvingStream: true,
          clearPlaybackError: true,
        );
        try {
          final fresh = await ytAudio.resolveAudioStream(
            vid,
            forceRefresh: true,
          );
          if (_isDisposed || !mounted || currentSeq != _playRequestSeq) return;
          _lastResolvedStreamUrl = fresh.streamUrl;
          _lastResolvedHeaders = fresh.headers;
          state = state.copyWith(
            isResolvingStream: false,
            activeStreamQuality: fresh.qualityInfo,
          );
          final player = _audioPlayer;
          if (player != null) {
            await _tryPlayOnPlayer(
              player,
              url: fresh.streamUrl,
              headers: fresh.headers,
              seekTo: state.position,
              allowDiskCache: false,
            );
            return;
          }
        } catch (_) {}
      }
    }

    if (_isDisposed || !mounted || currentSeq != _playRequestSeq) return;
    _failCurrentTrackPlayback(
      'Stream interrupted (${_friendlyPlaybackErrorMessage(error)}). Tap retry.',
    );
  }

  AudioPlayer? _recreatePlainPlayer() {
    if (_isDisposed || !mounted) return null;
    _usingPipeline = false;
    try {
      _audioPlayer?.dispose();
    } catch (_) {}
    try {
      final plain = AudioPlayer();
      _audioPlayer = plain;
      _attachPlayerListeners(
        plain,
        eqNotifier: _ref.read(equalizerProvider.notifier),
      );
      return plain;
    } catch (_) {
      _audioPlayer = null;
      return null;
    }
  }

  Future<bool> _recoverWithPlainPlayer(MusicTrack track) async {
    final plain = _recreatePlainPlayer();
    if (plain == null) return false;
    final url = _lastResolvedStreamUrl.isNotEmpty
        ? _lastResolvedStreamUrl
        : (track.isLocalTrack ? track.streamUrl : '');
    if (url.isEmpty) return false;
    try {
      await _tryPlayOnPlayer(
        plain,
        url: url,
        headers: _lastResolvedHeaders,
        seekTo: state.position,
        allowDiskCache: false,
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> _configureAudioSession() async {
    try {
      final session = await AudioSession.instance;
      await session.configure(const AudioSessionConfiguration.music());
    } catch (_) {}
    _audioSessionReady = true;
  }

  /// Plays [track] immediately, optionally replacing the active queue with [newQueue].
  /// Routes cleanly by [TrackSource]:
  /// - [TrackSource.local]: plays local file path or `content://` URI directly.
  /// - [TrackSource.matched]: matches metadata to a YouTube `videoId` via [YouTubeAudioService], then resolves audio stream.
  /// - [TrackSource.youtube]: resolves audio stream URL just-in-time via [YouTubeAudioService] (with TTL cache & fallback).
  Future<void> playTrack(
    MusicTrack track, {
    List<MusicTrack>? newQueue,
    Duration startPosition = Duration.zero,
    bool forceRefreshStream = false,
  }) async {
    if (_isDisposed || !mounted) return;
    final reqSeq = ++_playRequestSeq;
    _prefetchedNextTrackKey = null;
    _lastResolvedStreamUrl = '';
    _lastResolvedHeaders = const {};

    final previousTrack = state.currentTrack;
    if (previousTrack != null && previousTrack.id != track.id) {
      HapticFeedback.selectionClick();
    }
    final updatedHistory = <MusicTrack>[
      if (previousTrack != null && previousTrack.id != track.id) previousTrack,
      ...state.history.where((t) => t.id != previousTrack?.id),
    ].take(30).toList();

    List<MusicTrack> updatedQueue;
    if (newQueue != null && newQueue.isNotEmpty) {
      _originalUnshuffledQueue = List<MusicTrack>.from(newQueue);
      updatedQueue = List<MusicTrack>.from(newQueue);
      if (state.isShuffleEnabled) {
        updatedQueue = _buildShuffledQueue(track, _originalUnshuffledQueue);
      }
    } else if (state.queue.any((t) => t.id == track.id)) {
      updatedQueue = state.queue;
    } else {
      updatedQueue = [track, ...state.queue];
      _originalUnshuffledQueue = [track, ..._originalUnshuffledQueue];
    }

    final needsOnlineResolution = !track.isLocalTrack;

    state = state.copyWith(
      currentTrack: track,
      queue: updatedQueue,
      history: updatedHistory,
      isPlaying: true,
      isBuffering: true,
      isResolvingStream: needsOnlineResolution,
      clearPlaybackError: true,
      hasPlaybackStarted: true,
      position: startPosition,
      duration: track.duration > Duration.zero
          ? track.duration
          : const Duration(minutes: 3, seconds: 12),
      activeStreamQuality: track.qualityInfo,
      playbackVolume: 1.0,
    );

    _notifyCollaborators(track, isPlaying: true);
    _startSimulatedProgressFallback();
    try {
      _ref.read(libraryProvider.notifier).saveLastPlayedSession(
            track: track,
            queue: updatedQueue,
            positionMs: startPosition.inMilliseconds,
          );
    } catch (_) {}

    if (!_audioSessionReady) {
      try {
        await _audioSessionFuture;
      } catch (_) {}
    }
    if (_isDisposed || !mounted || reqSeq != _playRequestSeq) return;

    // Headless / widget-test environment without native AudioPlayer channel:
    // keep simulated state healthy without failing on blocked test HTTP sockets.
    if (_audioPlayer == null) {
      state = state.copyWith(
        isBuffering: false,
        isResolvingStream: false,
      );
      return;
    }

    bool isDirectlyPlayableLocal(String url) =>
        url.startsWith('file://') ||
        url.startsWith('content://') ||
        url.startsWith('/') ||
        RegExp(r'^[a-zA-Z]:[\\/]').hasMatch(url);

    bool isDirectlyPlayableHttp(String url) =>
        url.startsWith('http://') || url.startsWith('https://');

    // ---- Path A: Local Track (direct file / content URI playback, completely unchanged) ----
    if (track.source == TrackSource.local) {
      final localPath = track.streamUrl.trim();
      if (localPath.isEmpty ||
          (!isDirectlyPlayableLocal(localPath) &&
              !isDirectlyPlayableHttp(localPath))) {
        _failCurrentTrackPlayback('Local audio file could not be found.');
        return;
      }
      _lastResolvedStreamUrl = localPath;
      _lastResolvedHeaders = const {};
      state = state.copyWith(
        isBuffering: false,
        isResolvingStream: false,
      );
      await _loadUrlIntoPlayer(
        localPath,
        headers: const {},
        seekTo: startPosition,
        fallbackTrack: track,
        requestSeq: reqSeq,
      );
      return;
    }

    // ---- Path B & C: Matched Track or YouTube Track ----
    MusicTrack effectiveTrack = track;
    String? targetVideoId = track.youtubeVideoId;
    final ytAudio = _ref.read(youtubeAudioServiceProvider);
    Object? lastResolveError;

    // Step B1: If TrackSource.matched has no videoId yet, match metadata -> best YouTube videoId
    if (track.source == TrackSource.matched &&
        (targetVideoId == null || targetVideoId.isEmpty)) {
      try {
        final matchedVid = await ytAudio.matchTrack(
          title: track.title,
          artist: track.artist,
          expectedDuration: track.duration > Duration.zero ? track.duration : null,
        );
        if (_isDisposed || !mounted || reqSeq != _playRequestSeq) return;
        targetVideoId = matchedVid;
        effectiveTrack = track.copyWith(
          matchedVideoId: matchedVid,
          coverUrl: track.coverUrl.isNotEmpty
              ? track.coverUrl
              : 'https://i.ytimg.com/vi/$matchedVid/hqdefault.jpg',
        );
        // Cache matchedVideoId on the in-memory queue item (never an expiring stream URL)
        final nextQueue = state.queue
            .map((t) => t.id == track.id ? effectiveTrack : t)
            .toList();
        state = state.copyWith(
          currentTrack: effectiveTrack,
          queue: nextQueue,
        );
      } catch (err) {
        lastResolveError = err;
      }
    }

    if (_isDisposed || !mounted || reqSeq != _playRequestSeq) return;

    String resolvedUrl = '';
    Map<String, String> headers = const {};
    StreamQualityInfo qualityInfo = effectiveTrack.qualityInfo;
    String? resolvedContainer;
    String? resolvedClientName;

    // Optional lossless add-on upgrade if explicitly configured
    try {
      final addonResolver = _ref.read(addonResolverProvider);
      if (state.directSourceAddonEnabled &&
          addonResolver.enabledAddons.isNotEmpty) {
        final addonStream = await addonResolver.resolveStreamWithFallback(
          effectiveTrack,
          currentPositionMs: startPosition.inMilliseconds,
          preferLossless: state.wifiQuality.isLossless,
        );
        if (addonStream.url.isNotEmpty &&
            isDirectlyPlayableHttp(addonStream.url)) {
          resolvedUrl = addonStream.url;
          headers = addonStream.headers;
          qualityInfo = addonStream.qualityInfo;
        }
      }
    } catch (_) {}

    if (_isDisposed || !mounted || reqSeq != _playRequestSeq) return;

    // Primary low-latency resolution:
    // 1. Check BOTH in-memory caches instantaneously (0ms) unless forceRefreshStream is true.
    // 2. On cache miss, RACE YouTubeAudioService (fast androidSdkless, no watch page)
    //    and InnerTube multi-client resolver in parallel so the fastest real stream wins immediately.
    if (resolvedUrl.isEmpty &&
        targetVideoId != null &&
        targetVideoId.isNotEmpty) {
      final ytmService = _ref.read(youtubeMusicServiceProvider);

      if (!forceRefreshStream) {
        final cachedPrimary = ytAudio.peekCachedStream(targetVideoId);
        if (cachedPrimary != null &&
            isDirectlyPlayableHttp(cachedPrimary.streamUrl)) {
          resolvedUrl = cachedPrimary.streamUrl;
          headers = cachedPrimary.headers;
          qualityInfo = cachedPrimary.qualityInfo;
          resolvedContainer = cachedPrimary.container;
        } else {
          final cachedSecondary = ytmService.peekCachedStream(targetVideoId);
          if (cachedSecondary != null &&
              isDirectlyPlayableHttp(cachedSecondary.url)) {
            resolvedUrl = cachedSecondary.url;
            headers = cachedSecondary.headers;
            qualityInfo = cachedSecondary.qualityInfo;
            resolvedClientName = cachedSecondary.clientName;
          }
        }
      }

      if (resolvedUrl.isEmpty) {
        final winner = await _raceFastestYouTubeStream(
          targetVideoId,
          ytAudio: ytAudio,
          ytmService: ytmService,
          forceRefresh: forceRefreshStream,
        );
        if (winner != null) {
          resolvedUrl = winner.url;
          headers = winner.headers;
          qualityInfo = winner.qualityInfo;
          resolvedContainer = winner.container;
          resolvedClientName = winner.clientName;
        } else {
          // Final graceful fallback: allow InnerTube demo/backup resolution if both real resolvers failed
          try {
            final fallbackRes = await ytmService.resolveStream(targetVideoId);
            if (fallbackRes.url.isNotEmpty &&
                isDirectlyPlayableHttp(fallbackRes.url)) {
              resolvedUrl = fallbackRes.url;
              headers = fallbackRes.headers;
              qualityInfo = fallbackRes.qualityInfo;
              resolvedClientName = fallbackRes.clientName;
            }
          } catch (err) {
            lastResolveError ??= err;
          }
        }
      }
    }

    // Final fallback for direct demo MP3 streams (`TrackSource.addon` with static HTTP demo URL)
    if (resolvedUrl.isEmpty &&
        !MusicTrack.isEphemeralStreamUrl(effectiveTrack.streamUrl) &&
        isDirectlyPlayableHttp(effectiveTrack.streamUrl)) {
      resolvedUrl = effectiveTrack.streamUrl;
    }

    if (_isDisposed || !mounted || reqSeq != _playRequestSeq) return;

    if (resolvedUrl.isEmpty) {
      _failCurrentTrackPlayback(
        _friendlyPlaybackErrorMessage(lastResolveError),
      );
      return;
    }

    _lastResolvedStreamUrl = resolvedUrl;
    _lastResolvedHeaders = headers;

    // IMPORTANT: Keep currentTrack.streamUrl as its permanent logical locator (`persistedStreamLocator`)
    // so ephemeral signed YouTube URLs are never written to Hive or cloud sync.
    state = state.copyWith(
      isResolvingStream: false,
      isBuffering: false,
      clearPlaybackError: true,
      activeStreamQuality: qualityInfo,
      currentTrack: effectiveTrack.copyWith(
        streamUrl: effectiveTrack.persistedStreamLocator,
        qualityInfo: qualityInfo,
      ),
    );

    await _loadUrlIntoPlayer(
      resolvedUrl,
      headers: headers,
      seekTo: startPosition,
      fallbackTrack: effectiveTrack,
      initialContainer: resolvedContainer,
      initialClientName: resolvedClientName,
      requestSeq: reqSeq,
    );
  }

  /// Races `YouTubeAudioService` (fast androidSdkless without watch page) against
  /// `YouTubeMusicService` (InnerTube multi-client resolver) in parallel and returns
  /// the first valid playable HTTP audio stream.
  Future<({
    String url,
    Map<String, String> headers,
    StreamQualityInfo qualityInfo,
    String? container,
    String? clientName,
  })?> _raceFastestYouTubeStream(
    String videoId, {
    required YouTubeAudioService ytAudio,
    required YouTubeMusicService ytmService,
    required bool forceRefresh,
  }) async {
    final completer = Completer<({
      String url,
      Map<String, String> headers,
      StreamQualityInfo qualityInfo,
      String? container,
      String? clientName,
    })?>();
    var remaining = 2;

    void onFailure() {
      remaining--;
      if (remaining <= 0 && !completer.isCompleted) {
        completer.complete(null);
      }
    }

    unawaited(() async {
      try {
        final primary = await ytAudio.resolveAudioStream(
          videoId,
          forceRefresh: forceRefresh,
        );
        if (primary.streamUrl.startsWith('http://') ||
            primary.streamUrl.startsWith('https://')) {
          if (!completer.isCompleted) {
            completer.complete((
              url: primary.streamUrl,
              headers: primary.headers,
              qualityInfo: primary.qualityInfo,
              container: primary.container,
              clientName: null,
            ));
          }
          return;
        }
      } catch (_) {}
      onFailure();
    }());

    unawaited(() async {
      try {
        final secondary = await ytmService.resolveStream(
          videoId,
          allowFallbackStream: false,
        );
        if (secondary.url.startsWith('http://') ||
            secondary.url.startsWith('https://')) {
          if (!completer.isCompleted) {
            completer.complete((
              url: secondary.url,
              headers: secondary.headers,
              qualityInfo: secondary.qualityInfo,
              container: null,
              clientName: secondary.clientName,
            ));
          }
          return;
        }
      } catch (_) {}
      onFailure();
    }());

    try {
      return await completer.future.timeout(const Duration(seconds: 9));
    } catch (_) {
      return null;
    }
  }

  /// Retries resolving and playing the current track (invalidating any stale cached URL).
  Future<void> retryCurrentTrack() async {
    final track = state.currentTrack;
    if (track == null) return;
    final vid = track.youtubeVideoId;
    if (vid != null && vid.isNotEmpty) {
      _ref.read(youtubeAudioServiceProvider).invalidateCache(vid);
    }
    await playTrack(
      track,
      startPosition: state.position,
      forceRefreshStream: true,
    );
  }

  /// Clears any visible playback error banner.
  void dismissPlaybackError() {
    if (state.playbackError != null) {
      state = state.copyWith(clearPlaybackError: true);
    }
  }

  /// Toggles optional `just_audio` disk stream caching (`LockCachingAudioSource`).
  void setAudioDiskCacheEnabled(bool enabled) {
    state = state.copyWith(enableAudioDiskCache: enabled);
  }

  void _failCurrentTrackPlayback(String message) {
    _simulatedProgressTimer?.cancel();
    try {
      _audioPlayer?.pause();
    } catch (_) {}
    state = state.copyWith(
      isPlaying: false,
      isBuffering: false,
      isResolvingStream: false,
      playbackError: message,
    );
    _notifyCollaborators(state.currentTrack, isPlaying: false);
  }

  String _friendlyPlaybackErrorMessage(Object? error) {
    if (error is YouTubeAudioException) {
      return error.message;
    }
    if (error is SocketException || error is TimeoutException) {
      return 'No internet connection. Check your network and tap retry.';
    }
    return 'Unable to play this track right now. Tap retry or skip to next.';
  }

  /// Pre-resolves the next YouTube/Matched track's manifest silently near the end of the active song.
  void _maybePrefetchNextTrack(Duration currentPos) {
    final total = state.duration;
    if (total <= const Duration(seconds: 20)) return;
    final remaining = total - currentPos;
    final nearEnd = remaining <= const Duration(seconds: 25) ||
        currentPos.inMilliseconds >= (total.inMilliseconds * 0.78);
    if (!nearEnd) return;

    final queue = state.queue;
    if (queue.length < 2) return;
    final currentId = state.currentTrack?.id;
    final idx =
        currentId == null ? -1 : queue.indexWhere((t) => t.id == currentId);
    if (idx < 0) return;

    MusicTrack? nextTrack;
    if (idx + 1 < queue.length) {
      nextTrack = queue[idx + 1];
    } else if (state.repeatMode == RepeatModeState.all) {
      nextTrack = queue.first;
    }
    if (nextTrack == null || nextTrack.isLocalTrack) return;
    if (_prefetchedNextTrackKey == nextTrack.id) return;
    _prefetchedNextTrackKey = nextTrack.id;

    final targetTrack = nextTrack;
    unawaited(() async {
      try {
        final ytAudio = _ref.read(youtubeAudioServiceProvider);
        String? vid = targetTrack.youtubeVideoId;
        if (targetTrack.isMatchedTrack && (vid == null || vid.isEmpty)) {
          vid = await ytAudio.matchTrack(
            title: targetTrack.title,
            artist: targetTrack.artist,
            expectedDuration: targetTrack.duration > Duration.zero
                ? targetTrack.duration
                : null,
          );
        }
        if (vid != null && vid.isNotEmpty && !_isDisposed && mounted) {
          await ytAudio.resolveAudioStream(vid);
        }
      } catch (_) {
        // Silent background optimization: never disturb current playback
      }
    }());
  }

  AudioSource _buildAudioSource(
    String url, {
    required Map<String, String> headers,
    required bool allowDiskCache,
  }) {
    if (url.startsWith('/') || RegExp(r'^[a-zA-Z]:[\\/]').hasMatch(url)) {
      return AudioSource.file(url);
    }
    if (url.startsWith('file://')) {
      return AudioSource.uri(Uri.parse(url));
    }
    final uri = Uri.parse(url);
    if (allowDiskCache &&
        state.enableAudioDiskCache &&
        !kIsWeb &&
        (Platform.isAndroid || Platform.isIOS || Platform.isMacOS) &&
        (uri.scheme == 'http' || uri.scheme == 'https')) {
      // ignore: experimental_member_use
      return LockCachingAudioSource(
        uri,
        headers: headers.isEmpty ? null : headers,
      );
    }
    return AudioSource.uri(
      uri,
      headers: headers.isEmpty ? null : headers,
    );
  }

  Future<bool> _tryPlayOnPlayer(
    AudioPlayer player, {
    required String url,
    required Map<String, String> headers,
    required Duration seekTo,
    bool allowDiskCache = true,
  }) async {
    await player.setVolume(1.0);
    final audioSource = _buildAudioSource(
      url,
      headers: headers,
      allowDiskCache: allowDiskCache,
    );
    await player.setAudioSource(
      audioSource,
      initialPosition: seekTo,
    );
    if (state.isPlaying && !_isDisposed && mounted) {
      unawaited(player.play().catchError((_) {}));
    }
    return true;
  }

  Future<void> _loadUrlIntoPlayer(
    String url, {
    Map<String, String> headers = const {},
    Duration seekTo = Duration.zero,
    required MusicTrack fallbackTrack,
    String? initialContainer,
    String? initialClientName,
    int? requestSeq,
  }) async {
    var player = _audioPlayer;
    if (player == null || url.isEmpty) return;
    if (requestSeq != null && requestSeq != _playRequestSeq) return;

    // Attempt 1: resolved URL with headers on current player
    try {
      await _tryPlayOnPlayer(
        player,
        url: url,
        headers: headers,
        seekTo: seekTo,
      );
      return;
    } catch (_) {}

    if (_isDisposed ||
        !mounted ||
        (requestSeq != null && requestSeq != _playRequestSeq)) {
      return;
    }

    // Attempt 2: direct uncached & headerless URI (bypasses LockCachingAudioSource or strict custom UA rejection)
    try {
      await _tryPlayOnPlayer(
        player,
        url: url,
        headers: const {},
        seekTo: seekTo,
        allowDiskCache: false,
      );
      return;
    } catch (_) {}

    // Attempt 3: if AudioPipeline/DSP effects failed on this device, recreate plain AudioPlayer
    if (_usingPipeline) {
      final plain = _recreatePlainPlayer();
      if (plain != null) {
        player = plain;
        try {
          await _tryPlayOnPlayer(
            plain,
            url: url,
            headers: headers,
            seekTo: seekTo,
            allowDiskCache: false,
          );
          return;
        } catch (_) {
          try {
            await _tryPlayOnPlayer(
              plain,
              url: url,
              headers: const {},
              seekTo: seekTo,
              allowDiskCache: false,
            );
            return;
          } catch (_) {}
        }
      }
    }

    // Attempt 4: Expired URL / HTTP 403 / Codec container fallback via YouTubeAudioService
    final vid = fallbackTrack.youtubeVideoId;
    if (vid != null && vid.isNotEmpty) {
      final ytAudio = _ref.read(youtubeAudioServiceProvider);
      ytAudio.invalidateCache(vid);
      try {
        final retryStream = await ytAudio.resolveAudioStream(
          vid,
          forceRefresh: true,
          excludedContainers: {
            if (initialContainer != null && initialContainer.isNotEmpty)
              initialContainer,
          },
        );
        if (_isDisposed ||
            !mounted ||
            (requestSeq != null && requestSeq != _playRequestSeq)) {
          return;
        }
        if (retryStream.streamUrl.isNotEmpty && retryStream.streamUrl != url) {
          _lastResolvedStreamUrl = retryStream.streamUrl;
          _lastResolvedHeaders = retryStream.headers;
          await _tryPlayOnPlayer(
            player,
            url: retryStream.streamUrl,
            headers: retryStream.headers,
            seekTo: state.position,
            allowDiskCache: false,
          );
          return;
        }
      } catch (_) {}
    }

    // Attempt 5: cascade to remaining InnerTube clients (excluding failed clients)
    final failedClients = <String>{
      if (initialClientName != null && initialClientName.isNotEmpty)
        initialClientName,
    };
    final ytmService = _ref.read(youtubeMusicServiceProvider);
    if (vid != null && vid.isNotEmpty) {
      for (var attempt = 0; attempt < 2; attempt++) {
        if (_isDisposed ||
            !mounted ||
            (requestSeq != null && requestSeq != _playRequestSeq)) {
          return;
        }
        try {
          final nextStream = await ytmService.resolveStream(
            vid,
            excludedClients: failedClients,
          );
          failedClients.add(nextStream.clientName);
          if (nextStream.url.isEmpty || nextStream.url == url) continue;
          _lastResolvedStreamUrl = nextStream.url;
          _lastResolvedHeaders = nextStream.headers;
          await _tryPlayOnPlayer(
            player,
            url: nextStream.url,
            headers: nextStream.headers,
            seekTo: state.position,
            allowDiskCache: false,
          );
          return;
        } catch (_) {
          continue;
        }
      }
    }

    if (_isDisposed ||
        !mounted ||
        (requestSeq != null && requestSeq != _playRequestSeq)) {
      return;
    }
    _failCurrentTrackPlayback(
      'Stream failed or expired for "${fallbackTrack.title}". Tap retry or skip.',
    );
  }

  void _startSimulatedProgressFallback() {
    _simulatedProgressTimer?.cancel();
    _simulatedProgressTimer =
        Timer.periodic(const Duration(milliseconds: 500), (_) {
      if (_isDisposed || !mounted || !state.isPlaying) return;

      final player = _audioPlayer;
      if (player != null && player.playing && player.position > Duration.zero) {
        return;
      }

      final nextPos = state.position + const Duration(milliseconds: 500);
      if (nextPos >= state.duration && state.duration > Duration.zero) {
        _handleTrackCompleted();
      } else {
        final nextBuffered = nextPos + const Duration(seconds: 35);
        state = state.copyWith(
          position: nextPos,
          bufferedPosition:
              nextBuffered > state.duration ? state.duration : nextBuffered,
        );
      }
    });
  }

  void _handleTrackCompleted() {
    if (_sleepEndOfTrackArmed || state.sleepTimerLabel == 'End of Track') {
      _sleepEndOfTrackArmed = false;
      state = state.copyWith(
        isPlaying: false,
        position: Duration.zero,
        sleepTimerLabel: 'Off',
        clearSleepTimerRemaining: true,
      );
      _audioPlayer?.pause();
      _notifyCollaborators(state.currentTrack, isPlaying: false);
      return;
    }

    if (state.repeatMode == RepeatModeState.one && state.currentTrack != null) {
      seek(Duration.zero);
      if (!state.isPlaying) {
        togglePlayPause();
      }
      return;
    }

    skipNext(fromAutoComplete: true);
  }

  void _notifyCollaborators(MusicTrack? track, {required bool isPlaying}) {
    try {
      _ref.read(equalizerProvider.notifier).setAudioPlaying(isPlaying);
      if (track != null) {
        _ref.read(artworkPaletteProvider.notifier).updateFromTrack(
              coverUrl: track.coverUrl,
              title: track.title,
              id: track.id,
            );
        _ref.read(libraryProvider.notifier).recordRecentlyPlayed(track);
        _ref.read(discordRpcProvider.notifier).updatePresence(track);
      }
    } catch (_) {}
    _syncSystemNotification();
  }

  /// Toggles play and pause state (or retries stream resolution if in an error state).
  Future<void> togglePlayPause() async {
    if (_isDisposed || !mounted) return;

    if (state.currentTrack == null && MusicTrack.demoTracks.isNotEmpty) {
      await playTrack(MusicTrack.demoTracks.first);
      return;
    }

    if (!state.isPlaying && state.hasError) {
      await retryCurrentTrack();
      return;
    }

    final nextPlaying = !state.isPlaying;
    state = state.copyWith(
      isPlaying: nextPlaying,
      hasPlaybackStarted: state.hasPlaybackStarted || nextPlaying,
    );
    _notifyCollaborators(state.currentTrack, isPlaying: nextPlaying);
    final activeTrack = state.currentTrack;
    if (activeTrack != null) {
      try {
        _ref.read(libraryProvider.notifier).saveLastPlayedSession(
              track: activeTrack,
              queue: state.queue,
              positionMs: state.position.inMilliseconds,
            );
      } catch (_) {}
    }

    if (nextPlaying) {
      _startSimulatedProgressFallback();
      try {
        await _audioPlayer?.play();
      } catch (_) {}
    } else {
      _simulatedProgressTimer?.cancel();
      try {
        await _audioPlayer?.pause();
      } catch (_) {}
    }
  }

  /// Explicitly pauses playback.
  Future<void> pause() async {
    if (!state.isPlaying) return;
    await togglePlayPause();
  }

  /// Explicitly resumes playback.
  Future<void> play() async {
    if (state.isPlaying) return;
    await togglePlayPause();
  }

  /// Seeks to an exact [pos] within the active track.
  Future<void> seek(Duration pos) async {
    if (_isDisposed || !mounted) return;
    final maxDur = state.duration > Duration.zero
        ? state.duration
        : const Duration(minutes: 4);
    final clamped = pos < Duration.zero
        ? Duration.zero
        : (pos > maxDur ? maxDur : pos);

    state = state.copyWith(position: clamped);
    _syncSystemNotification();
    final activeTrack = state.currentTrack;
    if (activeTrack != null) {
      try {
        _ref.read(libraryProvider.notifier).saveLastPlayedSession(
              track: activeTrack,
              queue: state.queue,
              positionMs: clamped.inMilliseconds,
            );
      } catch (_) {}
    }
    try {
      await _audioPlayer?.seek(clamped);
    } catch (_) {}
  }

  /// Seeks relative to the current position (e.g. `-10s` or `+15s`).
  Future<void> seekRelative(Duration delta) async {
    await seek(state.position + delta);
  }

  /// Skips to the next track in the queue.
  Future<void> skipNext({bool fromAutoComplete = false}) async {
    final queue = state.queue;
    if (queue.isEmpty) return;

    final currentId = state.currentTrack?.id;
    final currentIndex =
        currentId == null ? -1 : queue.indexWhere((t) => t.id == currentId);

    if (currentIndex + 1 < queue.length) {
      await playTrack(queue[currentIndex + 1]);
    } else if (state.repeatMode == RepeatModeState.all || !fromAutoComplete) {
      await playTrack(queue.first);
    } else {
      state = state.copyWith(isPlaying: false, position: Duration.zero);
      try {
        await _audioPlayer?.pause();
      } catch (_) {}
    }
  }

  /// Skips to the previous track or restarts the current track if `position > 3s`.
  Future<void> skipPrevious() async {
    if (state.position > const Duration(seconds: 3)) {
      await seek(Duration.zero);
      return;
    }

    if (state.history.isNotEmpty) {
      final previous = state.history.first;
      await playTrack(previous);
      return;
    }

    final queue = state.queue;
    if (queue.isEmpty) return;

    final currentId = state.currentTrack?.id;
    final currentIndex =
        currentId == null ? 0 : queue.indexWhere((t) => t.id == currentId);
    final prevIndex = currentIndex > 0 ? currentIndex - 1 : queue.length - 1;
    await playTrack(queue[prevIndex]);
  }

  /// Toggles persistent queue shuffle, keeping the current track anchored at index 0
  /// when shuffling, and restoring the original order when unshuffling.
  void toggleShuffle() {
    final nextShuffle = !state.isShuffleEnabled;
    if (nextShuffle) {
      _originalUnshuffledQueue = List<MusicTrack>.from(state.queue);
      final shuffled =
          _buildShuffledQueue(state.currentTrack, _originalUnshuffledQueue);
      state = state.copyWith(
        isShuffleEnabled: true,
        queue: shuffled,
      );
    } else {
      final restored = _originalUnshuffledQueue.isNotEmpty
          ? List<MusicTrack>.from(_originalUnshuffledQueue)
          : List<MusicTrack>.from(state.queue);
      state = state.copyWith(
        isShuffleEnabled: false,
        queue: restored,
      );
    }
  }

  /// Shuffles and immediately starts playing [tracks] (or the current queue if omitted).
  Future<void> shuffleAll([List<MusicTrack>? tracks]) async {
    final pool = (tracks != null && tracks.isNotEmpty) ? tracks : state.queue;
    if (pool.isEmpty) return;
    _originalUnshuffledQueue = List<MusicTrack>.from(pool);
    final shuffled = List<MusicTrack>.from(pool)..shuffle();
    state = state.copyWith(
      isShuffleEnabled: true,
      queue: shuffled,
    );
    await playTrack(shuffled.first, newQueue: shuffled);
  }

  /// Alias for `shuffleAll`.
  Future<void> shuffleAndPlay(List<MusicTrack> tracks) => shuffleAll(tracks);

  List<MusicTrack> _buildShuffledQueue(
    MusicTrack? anchor,
    List<MusicTrack> source,
  ) {
    final rest = source.where((t) => t.id != anchor?.id).toList()..shuffle();
    return <MusicTrack>[
      if (anchor != null) anchor,
      ...rest,
    ];
  }

  /// Cycles repeat mode (`off` -> `all` -> `one` -> `off`).
  void cycleRepeatMode() {
    final nextMode = switch (state.repeatMode) {
      RepeatModeState.off => RepeatModeState.all,
      RepeatModeState.all => RepeatModeState.one,
      RepeatModeState.one => RepeatModeState.off,
    };
    state = state.copyWith(repeatMode: nextMode);
  }

  /// Reorders the active playback queue from [oldIndex] to [newIndex].
  void reorderQueue(int oldIndex, int newIndex) {
    final list = List<MusicTrack>.from(state.queue);
    if (oldIndex < 0 ||
        oldIndex >= list.length ||
        newIndex < 0 ||
        newIndex > list.length) {
      return;
    }
    var targetIndex = newIndex;
    if (oldIndex < targetIndex) {
      targetIndex -= 1;
    }
    final item = list.removeAt(oldIndex);
    list.insert(targetIndex.clamp(0, list.length), item);
    state = state.copyWith(queue: list);
  }

  /// Appends [track] to the playback queue (if not already present).
  void addToQueue(MusicTrack track) {
    if (state.queue.any((t) => t.id == track.id)) return;
    final updated = [...state.queue, track];
    _originalUnshuffledQueue = [..._originalUnshuffledQueue, track];
    state = state.copyWith(queue: updated);
  }

  /// Removes a track from the queue by ID.
  void removeFromQueue(String trackId) {
    final updated = state.queue.where((t) => t.id != trackId).toList();
    state = state.copyWith(queue: updated);
  }

  /// Restores the user's last active queue, track, and position from cloud/local preferences without auto-playing.
  void restoreSavedSessionTrack({
    required MusicTrack track,
    List<MusicTrack>? queue,
    Duration position = Duration.zero,
  }) {
    if (_isDisposed || !mounted || state.isPlaying) return;
    final nextQueue =
        (queue != null && queue.isNotEmpty) ? queue : <MusicTrack>[track];
    _originalUnshuffledQueue = List<MusicTrack>.from(nextQueue);
    state = state.copyWith(
      currentTrack: track,
      queue: nextQueue,
      position: position,
      duration: track.duration > Duration.zero
          ? track.duration
          : const Duration(minutes: 3, seconds: 12),
      hasPlaybackStarted: true,
    );
    // Warm up the restored track + next track silently so tapping play is instant.
    try {
      _ref.read(youtubeAudioServiceProvider).prefetchAudioStreams(
            nextQueue.take(3),
            maxTracks: 3,
            maxConcurrency: 2,
          );
    } catch (_) {}
  }

  /// Stops playback, persists the current mini-player session, and clears the Android notification bar when the app closes.
  Future<void> dismissNotificationOnAppClose() async {
    final activeTrack = state.currentTrack;
    if (activeTrack != null) {
      try {
        _ref.read(libraryProvider.notifier).saveLastPlayedSession(
              track: activeTrack,
              queue: state.queue,
              positionMs: state.position.inMilliseconds,
            );
      } catch (_) {}
    }
    _simulatedProgressTimer?.cancel();
    if (state.isPlaying) {
      state = state.copyWith(isPlaying: false);
    }
    try {
      await _audioPlayer?.pause();
    } catch (_) {}
    try {
      await systemMediaNotificationHandler?.dismissOnAppClose();
    } catch (_) {}
  }

  /// Toggles looping motion Canvas video mode on `NowPlayingScreen`.
  void toggleCanvasMode([bool? enabled]) {
    state = state.copyWith(
      isCanvasEnabled: enabled ?? !state.isCanvasEnabled,
    );
  }

  /// Configures the Radial Arc Wheel Sleep Timer (`Off`, `15m`, `30m`, `45m`, `60m`, `End of Track`)
  /// with a smooth 10-second volume fade-out before pausing playback.
  void setSleepTimer(String presetLabel, [Duration? duration]) {
    _sleepTimer?.cancel();
    _sleepEndOfTrackArmed = false;

    final cleanLabel = presetLabel.trim();
    final lower = cleanLabel.toLowerCase();

    if (lower == 'off' ||
        (duration == null &&
            !lower.contains('end') &&
            _parsePresetDuration(cleanLabel) == null)) {
      state = state.copyWith(
        sleepTimerLabel: 'Off',
        clearSleepTimerRemaining: true,
        playbackVolume: 1.0,
      );
      try {
        _audioPlayer?.setVolume(1.0);
      } catch (_) {}
      return;
    }

    if (lower.contains('end')) {
      _sleepEndOfTrackArmed = true;
      state = state.copyWith(
        sleepTimerLabel: 'End of Track',
        sleepTimerRemaining: state.remainingDuration,
      );
      return;
    }

    final initialRemaining = duration ?? _parsePresetDuration(cleanLabel);
    if (initialRemaining == null || initialRemaining <= Duration.zero) {
      state = state.copyWith(
        sleepTimerLabel: 'Off',
        clearSleepTimerRemaining: true,
      );
      return;
    }

    state = state.copyWith(
      sleepTimerLabel: cleanLabel,
      sleepTimerRemaining: initialRemaining,
      playbackVolume: 1.0,
    );

    _sleepTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (_isDisposed || !mounted) {
        timer.cancel();
        return;
      }

      final currentRemaining = state.sleepTimerRemaining;
      if (currentRemaining == null) {
        timer.cancel();
        return;
      }

      final nextRemaining = currentRemaining - const Duration(seconds: 1);
      if (nextRemaining <= Duration.zero) {
        timer.cancel();
        state = state.copyWith(
          isPlaying: false,
          sleepTimerLabel: 'Off',
          clearSleepTimerRemaining: true,
          playbackVolume: 1.0,
        );
        try {
          _audioPlayer?.pause();
          _audioPlayer?.setVolume(1.0);
        } catch (_) {}
        _notifyCollaborators(state.currentTrack, isPlaying: false);
        return;
      }

      // Smooth 10-second volume fade-out curve during the final 10 seconds
      double nextVolume = 1.0;
      if (nextRemaining.inSeconds <= 10) {
        nextVolume = (nextRemaining.inSeconds / 10.0).clamp(0.05, 1.0);
        try {
          _audioPlayer?.setVolume(nextVolume);
        } catch (_) {}
      }

      state = state.copyWith(
        sleepTimerRemaining: nextRemaining,
        playbackVolume: nextVolume,
      );
    });
  }

  Duration? _parsePresetDuration(String label) {
    final lower = label.toLowerCase();
    if (lower.contains('15')) return const Duration(minutes: 15);
    if (lower.contains('30')) return const Duration(minutes: 30);
    if (lower.contains('45')) return const Duration(minutes: 45);
    if (lower.contains('60') || lower.contains('1h')) {
      return const Duration(minutes: 60);
    }
    return null;
  }

  /// Updates Wi-Fi streaming quality tier (`Low 96kbps` .. `Lossless 24-bit FLAC`).
  void setWifiQuality(AudioQualityTier tier) {
    state = state.copyWith(
      wifiQuality: tier,
      activeStreamQuality: tier.toStreamQualityInfo(),
    );
    try {
      _ref.read(libraryProvider.notifier).schedulePreferencesSync();
    } catch (_) {}
  }

  /// Updates Mobile Data streaming quality tier.
  void setMobileQuality(AudioQualityTier tier) {
    state = state.copyWith(mobileQuality: tier);
    try {
      _ref.read(libraryProvider.notifier).schedulePreferencesSync();
    } catch (_) {}
  }

  /// Toggles Direct Source Add-on resolution (`AddonResolver`).
  void setDirectSourceAddonEnabled(bool enabled) {
    state = state.copyWith(directSourceAddonEnabled: enabled);
    try {
      _ref.read(addonResolverProvider).setDirectSourceStream(enabled);
    } catch (_) {}
  }

  /// Compatibility aliases for `MakeItYoursScreen`.
  void setDirectSourceStreamEnabled(bool enabled) =>
      setDirectSourceAddonEnabled(enabled);

  void toggleDirectSourceStream() =>
      setDirectSourceAddonEnabled(!state.directSourceAddonEnabled);

  @override
  void dispose() {
    _isDisposed = true;
    _simulatedProgressTimer?.cancel();
    _sleepTimer?.cancel();
    _positionSub?.cancel();
    _durationSub?.cancel();
    _bufferedSub?.cancel();
    _playerStateSub?.cancel();
    _playbackEventSub?.cancel();
    _audioSessionSub?.cancel();
    try {
      _audioPlayer?.dispose();
    } catch (_) {}
    super.dispose();
  }
}

/// Global Riverpod provider for QT Player's audio playback controller and UI state.
final qtPlayerProvider =
    StateNotifierProvider<QtPlayerController, PlayerUiState>((ref) {
  return QtPlayerController(ref);
});
