import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app_colors.dart';

/// Atmospheric color palette extracted from a track's YouTube thumbnail / artwork.
/// Drives photo-reactive background tinting, soft dome glow, and like/control accents.
@immutable
class ArtworkPalette {
  final Color dominantColor;
  final Color ambientTopColor;
  final Color accentColor;
  final bool isDark;

  const ArtworkPalette({
    required this.dominantColor,
    required this.ambientTopColor,
    required this.accentColor,
    this.isDark = true,
  });

  static const ArtworkPalette starlitReverie = ArtworkPalette(
    dominantColor: Color(0xFF6B2226),
    ambientTopColor: Color(0xFF943236),
    accentColor: Color(0xFFFF6B6B),
    isDark: true,
  );

  static const ArtworkPalette defaultPalette = starlitReverie;

  ArtworkPalette copyWith({
    Color? dominantColor,
    Color? ambientTopColor,
    Color? accentColor,
    bool? isDark,
  }) {
    return ArtworkPalette(
      dominantColor: dominantColor ?? this.dominantColor,
      ambientTopColor: ambientTopColor ?? this.ambientTopColor,
      accentColor: accentColor ?? this.accentColor,
      isDark: isDark ?? this.isDark,
    );
  }
}

/// Extracts and caches real pixel-sampled color palettes from YouTube thumbnails
/// with an instant deterministic seed fallback while image bytes load.
class ArtworkPaletteExtractor {
  ArtworkPaletteExtractor._();

  static final Map<String, ArtworkPalette> _cache = <String, ArtworkPalette>{};

  static const List<ArtworkPalette> _curatedPalettes = [
    ArtworkPalette(
      dominantColor: Color(0xFF6E2024),
      ambientTopColor: Color(0xFF9E3136),
      accentColor: Color(0xFFFF6B6B),
      isDark: true,
    ),
    ArtworkPalette(
      dominantColor: Color(0xFF4B2D73),
      ambientTopColor: Color(0xFF6E44A6),
      accentColor: AppColors.accentLavender,
      isDark: true,
    ),
    ArtworkPalette(
      dominantColor: Color(0xFF1F4E5B),
      ambientTopColor: Color(0xFF2E7182),
      accentColor: AppColors.accentMint,
      isDark: true,
    ),
    ArtworkPalette(
      dominantColor: Color(0xFF7A3B2E),
      ambientTopColor: Color(0xFFA8543E),
      accentColor: Color(0xFFFF9A6C),
      isDark: true,
    ),
    ArtworkPalette(
      dominantColor: Color(0xFF27396B),
      ambientTopColor: Color(0xFF3E579E),
      accentColor: AppColors.accentPeriwinkle,
      isDark: true,
    ),
    ArtworkPalette(
      dominantColor: Color(0xFF5E1D39),
      ambientTopColor: Color(0xFF8C2D56),
      accentColor: AppColors.liveCoral,
      isDark: true,
    ),
  ];

  /// Synchronously returns a cached or deterministic [ArtworkPalette].
  static ArtworkPalette extractFromSeed(String? seed) {
    if (seed == null || seed.trim().isEmpty) {
      return ArtworkPalette.starlitReverie;
    }

    final key = seed.trim();
    final cached = _cache[key];
    if (cached != null) return cached;

    int hash = 0;
    for (int i = 0; i < key.length; i++) {
      hash = 31 * hash + key.codeUnitAt(i);
    }
    final resolved = _curatedPalettes[hash.abs() % _curatedPalettes.length];
    _cache[key] = resolved;
    return resolved;
  }

