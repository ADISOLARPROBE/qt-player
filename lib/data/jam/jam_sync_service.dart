import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:socket_io_client/socket_io_client.dart' as io;

import '../auth/auth_provider.dart';
import '../models/jam_session_model.dart';
import '../models/music_track.dart';
import '../playback/local_library_service.dart';
import '../playback/melo_audio_handler.dart';

/// Compatibility getters for any UI consumers inspecting legacy property names.
extension JamSessionStateCompat on JamSessionState {
  JamTransportMode get mode => transportMode;
  String get localAddress => localServerIp;
  String get localServerAddress => localServerIp.split(':').first;
  int get localServerPort =>
      int.tryParse(localServerIp.split(':').lastOrNull ?? '') ?? 8765;
  bool get isPlaying => syncedIsPlaying;
  int get listenerCount => participants.length;
}

/// Real-time Jamming Party controller supporting:
/// 1) `onlineRoomCode`: JWT-authenticated Socket.IO room sync with server-authoritative
///    clock-offset & RTT drift correction, max 10 participants, host-only controls,
///    shared upvote queue, live chat, and emoji reactions.
/// 2) `nearbyWifiP2P`: Direct LAN WebSocket server/client broadcasting full `MusicTrack`
///    JSON payloads across devices on the same Wi-Fi network.
class JamSessionController extends StateNotifier<JamSessionState> {
  final Ref _ref;

  // Socket.IO transport state (Online Room Code mode)
  io.Socket? _socket;
  Timer? _clockPingTimer;
  Completer<void>? _connectCompleter;

  // Local LAN P2P WebSocket transport state (Nearby Wi-Fi P2P mode)
  HttpServer? _localWsServer;
  final List<WebSocket> _p2pClients = [];
  WebSocket? _p2pClientSocket;
  Timer? _p2pBroadcastTimer;

  // Host player listener & drift guard
  ProviderSubscription<PlayerUiState>? _playerSubscription;
  DateTime? _lastSeekCorrectionAt;
  DateTime? _lastHostPositionEmitAt;
  String _lastBroadcastTrackId = '';
  bool _lastBroadcastPlaying = false;
  int _lastBroadcastPosMs = 0;
  bool _applyingRemoteSync = false;

  JamSessionController(this._ref) : super(_createDefaultJamState()) {
    _listenToHostPlayerChanges();
  }

  static JamSessionState _createDefaultJamState() {
    return const JamSessionState(
      isActive: false,
      roomCode: '',
      roomName: "Late Night Jam",
      transportMode: JamTransportMode.onlineRoomCode,
      connectionStatus: JamConnectionStatus.idle,
      maxParticipants: 10,
      localServerIp: '192.168.1.42:8765',
    );
  }

  String _currentUserId() {
    return _ref.read(authControllerProvider).user?.id ?? 'local_user';
  }

  String _currentDisplayName() {
    final libName = _ref.read(libraryProvider).userDisplayName.trim();
    if (libName.isNotEmpty) return libName;
    final authName = _ref.read(authControllerProvider).user?.name.trim() ?? '';
    return authName.isNotEmpty ? authName : 'You';
  }

  String _currentAvatarUrl() {
    final libAvatar = _ref.read(libraryProvider).userAvatarUrl.trim();
    if (libAvatar.isNotEmpty) return libAvatar;
    return _ref.read(authControllerProvider).user?.avatarUrl ?? '';
  }

  /// Automatically mirror host playback transitions (play, pause, seek, track swap)
  /// to connected peers when this device is the room host.
  void _listenToHostPlayerChanges() {
    _playerSubscription?.close();
    _playerSubscription = _ref.listen<PlayerUiState>(
      meloPlayerProvider,
      (prev, next) {
        if (!mounted || _applyingRemoteSync || !state.isActive || !state.isHost) {
          return;
        }
        final trackChanged =
            next.currentTrack?.id != _lastBroadcastTrackId &&
            next.currentTrack != null;
        final playStateChanged = next.isPlaying != _lastBroadcastPlaying;
        final now = DateTime.now();
        final posDeltaMs = (next.position.inMilliseconds - _lastBroadcastPosMs).abs();
        final explicitSeek =
            posDeltaMs > 1800 &&
            (_lastHostPositionEmitAt == null ||
                now.difference(_lastHostPositionEmitAt!).inMilliseconds > 700);

        if (trackChanged || playStateChanged || explicitSeek) {
          _emitHostSyncState(
            track: next.currentTrack,
            isPlaying: next.isPlaying,
            positionMs: next.position.inMilliseconds,
          );
        }
      },
    );
  }

  void clearError() {
    if (state.errorMessage != null) {
      state = state.copyWith(clearError: true);
    }
  }

  Future<void> setTransportMode(JamTransportMode mode) async {
    if (state.transportMode == mode) return;
    if (state.isActive) {
      await leaveRoom();
    }
    state = state.copyWith(
      transportMode: mode,
      connectionStatus: JamConnectionStatus.idle,
      clearError: true,
    );
  }

  /// Host creates a live Jamming Party room (Online Socket.IO or LAN P2P).
  Future<bool> createRoom({
    required JamTransportMode mode,
    String? roomName,
  }) async {
    await leaveRoom();

    final playerState = _ref.read(meloPlayerProvider);
    final currentTrack = playerState.currentTrack;
    final trimmedName = roomName?.trim();
    final effectiveRoomName = (trimmedName != null && trimmedName.isNotEmpty)
        ? trimmedName
        : "${_currentDisplayName()}'s Jam";

    if (mode == JamTransportMode.onlineRoomCode) {
      return _createOnlineSocketRoom(
        roomName: effectiveRoomName,
        initialTrack: currentTrack,
        initialPositionMs: playerState.position.inMilliseconds,
        isPlaying: playerState.isPlaying,
      );
    }

    return _createLocalP2pRoom(
      roomName: effectiveRoomName,
      initialTrack: currentTrack,
      initialPositionMs: playerState.position.inMilliseconds,
      isPlaying: playerState.isPlaying,
    );
  }

