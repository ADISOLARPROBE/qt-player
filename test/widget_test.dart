import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qt_music_player/app.dart';
import 'package:qt_music_player/core/widgets/floating_glass_dock.dart';
import 'package:qt_music_player/data/auth/auth_api_client.dart';
import 'package:qt_music_player/data/auth/auth_provider.dart';
import 'package:qt_music_player/data/auth/token_storage.dart';
import 'package:qt_music_player/data/jam/jam_sync_service.dart';
import 'package:qt_music_player/data/models/jam_session_model.dart';
import 'package:qt_music_player/data/models/music_track.dart';
import 'package:qt_music_player/data/playback/local_library_service.dart';
import 'package:qt_music_player/data/playback/qt_audio_handler.dart';
import 'package:qt_music_player/data/spotify/spotify_import_service.dart';
import 'package:qt_music_player/data/youtube/youtube_audio_service.dart';
import 'package:qt_music_player/features/jam/jam_party_screen.dart';
import 'package:qt_music_player/features/player/capsule_mini_player.dart';
import 'package:qt_music_player/features/player/now_playing_screen.dart';

/// Deterministic HTTP adapter simulating Express `/api/auth/*`, `/api/user/me`,
/// and `/api/sync/*` endpoints (including offline failures & idempotent outbox replay).
class _TestBackendHttpAdapter implements HttpClientAdapter {
  final Map<String, Map<String, String>> _usersByEmail = {};
  final Set<String> _validAccessTokens = {};
  final Set<String> _validRefreshTokens = {};
  final Map<String, List<Map<String, dynamic>>> _favoritesByEmail = {};
  final Map<String, List<Map<String, dynamic>>> _playlistsByEmail = {};
  final Map<String, List<Map<String, dynamic>>> _historyByEmail = {};
  final Map<String, List<Map<String, dynamic>>> _searchesByEmail = {};
  final Set<String> _processedMutationIds = {};
  int _tokenCounter = 0;
  bool simulateOffline = false;

  ResponseBody _jsonResponse(int statusCode, Map<String, dynamic> body) {
    return ResponseBody.fromBytes(
      Uint8List.fromList(utf8.encode(jsonEncode(body))),
      statusCode,
      headers: <String, List<String>>{
        Headers.contentTypeHeader: <String>[Headers.jsonContentType],
      },
    );
  }

  void expireAccessTokens() {
    _validAccessTokens.clear();
  }

  String? _emailFromAuth(RequestOptions options) {
    final authHeader = options.headers['Authorization']?.toString() ?? '';
    final token = authHeader.startsWith('Bearer ')
        ? authHeader.substring('Bearer '.length)
        : '';
    if (!_validAccessTokens.contains(token)) return null;
    return token.split(':').last;
  }

  Map<String, dynamic> _snapshotFor(String email) {
    return <String, dynamic>{
      'favorites': _favoritesByEmail[email] ?? const <Map<String, dynamic>>[],
      'playlists': _playlistsByEmail[email] ?? const <Map<String, dynamic>>[],
      'savedYoutubePlaylists': const <Map<String, dynamic>>[],
      'recentlyPlayed': (_historyByEmail[email] ?? const <Map<String, dynamic>>[])
          .map((e) => e['track'])
          .whereType<Map<String, dynamic>>()
          .toList(),
      'listeningHistory': <String, dynamic>{
        'items': _historyByEmail[email] ?? const <Map<String, dynamic>>[],
        'total': (_historyByEmail[email] ?? const <Map<String, dynamic>>[]).length,
      },
      'searchHistory': _searchesByEmail[email] ?? const <Map<String, dynamic>>[],
    };
  }

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final path = options.path;
    final method = options.method.toUpperCase();
    final data = options.data is Map<String, dynamic>
        ? options.data as Map<String, dynamic>
        : <String, dynamic>{};

