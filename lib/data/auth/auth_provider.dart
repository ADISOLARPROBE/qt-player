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

  /// Checks secure storage on app startup, restores cached user immediately for instant
  /// zero-spinner launch (even offline), and revalidates tokens silently in the background.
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

      final accessToken = await _tokenStorage.getAccessToken();
      final refreshToken = await _tokenStorage.getRefreshToken();
      final hasTokens = (accessToken != null && accessToken.isNotEmpty) ||
          (refreshToken != null && refreshToken.isEmpty == false);
      final cachedUser = await _tokenStorage.getCachedUser();

      if (!hasTokens) {
        if (!mounted) return;
        state = state.copyWith(
          status: AuthStatus.unauthenticated,
          clearUser: true,
          apiBaseUrl: _apiClient.baseUrl,
          clearError: true,
        );
        return;
      }

      // Optimistically restore authenticated UI immediately when cachedUser exists
      if (cachedUser != null) {
        if (!mounted) return;
        _syncUserToLibrary(cachedUser);
        state = state.copyWith(
          status: AuthStatus.authenticated,
          user: cachedUser,
          apiBaseUrl: _apiClient.baseUrl,
          clearError: true,
        );
        unawaited(_revalidateCachedSessionSilently());
        return;
      }

      // Tokens exist without cachedUser — fetch profile synchronously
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
      if (err.isUnauthorized) {
        _ref.read(libraryProvider.notifier).signOutToWelcome();
        state = state.copyWith(
          status: AuthStatus.unauthenticated,
          clearUser: true,
          apiBaseUrl: _apiClient.baseUrl,
          errorMessage: 'Your session has expired. Please log in again.',
        );
      }
    } catch (_) {
      if (!mounted) return;
      if (!state.isAuthenticated) {
        state = state.copyWith(
          status: AuthStatus.unauthenticated,
          clearUser: true,
          apiBaseUrl: _apiClient.baseUrl,
        );
      }
    }
  }

  Future<void> _revalidateCachedSessionSilently() async {
    try {
      final freshUser = await _repository.getProfile();
      if (!mounted || !state.isAuthenticated) return;
      _syncUserToLibrary(freshUser);
      state = state.copyWith(user: freshUser, clearError: true);
    } on AuthApiException catch (err) {
      if (!mounted) return;
      if (err.isUnauthorized) {
        // Double-check whether tokens were actually cleared by an explicit 401 refresh rejection
        final remainingRefresh = await _tokenStorage.getRefreshToken();
        if (remainingRefresh == null || remainingRefresh.isEmpty) {
          _handleExpiredSession();
        }
      }
      // Network errors or 5xx Render cold-start errors keep the user signed in!
    } catch (_) {}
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
        final remainingRefresh = await _tokenStorage.getRefreshToken();
        if (remainingRefresh == null || remainingRefresh.isEmpty) {
          _handleExpiredSession();
        }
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

  Future<({bool ok, String message, bool emailSent, String? resetCode})>
      requestPasswordReset({required String email}) async {
    state = state.copyWith(clearError: true);
    try {
      final res = await _repository.forgotPassword(email: email);
      return (
        ok: true,
        message: res.message,
        emailSent: res.emailSent,
        resetCode: res.resetCode,
      );
    } on AuthApiException catch (err) {
      return (
        ok: false,
        message: err.message,
        emailSent: false,
        resetCode: null,
      );
    } catch (_) {
      return (
        ok: false,
        message: 'Could not request reset code. Please try again.',
        emailSent: false,
        resetCode: null,
      );
    }
  }

  Future<({bool ok, String message})> confirmPasswordReset({
    required String email,
    required String resetCode,
    required String newPassword,
  }) async {
    state = state.copyWith(clearError: true);
    try {
      final msg = await _repository.resetPassword(
        email: email,
        resetCode: resetCode,
        newPassword: newPassword,
      );
      return (ok: true, message: msg);
    } on AuthApiException catch (err) {
      return (ok: false, message: err.message);
    } catch (_) {
      return (
        ok: false,
        message: 'Password reset failed. Please try again.',
      );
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