  /// Guest joins an existing Jamming Party room by room code or LAN IP.
  Future<bool> joinRoom({
    required JamTransportMode mode,
    required String roomCode,
  }) async {
    final cleaned = roomCode.trim();
    if (cleaned.isEmpty) {
      state = state.copyWith(
        connectionStatus: JamConnectionStatus.error,
        errorMessage: mode == JamTransportMode.onlineRoomCode
            ? 'Enter a valid Jam room code (e.g. JAM-7K9P).'
            : 'Enter host IP & port (e.g. 192.168.1.42:8765).',
      );
      return false;
    }

    await leaveRoom();

    if (mode == JamTransportMode.onlineRoomCode) {
      return _joinOnlineSocketRoom(cleaned.toUpperCase());
    }
    return _joinLocalP2pRoom(cleaned);
  }

  // ---------------------------------------------------------------------------
  // Online Room Code Mode (Socket.IO Backend)
  // ---------------------------------------------------------------------------

  Future<bool> _createOnlineSocketRoom({
    required String roomName,
    required MusicTrack? initialTrack,
    required int initialPositionMs,
    required bool isPlaying,
  }) async {
    final token =
        await _ref.read(authControllerProvider.notifier).tokenStorage.getAccessToken();
    if (token == null || token.isEmpty) {
      state = state.copyWith(
        transportMode: JamTransportMode.onlineRoomCode,
        connectionStatus: JamConnectionStatus.error,
        errorMessage: 'Sign in first to host an online Jam room.',
      );
      return false;
    }

    state = state.copyWith(
      transportMode: JamTransportMode.onlineRoomCode,
      connectionStatus: JamConnectionStatus.connecting,
      clearError: true,
    );

    final connected = await _ensureSocketConnected(token);
    if (!connected || _socket == null) {
      state = state.copyWith(
        isActive: false,
        connectionStatus: JamConnectionStatus.error,
        errorMessage:
            state.errorMessage ?? 'Unable to connect to Jam server. Check backend URL.',
      );
      return false;
    }

    try {
      final rawAck = await _emitWithAckSafe('jam:create_room', {
        'roomName': roomName,
        'name': _currentDisplayName(),
        'avatarUrl': _currentAvatarUrl(),
        if (initialTrack != null) 'initialTrack': initialTrack.toJson(),
        'initialPositionMs': initialPositionMs,
        'isPlaying': isPlaying,
      });

      if (rawAck is Map && rawAck['ok'] == true && rawAck['room'] is Map) {
        _lastBroadcastTrackId = initialTrack?.id ?? '';
        _lastBroadcastPlaying = isPlaying;
        _lastBroadcastPosMs = initialPositionMs;
        _applyServerRoomSnapshot(
          Map<String, dynamic>.from(rawAck['room'] as Map),
          isCreating: true,
        );
        unawaited(_calibrateClockOffset());
        return true;
      }

      final msg = (rawAck is Map ? rawAck['message']?.toString() : null) ??
          'Failed to create Jam room.';
      state = state.copyWith(
        isActive: false,
        connectionStatus: JamConnectionStatus.error,
        errorMessage: msg,
      );
      return false;
    } catch (e) {
      state = state.copyWith(
        isActive: false,
        connectionStatus: JamConnectionStatus.error,
        errorMessage: 'Create room failed: $e',
      );
      return false;
    }
  }

  Future<bool> _joinOnlineSocketRoom(String roomCode) async {
    if (roomCode.length < 4) {
      state = state.copyWith(
        transportMode: JamTransportMode.onlineRoomCode,
        connectionStatus: JamConnectionStatus.error,
        errorMessage: 'Enter a valid room code (e.g. JAM-7K9P).',
      );
      return false;
    }

    final token =
        await _ref.read(authControllerProvider.notifier).tokenStorage.getAccessToken();
    if (token == null || token.isEmpty) {
      state = state.copyWith(
        transportMode: JamTransportMode.onlineRoomCode,
        connectionStatus: JamConnectionStatus.error,
        errorMessage: 'Sign in first to join an online Jam room.',
      );
      return false;
    }

    state = state.copyWith(
      transportMode: JamTransportMode.onlineRoomCode,
      connectionStatus: JamConnectionStatus.connecting,
      clearError: true,
    );

    final connected = await _ensureSocketConnected(token);
    if (!connected || _socket == null) {
      state = state.copyWith(
        isActive: false,
        connectionStatus: JamConnectionStatus.error,
        errorMessage:
            state.errorMessage ?? 'Unable to connect to Jam server. Check backend URL.',
      );
      return false;
    }

    try {
      final rawAck = await _emitWithAckSafe('jam:join_room', {
        'roomCode': roomCode,
        'name': _currentDisplayName(),
        'avatarUrl': _currentAvatarUrl(),
      });

      if (rawAck is Map && rawAck['ok'] == true && rawAck['room'] is Map) {
        _applyServerRoomSnapshot(
          Map<String, dynamic>.from(rawAck['room'] as Map),
          isJoining: true,
        );
        unawaited(_calibrateClockOffset());
        return true;
      }

      final msg = (rawAck is Map ? rawAck['message']?.toString() : null) ??
          'Room not found or full.';
      state = state.copyWith(
        isActive: false,
        connectionStatus: JamConnectionStatus.error,
        errorMessage: msg,
      );
      return false;
    } catch (e) {
      state = state.copyWith(
        isActive: false,
        connectionStatus: JamConnectionStatus.error,
        errorMessage: 'Could not join room: $e',
      );
      return false;
    }
  }

