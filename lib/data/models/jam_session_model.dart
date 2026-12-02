import 'package:flutter/foundation.dart';

import 'music_track.dart';

/// How peers discover and sync playback in a Jamming Party session.
enum JamTransportMode {
  nearbyWifiP2P('Nearby Wi-Fi P2P'),
  onlineRoomCode('Online Room Code');

  final String label;
  const JamTransportMode(this.label);

  String get shortLabel =>
      this == JamTransportMode.nearbyWifiP2P ? 'P2P' : 'Online';
}

/// Real-time socket/transport connection lifecycle state for Jamming Party.
enum JamConnectionStatus {
  idle('Not connected'),
  connecting('Connecting...'),
  connected('Connected & Synced'),
  reconnecting('Reconnecting...'),
  hostDisconnected('Host reconnecting...'),
  error('Connection Error'),
  closed('Room Closed');

  final String label;
  const JamConnectionStatus(this.label);
}

/// A participant inside an active Jamming Party room.
@immutable
class JamParticipant {
  final String id;
  final String name;
  final String avatarUrl;
  final bool isHost;
  final bool isOnline;
  final int latencyMs;

  const JamParticipant({
    required this.id,
    required this.name,
    required this.avatarUrl,
    this.isHost = false,
    this.isOnline = true,
    this.latencyMs = 12,
  });

  static const List<JamParticipant> demoParticipants = [];
  static const List<JamParticipant> defaultFriends = [];

  JamParticipant copyWith({
    String? id,
    String? name,
    String? avatarUrl,
    bool? isHost,
    bool? isOnline,
    int? latencyMs,
  }) {
    return JamParticipant(
      id: id ?? this.id,
      name: name ?? this.name,
      avatarUrl: avatarUrl ?? this.avatarUrl,
      isHost: isHost ?? this.isHost,
      isOnline: isOnline ?? this.isOnline,
      latencyMs: latencyMs ?? this.latencyMs,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'avatarUrl': avatarUrl,
        'isHost': isHost,
        'isOnline': isOnline,
        'latencyMs': latencyMs,
      };

  factory JamParticipant.fromJson(Map<String, dynamic> json) {
    return JamParticipant(
      id: json['id']?.toString() ?? json['userId']?.toString() ?? 'guest',
      name: json['name'] as String? ?? 'Listener',
      avatarUrl: json['avatarUrl'] as String? ?? '',
      isHost: json['isHost'] as bool? ?? false,
      isOnline: json['isOnline'] as bool? ?? true,
      latencyMs: (json['latencyMs'] as num?)?.toInt() ?? 14,
    );
  }
}

/// Song entry in the collaborative shared Jam queue with upvote tracking.
@immutable
class JamQueueItem {
  final MusicTrack track;
  final String addedBy;
  final String addedByUserId;
  final int upvotes;
  final List<String> upvotedByIds;

  const JamQueueItem({
    required this.track,
    required this.addedBy,
    this.addedByUserId = '',
    this.upvotes = 1,
    this.upvotedByIds = const ['host'],
  });

  JamQueueItem copyWith({
    MusicTrack? track,
    String? addedBy,
    String? addedByUserId,
    int? upvotes,
    List<String>? upvotedByIds,
  }) {
    return JamQueueItem(
      track: track ?? this.track,
      addedBy: addedBy ?? this.addedBy,
      addedByUserId: addedByUserId ?? this.addedByUserId,
      upvotes: upvotes ?? this.upvotes,
      upvotedByIds: upvotedByIds ?? this.upvotedByIds,
    );
  }

  Map<String, dynamic> toJson() => {
        'track': track.toJson(),
        'addedBy': addedBy,
        'addedByUserId': addedByUserId,
        'upvotes': upvotes,
        'upvotedByIds': upvotedByIds,
      };