  /// Samples real pixels from an HTTP(S) thumbnail URL (`24x24` downsampled)
  /// to compute the true dominant, ambient, and accent colors of the photo.
  static Future<ArtworkPalette> extractFromImageUrl(
    String? imageUrl, {
    String? fallbackSeed,
  }) async {
    final trimmed = imageUrl?.trim() ?? '';
    if (trimmed.isEmpty ||
        (!trimmed.startsWith('http://') && !trimmed.startsWith('https://'))) {
      return extractFromSeed(fallbackSeed ?? trimmed);
    }

    final cached = _cache[trimmed];
    if (cached != null) return cached;

    try {
      final provider = ResizeImage(
        NetworkImage(trimmed),
        width: 24,
        height: 24,
      );
      final completer = Completer<ui.Image>();
      final stream = provider.resolve(ImageConfiguration.empty);
      late final ImageStreamListener listener;
      listener = ImageStreamListener(
        (ImageInfo info, bool _) {
          if (!completer.isCompleted) {
            completer.complete(info.image);
          }
          stream.removeListener(listener);
        },
        onError: (Object error, StackTrace? stackTrace) {
          if (!completer.isCompleted) {
            completer.completeError(error, stackTrace);
          }
          stream.removeListener(listener);
        },
      );
      stream.addListener(listener);

      final image = await completer.future.timeout(const Duration(seconds: 4));
      final byteData =
          await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      if (byteData == null) {
        return extractFromSeed(fallbackSeed ?? trimmed);
      }

      final bytes = byteData.buffer.asUint8List();
      double weightedR = 0;
      double weightedG = 0;
      double weightedB = 0;
      double totalWeight = 0;

      Color? bestVibrant;
      double bestScore = -1.0;

      for (int i = 0; i + 3 < bytes.length; i += 4) {
        final r = bytes[i];
        final g = bytes[i + 1];
        final b = bytes[i + 2];
        final a = bytes[i + 3];
        if (a < 140) continue;

        final c = Color.fromARGB(255, r, g, b);
        final hsv = HSVColor.fromColor(c);
        // Ignore pure black letterbox bars and washed-out pure white glare
        if (hsv.value < 0.12) continue;
        if (hsv.saturation < 0.08 && hsv.value > 0.90) continue;

        final weight = 0.35 + hsv.saturation * 1.4 + hsv.value * 0.35;
        weightedR += r * weight;
        weightedG += g * weight;
        weightedB += b * weight;
        totalWeight += weight;

        final vibrancyScore =
            hsv.saturation * 1.6 + (1.0 - (hsv.value - 0.68).abs());
        if (vibrancyScore > bestScore) {
          bestScore = vibrancyScore;
          bestVibrant = c;
        }
      }

      if (totalWeight <= 0) {
        return extractFromSeed(fallbackSeed ?? trimmed);
      }

      final avgColor = Color.fromARGB(
        255,
        (weightedR / totalWeight).round().clamp(0, 255),
        (weightedG / totalWeight).round().clamp(0, 255),
        (weightedB / totalWeight).round().clamp(0, 255),
      );

      final baseHsv = HSVColor.fromColor(avgColor);
      final vibrantHsv = bestVibrant != null
          ? HSVColor.fromColor(bestVibrant)
          : baseHsv;

      // Dominant dome/scrim tint: deep atmospheric shade derived from photo hue
      final dominant = baseHsv
          .withSaturation((baseHsv.saturation * 1.15).clamp(0.32, 0.78))
          .withValue(baseHsv.value.clamp(0.24, 0.44))
          .toColor();

      // Ambient top glow: slightly warmer/brighter atmospheric hue
      final ambientTop = vibrantHsv
          .withSaturation((vibrantHsv.saturation * 1.1).clamp(0.36, 0.82))
          .withValue(vibrantHsv.value.clamp(0.38, 0.62))
          .toColor();

      // Soft luminous accent for active heart, rim glow, and dials
      final accent = vibrantHsv
          .withSaturation(vibrantHsv.saturation.clamp(0.45, 0.88))
          .withValue(vibrantHsv.value.clamp(0.72, 0.95))
          .toColor();

      final palette = ArtworkPalette(
        dominantColor: dominant,
        ambientTopColor: ambientTop,
        accentColor: accent,
        isDark: true,
      );
      _cache[trimmed] = palette;
      if (fallbackSeed != null && fallbackSeed.isNotEmpty) {
        _cache[fallbackSeed] = palette;
      }
      return palette;
    } catch (_) {
      return extractFromSeed(fallbackSeed ?? trimmed);
    }
  }

  static Future<ArtworkPalette> extract(String? coverUrlOrSeed) async {
    return extractFromImageUrl(
      coverUrlOrSeed,
      fallbackSeed: coverUrlOrSeed,
    );
  }
}

/// Notifier that holds the active [ArtworkPalette] and updates dynamically
/// from each song's YouTube thumbnail or cover art.
class ArtworkPaletteNotifier extends StateNotifier<ArtworkPalette> {
  String _activeRequestKey = '';

  ArtworkPaletteNotifier() : super(ArtworkPalette.starlitReverie);

  void updateFromTrack({String? coverUrl, String? title, String? id}) {
    final url = coverUrl?.trim() ?? '';
    final seed = '${id ?? ''}_${title ?? ''}_$url';
    _activeRequestKey = seed;

    // Set immediate cached or seed palette first so there is zero frame lag
    if (url.isNotEmpty && ArtworkPaletteExtractor._cache.containsKey(url)) {
      state = ArtworkPaletteExtractor._cache[url]!;
      return;
    }
    state = ArtworkPaletteExtractor.extractFromSeed(seed);

    if (url.startsWith('http://') || url.startsWith('https://')) {
      unawaited(_resolveLivePhotoPalette(url, seed));
    }
  }

  Future<void> _resolveLivePhotoPalette(String url, String requestKey) async {
    final livePalette = await ArtworkPaletteExtractor.extractFromImageUrl(
      url,
      fallbackSeed: requestKey,
    );
    if (!mounted || _activeRequestKey != requestKey) return;
    state = livePalette;
  }

  void setSeed(String? seed) {
    state = ArtworkPaletteExtractor.extractFromSeed(seed);
  }

  void setPalette(ArtworkPalette palette) {
    state = palette;
  }
}

final artworkPaletteProvider =
    StateNotifierProvider<ArtworkPaletteNotifier, ArtworkPalette>((ref) {
  return ArtworkPaletteNotifier();
});

final artworkPaletteBySeedProvider =
    Provider.family<ArtworkPalette, String?>((ref, seed) {
  if (seed == null || seed.isEmpty) {
    return ref.watch(artworkPaletteProvider);
  }
  return ArtworkPaletteExtractor.extractFromSeed(seed);
});