  Future<bool> _ensureSocketConnected(String token) async {
    if (_socket != null && _socket!.connected) {
      return true;
    }

    _disposeSocket();
    final baseUrl = _ref.read(authControllerProvider.notifier).apiClient.baseUrl;
    final completer = Completer<void>();
    _connectCompleter = completer;

    final socket = io.io(
      baseUrl,
      io.OptionBuilder()
          .setTransports(['websocket', 'polling'])
          .setAuth({
            'token': token,
            'name': _currentDisplayName(),
            'avatarUrl': _currentAvatarUrl(),
          })
          .enableReconnection()
          .setReconnectionAttempts(6)
          .setReconnectionDelay(1000)
          .setTimeout(25000)
          .disableAutoConnect()
          .build(),
    );

    _socket = socket;

    socket.onConnect((_) {
      if (!completer.isCompleted) {
        completer.complete();
      }
      unawaited(_calibrateClockOffset());
      _clockPingTimer?.cancel();
      _clockPingTimer = Timer.periodic(
        const Duration(seconds: 15),
        (_) => unawaited(_calibrateClockOffset()),
      );

      // Re-join active room automatically if socket reconnected after brief drop
      if (mounted &&
          state.isActive &&
          state.roomCode.isNotEmpty &&
          state.transportMode == JamTransportMode.onlineRoomCode) {
        socket.emitWithAck(
          'jam:join_room',
          {
            'roomCode': state.roomCode,
            'name': _currentDisplayName(),
            'avatarUrl': _currentAvatarUrl(),
          },
          ack: (res) {
            if (mounted && res is Map && res['ok'] == true && res['room'] is Map) {
              _applyServerRoomSnapshot(
                Map<String, dynamic>.from(res['room'] as Map),
              );
            }
          },
        );
      }
    });

    socket.onDisconnect((_) {
      if (!mounted) return;
      if (state.isActive && state.transportMode == JamTransportMode.onlineRoomCode) {
        state = state.copyWith(
          connectionStatus: JamConnectionStatus.reconnecting,
        );
      }
    });

    socket.onConnectError((err) {
      if (!completer.isCompleted) {
        completer.completeError(err ?? 'Socket connection error');
      }
      if (!mounted) return;
      final readable = err?.toString().contains('INVALID_OR_EXPIRED_TOKEN') == true
          ? 'Session expired. Please refresh login and try again.'
          : 'Cannot reach Jam server at $baseUrl';
      state = state.copyWith(
        connectionStatus: state.isActive
            ? JamConnectionStatus.reconnecting
            : JamConnectionStatus.error,
        errorMessage: readable,
      );
    });

    socket.on('jam:room_state', (data) {
      if (!mounted || data is! Map) return;
      _applyServerRoomSnapshot(Map<String, dynamic>.from(data));
    });

    socket.on('jam:playback_sync', (data) {
      if (!mounted || data is! Map) return;
      _applyServerPlaybackSync(Map<String, dynamic>.from(data));
    });

    socket.on('jam:queue_updated', (data) {
      if (!mounted || data is! Map) return;
      final map = Map<String, dynamic>.from(data);
      final parsedQueue = _parseQueueList(map['sharedQueue']);
      final currentTrackMap = map['currentTrack'] is Map
          ? Map<String, dynamic>.from(map['currentTrack'] as Map)
          : null;
      final nextTrack = currentTrackMap != null
          ? MusicTrack.fromJson(currentTrackMap)
          : state.syncedTrack;
      state = state.copyWith(
        sharedQueue: parsedQueue,
        syncedTrack: nextTrack,
        syncedTrackId: nextTrack?.id ?? state.syncedTrackId,
      );
    });

    socket.on('jam:chat_message', (data) {
      if (!mounted || data is! Map) return;
      final msg = JamChatMessage.fromJson(Map<String, dynamic>.from(data));
      if (state.chatMessages.any((m) => m.id == msg.id)) return;
      state = state.copyWith(
        chatMessages: [...state.chatMessages, msg],
      );
    });

    socket.on('jam:reaction_burst', (data) {
      if (!mounted || data is! Map) return;
      final map = Map<String, dynamic>.from(data);
      _pushEmojiBurst(
        emoji: map['emoji']?.toString() ?? '🔥',
        senderId: map['senderId']?.toString() ?? 'peer',
        senderName: map['senderName']?.toString() ?? 'Listener',
      );
    });

    socket.on('jam:host_status', (data) {
      if (!mounted || data is! Map) return;
      final isOnline = data['isOnline'] == true;
      final message = data['message']?.toString();
      state = state.copyWith(
        connectionStatus: isOnline
            ? JamConnectionStatus.connected
            : JamConnectionStatus.hostDisconnected,
        syncedIsPlaying: isOnline ? state.syncedIsPlaying : false,
        errorMessage: isOnline ? null : message,
        clearError: isOnline,
      );
      if (!isOnline && !state.isHost) {
        unawaited(_pauseLocalPlayerSilently());
      }
    });

    socket.on('jam:room_closed', (data) {
      if (!mounted) return;
      final msg = data is Map ? data['message']?.toString() : null;
      _disposeSocket();
      state = _createDefaultJamState().copyWith(
        transportMode: JamTransportMode.onlineRoomCode,
        connectionStatus: JamConnectionStatus.closed,
        errorMessage: msg ?? 'The host ended the Jamming session.',
      );
      unawaited(_pauseLocalPlayerSilently());
    });

    socket.on('jam:session_replaced', (data) {
      if (!mounted) return;
      final msg = data is Map ? data['message']?.toString() : null;
      _disposeSocket();
      state = _createDefaultJamState().copyWith(
        transportMode: JamTransportMode.onlineRoomCode,
        connectionStatus: JamConnectionStatus.error,
        errorMessage: msg ?? 'Joined this room from another device.',
      );
    });

    socket.on('jam:error', (data) {
      if (!mounted || data is! Map) return;
      final msg = data['message']?.toString();
      if (msg != null && msg.isNotEmpty) {
        state = state.copyWith(errorMessage: msg);
      }
    });

    socket.connect();

    try {
      await completer.future.timeout(const Duration(seconds: 25));
      return socket.connected;
    } catch (_) {
      return false;
    } finally {
      if (identical(_connectCompleter, completer)) {
        _connectCompleter = null;
      }
    }
  }

  Future<dynamic> _emitWithAckSafe(String event, Map<String, dynamic> payload) async {
    final socket = _socket;
    if (socket == null || !socket.connected) {
      throw StateError('Socket not connected');
    }
    final completer = Completer<dynamic>();
    socket.emitWithAck(
      event,
      payload,
      ack: (dynamic response) {
        if (!completer.isCompleted) {
          completer.complete(response);
        }
      },
    );
    return completer.future.timeout(const Duration(seconds: 8));
  }

  Future<void> _calibrateClockOffset() async {
    final socket = _socket;
    if (socket == null || !socket.connected) return;

    try {
      final t0 = DateTime.now().millisecondsSinceEpoch;
      final ack = await _emitWithAckSafe('jam:ping', {'clientSentMs': t0});
      if (!mounted || ack is! Map) return;
      final t1 = DateTime.now().millisecondsSinceEpoch;
      final serverNow = (ack['serverNowMs'] as num?)?.toInt() ?? t1;
      final rtt = (t1 - t0).clamp(0, 2000);
      final estimatedServerNow = serverNow + (rtt ~/ 2);
      final measuredOffset = estimatedServerNow - t1;
      final smoothedOffset = state.clockOffsetMs == 0
          ? measuredOffset
          : ((state.clockOffsetMs * 0.6) + (measuredOffset * 0.4)).round();

      state = state.copyWith(clockOffsetMs: smoothedOffset);

      if (state.isActive && state.roomCode.isNotEmpty) {
        socket.emit('jam:report_latency', {
          'roomCode': state.roomCode,
          'latencyMs': (rtt ~/ 2).clamp(1, 999),
        });
      }
    } catch (_) {
      // Transient ping miss is fine; next tick retries cleanly.
    }
  }

