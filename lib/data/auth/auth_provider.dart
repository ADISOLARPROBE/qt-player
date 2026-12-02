import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../playback/local_library_service.dart';
import '../playback/melo_audio_handler.dart';
import 'auth_api_client.dart';
import 'auth_repository.dart';
import 'auth_user.dart';
import 'token_storage.dart';

enum AuthStatus {
  initial,
  authenticating,
  authenticated,
  unauthenticated,
}

@immutable
class AuthState {
  final AuthStatus status;
  final AuthUser? user;
  final String? errorMessage;
  final String apiBaseUrl;

  const AuthState({
    this.status = AuthStatus.initial,
    this.user,
    this.errorMessage,
    this.apiBaseUrl = kDefaultAuthApiBaseUrl,
  });

  bool get isAuthenticated =>
      status == AuthStatus.authenticated && user != null;

  bool get isLoading =>
      status == AuthStatus.initial || status == AuthStatus.authenticating;

  AuthState copyWith({
    AuthStatus? status,
    AuthUser? user,
    bool clearUser = false,
    String? errorMessage,
    bool clearError = false,
    String? apiBaseUrl,
  }) {
    return AuthState(
      status: status ?? this.status,
      user: clearUser ? null : (user ?? this.user),
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      apiBaseUrl: apiBaseUrl ?? this.apiBaseUrl,
    );
  }
}

final tokenStorageProvider = Provider<TokenStorage>((ref) {
  return const SecureTokenStorage();
});

final authControllerProvider =
    StateNotifierProvider<AuthController, AuthState>((ref) {
  final tokenStorage = ref.watch(tokenStorageProvider);
  return AuthController(ref: ref, tokenStorage: tokenStorage);
});

class AuthController extends StateNotifier<AuthState> {
  final Ref _ref;
  final TokenStorage _tokenStorage;
  late final AuthApiClient _apiClient;
  late final AuthRepository _repository;

  AuthController({
    required Ref ref,
    required TokenStorage tokenStorage,
    AuthApiClient? customApiClient,
  })  : _ref = ref,
        _tokenStorage = tokenStorage,
        super(const AuthState()) {
    _apiClient = customApiClient ??
        AuthApiClient(
          tokenStorage: _tokenStorage,
          onSessionExpired: _handleExpiredSession,
        );
    _repository = AuthRepository(
      apiClient: _apiClient,
      tokenStorage: _tokenStorage,
    );
    unawaited(restoreSession());
  }

  AuthRepository get repository => _repository;
  AuthApiClient get apiClient => _apiClient;
  TokenStorage get tokenStorage => _tokenStorage;

  void clearError() {
    if (state.errorMessage != null) {
      state = state.copyWith(clearError: true);
    }
  }

  Future<void> setApiBaseUrl(String baseUrl) async {
    final trimmed = baseUrl.trim();
    await _tokenStorage.saveCustomApiBaseUrl(trimmed);
    _apiClient.updateBaseUrl(
      trimmed.isEmpty ? kDefaultAuthApiBaseUrl : trimmed,
    );
    if (mounted) {
      state = state.copyWith(apiBaseUrl: _apiClient.baseUrl, clearError: true);
    }
  }

  /// Checks secure storage on app startup and restores the authenticated user.
  Future<void> restoreSession() async {
    try {
      final savedUrl = await _tokenStorage.getCustomApiBaseUrl();
      if (savedUrl != null && savedUrl.isNotEmpty) {
        if (savedUrl.contains('0.0.0.0')) {
          await _tokenStorage.saveCustomApiBaseUrl('');
          _apiClient.updateBaseUrl(kDefaultAuthApiBaseUrl);
        } else {
          _apiClient.updateBaseUrl(savedUrl);
        }
      }

      final user = await _repository.restoreSession();
      if (!mounted) return;

      if (user != null) {
        _syncUserToLibrary(user);
        state = state.copyWith(
          status: AuthStatus.authenticated,
          user: user,
          apiBaseUrl: _apiClient.baseUrl,
          clearError: true,
        );
      } else {
        state = state.copyWith(
          status: AuthStatus.unauthenticated,
          clearUser: true,
          apiBaseUrl: _apiClient.baseUrl,
          clearError: true,
        );
      }
    } on AuthApiException catch (err) {
      if (!mounted) return;
      _ref.read(libraryProvider.notifier).signOutToWelcome();
      state = state.copyWith(
        status: AuthStatus.unauthenticated,
        clearUser: true,
        apiBaseUrl: _apiClient.baseUrl,
        errorMessage: err.isUnauthorized
            ? 'Your session has expired. Please log in again.'
            : err.message,
      );
    } catch (_) {
      if (!mounted) return;
      state = state.copyWith(
        status: AuthStatus.unauthenticated,
        clearUser: true,
        apiBaseUrl: _apiClient.baseUrl,
      );
    }
  }

