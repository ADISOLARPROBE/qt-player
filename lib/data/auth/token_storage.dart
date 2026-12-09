import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'auth_user.dart';

/// Default API base URL pointing to the deployed Render backend.
/// Can still be overridden at build time via `--dart-define=API_BASE_URL=...`
/// or in-app via the Server URL dialog.
const String kDefaultAuthApiBaseUrl = String.fromEnvironment(
  'API_BASE_URL',
  defaultValue: 'https://android-music-player.onrender.com',
);

/// Abstraction over secure key-value storage so production uses Android Keystore / iOS Keychain
/// (with resilient local Hive mirror fallback on OEM devices) and tests inject [InMemoryTokenStorage].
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

/// Encrypted token storage backed by `flutter_secure_storage` with a synchronized Hive
/// fallback mirror so OEM Android Keystore cold-boot hiccups never drop a user's persistent login.
class SecureTokenStorage implements TokenStorage {
  static const String _kAccessTokenKey = 'qt_auth_access_token';
  static const String _kRefreshTokenKey = 'qt_auth_refresh_token';
  static const String _kCachedUserKey = 'qt_auth_cached_user';
  static const String _kApiBaseUrlKey = 'qt_auth_api_base_url';
  static const String _kHiveMirrorBox = 'melo_user_profile_v1';

  final FlutterSecureStorage _storage;

  const SecureTokenStorage({FlutterSecureStorage? storage})
      : _storage = storage ??
            const FlutterSecureStorage(
              aOptions: AndroidOptions(
                encryptedSharedPreferences: true,
                resetOnError: true,
              ),
            );

  Box<dynamic>? _hiveBoxOrNull() {
    try {
      if (Hive.isBoxOpen(_kHiveMirrorBox)) {
        return Hive.box<dynamic>(_kHiveMirrorBox);
      }
    } catch (_) {}
    return null;
  }

  Future<String?> _readResilient(String key) async {
    try {
      final val = await _storage.read(key: key);
      if (val != null && val.isNotEmpty) {
        return val;
      }
    } catch (_) {}

    final fallback = _hiveBoxOrNull()?.get(key)?.toString();
    if (fallback != null && fallback.isNotEmpty) {
      try {
        await _storage.write(key: key, value: fallback);
      } catch (_) {}
      return fallback;
    }
    return null;
  }

  Future<void> _writeResilient(String key, String value) async {
    try {
      await _storage.write(key: key, value: value);
    } catch (_) {}
    try {
      await _hiveBoxOrNull()?.put(key, value);
    } catch (_) {}
  }

  Future<void> _deleteResilient(String key) async {
    try {
      await _storage.delete(key: key);
    } catch (_) {}
    try {
      await _hiveBoxOrNull()?.delete(key);
    } catch (_) {}
  }

  @override
  Future<String?> getAccessToken() => _readResilient(_kAccessTokenKey);

  @override
  Future<String?> getRefreshToken() => _readResilient(_kRefreshTokenKey);

  @override
  Future<void> saveTokens({
    required String accessToken,
    required String refreshToken,
  }) async {
    await _writeResilient(_kAccessTokenKey, accessToken);
    await _writeResilient(_kRefreshTokenKey, refreshToken);
  }

  @override
  Future<AuthUser?> getCachedUser() async {
    final raw = await _readResilient(_kCachedUserKey);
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
    await _writeResilient(_kCachedUserKey, jsonEncode(user.toJson()));
  }

  @override
  Future<void> clearAuthSession() async {
    await _deleteResilient(_kAccessTokenKey);
    await _deleteResilient(_kRefreshTokenKey);
    await _deleteResilient(_kCachedUserKey);
  }

  @override
  Future<String?> getCustomApiBaseUrl() => _readResilient(_kApiBaseUrlKey);

  @override
  Future<void> saveCustomApiBaseUrl(String baseUrl) async {
    final clean = baseUrl.trim();
    if (clean.isEmpty) {
      await _deleteResilient(_kApiBaseUrlKey);
    } else {
      await _writeResilient(_kApiBaseUrlKey, clean);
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