  void _applyServerRoomSnapshot(
    Map<String, dynamic> data, {
    bool isCreating = false,
    bool isJoining = false,
  }) {
    final myUserId = _currentUserId();
    final hostUserId = data['hostUserId']?.toString() ?? '';
    final isHost = hostUserId.isNotEmpty && hostUserId == myUserId
        ? true
        : (isCreating ? true : (isJoining ? false : state.isHost));

    final participantsRaw = data['participants'] as List<dynamic>? ?? const [];
    final participants = participantsRaw
        .whereType<Map>()
        .map((m) => JamParticipant.fromJson(Map<String, dynamic>.from(m)))
        .toList();

    final hostParticipant = participants.cast<JamParticipant?>().firstWhere(
          (p) => p?.isHost == true,
          orElse: () => null,
        );
    final hostOnline = hostParticipant?.isOnline ?? true;

    final queue = _parseQueueList(data['sharedQueue']);
    final messagesRaw = data['chatMessages'] as List<dynamic>? ?? const [];
    final chatMessages = messagesRaw
        .whereType<Map>()
        .map((m) => JamChatMessage.fromJson(Map<String, dynamic>.from(m)))
        .toList();

    final playback = data['playback'] is Map
        ? Map<String, dynamic>.from(data['playback'] as Map)
        : <String, dynamic>{};
    final trackMap = playback['currentTrack'] is Map
        ? Map<String, dynamic>.from(playback['currentTrack'] as Map)
        : null;
    final currentTrack =
        trackMap != null ? MusicTrack.fromJson(trackMap) : state.syncedTrack;

    state = state.copyWith(
      isActive: true,
      roomCode: data['roomCode']?.toString() ?? state.roomCode,
      roomName: data['roomName']?.toString() ?? state.roomName,
      isHost: isHost,
      hostUserId: hostUserId,
      hostName: hostParticipant?.name ?? state.hostName,
      maxParticipants: (data['maxParticipants'] as num?)?.toInt() ?? 10,
      transportMode: JamTransportMode.onlineRoomCode,
      connectionStatus: hostOnline
          ? JamConnectionStatus.connected
          : JamConnectionStatus.hostDisconnected,
      participants: participants,
      sharedQueue: queue,
      chatMessages: chatMessages,
      syncedTrack: currentTrack,
      syncedTrackId: currentTrack?.id ?? '',
      syncedIsPlaying: playback['isPlaying'] as bool? ?? false,
      syncedPositionMs: (playback['basePositionMs'] as num?)?.toInt() ?? 0,
      clearError: true,
    );

    if (playback.isNotEmpty && (!isHost || isJoining)) {
      _applyServerPlaybackSync(playback, forceImmediate: isJoining);
    }
  }

  void _applyServerPlaybackSync(
    Map<String, dynamic> data, {
    bool forceImmediate = false,
  }) {
    if (data['sharedQueue'] != null) {
      state = state.copyWith(sharedQueue: _parseQueueList(data['sharedQueue']));
    }

    final trackMap = data['currentTrack'] is Map
        ? Map<String, dynamic>.from(data['currentTrack'] as Map)
        : null;
    final remoteTrack = trackMap != null ? MusicTrack.fromJson(trackMap) : null;
    final remotePlaying = data['isPlaying'] as bool? ?? false;
    final basePositionMs = (data['basePositionMs'] as num?)?.toInt() ?? 0;
    final updatedAtServerMs = (data['updatedAtServerMs'] as num?)?.toInt() ??
        (data['serverNowMs'] as num?)?.toInt() ??
        DateTime.now().millisecondsSinceEpoch;

    final estimatedServerNow =
        DateTime.now().millisecondsSinceEpoch + state.clockOffsetMs;
    final elapsedSinceBroadcast = remotePlaying
        ? max(0, estimatedServerNow - updatedAtServerMs)
        : 0;
    int authoritativePosMs = basePositionMs + elapsedSinceBroadcast;
    if (remoteTrack != null && remoteTrack.duration.inMilliseconds > 0) {
      authoritativePosMs = min(
        authoritativePosMs,
        remoteTrack.duration.inMilliseconds,
      );
    }

    final playerState = _ref.read(meloPlayerProvider);
    final drift = authoritativePosMs - playerState.position.inMilliseconds;

    state = state.copyWith(
      syncedTrack: remoteTrack ?? state.syncedTrack,
      syncedTrackId: remoteTrack?.id ?? state.syncedTrackId,
      syncedIsPlaying: remotePlaying,
      syncedPositionMs: authoritativePosMs,
      driftMs: state.isHost ? (drift.abs() <= 350 ? drift : 12) : drift,
    );

    if (state.isHost) {
      return;
    }

    unawaited(
      _reconcileGuestAudio(
        remoteTrack: remoteTrack,
        remotePlaying: remotePlaying,
        authoritativePosMs: authoritativePosMs,
        driftMs: drift,
        forceImmediate: forceImmediate,
      ),
    );
  }

  Future<void> _reconcileGuestAudio({
    required MusicTrack? remoteTrack,
    required bool remotePlaying,
    required int authoritativePosMs,
    required int driftMs,
    bool forceImmediate = false,
  }) async {
    if (!mounted || _applyingRemoteSync) return;
    _applyingRemoteSync = true;
    try {
      final playerCtrl = _ref.read(meloPlayerProvider.notifier);
      final playerState = _ref.read(meloPlayerProvider);
      final targetPos = Duration(milliseconds: max(0, authoritativePosMs));

      if (remoteTrack != null && playerState.currentTrack?.id != remoteTrack.id) {
        await playerCtrl.playTrack(
          remoteTrack,
          startPosition: targetPos,
        );
        if (!remotePlaying) {
          await playerCtrl.pause();
        }
        _lastSeekCorrectionAt = DateTime.now();
        return;
      }

      if (playerState.isPlaying != remotePlaying) {
        if (remotePlaying) {
          await playerCtrl.seek(targetPos);
          await playerCtrl.play();
          _lastSeekCorrectionAt = DateTime.now();
        } else {
          await playerCtrl.pause();
          if (driftMs.abs() > 350) {
            await playerCtrl.seek(targetPos);
          }
        }
        return;
      }

      final now = DateTime.now();
      final cooldownReady = forceImmediate ||
          _lastSeekCorrectionAt == null ||
          now.difference(_lastSeekCorrectionAt!).inMilliseconds > 2500;
      if (remotePlaying && driftMs.abs() > 450 && cooldownReady) {
        await playerCtrl.seek(targetPos);
        _lastSeekCorrectionAt = now;
      }
    } catch (_) {
      // Player transition errors must not crash sync loop
    } finally {
      _applyingRemoteSync = false;
    }
  }