  factory JamQueueItem.fromJson(Map<String, dynamic> json) {
    final trackRaw = json['track'];
    final trackMap = trackRaw is Map
        ? Map<String, dynamic>.from(trackRaw)
        : <String, dynamic>{};
    return JamQueueItem(
      track: MusicTrack.fromJson(trackMap),
      addedBy: json['addedBy'] as String? ?? 'Listener',
      addedByUserId: json['addedByUserId'] as String? ?? '',
      upvotes: (json['upvotes'] as num?)?.toInt() ?? 1,
      upvotedByIds: (json['upvotedByIds'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          const [],
    );
  }
}

/// Real-time chat message in the Jamming Party room.
@immutable
class JamChatMessage {
  final String id;
  final String senderId;
  final String senderName;
  final String avatarUrl;
  final String message;
  final DateTime sentAt;

  const JamChatMessage({
    required this.id,
    required this.senderId,
    required this.senderName,
    required this.avatarUrl,
    required this.message,
    required this.sentAt,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'senderId': senderId,
        'senderName': senderName,
        'avatarUrl': avatarUrl,
        'message': message,
        'sentAt': sentAt.toIso8601String(),
      };

  factory JamChatMessage.fromJson(Map<String, dynamic> json) {
    return JamChatMessage(
      id: json['id']?.toString() ?? DateTime.now().millisecondsSinceEpoch.toString(),
      senderId: json['senderId']?.toString() ?? 'guest',
      senderName: json['senderName'] as String? ?? 'Listener',
      avatarUrl: json['avatarUrl'] as String? ?? '',
      message: json['message'] as String? ?? '',
      sentAt: DateTime.tryParse(json['sentAt']?.toString() ?? '') ??
          DateTime.now(),
    );
  }
}

/// Transient floating emoji burst spawned over Now Playing or Jam Party screens.
@immutable
class JamEmojiBurst {
  final String id;
  final String emoji;
  final String senderId;
  final String senderName;
  final DateTime createdAt;

  const JamEmojiBurst({
    required this.id,
    required this.emoji,
    required this.senderId,
    required this.senderName,
    required this.createdAt,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'emoji': emoji,
        'senderId': senderId,
        'senderName': senderName,
        'createdAt': createdAt.toIso8601String(),
      };

  factory JamEmojiBurst.fromJson(Map<String, dynamic> json) {
    return JamEmojiBurst(
      id: json['id']?.toString() ?? DateTime.now().microsecondsSinceEpoch.toString(),
      emoji: json['emoji'] as String? ?? '🔥',
      senderId: json['senderId']?.toString() ?? 'guest',
      senderName: json['senderName'] as String? ?? 'Listener',
      createdAt: DateTime.tryParse(json['createdAt']?.toString() ?? '') ??
          DateTime.now(),
    );
  }
}

/// Full immutable state for the Jamming Party room.
@immutable
class JamSessionState {
  final bool isActive;
  final String roomCode;
  final String roomName;
  final bool isHost;
  final String hostUserId;
  final String hostName;
  final String localServerIp;
  final JamTransportMode transportMode;
  final JamConnectionStatus connectionStatus;
  final int maxParticipants;
  final int clockOffsetMs;
  final int syncedPositionMs;
  final int driftMs;
  final bool syncedIsPlaying;
  final MusicTrack? syncedTrack;
  final String syncedTrackId;
  final List<JamParticipant> participants;
  final List<JamQueueItem> sharedQueue;
  final List<JamChatMessage> chatMessages;
  final List<JamEmojiBurst> activeEmojiBursts;
  final String? errorMessage;

  const JamSessionState({
    this.isActive = false,
    this.roomCode = '',
    this.roomName = "Late Night Jam",
    this.isHost = true,
    this.hostUserId = '',
    this.hostName = 'You',
    this.localServerIp = '192.168.1.42:8765',
    this.transportMode = JamTransportMode.onlineRoomCode,
    this.connectionStatus = JamConnectionStatus.idle,
    this.maxParticipants = 10,
    this.clockOffsetMs = 0,
    this.syncedPositionMs = 0,
    this.driftMs = 0,
    this.syncedIsPlaying = false,
    this.syncedTrack,
    this.syncedTrackId = '',
    this.participants = const [],
    this.sharedQueue = const [],
    this.chatMessages = const [],
    this.activeEmojiBursts = const [],
    this.errorMessage,
  });

  /// Backwards-compatible getters for existing UI/helper consumers.
  bool get isInRoom => isActive;
  JamTransportMode get mode => transportMode;
  String get localAddress => localServerIp;
  String get localServerAddress => localServerIp.split(':').first;
  int get localServerPort =>
      int.tryParse(localServerIp.split(':').lastOrNull ?? '') ?? 8765;
  bool get isPlaying => syncedIsPlaying;
  int get listenerCount => participants.length;
  bool get isConnecting => connectionStatus == JamConnectionStatus.connecting;
  bool get hostDisconnected =>
      connectionStatus == JamConnectionStatus.hostDisconnected;
  bool get isSynced =>
      isActive &&
      (connectionStatus == JamConnectionStatus.connected ||
          transportMode == JamTransportMode.nearbyWifiP2P);

  String get driftSummary {
    if (!isActive) return 'Not in room';
    if (connectionStatus == JamConnectionStatus.hostDisconnected) {
      return 'Host disconnected — waiting for reconnection...';
    }
    if (connectionStatus == JamConnectionStatus.reconnecting) {
      return 'Reconnecting to Jam room...';
    }
    final absDrift = driftMs.abs();
    if (absDrift <= 180) {
      return 'Synced • ${absDrift}ms drift';
    }
    return 'Calibrating • ${absDrift}ms offset';
  }

  JamSessionState copyWith({
    bool? isActive,
    String? roomCode,
    String? roomName,
    bool? isHost,
    String? hostUserId,
    String? hostName,
    String? localServerIp,
    JamTransportMode? transportMode,
    JamConnectionStatus? connectionStatus,
    int? maxParticipants,
    int? clockOffsetMs,
    int? syncedPositionMs,
    int? driftMs,
    bool? syncedIsPlaying,
    MusicTrack? syncedTrack,
    bool clearTrack = false,
    String? syncedTrackId,
    List<JamParticipant>? participants,
    List<JamQueueItem>? sharedQueue,
    List<JamChatMessage>? chatMessages,
    List<JamEmojiBurst>? activeEmojiBursts,
    String? errorMessage,
    bool clearError = false,
  }) {
    return JamSessionState(
      isActive: isActive ?? this.isActive,
      roomCode: roomCode ?? this.roomCode,
      roomName: roomName ?? this.roomName,
      isHost: isHost ?? this.isHost,
      hostUserId: hostUserId ?? this.hostUserId,
      hostName: hostName ?? this.hostName,
      localServerIp: localServerIp ?? this.localServerIp,
      transportMode: transportMode ?? this.transportMode,
      connectionStatus: connectionStatus ?? this.connectionStatus,
      maxParticipants: maxParticipants ?? this.maxParticipants,
      clockOffsetMs: clockOffsetMs ?? this.clockOffsetMs,
      syncedPositionMs: syncedPositionMs ?? this.syncedPositionMs,
      driftMs: driftMs ?? this.driftMs,
      syncedIsPlaying: syncedIsPlaying ?? this.syncedIsPlaying,
      syncedTrack: clearTrack ? null : (syncedTrack ?? this.syncedTrack),
      syncedTrackId: syncedTrackId ?? this.syncedTrackId,
      participants: participants ?? this.participants,
      sharedQueue: sharedQueue ?? this.sharedQueue,
      chatMessages: chatMessages ?? this.chatMessages,
      activeEmojiBursts: activeEmojiBursts ?? this.activeEmojiBursts,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}
