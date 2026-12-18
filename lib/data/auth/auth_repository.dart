import 'package:dio/dio.dart';

import 'auth_api_client.dart';
import 'auth_user.dart';
import 'token_storage.dart';

/// Repository coordinating JWT registration, login, logout, session restoration,
/// and protected user profile calls.
class AuthRepository {
  final AuthApiClient apiClient;
  final TokenStorage tokenStorage;

  const AuthRepository({
    required this.apiClient,
    required this.tokenStorage,
  });

  Future<AuthUser> register({
    required String name,
    required String email,
    required String password,
    String avatarUrl = '',
  }) async {
    try {
      final response = await apiClient.dio.post<Map<String, dynamic>>(
        '/api/auth/register',
        data: <String, dynamic>{
          'name': name.trim(),
          'email': email.trim(),
          'password': password,
          'avatarUrl': avatarUrl,
        },
        options: Options(extra: const <String, dynamic>{'skipAuth': true}),
      );

      return await _persistAuthResponse(response.data);
    } on DioException catch (err) {
      throw apiClient.mapDioException(err);
    }
  }

  Future<AuthUser> login({
    required String email,
    required String password,
  }) async {
    try {
      final response = await apiClient.dio.post<Map<String, dynamic>>(
        '/api/auth/login',
        data: <String, dynamic>{
          'email': email.trim(),
          'password': password,
        },
        options: Options(extra: const <String, dynamic>{'skipAuth': true}),
      );

      return await _persistAuthResponse(response.data);
    } on DioException catch (err) {
      throw apiClient.mapDioException(err);
    }
  }

  /// Fetches the authenticated user's profile from the protected `GET /api/user/me` route.
  /// If the access token has expired, [AuthApiClient] automatically refreshes it and retries.
  Future<AuthUser> getProfile() async {
    try {
      final response =
          await apiClient.dio.get<Map<String, dynamic>>('/api/user/me');
      final body = response.data;
      if (body == null || body['user'] is! Map<String, dynamic>) {
        throw const AuthApiException(
          message: 'Invalid profile response from server.',
          code: 'INVALID_RESPONSE',
        );
      }
      final user = AuthUser.fromJson(body['user'] as Map<String, dynamic>);
      await tokenStorage.saveCachedUser(user);
      return user;
    } on DioException catch (err) {
      throw apiClient.mapDioException(err);
    }
  }

  /// Updates the user's profile (`name`, `bio`, `avatarUrl`) via protected `PATCH /api/user/me`.
  Future<AuthUser> updateProfile({
    String? name,
    String? bio,
    String? avatarUrl,
  }) async {
    try {
      final response = await apiClient.dio.patch<Map<String, dynamic>>(
        '/api/user/me',
        data: <String, dynamic>{
          if (name != null) 'name': name.trim(),
          if (bio != null) 'bio': bio.trim(),
          if (avatarUrl != null) 'avatarUrl': avatarUrl.trim(),
        },
      );
      final body = response.data;
      if (body == null || body['user'] is! Map<String, dynamic>) {
        throw const AuthApiException(
          message: 'Invalid profile update response from server.',
          code: 'INVALID_RESPONSE',
        );
      }
      final user = AuthUser.fromJson(body['user'] as Map<String, dynamic>);
      await tokenStorage.saveCachedUser(user);
      return user;
    } on DioException catch (err) {
      throw apiClient.mapDioException(err);
    }
  }

  /// Restores login session across app restarts:
  /// 1. Reads stored tokens from secure storage.
  /// 2. Calls protected `GET /api/user/me` (triggering automatic token refresh if access token expired).
  /// 3. Clears session if refresh token is expired/revoked; falls back to cached user if temporarily offline.
  Future<AuthUser?> restoreSession() async {
    final savedUrl = await tokenStorage.getCustomApiBaseUrl();
    if (savedUrl != null && savedUrl.isNotEmpty) {
      apiClient.updateBaseUrl(savedUrl);
    }

    final accessToken = await tokenStorage.getAccessToken();
    final refreshToken = await tokenStorage.getRefreshToken();
    if ((accessToken == null || accessToken.isEmpty) &&
        (refreshToken == null || refreshToken.isEmpty)) {
      return null;
    }

    try {
      return await getProfile();
    } on AuthApiException catch (err) {
      if (err.isUnauthorized) {
        await tokenStorage.clearAuthSession();
        rethrow;
      }
      // Keep persistent login alive offline or during 5xx cold-start wakeups
      final cached = await tokenStorage.getCachedUser();
      if (cached != null) {
        return cached;
      }
      return null;
    } catch (_) {
      return tokenStorage.getCachedUser();
    }
  }

  Future<void> logout() async {
    final refreshToken = await tokenStorage.getRefreshToken();
    try {
      if (refreshToken != null && refreshToken.isNotEmpty) {
        await apiClient.dio.post<dynamic>(
          '/api/auth/logout',
          data: <String, dynamic>{'refreshToken': refreshToken},
          options: Options(extra: const <String, dynamic>{'skipAuth': true}),
        );
      }
    } catch (_) {
      // Always clear local credentials even if the server is offline during logout
    } finally {
      await tokenStorage.clearAuthSession();
    }
  }

  /// Requests a 6-digit password reset code via `POST /api/auth/forgot-password`.
  Future<({String message, bool emailSent, String? resetCode})> forgotPassword({
    required String email,
  }) async {
    try {
      final response = await apiClient.dio.post<Map<String, dynamic>>(
        '/api/auth/forgot-password',
        data: <String, dynamic>{'email': email.trim()},
        options: Options(extra: const <String, dynamic>{'skipAuth': true}),
      );
      final body = response.data ?? const <String, dynamic>{};
      return (
        message: (body['message']?.toString() ??
                'If an account exists, a reset code has been generated.')
            .trim(),
        emailSent: body['emailSent'] == true,
        resetCode: body['resetCode']?.toString(),
      );
    } on DioException catch (err) {
      throw apiClient.mapDioException(err);
    }
  }

  /// Completes a password reset via `POST /api/auth/reset-password`.
  Future<String> resetPassword({
    required String email,
    required String resetCode,
    required String newPassword,
  }) async {
    try {
      final response = await apiClient.dio.post<Map<String, dynamic>>(
        '/api/auth/reset-password',
        data: <String, dynamic>{
          'email': email.trim(),
          'resetCode': resetCode.trim(),
          'newPassword': newPassword,
        },
        options: Options(extra: const <String, dynamic>{'skipAuth': true}),
      );
      final body = response.data ?? const <String, dynamic>{};
      return (body['message']?.toString() ??
              'Password reset successfully. Please log in.')
          .trim();
    } on DioException catch (err) {
      throw apiClient.mapDioException(err);
    }
  }

  Future<AuthUser> _persistAuthResponse(Map<String, dynamic>? body) async {
    if (body == null || body['user'] is! Map<String, dynamic>) {
      throw const AuthApiException(
        message: 'Unexpected response from authentication server.',
        code: 'INVALID_RESPONSE',
      );
    }

    final accessToken = body['accessToken']?.toString() ?? '';
    final refreshToken = body['refreshToken']?.toString() ?? '';
    if (accessToken.isEmpty || refreshToken.isEmpty) {
      throw const AuthApiException(
        message: 'Authentication tokens missing from server response.',
        code: 'MISSING_TOKENS',
      );
    }

    final user = AuthUser.fromJson(body['user'] as Map<String, dynamic>);
    await tokenStorage.saveTokens(
      accessToken: accessToken,
      refreshToken: refreshToken,
    );
    await tokenStorage.saveCachedUser(user);
    return user;
  }
}