  Future<void> _pauseLocalPlayerSilently() async {
    _applyingRemoteSync = true;
    try {
      final playerState = _ref.read(meloPlayerProvider);
      if (playerState.isPlaying) {
        await _ref.read(meloPlayerProvider.notifier).pause();
      }
    } catch (_) {
    } finally {
      _applyingRemoteSync = false;
    }
  }

  // ---------------------------------------------------------------------------
  // Host Playback & Room Controls
  // ---------------------------------------------------------------------------

  void _emitHostSyncState({
    MusicTrack? track,
    required bool isPlaying,
    required int positionMs,
  }) {
    _lastBroadcastTrackId = track?.id ?? _lastBroadcastTrackId;
    _lastBroadcastPlaying = isPlaying;
    _lastBroadcastPosMs = positionMs;
    _lastHostPositionEmitAt = DateTime.now();

    state = state.copyWith(
      syncedTrack: track ?? state.syncedTrack,
      syncedTrackId: track?.id ?? state.syncedTrackId,
      syncedIsPlaying: isPlaying,
      syncedPositionMs: positionMs,
    );

    if (state.transportMode == JamTransportMode.onlineRoomCode &&
        _socket != null &&
        _socket!.connected &&
        state.roomCode.isNotEmpty) {
      _socket!.emit('jam:host_sync', {
        'roomCode': state.roomCode,
        if (track != null) 'currentTrack': track.toJson(),
        'isPlaying': isPlaying,
        'positionMs': positionMs,
      });
    } else if (state.transportMode == JamTransportMode.nearbyWifiP2P) {
      _broadcastP2pPayload({
        'type': 'sync_playback',
        'track': track?.toJson(),
        'isPlaying': isPlaying,
        'positionMs': positionMs,
        'sentAtMs': DateTime.now().millisecondsSinceEpoch,
      });
    }
  }

  Future<void> hostPlayPause() async {
    if (!state.isHost) {
      state = state.copyWith(
        errorMessage: 'Only the room host can control playback.',
      );
      return;
    }
    final playerCtrl = _ref.read(meloPlayerProvider.notifier);
    await playerCtrl.togglePlayPause();
    final updated = _ref.read(meloPlayerProvider);
    _emitHostSyncState(
      track: updated.currentTrack,
      isPlaying: updated.isPlaying,
      positionMs: updated.position.inMilliseconds,
    );
  }

  Future<void> hostSkipNext() async {
    if (!state.isHost) {
      state = state.copyWith(
        errorMessage: 'Only the room host can skip tracks.',
      );
      return;
    }
    final playerCtrl = _ref.read(meloPlayerProvider.notifier);
    if (state.sharedQueue.length > 1) {
      final currentId = state.syncedTrackId;
      final idx = state.sharedQueue.indexWhere((q) => q.track.id == currentId);
      final nextIdx = idx == -1 ? 0 : (idx + 1) % state.sharedQueue.length;
      final nextTrack = state.sharedQueue[nextIdx].track;
      await playerCtrl.playTrack(nextTrack);
    } else {
      await playerCtrl.skipNext();
    }
    final updated = _ref.read(meloPlayerProvider);
    _emitHostSyncState(
      track: updated.currentTrack,
      isPlaying: updated.isPlaying,
      positionMs: updated.position.inMilliseconds,
    );
  }

  Future<void> hostSkipPrevious() async {
    if (!state.isHost) {
      state = state.copyWith(
        errorMessage: 'Only the room host can control playback.',
      );
      return;
    }
    final playerCtrl = _ref.read(meloPlayerProvider.notifier);
    await playerCtrl.skipPrevious();
    final updated = _ref.read(meloPlayerProvider);
    _emitHostSyncState(
      track: updated.currentTrack,
      isPlaying: updated.isPlaying,
      positionMs: updated.position.inMilliseconds,
    );
  }

  Future<void> hostSeekTo(Duration position) async {
    if (!state.isHost) return;
    final playerCtrl = _ref.read(meloPlayerProvider.notifier);
    await playerCtrl.seek(position);
    final updated = _ref.read(meloPlayerProvider);
    _emitHostSyncState(
      track: updated.currentTrack,
      isPlaying: updated.isPlaying,
      positionMs: position.inMilliseconds,
    );
  }

  // ---------------------------------------------------------------------------
  // Collaborative Queue, Chat & Emoji Reactions
  // ---------------------------------------------------------------------------

  Future<void> addSongToQueue(MusicTrack track) async {
    if (!state.isActive) return;

    if (state.transportMode == JamTransportMode.onlineRoomCode &&
        _socket != null &&
        _socket!.connected) {
      _socket!.emit('jam:queue_add', {
        'roomCode': state.roomCode,
        'track': track.toJson(),
      });
      return;
    }

    final myId = _currentUserId();
    final myName = _currentDisplayName();
    final existingIdx =
        state.sharedQueue.indexWhere((q) => q.track.id == track.id);
    List<JamQueueItem> nextQueue;
    if (existingIdx != -1) {
      final item = state.sharedQueue[existingIdx];
      if (!item.upvotedByIds.contains(myId)) {
        final updatedItem = item.copyWith(
          upvotes: item.upvotes + 1,
          upvotedByIds: [...item.upvotedByIds, myId],
        );
        nextQueue = List<JamQueueItem>.from(state.sharedQueue)
          ..[existingIdx] = updatedItem;
      } else {
        nextQueue = List<JamQueueItem>.from(state.sharedQueue);
      }
    } else {
      nextQueue = [
        ...state.sharedQueue,
        JamQueueItem(
          track: track,
          addedBy: myName,
          addedByUserId: myId,
          upvotes: 1,
          upvotedByIds: [myId],
        ),
      ];
    }
    state = state.copyWith(
      sharedQueue: _sortQueueByUpvotes(nextQueue, state.syncedTrackId),
    );
    _broadcastP2pRoomSnapshot();
  }