    if (method == 'POST' && path.endsWith('/api/auth/register')) {
      final name = (data['name']?.toString() ?? '').trim();
      final email = (data['email']?.toString() ?? '').trim().toLowerCase();
      final password = data['password']?.toString() ?? '';

      if (_usersByEmail.containsKey(email)) {
        return _jsonResponse(409, <String, dynamic>{
          'code': 'EMAIL_ALREADY_REGISTERED',
          'message': 'An account with this email already exists.',
        });
      }

      final id = 'user_${_usersByEmail.length + 1}';
      _usersByEmail[email] = <String, String>{
        'id': id,
        'name': name,
        'email': email,
        'password': password,
        'bio': 'Music Lover',
        'avatarUrl': data['avatarUrl']?.toString() ?? '',
      };

      final access = 'access_${++_tokenCounter}:$email';
      final refresh = 'refresh_${++_tokenCounter}:$email';
      _validAccessTokens.add(access);
      _validRefreshTokens.add(refresh);

      return _jsonResponse(201, <String, dynamic>{
        'user': _publicUser(_usersByEmail[email]!),
        'accessToken': access,
        'refreshToken': refresh,
      });
    }

    if (method == 'POST' && path.endsWith('/api/auth/login')) {
      final email = (data['email']?.toString() ?? '').trim().toLowerCase();
      final password = data['password']?.toString() ?? '';
      final stored = _usersByEmail[email];
      if (stored == null || stored['password'] != password) {
        return _jsonResponse(401, <String, dynamic>{
          'code': 'INVALID_CREDENTIALS',
          'message': 'Invalid email or password.',
        });
      }

      final access = 'access_${++_tokenCounter}:$email';
      final refresh = 'refresh_${++_tokenCounter}:$email';
      _validAccessTokens.add(access);
      _validRefreshTokens.add(refresh);

      return _jsonResponse(200, <String, dynamic>{
        'user': _publicUser(stored),
        'accessToken': access,
        'refreshToken': refresh,
      });
    }

    if (method == 'POST' && path.endsWith('/api/auth/refresh')) {
      if (simulateOffline) {
        return _jsonResponse(503, <String, dynamic>{
          'message': 'Server waking up (Render cold start)',
        });
      }
      // Yield once so concurrent 401 interceptors overlap in flight
      await Future<void>.delayed(Duration.zero);
      final refresh = data['refreshToken']?.toString() ?? '';
      if (!_validRefreshTokens.contains(refresh)) {
        return _jsonResponse(401, <String, dynamic>{
          'code': 'SESSION_EXPIRED',
          'message': 'Your session has expired. Please log in again.',
        });
      }
      _validRefreshTokens.remove(refresh);
      final email = refresh.split(':').last;
      final stored = _usersByEmail[email]!;
      final nextAccess = 'access_${++_tokenCounter}:$email';
      final nextRefresh = 'refresh_${++_tokenCounter}:$email';
      _validAccessTokens.add(nextAccess);
      _validRefreshTokens.add(nextRefresh);

      return _jsonResponse(200, <String, dynamic>{
        'user': _publicUser(stored),
        'accessToken': nextAccess,
        'refreshToken': nextRefresh,
      });
    }

    if (method == 'POST' && path.endsWith('/api/auth/logout')) {
      final refresh = data['refreshToken']?.toString() ?? '';
      _validRefreshTokens.remove(refresh);
      return _jsonResponse(200, <String, dynamic>{
        'message': 'Logged out successfully.',
      });
    }

    if (method == 'POST' && path.endsWith('/api/auth/forgot-password')) {
      final email = (data['email']?.toString() ?? '').trim().toLowerCase();
      if (!_usersByEmail.containsKey(email)) {
        return _jsonResponse(200, <String, dynamic>{
          'message': 'If an account exists, a reset code has been generated.',
          'emailSent': false,
        });
      }
      return _jsonResponse(200, <String, dynamic>{
        'message': 'Use the 6-digit reset code below to set a new password.',
        'emailSent': false,
        'resetCode': '123456',
      });
    }

    if (method == 'POST' && path.endsWith('/api/auth/reset-password')) {
      final email = (data['email']?.toString() ?? '').trim().toLowerCase();
      final code = data['resetCode']?.toString() ?? '';
      final newPassword = data['newPassword']?.toString() ?? '';
      final stored = _usersByEmail[email];
      if (stored == null || code != '123456' || newPassword.length < 6) {
        return _jsonResponse(400, <String, dynamic>{
          'code': 'INVALID_RESET_CODE',
          'message': 'Invalid or expired reset code.',
        });
      }
      stored['password'] = newPassword;
      return _jsonResponse(200, <String, dynamic>{
        'message': 'Password reset successfully. Please log in.',
      });
    }

