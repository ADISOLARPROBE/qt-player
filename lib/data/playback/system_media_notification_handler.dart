import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';

import '../models/music_track.dart';
import 'qt_audio_handler.dart';

/// Global singleton instance of the Android/iOS background media notification handler.
SystemMediaNotificationHandler? systemMediaNotificationHandler;

/// Initializes `audio_service` so Android displays the native MediaStyle mini-player
/// in the notification shade and lock screen whenever music plays in the background.
Future<SystemMediaNotificationHandler?> initSystemMediaNotificationHandler() async {
  if (kIsWeb) return null;
  if (systemMediaNotificationHandler != null) {
    return systemMediaNotificationHandler;
  }
  try {
    final handler = await AudioService.init<SystemMediaNotificationHandler>(
      builder: () => SystemMediaNotificationHandler(),
      config: const AudioServiceConfig(
        androidNotificationChannelId: 'in.qt.qt_music_player.channel.audio',
        androidNotificationChannelName: 'Music Playback',
        androidNotificationChannelDescription:
            'Background music playback and media controls',
        androidNotificationOngoing: true,
        androidStopForegroundOnPause: true,
        androidShowNotificationBadge: false,
      ),
    );
    systemMediaNotificationHandler = handler;
    return handler;
  } catch (_) {
    // Graceful fallback in widget tests or platforms without native AudioService channel
    return null;
  }
}

/// Bridges `QtPlayerController` state and transport controls with Android's
/// system notification & lock-screen media session (`BaseAudioHandler`).
class SystemMediaNotificationHandler extends BaseAudioHandler with SeekHandler {
  Future<void> Function()? _onPlay;
  Future<void> Function()? _onPause;
  Future<void> Function()? _onSkipNext;
  Future<void> Function()? _onSkipPrevious;
  Future<void> Function(Duration position)? _onSeek;
  String? _lastMediaId;
  Duration? _lastDuration;
  String? _lastCoverUrl;

  void bindCallbacks({
    required Future<void> Function() onPlay,
    required Future<void> Function() onPause,
    required Future<void> Function() onSkipNext,
    required Future<void> Function() onSkipPrevious,
    required Future<void> Function(Duration position) onSeek,
  }) {
    _onPlay = onPlay;
    _onPause = onPause;
    _onSkipNext = onSkipNext;
    _onSkipPrevious = onSkipPrevious;
    _onSeek = onSeek;
  }

  /// Pushes current track metadata (cover thumbnail, title, channel/artist, duration)
  /// and playback controls (`⏮`, `⏸/▶`, `⏭`, seek bar) to the system notification.
  void syncState(PlayerUiState uiState) {
    final MusicTrack? track = uiState.currentTrack;
    if (track == null || (!uiState.hasPlaybackStarted && !uiState.isPlaying)) {
      return;
    }

    final effectiveDuration = uiState.duration > Duration.zero
        ? uiState.duration
        : track.duration;

    if (_lastMediaId != track.id ||
        _lastDuration != effectiveDuration ||
        _lastCoverUrl != track.coverUrl) {
      _lastMediaId = track.id;
      _lastDuration = effectiveDuration;
      _lastCoverUrl = track.coverUrl;

      Uri? artUri;
      if (track.coverUrl.startsWith('http://') ||
          track.coverUrl.startsWith('https://')) {
        artUri = Uri.tryParse(track.coverUrl);
      } else if (track.coverUrl.startsWith('file://')) {
        artUri = Uri.tryParse(track.coverUrl);
      } else if (track.coverUrl.startsWith('/')) {
        artUri = Uri.file(track.coverUrl);
      }

      mediaItem.add(
        MediaItem(
          id: track.id,
          title: track.title,
          artist: track.channelName,
          album: track.album.isNotEmpty ? track.album : track.channelName,
          duration: effectiveDuration,
          artUri: artUri,
        ),
      );
    }

    playbackState.add(
      PlaybackState(
        controls: <MediaControl>[
          MediaControl.skipToPrevious,
          uiState.isPlaying ? MediaControl.pause : MediaControl.play,
          MediaControl.skipToNext,
        ],
        systemActions: const <MediaAction>{
          MediaAction.seek,
          MediaAction.seekForward,
          MediaAction.seekBackward,
        },
        androidCompactActionIndices: const <int>[0, 1, 2],
        processingState: uiState.isBuffering
            ? AudioProcessingState.buffering
            : AudioProcessingState.ready,
        playing: uiState.isPlaying,
        updatePosition: uiState.position,
        bufferedPosition: uiState.bufferedPosition,
        speed: uiState.isPlaying ? 1.0 : 0.0,
      ),
    );
  }

  @override
  Future<void> play() async {
    await _onPlay?.call();
  }

  @override
  Future<void> pause() async {
    await _onPause?.call();
  }

  @override
  Future<void> skipToNext() async {
    await _onSkipNext?.call();
  }

  @override
  Future<void> skipToPrevious() async {
    await _onSkipPrevious?.call();
  }

  @override
  Future<void> seek(Duration position) async {
    await _onSeek?.call(position);
  }

  /// Clears the media notification and stops playback cleanly when the app is closed/swiped away.
  Future<void> dismissOnAppClose() async {
    try {
      await _onPause?.call();
    } catch (_) {}
    _lastMediaId = null;
    _lastDuration = null;
    _lastCoverUrl = null;
    playbackState.add(
      PlaybackState(
        controls: const <MediaControl>[],
        systemActions: const <MediaAction>{},
        androidCompactActionIndices: const <int>[],
        processingState: AudioProcessingState.idle,
        playing: false,
        updatePosition: Duration.zero,
        bufferedPosition: Duration.zero,
        speed: 0.0,
      ),
    );
    try {
      await super.stop();
    } catch (_) {}
  }

  @override
  Future<void> onTaskRemoved() async {
    await dismissOnAppClose();
    await super.onTaskRemoved();
  }

  @override
  Future<void> stop() async {
    await dismissOnAppClose();
  }
}