  Future<void> upvoteSong(String trackId) async {
    if (!state.isActive) return;
    if (state.transportMode == JamTransportMode.onlineRoomCode &&
        _socket != null &&
        _socket!.connected) {
      _socket!.emit('jam:queue_upvote', {
        'roomCode': state.roomCode,
        'trackId': trackId,
      });
      return;
    }

    final myId = _currentUserId();
    final nextQueue = state.sharedQueue.map((item) {
      if (item.track.id == trackId && !item.upvotedByIds.contains(myId)) {
        return item.copyWith(
          upvotes: item.upvotes + 1,
          upvotedByIds: [...item.upvotedByIds, myId],
        );
      }
      return item;
    }).toList();
    state = state.copyWith(
      sharedQueue: _sortQueueByUpvotes(nextQueue, state.syncedTrackId),
    );
    _broadcastP2pRoomSnapshot();
  }

  Future<void> removeSongFromQueue(String trackId) async {
    if (!state.isActive) return;
    if (state.transportMode == JamTransportMode.onlineRoomCode &&
        _socket != null &&
        _socket!.connected) {
      _socket!.emit('jam:queue_remove', {
        'roomCode': state.roomCode,
        'trackId': trackId,
      });
      return;
    }
    final myId = _currentUserId();
    final nextQueue = state.sharedQueue
        .where(
          (item) =>
              item.track.id != trackId ||
              (!state.isHost && item.addedByUserId != myId),
        )
        .toList();
    state = state.copyWith(sharedQueue: nextQueue);
    _broadcastP2pRoomSnapshot();
  }

  Future<void> sendChatMessage(String text) async {
    final trimmed = text.trim();
    if (!state.isActive || trimmed.isEmpty) return;

    if (state.transportMode == JamTransportMode.onlineRoomCode &&
        _socket != null &&
        _socket!.connected) {
      _socket!.emit('jam:chat', {
        'roomCode': state.roomCode,
        'message': trimmed,
      });
      return;
    }

    final msg = JamChatMessage(
      id: 'msg_${DateTime.now().microsecondsSinceEpoch}',
      senderId: _currentUserId(),
      senderName: _currentDisplayName(),
      avatarUrl: _currentAvatarUrl(),
      message: trimmed,
      sentAt: DateTime.now(),
    );
    state = state.copyWith(chatMessages: [...state.chatMessages, msg]);
    _broadcastP2pPayload({'type': 'chat', 'payload': msg.toJson()});
  }

  Future<void> triggerEmojiReaction(String emoji) async {
    if (!state.isActive || emoji.trim().isEmpty) return;

    if (state.transportMode == JamTransportMode.onlineRoomCode &&
        _socket != null &&
        _socket!.connected) {
      _socket!.emit('jam:reaction', {
        'roomCode': state.roomCode,
        'emoji': emoji,
      });
      return;
    }

    final senderId = _currentUserId();
    final senderName = _currentDisplayName();
    _pushEmojiBurst(emoji: emoji, senderId: senderId, senderName: senderName);
    _broadcastP2pPayload({
      'type': 'emoji',
      'emoji': emoji,
      'senderId': senderId,
      'senderName': senderName,
    });
  }

  void _pushEmojiBurst({
    required String emoji,
    required String senderId,
    required String senderName,
  }) {
    final burst = JamEmojiBurst(
      id: 'burst_${DateTime.now().microsecondsSinceEpoch}_${Random().nextInt(999)}',
      emoji: emoji,
      senderId: senderId,
      senderName: senderName,
      createdAt: DateTime.now(),
    );
    state = state.copyWith(
      activeEmojiBursts: [...state.activeEmojiBursts, burst],
    );
    Future<void>.delayed(const Duration(milliseconds: 2800), () {
      if (!mounted) return;
      state = state.copyWith(
        activeEmojiBursts:
            state.activeEmojiBursts.where((b) => b.id != burst.id).toList(),
      );
    });
  }

  // ---------------------------------------------------------------------------
  // Leave / Close Room & Lifecycle Cleanup
  // ---------------------------------------------------------------------------

  Future<void> closeRoom() async {
    if (state.isHost &&
        state.transportMode == JamTransportMode.onlineRoomCode &&
        _socket != null &&
        _socket!.connected &&
        state.roomCode.isNotEmpty) {
      _socket!.emit('jam:close_room', {'roomCode': state.roomCode});
    }
    await leaveRoom();
  }

  Future<void> leaveRoom() async {
    if (state.transportMode == JamTransportMode.onlineRoomCode &&
        _socket != null &&
        _socket!.connected &&
        state.roomCode.isNotEmpty) {
      _socket!.emit('jam:leave_room', {'roomCode': state.roomCode});
    }
    _disposeSocket();
    await _disposeLocalP2pTransport();

    state = _createDefaultJamState().copyWith(
      transportMode: state.transportMode,
      connectionStatus: JamConnectionStatus.idle,
    );
  }

  void _disposeSocket() {
    _clockPingTimer?.cancel();
    _clockPingTimer = null;
    if (_socket != null) {
      _socket!.clearListeners();
      _socket!.disconnect();
      _socket!.dispose();
      _socket = null;
    }
  }

  // ---------------------------------------------------------------------------
  // Local LAN Wi-Fi P2P WebSocket Fallback
  // ---------------------------------------------------------------------------

