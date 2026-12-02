import 'package:flutter/foundation.dart';

/// Individual word/syllable timing parsed from Apple TTML (`<span begin="..." end="...">`)
/// or enhanced LRC (`<00:12.34>`).
@immutable
class LyricWord {
  final String text;
  final int startMs;
  final int endMs;

  const LyricWord({
    required this.text,
    required this.startMs,
    required this.endMs,
  });

  /// Returns `true` if [positionMs] is currently inside this word's window.
  bool isActiveAt(int positionMs) =>
      positionMs >= startMs && positionMs <= endMs;

  /// Returns normalized fill progress (`0.0..1.0`) for word-by-word karaoke glow.
  double progressAt(int positionMs) {
    if (positionMs <= startMs) return 0.0;
    if (positionMs >= endMs || endMs <= startMs) return 1.0;
    return ((positionMs - startMs) / (endMs - startMs)).clamp(0.0, 1.0);
  }
}

/// A single synced lyric line with optional word-by-word syllable timings.
@immutable
class LyricLine {
  final int startMs;
  final int endMs;
  final String text;
  final List<LyricWord> words;

  const LyricLine({
    required this.startMs,
    required this.endMs,
    required this.text,
    this.words = const [],
  });

  bool get hasWordTimings => words.isNotEmpty;

  bool isActiveAt(int positionMs) =>
      positionMs >= startMs && positionMs < endMs;
}

/// Complete synced lyrics payload returned by the 6-provider cascade
/// (`lrc.red TTML -> BetterLyrics -> LyricsPlus -> Unison -> LRCLIB -> KuGou`).
@immutable
class SyncedLyrics {
  final String trackId;
  final String providerName;
  final bool isWordTimed;
  final List<LyricLine> lines;

  const SyncedLyrics({
    required this.trackId,
    required this.providerName,
    required this.isWordTimed,
    required this.lines,
  });

  bool get isEmpty => lines.isEmpty;
  bool get isNotEmpty => lines.isNotEmpty;

  /// Finds the index of the active lyric line at [positionMs].
  /// Always returns a valid index in `0..lines.length - 1` when `lines` is non-empty.
  int activeLineIndexAt(int positionMs) {
    if (lines.isEmpty) return 0;
    if (positionMs <= lines.first.startMs) return 0;

    for (int i = lines.length - 1; i >= 0; i--) {
      if (positionMs >= lines[i].startMs) {
        return i;
      }
    }
    return 0;
  }

  /// Helper returning `[previousLine, activeLine, nextLine]` for the 3-line
  /// inline lyrics preview on `NowPlayingScreen`.
  ({LyricLine? previous, LyricLine? current, LyricLine? next})
      threeLineWindowAt(int positionMs) {
    if (lines.isEmpty) {
      return (previous: null, current: null, next: null);
    }
    final idx = activeLineIndexAt(positionMs);
    return (
      previous: idx > 0 ? lines[idx - 1] : null,
      current: lines[idx],
      next: idx + 1 < lines.length ? lines[idx + 1] : null,
    );
  }
}
