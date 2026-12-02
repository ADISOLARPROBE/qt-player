import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import 'auth_user.dart';
import 'token_storage.dart';

/// Structured authentication / API exception surfaced to the UI.
class AuthApiException implements Exception {
  final String message;
  final String code;
  final int? statusCode;

  const AuthApiException({
    required this.message,
    this.code = 'AUTH_ERROR',
    this.statusCode,
  });

  bool get isUnauthorized => statusCode == 401;

  bool get isNetworkError => code == 'NETWORK_ERROR';

  @override
  String toString() => message;
}

/// Dio HTTP client configured with:
/// 1. Automatic `Authorization: Bearer <accessToken>` header injection
/// 2. Automatic `POST /api/auth/refresh` token rotation & request retry on `401`
/// 3. Clean session-expiration callback when a refresh token is expired or revoked.
class AuthApiClient {
  final TokenStorage tokenStorage;
  final VoidCallback? onSessionExpired;
  late final Dio dio;
  late final Dio _refreshDio;
  String _baseUrl;

  AuthApiClient({
    required this.tokenStorage,
    String baseUrl = kDefaultAuthApiBaseUrl,
    this.onSessionExpired,
    HttpClientAdapter? httpClientAdapter,
  }) : _baseUrl = _normalizeBaseUrl(baseUrl) {
    final options = BaseOptions(
      baseUrl: _baseUrl,
      connectTimeout: const Duration(seconds: 45),
      receiveTimeout: const Duration(seconds: 45),
      sendTimeout: const Duration(seconds: 30),
      headers: const <String, String>{
        'Content-Type': 'application/json',
        'Accept': 'application/json',
      },
    );

    dio = Dio(options);
    _refreshDio = Dio(options);

    if (httpClientAdapter != null) {
      dio.httpClientAdapter = httpClientAdapter;
      _refreshDio.httpClientAdapter = httpClientAdapter;
    }

    dio.interceptors.add(
      QueuedInterceptorsWrapper(
        onRequest: (options, handler) async {
          final skipAuth = options.extra['skipAuth'] == true;
          if (!skipAuth) {
            final accessToken = await tokenStorage.getAccessToken();
            if (accessToken != null && accessToken.isNotEmpty) {
              options.headers['Authorization'] = 'Bearer $accessToken';
            }
          }
          handler.next(options);
        },
        onError: (err, handler) async {
          final statusCode = err.response?.statusCode;
          final path = err.requestOptions.path;
          final alreadyRetried = err.requestOptions.extra['retriedAfterRefresh'] == true;
          final isAuthEndpoint = path.contains('/api/auth/login') ||
              path.contains('/api/auth/register') ||
              path.contains('/api/auth/refresh') ||
              path.contains('/api/auth/logout');

          if (statusCode == 401 && !alreadyRetried && !isAuthEndpoint) {
            final refreshed = await tryRefreshTokens();
            if (refreshed) {
              final newAccessToken = await tokenStorage.getAccessToken();
              final retryOptions = err.requestOptions;
              retryOptions.extra['retriedAfterRefresh'] = true;
              retryOptions.headers['Authorization'] = 'Bearer $newAccessToken';
              try {
                final retryResponse = await dio.fetch<dynamic>(retryOptions);
                handler.resolve(retryResponse);
                return;
              } on DioException catch (retryErr) {
                handler.next(retryErr);
                return;
              }
            } else {
              await tokenStorage.clearAuthSession();
              onSessionExpired?.call();
            }
          }

          handler.next(err);
        },
      ),
    );
  }

  String get baseUrl => _baseUrl;

  void updateBaseUrl(String newBaseUrl) {
    _baseUrl = _normalizeBaseUrl(newBaseUrl);
    dio.options.baseUrl = _baseUrl;
    _refreshDio.options.baseUrl = _baseUrl;
  }

  static String _normalizeBaseUrl(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return kDefaultAuthApiBaseUrl;
    return trimmed.endsWith('/')
        ? trimmed.substring(0, trimmed.length - 1)
        : trimmed;
  }

  /// Calls `POST /api/auth/refresh` using the stored refresh token and saves the new pair.
  Future<bool> tryRefreshTokens() async {
    final refreshToken = await tokenStorage.getRefreshToken();
    if (refreshToken == null || refreshToken.isEmpty) {
      return false;
    }

    try {
      final res = await _refreshDio.post<Map<String, dynamic>>(
        '/api/auth/refresh',
        data: <String, dynamic>{'refreshToken': refreshToken},
      );
      final body = res.data;
      if (res.statusCode == 200 && body != null) {
        final nextAccess = body['accessToken']?.toString() ?? '';
        final nextRefresh = body['refreshToken']?.toString() ?? '';
        if (nextAccess.isNotEmpty && nextRefresh.isNotEmpty) {
          await tokenStorage.saveTokens(
            accessToken: nextAccess,
            refreshToken: nextRefresh,
          );
          if (body['user'] is Map<String, dynamic>) {
            await tokenStorage.saveCachedUser(
              AuthUser.fromJson(body['user'] as Map<String, dynamic>),
            );
          }
          return true;
        }
      }
      return false;
    } catch (_) {
      return false;
    }
  }

  /// Converts any [DioException] into a clean, readable [AuthApiException].
  AuthApiException mapDioException(DioException err) {
    final status = err.response?.statusCode;
    final data = err.response?.data;

    if (data is Map<String, dynamic>) {
      final serverMsg = data['message']?.toString();
      final serverCode = data['code']?.toString() ?? 'AUTH_ERROR';
      if (serverMsg != null && serverMsg.trim().isNotEmpty) {
        return AuthApiException(
          message: serverMsg.trim(),
          code: serverCode,
          statusCode: status,
        );
      }
    }

    if (err.type == DioExceptionType.connectionTimeout ||
        err.type == DioExceptionType.sendTimeout ||
        err.type == DioExceptionType.receiveTimeout ||
        err.type == DioExceptionType.connectionError) {
      return AuthApiException(
        message:
            'Cannot reach auth server ($_baseUrl). Make sure the backend is running and Server URL is correct.',
        code: 'NETWORK_ERROR',
        statusCode: status,
      );
    }

    if (status == 401) {
      return const AuthApiException(
        message: 'Invalid credentials or expired session. Please log in again.',
        code: 'UNAUTHORIZED',
        statusCode: 401,
      );
    }

    return AuthApiException(
      message: 'Request failed${status != null ? ' (HTTP $status)' : ''}. Please try again.',
      code: 'AUTH_ERROR',
      statusCode: status,
    );
  }
}
