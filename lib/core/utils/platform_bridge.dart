import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Platform helpers for picking a gallery image and opening external URLs on Android.
class PlatformBridge {
  PlatformBridge._();

  static const MethodChannel _channel =
      MethodChannel('in.qt.qt_music_player/platform');

  /// Opens the Android gallery / photo picker and returns the saved local image path,
  /// or `null` if cancelled or unsupported.
  static Future<String?> pickProfileImage() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return null;
    try {
      final path = await _channel.invokeMethod<String>('pickProfileImage');
      if (path != null && path.trim().isNotEmpty) {
        return path.trim();
      }
    } catch (_) {}
    return null;
  }

  /// Launches Android's native speech recognizer dialog and returns the spoken query,
  /// or `null` if cancelled or unavailable.
  static Future<String?> startVoiceSearch({
    String prompt = 'Say a song, artist, or playlist',
  }) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return null;
    try {
      final spoken = await _channel.invokeMethod<String>(
        'startVoiceSearch',
        <String, dynamic>{'prompt': prompt},
      );
      if (spoken != null && spoken.trim().isNotEmpty) {
        return spoken.trim();
      }
    } catch (_) {}
    return null;
  }

  /// Opens [url] in the external browser or app (e.g. Instagram profile link).
  static Future<bool> openUrl(String url) async {
    try {
      final ok = await _channel.invokeMethod<bool>(
        'openUrl',
        <String, dynamic>{'url': url},
      );
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }
}
