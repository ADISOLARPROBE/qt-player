import 'dart:async';
import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';

import '../../core/theme/artwork_palette.dart';
import '../addons/addon_resolver.dart';
import '../discord/discord_rpc_service.dart';
import '../models/music_track.dart';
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

/// Complete immutable UI state for Melo's audio playback pipeline.
@immutable
class PlayerUiState {
  final MusicTrack? currentTrack;
  final List<MusicTrack> queue;
  final List<MusicTrack> history;
  final bool isPlaying;
  final bool isBuffering;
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

/// Melo's primary audio playback controller backed by `just_audio` (`AudioPlayer`),
/// Multi-Client InnerTube (`YouTubeMusicService`), Lossless Add-on Stream Upgrade (`AddonResolver`),
/// persistent shuffle queue, and radial Sleep Timer with 10-second smooth volume fade-out.
class MeloPlayerController extends StateNotifier<PlayerUiState> {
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

  MeloPlayerController(this._ref) : super(_createDefaultState()) {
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
  int _playRequestSeq = 0;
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
        if (_usingPipeline) {
          final track = state.currentTrack;
          if (track != null && state.isPlaying) {
            unawaited(_recoverWithPlainPlayer(track));
          }
        }
      },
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

  Future<void> _recoverWithPlainPlayer(MusicTrack track) async {
    final plain = _recreatePlainPlayer();
    if (plain == null) return;
    final url = track.streamUrl;
    if (url.isEmpty) return;
    try {
      await plain.setVolume(1.0);
      final source = url.startsWith('/')
          ? AudioSource.file(url)
          : AudioSource.uri(Uri.parse(url));
      await plain.setAudioSource(source, initialPosition: state.position);
      if (state.isPlaying && !_isDisposed && mounted) {
        unawaited(plain.play().catchError((_) {}));
      }
    } catch (_) {}
  }

  Future<void> _configureAudioSession() async {
    try {
      final session = await AudioSession.instance;
      await session.configure(const AudioSessionConfiguration.music());
    } catch (_) {}
  }

  /// Plays [track] immediately, optionally replacing the active queue with [newQueue].
  /// Resolves high-bitrate / lossless add-on stream via `AddonResolver` first when enabled,
  /// and seamlessly falls back to `YouTubeMusicService` at the exact millisecond position if needed.
  Future<void> playTrack(
    MusicTrack track, {
    List<MusicTrack>? newQueue,
    Duration startPosition = Duration.zero,
  }) async {
    if (_isDisposed || !mounted) return;
    final reqSeq = ++_playRequestSeq;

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

    state = state.copyWith(
      currentTrack: track,
      queue: updatedQueue,
      history: updatedHistory,
      isPlaying: true,
      isBuffering: true,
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
      await _audioSessionFuture;
    } catch (_) {}
    if (_isDisposed || !mounted || reqSeq != _playRequestSeq) return;

    bool isDirectlyPlayable(String url) =>
        url.startsWith('http://') ||
        url.startsWith('https://') ||
        url.startsWith('file://') ||
        url.startsWith('/');

    // Resolve stream URL (Lossless Add-on upgrade if configured -> YouTube InnerTube cascade -> track.streamUrl fallback)
    String resolvedUrl =
        isDirectlyPlayable(track.streamUrl) ? track.streamUrl : '';
    Map<String, String> headers = const {};
    StreamQualityInfo qualityInfo = track.qualityInfo;
    String? resolvedClientName;

    try {
      final addonResolver = _ref.read(addonResolverProvider);
      if (state.directSourceAddonEnabled &&
          track.source != TrackSource.local &&
          addonResolver.enabledAddons.isNotEmpty) {
        final addonStream = await addonResolver.resolveStreamWithFallback(
          track,
          currentPositionMs: startPosition.inMilliseconds,
          preferLossless: state.wifiQuality.isLossless,
        );
        if (addonStream.url.isNotEmpty &&
            isDirectlyPlayable(addonStream.url)) {
          resolvedUrl = addonStream.url;
          headers = addonStream.headers;
          qualityInfo = addonStream.qualityInfo;
        }
      }
    } catch (_) {
      // Fallback to YouTube Music InnerTube cascade below
    }

    if (_isDisposed || !mounted || reqSeq != _playRequestSeq) return;

    if (resolvedUrl.isEmpty ||
        !isDirectlyPlayable(resolvedUrl) ||
        track.source == TrackSource.youtube) {
      try {
        final ytmService = _ref.read(youtubeMusicServiceProvider);
        final ytmStream = await ytmService.resolveStream(track.id);
        if (ytmStream.url.isNotEmpty && isDirectlyPlayable(ytmStream.url)) {
          resolvedUrl = ytmStream.url;
          headers = ytmStream.headers;
          qualityInfo = ytmStream.qualityInfo;
          resolvedClientName = ytmStream.clientName;
        }
      } catch (_) {
        resolvedUrl =
            isDirectlyPlayable(track.streamUrl) ? track.streamUrl : '';
      }
    }

    if (_isDisposed || !mounted || reqSeq != _playRequestSeq) return;

    state = state.copyWith(
      isBuffering: false,
      activeStreamQuality: qualityInfo,
      currentTrack: track.copyWith(
        streamUrl: resolvedUrl.isNotEmpty ? resolvedUrl : track.streamUrl,
        qualityInfo: qualityInfo,
      ),
    );

    if (resolvedUrl.isNotEmpty) {
      await _loadUrlIntoPlayer(
        resolvedUrl,
        headers: headers,
        seekTo: startPosition,
        fallbackTrack: track,
        initialClientName: resolvedClientName,
        requestSeq: reqSeq,
      );
    }
  }