    if (path.endsWith('/api/user/me')) {
      if (simulateOffline) {
        return _jsonResponse(503, <String, dynamic>{
          'message': 'Server waking up (Render cold start)',
        });
      }
      final email = _emailFromAuth(options);
      if (email == null) {
        return _jsonResponse(401, <String, dynamic>{
          'code': 'TOKEN_EXPIRED',
          'message': 'Access token has expired.',
        });
      }
      final stored = _usersByEmail[email]!;
      if (method == 'PATCH') {
        if (data['name'] != null) stored['name'] = data['name'].toString();
        if (data['bio'] != null) stored['bio'] = data['bio'].toString();
        if (data['avatarUrl'] != null) {
          stored['avatarUrl'] = data['avatarUrl'].toString();
        }
      }
      return _jsonResponse(200, <String, dynamic>{
        'user': _publicUser(stored),
      });
    }

    if (path.contains('/api/sync')) {
      if (simulateOffline) {
        return _jsonResponse(503, <String, dynamic>{
          'message': 'Offline simulation',
        });
      }
      final email = _emailFromAuth(options);
      if (email == null) {
        return _jsonResponse(401, <String, dynamic>{'message': 'Unauthorized'});
      }

      if (method == 'GET' && path.endsWith('/api/sync/bootstrap')) {
        return _jsonResponse(200, _snapshotFor(email));
      }

      if (method == 'POST' && path.endsWith('/api/sync/batch')) {
        final mutations = data['mutations'] as List<dynamic>? ?? const [];
        final processedIds = <String>[];
        final favs = _favoritesByEmail.putIfAbsent(email, () => []);
        final playlists = _playlistsByEmail.putIfAbsent(email, () => []);
        final hist = _historyByEmail.putIfAbsent(email, () => []);
        final searches = _searchesByEmail.putIfAbsent(email, () => []);

        for (final raw in mutations) {
          if (raw is! Map) continue;
          final m = Map<String, dynamic>.from(raw);
          final id = (m['id'] ?? m['clientMutationId'])?.toString() ?? '';
          final type = m['type']?.toString() ?? '';
          final payload = m['payload'] is Map
              ? Map<String, dynamic>.from(m['payload'] as Map)
              : <String, dynamic>{};

          if (id.isNotEmpty) processedIds.add(id);
          if (id.isNotEmpty && _processedMutationIds.contains(id)) continue;
          if (id.isNotEmpty) _processedMutationIds.add(id);

          switch (type) {
            case 'LIKE_SONG':
              final track = Map<String, dynamic>.from(payload['track'] as Map);
              favs.removeWhere((t) => t['id'] == track['id']);
              favs.insert(0, track);
              break;
            case 'UNLIKE_SONG':
              favs.removeWhere((t) => t['id'] == payload['songId']);
              break;
            case 'CREATE_PLAYLIST':
              playlists.insert(0, <String, dynamic>{
                'id': payload['id'],
                'title': payload['title'],
                'author': _usersByEmail[email]?['name'] ?? 'Listener',
                'description': payload['description'] ?? '',
                'coverUrl': payload['coverUrl'] ?? '',
                'tracks': <Map<String, dynamic>>[],
              });
              break;
            case 'ADD_PLAYLIST_SONG':
              final plId = payload['playlistId']?.toString();
              final track = Map<String, dynamic>.from(payload['track'] as Map);
              for (final pl in playlists) {
                if (pl['id'] == plId) {
                  final tracks = (pl['tracks'] as List).cast<Map<String, dynamic>>();
                  if (!tracks.any((t) => t['id'] == track['id'])) {
                    tracks.add(track);
                  }
                }
              }
              break;
            case 'RECORD_HISTORY':
              final track = Map<String, dynamic>.from(payload['track'] as Map);
              hist.insert(0, <String, dynamic>{
                'id': 'hist_${hist.length + 1}',
                'playedAt': DateTime.now().toIso8601String(),
                'durationPlayedMs': payload['positionMs'] ?? 0,
                'track': track,
              });
              break;
            case 'CLEAR_HISTORY':
              hist.clear();
              break;
            case 'ADD_SEARCH_HISTORY':
            case 'RECORD_SEARCH':
              searches.removeWhere(
                (s) => s['query'] == payload['query'],
              );
              searches.insert(0, <String, dynamic>{
                'id': 'search_${searches.length + 1}',
                'query': payload['query'],
                'searchedAt': DateTime.now().toIso8601String(),
              });
              break;
          }
        }

        return _jsonResponse(200, <String, dynamic>{
          'processedIds': processedIds,
          'snapshot': _snapshotFor(email),
        });
      }
    }

