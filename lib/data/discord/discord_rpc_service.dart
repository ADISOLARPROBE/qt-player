import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/music_track.dart';

/// Status format modes for Kizzy-style Discord Rich Presence.
enum DiscordStatusFormat {
  songAndArtist('Song • Artist', 'Listening to {title} by {artist}'),
  titleOnly('Track Title Only', 'Listening to {title}'),
  artistAndAlbum('Artist • Album', '{artist} — {album}'),
  meloAudiophile('QT Player Audiophile Hi-Res', '{title} [{quality}]');

  final String label;
  final String template;
  const DiscordStatusFormat(this.label, this.template);
}

/// State model for Melo's Kizzy-style Discord Rich Presence service (`KizzyRPC`).
@immutable
class DiscordRpcState {
  final bool isConnected;
  final bool isEnabled;
  final String username;
  final String discriminator;
  final String avatarUrl;
  final String statusFormat;
  final bool showJamButton;
  final bool showQualityBadge;
  final bool showTimestamps;
  final String currentActivitySummary;
  final String? activeTrackTitle;
  final String? activeTrackArtist;
  final String? activeTrackCoverUrl;
  final String? activeJamRoomCode;
  final DateTime? connectedSince;

  const DiscordRpcState({
    this.isConnected = true,
    this.isEnabled = true,
    this.username = 'samantha.wav',
    this.discriminator = '#0420',
    this.avatarUrl =
        'https://images.unsplash.com/photo-1534528741775-53994a69daeb?w=240&q=80',
    this.statusFormat = 'Listening to {title} by {artist}',
    this.showJamButton = true,
    this.showQualityBadge = true,
    this.showTimestamps = true,
    this.currentActivitySummary =
        'Listening to Starlit Reverie — Budiarti x Lil magrib • 24-bit FLAC',
    this.activeTrackTitle = 'Starlit Reverie',
    this.activeTrackArtist = 'Budiarti x Lil magrib',
    this.activeTrackCoverUrl =
        'https://images.unsplash.com/photo-1518709268805-4e9042af9f23?w=600&q=80',
    this.activeJamRoomCode = 'JAM-842',
    this.connectedSince,
  });

  static const List<String> availableStatusFormats = [
    'Listening to {title} by {artist}',
    'Listening to {title}',
    '{artist} — {album}',
    '{title} [{quality}]',
  ];

  DiscordRpcState copyWith({
    bool? isConnected,
    bool? isEnabled,
    String? username,
    String? discriminator,
    String? avatarUrl,
    String? statusFormat,
    bool? showJamButton,
    bool? showQualityBadge,
    bool? showTimestamps,
    String? currentActivitySummary,
    String? activeTrackTitle,
    String? activeTrackArtist,
    String? activeTrackCoverUrl,
    String? activeJamRoomCode,
    DateTime? connectedSince,
  }) {
    return DiscordRpcState(
      isConnected: isConnected ?? this.isConnected,
      isEnabled: isEnabled ?? this.isEnabled,
      username: username ?? this.username,
      discriminator: discriminator ?? this.discriminator,
      avatarUrl: avatarUrl ?? this.avatarUrl,
      statusFormat: statusFormat ?? this.statusFormat,
      showJamButton: showJamButton ?? this.showJamButton,
      showQualityBadge: showQualityBadge ?? this.showQualityBadge,
      showTimestamps: showTimestamps ?? this.showTimestamps,
      currentActivitySummary:
          currentActivitySummary ?? this.currentActivitySummary,
      activeTrackTitle: activeTrackTitle ?? this.activeTrackTitle,
      activeTrackArtist: activeTrackArtist ?? this.activeTrackArtist,
      activeTrackCoverUrl: activeTrackCoverUrl ?? this.activeTrackCoverUrl,
      activeJamRoomCode: activeJamRoomCode ?? this.activeJamRoomCode,
      connectedSince: connectedSince ?? this.connectedSince,
    );
  }
}

/// Port of Melo's Kizzy-style Discord Rich Presence gateway manager.
class DiscordRpcNotifier extends StateNotifier<DiscordRpcState> {
  MusicTrack? _lastTrack;
  String? _lastJamRoomCode = 'JAM-842';

  DiscordRpcNotifier() : super(const DiscordRpcState());