  Future<bool> register({
    required String name,
    required String email,
    required String password,
    String avatarPath = '',
  }) async {
    state = state.copyWith(
      status: AuthStatus.authenticating,
      clearError: true,
    );
    try {
      final user = await _repository.register(
        name: name,
        email: email,
        password: password,
        avatarUrl: avatarPath,
      );
      if (!mounted) return false;

      _syncUserToLibrary(user, fallbackLocalAvatar: avatarPath);
      state = state.copyWith(
        status: AuthStatus.authenticated,
        user: user,
        clearError: true,
      );
      return true;
    } on AuthApiException catch (err) {
      if (!mounted) return false;
      state = state.copyWith(
        status: AuthStatus.unauthenticated,
        clearUser: true,
        errorMessage: err.message,
      );
      return false;
    } catch (_) {
      if (!mounted) return false;
      state = state.copyWith(
        status: AuthStatus.unauthenticated,
        clearUser: true,
        errorMessage: 'Registration failed. Please try again.',
      );
      return false;
    }
  }

  Future<bool> login({
    required String email,
    required String password,
  }) async {
    state = state.copyWith(
      status: AuthStatus.authenticating,
      clearError: true,
    );
    try {
      final user = await _repository.login(
        email: email,
        password: password,
      );
      if (!mounted) return false;

      _syncUserToLibrary(user);
      state = state.copyWith(
        status: AuthStatus.authenticated,
        user: user,
        clearError: true,
      );
      return true;
    } on AuthApiException catch (err) {
      if (!mounted) return false;
      state = state.copyWith(
        status: AuthStatus.unauthenticated,
        clearUser: true,
        errorMessage: err.message,
      );
      return false;
    } catch (_) {
      if (!mounted) return false;
      state = state.copyWith(
        status: AuthStatus.unauthenticated,
        clearUser: true,
        errorMessage: 'Login failed. Please try again.',
      );
      return false;
    }
  }

  Future<void> refreshProfile() async {
    if (!state.isAuthenticated) return;
    try {
      final freshUser = await _repository.getProfile();
      if (!mounted) return;
      _syncUserToLibrary(freshUser);
      state = state.copyWith(user: freshUser);
    } on AuthApiException catch (err) {
      if (err.isUnauthorized) {
        _handleExpiredSession();
      }
    } catch (_) {}
  }

  Future<bool> updateUserProfile({
    String? name,
    String? bio,
    String? avatarUrl,
  }) async {
    // Update local UI state immediately for snappy UX
    _ref.read(libraryProvider.notifier).updateProfile(
          displayName: name,
          bio: bio,
          avatarUrl: avatarUrl,
        );

    if (!state.isAuthenticated) return false;
    try {
      final updated = await _repository.updateProfile(
        name: name,
        bio: bio,
        avatarUrl: avatarUrl,
      );
      if (!mounted) return false;
      _syncUserToLibrary(updated, fallbackLocalAvatar: avatarUrl);
      state = state.copyWith(user: updated, clearError: true);
      return true;
    } on AuthApiException catch (err) {
      if (!mounted) return false;
      if (err.isUnauthorized) {
        _handleExpiredSession();
      } else {
        state = state.copyWith(errorMessage: err.message);
      }
      return false;
    } catch (_) {
      return false;
    }
  }

  Future<void> logout() async {
    try {
      await _ref.read(meloPlayerProvider.notifier).pause();
    } catch (_) {}
    await _repository.logout();
    if (!mounted) return;
    _ref.read(libraryProvider.notifier).signOutToWelcome();
    state = state.copyWith(
      status: AuthStatus.unauthenticated,
      clearUser: true,
      clearError: true,
    );
  }

  void _handleExpiredSession() {
    if (!mounted) return;
    try {
      unawaited(_ref.read(meloPlayerProvider.notifier).pause());
    } catch (_) {}
    _ref.read(libraryProvider.notifier).signOutToWelcome();
    state = state.copyWith(
      status: AuthStatus.unauthenticated,
      clearUser: true,
      errorMessage: 'Your session expired. Please log in again.',
    );
  }

  void _syncUserToLibrary(AuthUser user, {String? fallbackLocalAvatar}) {
    final currentAvatar = _ref.read(libraryProvider).userAvatarUrl;
    final resolvedAvatar = user.avatarUrl.isNotEmpty
        ? user.avatarUrl
        : ((fallbackLocalAvatar != null && fallbackLocalAvatar.isNotEmpty)
            ? fallbackLocalAvatar
            : currentAvatar);
    final libNotifier = _ref.read(libraryProvider.notifier);
    libNotifier.completeAccountSetup(
      displayName: user.name,
      bio: user.bio,
      avatarPath: resolvedAvatar,
    );
    if (user.id.isNotEmpty) {
      unawaited(
        libNotifier.bindAuthenticatedUser(
          userId: user.id,
          apiClient: _apiClient,
        ),
      );
    }
  }
}