    return _jsonResponse(404, <String, dynamic>{'message': 'Not found'});
  }

  Map<String, dynamic> _publicUser(Map<String, String> u) => <String, dynamic>{
        'id': u['id'],
        'name': u['name'],
        'email': u['email'],
        'bio': u['bio'],
        'avatarUrl': u['avatarUrl'],
      };

  @override
  void close({bool force = false}) {}
}

ProviderContainer _createTestContainer(
  InMemoryTokenStorage storage,
  _TestBackendHttpAdapter adapter,
) {
  return ProviderContainer(
    overrides: [
      tokenStorageProvider.overrideWithValue(storage),
      authControllerProvider.overrideWith((ref) {
        final client = AuthApiClient(
          tokenStorage: storage,
          httpClientAdapter: adapter,
        );
        return AuthController(
          ref: ref,
          tokenStorage: storage,
          customApiClient: client,
        );
      }),
    ],
  );
}

class _StubJamController extends JamSessionController {
  _StubJamController(super.ref, JamSessionState initialState) {
    state = initialState;
  }
}

void main() {
  test(
    'Offline sync outbox queues mutations offline, reconciles on reconnect, and isolates accounts',
    () async {
      final storage = InMemoryTokenStorage();
      final httpAdapter = _TestBackendHttpAdapter();
      final container = _createTestContainer(storage, httpAdapter);
      addTearDown(container.dispose);

      const trackA = MusicTrack(
        id: 'ytm:track:testA',
        title: 'Midnight Mirage',
        artist: 'Solar Echo',
        duration: Duration(minutes: 3, seconds: 10),
        coverUrl: '',
        streamUrl: 'ytm:track:testA',
      );

      // Register & log in User A while offline during sync
      await container
          .read(authControllerProvider.notifier)
          .register(name: 'User A', email: 'usera@example.com', password: 'password123');
      httpAdapter.simulateOffline = true;

      final libCtrl = container.read(libraryProvider.notifier);
      libCtrl.toggleLike(trackA);
      final pl = libCtrl.createPlaylist('Roadtrip Mix', 'Evening vibes');
      libCtrl.addTrackToPlaylist(pl.id, trackA);
      libCtrl.recordSearchQuery('arjit singh');
      await Future<void>.delayed(const Duration(milliseconds: 50));

      // Outbox retained offline mutations instead of losing them
      expect(container.read(libraryProvider).pendingOutboxCount, greaterThan(0));
      expect(container.read(libraryProvider).likedTracks.length, 1);

      // Reconnect and flush idempotent batch sync
      httpAdapter.simulateOffline = false;
      await libCtrl.syncWithCloud();
      expect(container.read(libraryProvider).pendingOutboxCount, 0);

      // Log out -> local personal lists cleared cleanly while cloud retains User A
      await container.read(authControllerProvider.notifier).logout();
      expect(container.read(libraryProvider).likedTracks, isEmpty);
      expect(container.read(libraryProvider).userPlaylists, isEmpty);

      // Register/log in User B -> isolated library (cannot see User A's items)
      await container
          .read(authControllerProvider.notifier)
          .register(name: 'User B', email: 'userb@example.com', password: 'password123');
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(container.read(libraryProvider).likedTracks, isEmpty);
      expect(container.read(libraryProvider).userPlaylists, isEmpty);

      // Log back in as User A -> cloud bootstrap restores Favorites + Playlist + Search History!
      await container.read(authControllerProvider.notifier).logout();
      await container
          .read(authControllerProvider.notifier)
          .login(email: 'usera@example.com', password: 'password123');
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(container.read(libraryProvider).likedTracks.length, 1);
      expect(container.read(libraryProvider).userPlaylists.length, 1);
      expect(container.read(libraryProvider).searchHistory.first.query, 'arjit singh');
    },
  );

  test(
    'Persistent login survives offline/503 cold start and concurrent 401 refresh calls',
    () async {
      final storage = InMemoryTokenStorage();
      final httpAdapter = _TestBackendHttpAdapter();
      final container1 = _createTestContainer(storage, httpAdapter);
      addTearDown(container1.dispose);

      await container1.read(authControllerProvider.notifier).register(
            name: 'Persistent Listener',
            email: 'stay@example.com',
            password: 'password123',
          );
      expect(container1.read(authControllerProvider).isAuthenticated, isTrue);
      final savedRefresh = await storage.getRefreshToken();
      expect(savedRefresh, isNotNull);

      // 1. Simulate app restart while offline / Render 503 cold-start & expired access token
      httpAdapter.expireAccessTokens();
      httpAdapter.simulateOffline = true;

      final offlineRestart = _createTestContainer(storage, httpAdapter);
      addTearDown(offlineRestart.dispose);
      offlineRestart.read(authControllerProvider);
      await Future<void>.delayed(const Duration(milliseconds: 60));

      // User stays signed in via cached profile + intact tokens (never logged out by 503!)
      expect(
        offlineRestart.read(authControllerProvider).isAuthenticated,
        isTrue,
      );
      expect(
        offlineRestart.read(authControllerProvider).user?.email,
        'stay@example.com',
      );
      expect(await storage.getRefreshToken(), equals(savedRefresh));

      // 2. Server comes back online while access token is expired -> fire 3 concurrent requests
      httpAdapter.simulateOffline = false;
      final sharedClient = AuthApiClient(
        tokenStorage: storage,
        httpClientAdapter: httpAdapter,
      );
      final responses = await Future.wait([
        sharedClient.dio.get<Map<String, dynamic>>('/api/user/me'),
        sharedClient.dio.get<Map<String, dynamic>>('/api/sync/bootstrap'),
        sharedClient.dio.get<Map<String, dynamic>>('/api/user/me'),
      ]);

      expect(responses.every((r) => r.statusCode == 200), isTrue);
      expect(await storage.getRefreshToken(), isNotNull);
      expect(await storage.getRefreshToken(), isNot(equals(savedRefresh)));
    },
  );

  testWidgets(
    'JWT Auth, IndexedStack Navigation, Bounded Home, Library History, Jam Lobby & No Overflow on Narrow Viewport',
    (WidgetTester tester) async {
      // Narrow 360x780 viewport to catch any dock/card pixel overflows
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final storage = InMemoryTokenStorage();
      final httpAdapter = _TestBackendHttpAdapter();
      final container = _createTestContainer(storage, httpAdapter);
      addTearDown(container.dispose);

      const sampleTrack = MusicTrack(
        id: 'ytm:track:dQw4w9WgXcQ',
        title: 'Test Track Long Title To Check Mini Player Constraints',
        artist: 'Test Channel',
        channelId: 'UC123',
        channelTitle: 'Test Channel',
        album: 'Single',
        duration: Duration(minutes: 3, seconds: 20),
        coverUrl: '',
        streamUrl: 'ytm:track:dQw4w9WgXcQ',
        source: TrackSource.youtube,
      );

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const QtMusicApp(),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));

      // 1. Unauthenticated users see Welcome screen (protected routes gated) and NO server URL icon
      expect(find.text('Welcome'), findsOneWidget);
      expect(find.byIcon(Icons.dns_outlined), findsNothing);
      expect(find.byType(FloatingGlassDock), findsNothing);

      // 2. Invalid login shows backend 401 error message
      await tester.tap(find.text('Login'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      await tester.enterText(
        find.byKey(const Key('auth_email_field')),
        'adi@example.com',
      );
      await tester.enterText(
        find.byKey(const Key('auth_password_field')),
        'wrongpass',
      );
      await tester.tap(find.byKey(const Key('auth_submit_button')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('Invalid email or password.'), findsOneWidget);

      // 3. Create real user account
      await tester.tap(find.text("Don't have an account? Create Account"));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      await tester.enterText(find.byKey(const Key('auth_name_field')), 'Adi');
      await tester.enterText(
        find.byKey(const Key('auth_email_field')),
        'adi@example.com',
      );
      await tester.enterText(
        find.byKey(const Key('auth_password_field')),
        'secret123',
      );
      await tester.ensureVisible(find.byKey(const Key('auth_submit_button')));
      await tester.tap(find.byKey(const Key('auth_submit_button')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));

      // 4. Inside MainShellScreen -> Home Screen with Daily Top Videos, Playlists & Bounded Curated Songs
      expect(find.byType(FloatingGlassDock), findsOneWidget);
      expect(find.byType(IndexedStack), findsOneWidget);
      expect(find.text('Search Songs & Channels'), findsOneWidget);
      expect(find.text('Curated Top Songs'), findsOneWidget);
      expect(await storage.getAccessToken(), isNotNull);

      // Verify keyboard open automatically hides the dock without overflow
      tester.view.viewInsets = const FakeViewPadding(bottom: 320);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 260));
      final hiddenOpacity = tester.widget<AnimatedOpacity>(
        find.ancestor(
          of: find.byType(FloatingGlassDock),
          matching: find.byType(AnimatedOpacity),
        ),
      );
      expect(hiddenOpacity.opacity, 0.0);
      tester.view.resetViewInsets();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 260));

      // 5. Automatic JWT token refresh works silently on 401
      final oldRefreshToken = await storage.getRefreshToken();
      httpAdapter.expireAccessTokens();
      final refreshFuture =
          container.read(authControllerProvider.notifier).refreshProfile();
      await tester.pump(const Duration(milliseconds: 150));
      await refreshFuture;
      expect(container.read(authControllerProvider).isAuthenticated, isTrue);
      expect(await storage.getRefreshToken(), isNot(equals(oldRefreshToken)));

      // 6. Mini-Player -> Now Playing transition & Equalizer modal
      container.read(qtPlayerProvider.notifier).playTrack(sampleTrack);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 280));
      expect(find.byIcon(Icons.skip_next_rounded), findsOneWidget);

      await tester.tap(
        find.descendant(
          of: find.byType(CapsuleMiniPlayer),
          matching: find.text(sampleTrack.title),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      expect(find.byType(NowPlayingScreen), findsOneWidget);
      await tester.tap(find.byIcon(Icons.arrow_back_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      // 7. Switch to Library tab -> verify History tab shows played song
      await tester.tap(find.text('Library'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Playlists'), findsOneWidget);
      expect(find.text('History'), findsOneWidget);
      await tester.tap(find.text('History'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.textContaining('Midnight Mirage'), findsNothing);
      expect(find.text(sampleTrack.title), findsWidgets);

      // 8. Switch to Party Lobby -> validate simple Create/Join UI, NO fake "Add Person" button, inline validation
      await tester.tap(find.byIcon(Icons.podcasts_rounded));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Online Room Code'), findsOneWidget);
      expect(find.text('Create Jam Room'), findsOneWidget);
      expect(find.text('Join Room'), findsOneWidget);
      expect(find.text('Add Person'), findsNothing);

      await tester.tap(find.text('Join Room'));
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text('Enter a room code (e.g. JAM-7K9P).'), findsOneWidget);

      // 9. Switch to Profile tab
      await tester.tap(find.text('Profile'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Adi'), findsOneWidget);
      expect(find.text('adi@example.com'), findsOneWidget);
      expect(find.text('Created by @solarprobe.raw'), findsOneWidget);

      // 10. Persistent login across container restart
      final restartedContainer = _createTestContainer(storage, httpAdapter);
      addTearDown(restartedContainer.dispose);
      restartedContainer.read(authControllerProvider);
      await tester.pump(const Duration(milliseconds: 200));
      expect(
        restartedContainer.read(authControllerProvider).isAuthenticated,
        isTrue,
      );

      // 11. Logout returns to Welcome screen
      await tester.tap(find.byKey(const Key('profile_logout_button')));
      await tester.pump(const Duration(milliseconds: 350));
      expect(await storage.getAccessToken(), isNull);
      expect(find.text('Welcome'), findsOneWidget);
    },
  );

  testWidgets(
    'Jam Party Guest Mode hides playback transport controls while Host sees them',
    (WidgetTester tester) async {
      const activeTrack = MusicTrack(
        id: 'ytm:track:jamSong',
        title: 'Synchronized Beat',
        artist: 'QT Radio',
        duration: Duration(minutes: 4, seconds: 0),
        coverUrl: '',
        streamUrl: 'ytm:track:jamSong',
      );

      const guestJamState = JamSessionState(
        isActive: true,
        roomCode: 'JAM-88KP',
        roomName: 'Midnight Room',
        isHost: false,
        hostUserId: 'host_1',
        hostName: 'DJ Host',
        transportMode: JamTransportMode.onlineRoomCode,
        connectionStatus: JamConnectionStatus.connected,
        maxParticipants: 10,
        driftMs: 12,
        syncedIsPlaying: true,
        syncedPositionMs: 42000,
        syncedTrack: activeTrack,
        syncedTrackId: 'ytm:track:jamSong',
        participants: [
          JamParticipant(
            id: 'host_1',
            name: 'DJ Host',
            avatarUrl: '',
            isHost: true,
            isOnline: true,
            latencyMs: 11,
          ),
          JamParticipant(
            id: 'guest_1',
            name: 'Guest Me',
            avatarUrl: '',
            isHost: false,
            isOnline: true,
            latencyMs: 16,
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            jamSessionProvider.overrideWith(
              (ref) => _StubJamController(ref, guestJamState),
            ),
          ],
          child: const MaterialApp(home: JamPartyScreen()),
        ),
      );
      await tester.pump(const Duration(milliseconds: 250));

      expect(find.textContaining('JAM-88KP'), findsOneWidget);
      expect(find.text('Listeners (2 / 10)'), findsOneWidget);
      expect(
        find.text('Host controls playback • Your audio stays synced'),
        findsOneWidget,
      );
      expect(find.text('Leave'), findsOneWidget);
      expect(find.byIcon(Icons.skip_next_rounded), findsNothing);
    },
  );

  test('SpotifyImportService extracts playlist IDs and forgot/reset password updates login', () async {
    expect(
      SpotifyImportService.extractPlaylistId(
        'https://open.spotify.com/playlist/37i9dQZF1DXcBWIGoYBM5M?si=abc123',
      ),
      '37i9dQZF1DXcBWIGoYBM5M',
    );
    expect(
      SpotifyImportService.extractPlaylistId(
        'https://open.spotify.com/embed/playlist/37i9dQZF1DX0XUsuxWHRQd',
      ),
      '37i9dQZF1DX0XUsuxWHRQd',
    );
    expect(
      SpotifyImportService.extractPlaylistId(
        'spotify:playlist:37i9dQZF1DX4dyzvuaRJ0n',
      ),
      '37i9dQZF1DX4dyzvuaRJ0n',
    );
    expect(
      SpotifyImportService.extractPlaylistId('37i9dQZF1DXcBWIGoYBM5M'),
      '37i9dQZF1DXcBWIGoYBM5M',
    );
    expect(SpotifyImportService.extractPlaylistId('https://example.com/nope'), isNull);

    final storage = InMemoryTokenStorage();
    final httpAdapter = _TestBackendHttpAdapter();
    final container = _createTestContainer(storage, httpAdapter);
    addTearDown(container.dispose);

    await container.read(authControllerProvider.notifier).register(
          name: 'Reset User',
          email: 'reset@example.com',
          password: 'oldPassword1',
        );
    await container.read(authControllerProvider.notifier).logout();

    final req = await container
        .read(authControllerProvider.notifier)
        .requestPasswordReset(email: 'reset@example.com');
    expect(req.ok, isTrue);
    expect(req.resetCode, '123456');

    final confirm = await container
        .read(authControllerProvider.notifier)
        .confirmPasswordReset(
          email: 'reset@example.com',
          resetCode: '123456',
          newPassword: 'newPassword9',
        );
    expect(confirm.ok, isTrue);

    final oldLogin = await container.read(authControllerProvider.notifier).login(
          email: 'reset@example.com',
          password: 'oldPassword1',
        );
    expect(oldLogin, isFalse);

    final newLogin = await container.read(authControllerProvider.notifier).login(
          email: 'reset@example.com',
          password: 'newPassword9',
        );
    expect(newLogin, isTrue);
  });

  test(
    'Unified MusicTrack sources strip ephemeral stream URLs on persistence and YouTubeAudioService manages TTL cache',
    () {
      // 1. Local track preserves file path untouched
      final local = MusicTrack.local(
        id: 'local_1',
        title: 'Offline Song',
        artist: 'Local Artist',
        filePathOrUri: '/storage/emulated/0/Music/song.flac',
      );
      expect(local.isLocalTrack, isTrue);
      expect(local.youtubeVideoId, isNull);
      expect(
        local.toJson()['streamUrl'],
        '/storage/emulated/0/Music/song.flac',
      );

      // 2. YouTube track strips signed googlevideo URLs when serialized to disk/cloud
      final yt = MusicTrack.youtube(
        videoId: 'dQw4w9WgXcQ',
        title: 'Online Hit',
        artist: 'Channel Artist',
      ).copyWith(
        streamUrl:
            'https://rr3---sn-ab5l6nzy.googlevideo.com/videoplayback?expire=1899999999&itag=251',
      );
      expect(yt.isYouTubeTrack, isTrue);
      expect(yt.youtubeVideoId, 'dQw4w9WgXcQ');
      final ytJson = yt.toJson();
      expect(ytJson['streamUrl'], 'ytm:track:dQw4w9WgXcQ');
      expect(ytJson['streamUrl'].toString().contains('googlevideo.com'), isFalse);

      // 3. Matched track stores metadata + optional matchedVideoId without expiring URLs
      final matched = MusicTrack.matched(
        id: 'sp_track_99',
        title: 'Blinding Lights',
        artist: 'The Weeknd',
        duration: const Duration(minutes: 3, seconds: 20),
        matchedVideoId: '4NRXx6U8ABQ',
      ).copyWith(
        streamUrl:
            'https://rr1---sn-ab5l6nzy.googlevideo.com/videoplayback?expire=1899999999&itag=140',
      );
      expect(matched.isMatchedTrack, isTrue);
      expect(matched.youtubeVideoId, '4NRXx6U8ABQ');
      final matchedJson = matched.toJson();
      expect(matchedJson['streamUrl'], 'matched:sp_track_99');
      expect(
        matchedJson['streamUrl'].toString().contains('googlevideo.com'),
        isFalse,
      );

      final roundTrip = MusicTrack.fromJson(matchedJson);
      expect(roundTrip.source, TrackSource.matched);
      expect(roundTrip.youtubeVideoId, '4NRXx6U8ABQ');

      // 4. ResolvedYouTubeAudioStream TTL expiry & service lifecycle
      final activeEntry = ResolvedYouTubeAudioStream(
        videoId: '4NRXx6U8ABQ',
        streamUrl: 'https://example.com/audio.m4a',
        headers: const {},
        container: 'mp4',
        codec: 'AAC',
        bitrateKbps: 128,
        expiresAt: DateTime.now().add(const Duration(minutes: 20)),
      );
      final expiredEntry = ResolvedYouTubeAudioStream(
        videoId: '4NRXx6U8ABQ',
        streamUrl: 'https://example.com/audio.m4a',
        headers: const {},
        container: 'mp4',
        codec: 'AAC',
        bitrateKbps: 128,
        expiresAt: DateTime.now().subtract(const Duration(seconds: 1)),
      );
      expect(activeEntry.isExpired(), isFalse);
      expect(expiredEntry.isExpired(), isTrue);

      final service = YouTubeAudioService();
      expect(service.peekCachedStream('4NRXx6U8ABQ'), isNull);
      service.invalidateCache('4NRXx6U8ABQ');
      service.dispose();
    },
  );
}