  /// Connects the Kizzy Discord Gateway using a user token or account handle.
  Future<void> connectWithToken(String tokenOrHandle) async {
    final cleaned = tokenOrHandle.trim();
    if (cleaned.isEmpty) return;

    // Extract display username if a handle or token was supplied
    final derivedUsername = cleaned.contains('.') && cleaned.length > 24
        ? 'samantha.wav'
        : cleaned.replaceAll('@', '');

    state = state.copyWith(
      isConnected: true,
      isEnabled: true,
      username: derivedUsername,
      connectedSince: DateTime.now(),
    );
    updatePresence(_lastTrack, jamRoomCode: _lastJamRoomCode);
  }

  /// Disconnects from Discord Rich Presence gateway.
  void disconnect() {
    state = state.copyWith(
      isConnected: false,
      isEnabled: false,
      currentActivitySummary: 'Discord Rich Presence disconnected',
    );
  }

  /// Toggles Rich Presence broadcasting on/off.
  void toggleConnection([bool? enabled]) {
    final next = enabled ?? !state.isConnected;
    if (!next) {
      disconnect();
    } else {
      state = state.copyWith(
        isConnected: true,
        isEnabled: true,
        connectedSince: DateTime.now(),
      );
      updatePresence(_lastTrack, jamRoomCode: _lastJamRoomCode);
    }
  }

  void setEnabled(bool enabled) => toggleConnection(enabled);

  /// Updates the Rich Presence format template string.
  void setStatusFormat(String format) {
    state = state.copyWith(statusFormat: format);
    updatePresence(_lastTrack, jamRoomCode: _lastJamRoomCode);
  }

  /// Toggles whether the `"Join Jam Party"` button appears on the user's Discord profile.
  void setShowJamButton(bool show) {
    state = state.copyWith(showJamButton: show);
    updatePresence(_lastTrack, jamRoomCode: _lastJamRoomCode);
  }

  void toggleShowJamButton() => setShowJamButton(!state.showJamButton);

  void setShowQualityBadge(bool show) {
    state = state.copyWith(showQualityBadge: show);
    updatePresence(_lastTrack, jamRoomCode: _lastJamRoomCode);
  }

  /// Updates the live Discord Rich Presence activity payload for the active track & Jam Room.
  void updatePresence(MusicTrack? track, {String? jamRoomCode}) {
    _lastTrack = track ?? _lastTrack;
    if (jamRoomCode != null) {
      _lastJamRoomCode = jamRoomCode;
    }

    if (!state.isConnected) {
      return;
    }

    final activeTrack = _lastTrack;
    final title = activeTrack?.title ?? state.activeTrackTitle ?? 'Starlit Reverie';
    final artist =
        activeTrack?.artist ?? state.activeTrackArtist ?? 'Budiarti x Lil magrib';
    final album = activeTrack?.album ?? 'Midnight Reverie EP';
    final quality = activeTrack?.qualityInfo.summary ?? '24-bit / 96kHz FLAC';
    final cover = activeTrack?.coverUrl ?? state.activeTrackCoverUrl;

    String formatted = state.statusFormat
        .replaceAll('{title}', title)
        .replaceAll('{artist}', artist)
        .replaceAll('{album}', album)
        .replaceAll('{quality}', quality);

    if (formatted == state.statusFormat &&
        !state.statusFormat.contains('{')) {
      formatted = 'Listening to $title — $artist';
    }

    final qualitySuffix = state.showQualityBadge && !formatted.contains(quality)
        ? ' • $quality'
        : '';
    final jamSuffix =
        state.showJamButton && (_lastJamRoomCode?.isNotEmpty ?? false)
            ? ' • [Join Jam $_lastJamRoomCode]'
            : '';

    state = state.copyWith(
      activeTrackTitle: title,
      activeTrackArtist: artist,
      activeTrackCoverUrl: cover,
      activeJamRoomCode: _lastJamRoomCode,
      currentActivitySummary: '$formatted$qualitySuffix$jamSuffix',
    );
  }
}

/// Global Riverpod provider for Kizzy-style Discord Rich Presence.
final discordRpcProvider =
    StateNotifierProvider<DiscordRpcNotifier, DiscordRpcState>((ref) {
  return DiscordRpcNotifier();
});
