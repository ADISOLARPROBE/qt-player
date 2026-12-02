import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'auth_user.dart';

/// Default API base URL.
/// - `10.0.2.2:4000` maps to `localhost:4000` on the Android Emulator.
/// - On a physical Android phone, pass `--dart-define=API_BASE_URL=http://<YOUR_PC_IP>:4000`
///   or set it directly in the app's Server URL dialog.
const String kDefaultAuthApiBaseUrl = String.fromEnvironment(
  'API_BASE_URL',
  defaultValue: 'http://10.0.2.2:4000',
);

/// Abstraction over secure key-value storage so production uses Android Keystore / iOS Keychain
/// and tests can inject [InMemoryTokenStorage] without platform channel mocks.
abstract class TokenStorage {
  Future<String?> getAccessToken();
  Future<String?> getRefreshToken();
  Future<void> saveTokens({
    required String accessToken,
    required String refreshToken,
  });
  Future<AuthUser?> getCachedUser();
  Future<void> saveCachedUser(AuthUser user);
  Future<void> clearAuthSession();
  Future<String?> getCustomApiBaseUrl();
  Future<void> saveCustomApiBaseUrl(String baseUrl);
}

/// Encrypted token storage backed by `flutter_secure_storage`.
class SecureTokenStorage implements TokenStorage {
  static const String _kAccessTokenKey = 'qt_auth_access_token';
  static const String _kRefreshTokenKey = 'qt_auth_refresh_token';
  static const String _kCachedUserKey = 'qt_auth_cached_user';
  static const String _kApiBaseUrlKey = 'qt_auth_api_base_url';

  final FlutterSecureStorage _storage;

  const SecureTokenStorage({FlutterSecureStorage? storage})
      : _storage = storage ??
            const FlutterSecureStorage(
              aOptions: AndroidOptions(encryptedSharedPreferences: true),
            );

  @override
  Future<String?> getAccessToken() => _storage.read(key: _kAccessTokenKey);

  @override
  Future<String?> getRefreshToken() => _storage.read(key: _kRefreshTokenKey);

  @override
  Future<void> saveTokens({
    required String accessToken,
    required String refreshToken,
  }) async {
    await _storage.write(key: _kAccessTokenKey, value: accessToken);
    await _storage.write(key: _kRefreshTokenKey, value: refreshToken);
  }

  @override
  Future<AuthUser?> getCachedUser() async {
    final raw = await _storage.read(key: _kCachedUserKey);
    if (raw == null || raw.isEmpty) return null;
    try {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      return AuthUser.fromJson(map);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> saveCachedUser(AuthUser user) async {
    await _storage.write(key: _kCachedUserKey, value: jsonEncode(user.toJson()));
  }

  @override
  Future<void> clearAuthSession() async {
    await _storage.delete(key: _kAccessTokenKey);
    await _storage.delete(key: _kRefreshTokenKey);
    await _storage.delete(key: _kCachedUserKey);
  }

  @override
  Future<String?> getCustomApiBaseUrl() => _storage.read(key: _kApiBaseUrlKey);

  @override
  Future<void> saveCustomApiBaseUrl(String baseUrl) async {
    final clean = baseUrl.trim();
    if (clean.isEmpty) {
      await _storage.delete(key: _kApiBaseUrlKey);
    } else {
      await _storage.write(key: _kApiBaseUrlKey, value: clean);
    }
  }
}

/// Simple in-memory implementation used for automated unit and widget tests.
class InMemoryTokenStorage implements TokenStorage {
  String? _accessToken;
  String? _refreshToken;
  AuthUser? _cachedUser;
  String? _customBaseUrl;

  @override
  Future<String?> getAccessToken() async => _accessToken;

  @override
  Future<String?> getRefreshToken() async => _refreshToken;

  @override
  Future<void> saveTokens({
    required String accessToken,
    required String refreshToken,
  }) async {
    _accessToken = accessToken;
    _refreshToken = refreshToken;
  }

  @override
  Future<AuthUser?> getCachedUser() async => _cachedUser;

  @override
  Future<void> saveCachedUser(AuthUser user) async {
    _cachedUser = user;
  }

  @override
  Future<void> clearAuthSession() async {
    _accessToken = null;
    _refreshToken = null;
    _cachedUser = null;
  }

  @override
  Future<String?> getCustomApiBaseUrl() async => _customBaseUrl;

  @override
  Future<void> saveCustomApiBaseUrl(String baseUrl) async {
    _customBaseUrl = baseUrl.trim().isEmpty ? null : baseUrl.trim();
  }
}