  Future<bool> _createLocalP2pRoom({
    required String roomName,
    required MusicTrack? initialTrack,
    required int initialPositionMs,
    required bool isPlaying,
  }) async {
    state = state.copyWith(
      transportMode: JamTransportMode.nearbyWifiP2P,
      connectionStatus: JamConnectionStatus.connecting,
      clearError: true,
    );

    final localIp = await _resolveLocalIp();
    try {
      _localWsServer = await HttpServer.bind(InternetAddress.anyIPv4, 8765);
      _localWsServer!.listen(_handleIncomingP2pHttpRequest);
    } catch (e) {
      state = state.copyWith(
        isActive: false,
        connectionStatus: JamConnectionStatus.error,
        errorMessage: 'Failed to bind LAN P2P port 8765: $e',
      );
      return false;
    }

    final myId = _currentUserId();
    final myName = _currentDisplayName();
    final hostParticipant = JamParticipant(
      id: myId,
      name: myName,
      avatarUrl: _currentAvatarUrl(),
      isHost: true,
      isOnline: true,
      latencyMs: 4,
    );

    _lastBroadcastTrackId = initialTrack?.id ?? '';
    _lastBroadcastPlaying = isPlaying;
    _lastBroadcastPosMs = initialPositionMs;

    state = state.copyWith(
      isActive: true,
      roomCode: '$localIp:8765',
      roomName: roomName,
      isHost: true,
      hostUserId: myId,
      hostName: myName,
      localServerIp: '$localIp:8765',
      transportMode: JamTransportMode.nearbyWifiP2P,
      connectionStatus: JamConnectionStatus.connected,
      maxParticipants: 10,
      driftMs: 6,
      syncedPositionMs: initialPositionMs,
      syncedIsPlaying: isPlaying,
      syncedTrack: initialTrack,
      syncedTrackId: initialTrack?.id ?? '',
      participants: [hostParticipant],
      sharedQueue: initialTrack != null
          ? [
              JamQueueItem(
                track: initialTrack,
                addedBy: myName,
                addedByUserId: myId,
                upvotes: 1,
                upvotedByIds: [myId],
              ),
            ]
          : const [],
      chatMessages: const [],
      clearError: true,
    );

    _p2pBroadcastTimer = Timer.periodic(const Duration(seconds: 3), (_) {
      if (!mounted || !state.isActive || !state.isHost) return;
      final player = _ref.read(meloPlayerProvider);
      _broadcastP2pPayload({
        'type': 'sync_playback',
        'track': player.currentTrack?.toJson(),
        'isPlaying': player.isPlaying,
        'positionMs': player.position.inMilliseconds,
        'sentAtMs': DateTime.now().millisecondsSinceEpoch,
      });
    });
    return true;
  }

  Future<bool> _joinLocalP2pRoom(String hostAddress) async {
    state = state.copyWith(
      transportMode: JamTransportMode.nearbyWifiP2P,
      connectionStatus: JamConnectionStatus.connecting,
      clearError: true,
    );

    final normalized = hostAddress.contains(':') ? hostAddress : '$hostAddress:8765';
    final uri = Uri.tryParse('ws://$normalized');
    if (uri == null || uri.host.isEmpty) {
      state = state.copyWith(
        isActive: false,
        connectionStatus: JamConnectionStatus.error,
        errorMessage: 'Invalid host IP address. Example: 192.168.1.42:8765',
      );
      return false;
    }

    try {
      _p2pClientSocket = await WebSocket.connect(uri.toString())
          .timeout(const Duration(seconds: 6));
      _p2pClientSocket!.listen(
        (raw) {
          if (raw is String && mounted) {
            _handleIncomingP2pMessage(raw);
          }
        },
        onDone: () {
          if (!mounted) return;
          state = _createDefaultJamState().copyWith(
            transportMode: JamTransportMode.nearbyWifiP2P,
            connectionStatus: JamConnectionStatus.closed,
            errorMessage: 'Disconnected from LAN Jam host.',
          );
          unawaited(_pauseLocalPlayerSilently());
        },
        onError: (_) {
          if (!mounted) return;
          state = state.copyWith(
            connectionStatus: JamConnectionStatus.error,
            errorMessage: 'Lost connection to LAN host.',
          );
        },
      );

      final me = JamParticipant(
        id: _currentUserId(),
        name: _currentDisplayName(),
        avatarUrl: _currentAvatarUrl(),
        isHost: false,
        isOnline: true,
        latencyMs: 10,
      );

      _p2pClientSocket!.add(jsonEncode({
        'type': 'hello',
        'participant': me.toJson(),
      }));

      state = state.copyWith(
        isActive: true,
        roomCode: normalized,
        roomName: 'LAN P2P Jam',
        isHost: false,
        localServerIp: normalized,
        transportMode: JamTransportMode.nearbyWifiP2P,
        connectionStatus: JamConnectionStatus.connected,
        participants: [me],
        clearError: true,
      );
      return true;
    } catch (e) {
      state = state.copyWith(
        isActive: false,
        connectionStatus: JamConnectionStatus.error,
        errorMessage: 'Could not reach LAN host ($normalized): $e',
      );
      return false;
    }
  }

  Future<void> _handleIncomingP2pHttpRequest(HttpRequest req) async {
    if (!WebSocketTransformer.isUpgradeRequest(req)) {
      req.response
        ..statusCode = HttpStatus.ok
        ..write('QT Player LAN Jam P2P endpoint')
        ..close();
      return;
    }

    if (state.participants.length >= state.maxParticipants) {
      req.response
        ..statusCode = HttpStatus.serviceUnavailable
        ..write('Room is full (max ${state.maxParticipants})')
        ..close();
      return;
    }

    try {
      final socket = await WebSocketTransformer.upgrade(req);
      _p2pClients.add(socket);
      socket.listen(
        (raw) {
          if (raw is String && mounted) {
            _handleIncomingP2pMessage(raw, sourceClient: socket);
          }
        },
        onDone: () => _p2pClients.remove(socket),
        onError: (_) => _p2pClients.remove(socket),
      );
      final player = _ref.read(meloPlayerProvider);
      socket.add(jsonEncode({
        'type': 'room_snapshot',
        'roomName': state.roomName,
        'hostUserId': state.hostUserId,
        'participants': state.participants.map((p) => p.toJson()).toList(),
        'sharedQueue': state.sharedQueue.map((q) => q.toJson()).toList(),
        'chatMessages': state.chatMessages.map((m) => m.toJson()).toList(),
        'track': player.currentTrack?.toJson(),
        'isPlaying': player.isPlaying,
        'positionMs': player.position.inMilliseconds,
        'sentAtMs': DateTime.now().millisecondsSinceEpoch,
      }));
    } catch (_) {}
  }