  Future<bool> _tryPlayOnPlayer(
    AudioPlayer player, {
    required String url,
    required Map<String, String> headers,
    required Duration seekTo,
  }) async {
    await player.setVolume(1.0);
    final audioSource = url.startsWith('/')
        ? AudioSource.file(url)
        : AudioSource.uri(
            Uri.parse(url),
            headers: headers.isEmpty ? null : headers,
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

    // Attempt 2: headerless URI (some ExoPlayer/Android builds reject custom UA headers)
    if (headers.isNotEmpty) {
      try {
        await _tryPlayOnPlayer(
          player,
          url: url,
          headers: const {},
          seekTo: seekTo,
        );
        return;
      } catch (_) {}
    }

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
          );
          return;
        } catch (_) {
          try {
            await _tryPlayOnPlayer(
              plain,
              url: url,
              headers: const {},
              seekTo: seekTo,
            );
            return;
          } catch (_) {}
        }
      }
    }

    // Attempt 4: cascade to remaining YouTube InnerTube clients (excluding failed clients)
    final failedClients = <String>{
      if (initialClientName != null && initialClientName.isNotEmpty)
        initialClientName,
    };
    final ytmService = _ref.read(youtubeMusicServiceProvider);
    for (var attempt = 0; attempt < 3; attempt++) {
      if (_isDisposed ||
          !mounted ||
          (requestSeq != null && requestSeq != _playRequestSeq)) {
        return;
      }
      try {
        final nextStream = await ytmService.resolveStream(
          fallbackTrack.id,
          excludedClients: failedClients,
        );
        failedClients.add(nextStream.clientName);
        if (nextStream.url.isEmpty || nextStream.url == url) continue;
        await _tryPlayOnPlayer(
          player,
          url: nextStream.url,
          headers: nextStream.headers,
          seekTo: state.position,
        );
        return;
      } catch (_) {
        continue;
      }
    }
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

  /// Toggles play and pause state.
  Future<void> togglePlayPause() async {
    if (_isDisposed || !mounted) return;

    if (state.currentTrack == null && MusicTrack.demoTracks.isNotEmpty) {
      await playTrack(MusicTrack.demoTracks.first);
      return;
    }

    final nextPlaying = !state.isPlaying;
    state = state.copyWith(
      isPlaying: nextPlaying,
      hasPlaybackStarted: state.hasPlaybackStarted || nextPlaying,
    );
    _notifyCollaborators(state.currentTrack, isPlaying: nextPlaying);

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

  /// Toggles Melo-style persistent queue shuffle, keeping the current track anchored at index 0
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

/// Global Riverpod provider for Melo's audio playback controller and UI state.
final meloPlayerProvider =
    StateNotifierProvider<MeloPlayerController, PlayerUiState>((ref) {
  return MeloPlayerController(ref);
});