  void _handleIncomingP2pMessage(String raw, {WebSocket? sourceClient}) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return;
      final type = decoded['type'] as String? ?? '';
      switch (type) {
        case 'hello':
          final rawPart = decoded['participant'];
          if (rawPart is Map) {
            final peer = JamParticipant.fromJson(Map<String, dynamic>.from(rawPart));
            final filtered =
                state.participants.where((p) => p.id != peer.id).toList();
            if (filtered.length < state.maxParticipants) {
              state = state.copyWith(participants: [...filtered, peer]);
              _broadcastP2pRoomSnapshot();
            }
          }
          break;
        case 'room_snapshot':
          final participantsRaw =
              decoded['participants'] as List<dynamic>? ?? const [];
          final queueRaw = decoded['sharedQueue'] as List<dynamic>? ?? const [];
          final chatRaw = decoded['chatMessages'] as List<dynamic>? ?? const [];
          final trackMap = decoded['track'] is Map
              ? Map<String, dynamic>.from(decoded['track'] as Map)
              : null;
          state = state.copyWith(
            roomName: decoded['roomName']?.toString() ?? state.roomName,
            hostUserId: decoded['hostUserId']?.toString() ?? state.hostUserId,
            participants: participantsRaw
                .whereType<Map>()
                .map((m) => JamParticipant.fromJson(Map<String, dynamic>.from(m)))
                .toList(),
            sharedQueue: queueRaw
                .whereType<Map>()
                .map((m) => JamQueueItem.fromJson(Map<String, dynamic>.from(m)))
                .toList(),
            chatMessages: chatRaw
                .whereType<Map>()
                .map((m) => JamChatMessage.fromJson(Map<String, dynamic>.from(m)))
                .toList(),
            syncedTrack: trackMap != null ? MusicTrack.fromJson(trackMap) : null,
            syncedTrackId: trackMap?['id']?.toString() ?? '',
            syncedIsPlaying: decoded['isPlaying'] as bool? ?? false,
            syncedPositionMs: (decoded['positionMs'] as num?)?.toInt() ?? 0,
          );
          if (!state.isHost) {
            _applyP2pSync(decoded);
          }
          break;
        case 'sync_playback':
          if (!state.isHost) {
            _applyP2pSync(decoded);
          }
          break;
        case 'chat':
          if (decoded['payload'] is Map) {
            final msg = JamChatMessage.fromJson(
              Map<String, dynamic>.from(decoded['payload'] as Map),
            );
            if (!state.chatMessages.any((m) => m.id == msg.id)) {
              state = state.copyWith(chatMessages: [...state.chatMessages, msg]);
              if (state.isHost) {
                _broadcastP2pPayload(decoded, exclude: sourceClient);
              }
            }
          }
          break;
        case 'emoji':
          _pushEmojiBurst(
            emoji: decoded['emoji']?.toString() ?? '🔥',
            senderId: decoded['senderId']?.toString() ?? 'peer',
            senderName: decoded['senderName']?.toString() ?? 'Listener',
          );
          if (state.isHost) {
            _broadcastP2pPayload(decoded, exclude: sourceClient);
          }
          break;
      }
    } catch (_) {}
  }

  void _applyP2pSync(Map<String, dynamic> decoded) {
    final trackMap = decoded['track'] is Map
        ? Map<String, dynamic>.from(decoded['track'] as Map)
        : null;
    final track = trackMap != null ? MusicTrack.fromJson(trackMap) : null;
    final playing = decoded['isPlaying'] as bool? ?? false;
    final posMs = (decoded['positionMs'] as num?)?.toInt() ?? 0;
    final drift = posMs - _ref.read(meloPlayerProvider).position.inMilliseconds;

    state = state.copyWith(
      syncedTrack: track ?? state.syncedTrack,
      syncedTrackId: track?.id ?? state.syncedTrackId,
      syncedIsPlaying: playing,
      syncedPositionMs: posMs,
      driftMs: drift,
    );
    unawaited(
      _reconcileGuestAudio(
        remoteTrack: track,
        remotePlaying: playing,
        authoritativePosMs: posMs,
        driftMs: drift,
      ),
    );
  }

  void _broadcastP2pRoomSnapshot() {
    if (!state.isHost) return;
    final player = _ref.read(meloPlayerProvider);
    _broadcastP2pPayload({
      'type': 'room_snapshot',
      'roomName': state.roomName,
      'hostUserId': state.hostUserId,
      'participants': state.participants.map((p) => p.toJson()).toList(),
      'sharedQueue': state.sharedQueue.map((q) => q.toJson()).toList(),
      'chatMessages': state.chatMessages.map((m) => m.toJson()).toList(),
      'track': player.currentTrack?.toJson(),
      'isPlaying': player.isPlaying,
      'positionMs': player.position.inMilliseconds,
      'sentAtMs': DateTime.now().millisecondsSinceEpoch,
    });
  }

  void _broadcastP2pPayload(Map<String, dynamic> payload, {WebSocket? exclude}) {
    final encoded = jsonEncode(payload);
    if (state.isHost) {
      for (final client in List<WebSocket>.from(_p2pClients)) {
        if (identical(client, exclude)) continue;
        try {
          client.add(encoded);
        } catch (_) {
          _p2pClients.remove(client);
        }
      }
    } else if (_p2pClientSocket != null) {
      try {
        _p2pClientSocket!.add(encoded);
      } catch (_) {}
    }
  }

  Future<void> _disposeLocalP2pTransport() async {
    _p2pBroadcastTimer?.cancel();
    _p2pBroadcastTimer = null;
    for (final client in List<WebSocket>.from(_p2pClients)) {
      try {
        await client.close();
      } catch (_) {}
    }
    _p2pClients.clear();
    try {
      await _p2pClientSocket?.close();
    } catch (_) {}
    _p2pClientSocket = null;
    try {
      await _localWsServer?.close(force: true);
    } catch (_) {}
    _localWsServer = null;
  }

  List<JamQueueItem> _parseQueueList(dynamic rawList) {
    if (rawList is! List) return state.sharedQueue;
    return rawList
        .whereType<Map>()
        .map((m) => JamQueueItem.fromJson(Map<String, dynamic>.from(m)))
        .toList();
  }

  List<JamQueueItem> _sortQueueByUpvotes(
    List<JamQueueItem> items,
    String activeTrackId,
  ) {
    final active = items.where((q) => q.track.id == activeTrackId).toList();
    final rest = items.where((q) => q.track.id != activeTrackId).toList()
      ..sort((a, b) => b.upvotes.compareTo(a.upvotes));
    return [...active, ...rest];
  }

  Future<String> _resolveLocalIp() async {
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
      );
      for (final iface in interfaces) {
        for (final addr in iface.addresses) {
          if (!addr.isLoopback && addr.address.contains('.')) {
            return addr.address;
          }
        }
      }
    } catch (_) {}
    return '192.168.1.42';
  }

  @override
  void dispose() {
    _playerSubscription?.close();
    _disposeSocket();
    unawaited(_disposeLocalP2pTransport());
    super.dispose();
  }
}

final jamSessionProvider =
    StateNotifierProvider<JamSessionController, JamSessionState>((ref) {
  return JamSessionController(ref);
});
