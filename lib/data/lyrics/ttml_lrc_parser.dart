import '../models/lyrics_model.dart';

/// Ported from Melo's `TtmlLyricsParser.kt` & `LyricsUtils.kt`.
/// Parses Apple-style TTML word timings (`<span begin="..." end="...">`),
/// enhanced LRC word tags (`<00:12.34>`), KuGou word-offset tags (`[12000,3400]<0,300,0>word`),
/// and standard LRC lines (`[00:12.34]`) into `SyncedLyrics` (`LyricLine` + `List<LyricWord>`).
class TtmlLrcParser {
  TtmlLrcParser._();

  static final RegExp _lrcLineRegex =
      RegExp(r'^\[(\d{1,2}):(\d{2})[.:](\d{2,3})\](.*)$');
  static final RegExp _lrcWordRegex =
      RegExp(r'<(\d{1,2}):(\d{2})[.:](\d{2,3})>([^<]*)');
  static final RegExp _lrcWordTagRegex =
      RegExp(r'<\d{1,2}:\d{2}[.:]\d{2,3}>');
  static final RegExp _lrcMetadataRegex = RegExp(r'^\[[a-zA-Z]+:.*\]$');
  static final RegExp _kugouLineRegex = RegExp(r'^\[(\d+),(\d+)\](.*)$');
  static final RegExp _kugouWordRegex = RegExp(r'<(\d+),(\d+),(\d+)>([^<]*)');

  static final RegExp _ttmlParagraphRegex = RegExp(
    r'<(?:[\w-]+:)?p\b([^>]*)>([\s\S]*?)<\/(?:[\w-]+:)?p>',
    caseSensitive: false,
  );
  static final RegExp _ttmlSpanRegex = RegExp(
    r'<(?:[\w-]+:)?span\b([^>]*)>([\s\S]*?)<\/(?:[\w-]+:)?span>',
    caseSensitive: false,
  );
  static final RegExp _attrBeginRegex = RegExp(
    r'''\bbegin\s*=\s*["']([^"']+)["']''',
    caseSensitive: false,
  );
  static final RegExp _attrEndRegex = RegExp(
    r'''\bend\s*=\s*["']([^"']+)["']''',
    caseSensitive: false,
  );
  static final RegExp _xmlTagStripRegex = RegExp(r'<[^>]+>');

  /// Detects if a document is Apple-style / broadcast TTML XML.
  static bool looksLikeTtml(String raw) {
    final trimmed = raw.trimLeft();
    if (trimmed.isEmpty) return false;
    final lower = trimmed.toLowerCase();
    if (lower.contains('<!doctype') || lower.contains('<!entity')) {
      return false;
    }
    return lower.contains('<tt') && lower.contains('<p');
  }

  /// Auto-detects TTML, Enhanced LRC, KuGou word-LRC, standard LRC, or plain text
  /// and parses into [SyncedLyrics].
  static SyncedLyrics parse({
    required String trackId,
    required String rawDocument,
    required String providerName,
  }) {
    final cleaned = _stripLeadingNoise(rawDocument);
    if (cleaned.isEmpty) {
      return SyncedLyrics(
        trackId: trackId,
        providerName: providerName,
        isWordTimed: false,
        lines: const <LyricLine>[],
      );
    }

    if (looksLikeTtml(cleaned)) {
      final ttmlParsed = parseTtml(
        trackId: trackId,
        ttmlText: cleaned,
        providerName: providerName,
      );
      if (ttmlParsed.lines.isNotEmpty) {
        return ttmlParsed;
      }
    }

    if (_looksLikeKugouFormat(cleaned)) {
      final kugouParsed = _parseKugouLyrics(
        trackId: trackId,
        rawText: cleaned,
        providerName: providerName,
      );
      if (kugouParsed.lines.isNotEmpty) {
        return kugouParsed;
      }
    }

    return parseLrc(
      trackId: trackId,
      lrcText: cleaned,
      providerName: providerName,
    );
  }

  /// Parses TTML XML directly into word-timed [SyncedLyrics], also supporting
  /// conversion to enhanced LRC (`parseToEnhancedLrc`).
  static SyncedLyrics parseTtml({
    required String trackId,
    required String ttmlText,
    String providerName = 'lrc.red TTML',
  }) {
    final normalized = _stripLeadingNoise(ttmlText);
    if (normalized.isEmpty ||
        normalized.toLowerCase().contains('<!doctype') ||
        normalized.toLowerCase().contains('<!entity')) {
      return SyncedLyrics(
        trackId: trackId,
        providerName: providerName,
        isWordTimed: false,
        lines: const <LyricLine>[],
      );
    }

    final parsedLines = <LyricLine>[];
    var hasWordTimings = false;

    final pMatches = _ttmlParagraphRegex.allMatches(normalized);
    for (final pMatch in pMatches) {
      final pAttrs = pMatch.group(1) ?? '';
      final pInner = pMatch.group(2) ?? '';

      int? lineStartMs = parseTimeExpression(
        _attrBeginRegex.firstMatch(pAttrs)?.group(1),
      );
      int? lineEndMs = parseTimeExpression(
        _attrEndRegex.firstMatch(pAttrs)?.group(1),
      );

      final words = <LyricWord>[];
      final spanMatches = _ttmlSpanRegex.allMatches(pInner).toList();

      if (spanMatches.isNotEmpty) {
        for (var i = 0; i < spanMatches.length; i++) {
          final sMatch = spanMatches[i];
          final sAttrs = sMatch.group(1) ?? '';
          final sInner = sMatch.group(2) ?? '';
          final wordText = _decodeXmlEntities(
            sInner.replaceAll(_xmlTagStripRegex, ''),
          ).trim();
          if (wordText.isEmpty) continue;

          final wStart = parseTimeExpression(
            _attrBeginRegex.firstMatch(sAttrs)?.group(1),
          );
          final wEnd = parseTimeExpression(
            _attrEndRegex.firstMatch(sAttrs)?.group(1),
          );

          if (wStart != null) {
            lineStartMs ??= wStart;
            final resolvedEnd = wEnd ?? (wStart + 380);
            if (lineEndMs == null || resolvedEnd > lineEndMs) {
              lineEndMs = resolvedEnd;
            }
            words.add(
              LyricWord(
                text: wordText,
                startMs: wStart,
                endMs: resolvedEnd,
              ),
            );
          }
        }
      }

      final lineText = _decodeXmlEntities(
        pInner
            .replaceAll(RegExp(r'<(?:[\w-]+:)?br\s*\/?>', caseSensitive: false), ' ')
            .replaceAll(_xmlTagStripRegex, ' '),
      ).replaceAll(RegExp(r'\s+'), ' ').trim();

      if (lineText.isEmpty || lineStartMs == null) continue;

      if (words.isNotEmpty) {
        hasWordTimings = true;
        // Fill any missing word end timings smoothly from next word start
        final normalizedWords = <LyricWord>[];
        for (var i = 0; i < words.length; i++) {
          final current = words[i];
          final nextStart =
              (i + 1 < words.length) ? words[i + 1].startMs : (lineEndMs ?? (current.startMs + 500));
          final endMs = current.endMs > current.startMs
              ? current.endMs
              : (nextStart > current.startMs ? nextStart : current.startMs + 350);
          normalizedWords.add(
            LyricWord(
              text: current.text,
              startMs: current.startMs,
              endMs: endMs,
            ),
          );
        }
        parsedLines.add(
          LyricLine(
            startMs: lineStartMs,
            endMs: lineEndMs ?? (normalizedWords.last.endMs + 200),
            text: lineText,
            words: normalizedWords,
          ),
        );
      } else {
        parsedLines.add(
          LyricLine(
            startMs: lineStartMs,
            endMs: lineEndMs ?? (lineStartMs + 3500),
            text: lineText,
            words: const <LyricWord>[],
          ),
        );
      }
    }

    parsedLines.sort((a, b) => a.startMs.compareTo(b.startMs));
    _fillLineEndTimestamps(parsedLines);

    return SyncedLyrics(
      trackId: trackId,
      providerName: providerName,
      isWordTimed: hasWordTimings,
      lines: parsedLines,
    );
  }

  /// Converts TTML XML to enhanced LRC string with `[mm:ss.xx]<mm:ss.xx>word` tags,
  /// matching Melo's `TtmlLyricsParser.parseToEnhancedLrc`.
  static String? parseToEnhancedLrc(String ttmlText) {
    final parsed = parseTtml(trackId: 'temp', ttmlText: ttmlText);
    if (parsed.lines.isEmpty) return null;

    final buffer = StringBuffer();
    for (final line in parsed.lines) {
      buffer.write('[${formatLrcTimestamp(line.startMs)}]');
      if (line.words.isNotEmpty) {
        for (var i = 0; i < line.words.length; i++) {
          final word = line.words[i];
          buffer.write('<${formatLrcTimestamp(word.startMs)}>${word.text}');
          if (i + 1 < line.words.length) buffer.write(' ');
        }
      } else {
        buffer.write(line.text);
      }
      buffer.writeln();
    }
    final result = buffer.toString().trim();
    return result.isEmpty ? null : result;
  }

  /// Parses enhanced word-timed LRC (`[00:12.34]<00:12.34>Word1 <00:12.80>Word2`)
  /// and standard LRC (`[00:12.34]Line text`).
  static SyncedLyrics parseLrc({
    required String trackId,
    required String lrcText,
    String providerName = 'LRCLIB',
  }) {
    final rawLines = lrcText.split(RegExp(r'\r?\n'));
    final syncedLines = <LyricLine>[];
    final plainLines = <String>[];
    var isWordTimed = false;

    for (final raw in rawLines) {
      final sanitized = _sanitizeLrcLine(raw);
      if (sanitized.isEmpty || _lrcMetadataRegex.hasMatch(sanitized)) {
        continue;
      }

      final match = _lrcLineRegex.firstMatch(sanitized);
      if (match != null) {
        final minutes = int.tryParse(match.group(1) ?? '0') ?? 0;
        final seconds = int.tryParse(match.group(2) ?? '0') ?? 0;
        final fractionStr = match.group(3) ?? '0';
        final fraction = int.tryParse(fractionStr) ?? 0;
        final millis = fractionStr.length == 2 ? fraction * 10 : fraction;
        final lineStartMs = minutes * 60000 + seconds * 1000 + millis;

        final bodyWithTags = (match.group(4) ?? '').trim();
        if (_lrcWordTagRegex.hasMatch(bodyWithTags)) {
          isWordTimed = true;
          final rawWords = <_RawTimedWord>[];
          for (final wMatch in _lrcWordRegex.allMatches(bodyWithTags)) {
            final wMin = int.tryParse(wMatch.group(1) ?? '0') ?? 0;
            final wSec = int.tryParse(wMatch.group(2) ?? '0') ?? 0;
            final wFracStr = wMatch.group(3) ?? '0';
            final wFrac = int.tryParse(wFracStr) ?? 0;
            final wMs = wFracStr.length == 2 ? wFrac * 10 : wFrac;
            final wordStartMs = wMin * 60000 + wSec * 1000 + wMs;
            final wordText = (wMatch.group(4) ?? '').trim();
            if (wordText.isNotEmpty) {
              rawWords.add(_RawTimedWord(text: wordText, startMs: wordStartMs));
            }
          }

          final displayText = bodyWithTags
              .replaceAll(_lrcWordTagRegex, ' ')
              .replaceAll(RegExp(r'\s+'), ' ')
              .trim();
          if (displayText.isEmpty && rawWords.isEmpty) continue;

          final words = <LyricWord>[];
          for (var i = 0; i < rawWords.length; i++) {
            final current = rawWords[i];
            final nextStart = (i + 1 < rawWords.length)
                ? rawWords[i + 1].startMs
                : (current.startMs + 450);
            words.add(
              LyricWord(
                text: current.text,
                startMs: current.startMs,
                endMs: nextStart > current.startMs
                    ? nextStart
                    : current.startMs + 350,
              ),
            );
          }

          final endMs =
              words.isNotEmpty ? words.last.endMs : (lineStartMs + 3200);
          syncedLines.add(
            LyricLine(
              startMs: lineStartMs,
              endMs: endMs,
              text: displayText.isNotEmpty
                  ? displayText
                  : words.map((w) => w.text).join(' '),
              words: words,
            ),
          );
        } else {
          final cleanText = bodyWithTags
              .replaceAll(RegExp(r'\[\d{1,2}:\d{2}(?:[.:]\d{1,3})?\]'), '')
              .trim();
          if (cleanText.isEmpty) continue;
          syncedLines.add(
            LyricLine(
              startMs: lineStartMs,
              endMs: lineStartMs + 3500,
              text: cleanText,
              words: const <LyricWord>[],
            ),
          );
        }
      } else {
        final plain = sanitized.trim();
        if (plain.isNotEmpty) {
          plainLines.add(plain);
        }
      }
    }

    if (syncedLines.isNotEmpty) {
      syncedLines.sort((a, b) => a.startMs.compareTo(b.startMs));
      _fillLineEndTimestamps(syncedLines);
      return SyncedLyrics(
        trackId: trackId,
        providerName: providerName,
        isWordTimed: isWordTimed,
        lines: syncedLines,
      );
    }

    // Fallback: synthesize evenly spaced line timings for plain lyrics
    final synthesized = <LyricLine>[];
    for (var i = 0; i < plainLines.length; i++) {
      final start = i * 3500;
      synthesized.add(
        LyricLine(
          startMs: start,
          endMs: start + 3500,
          text: plainLines[i],
          words: const <LyricWord>[],
        ),
      );
    }
    return SyncedLyrics(
      trackId: trackId,
      providerName: providerName,
      isWordTimed: false,
      lines: synthesized,
    );
  }

  static bool _looksLikeKugouFormat(String text) {
    for (final raw in text.split(RegExp(r'\r?\n'))) {
      final line = raw.trim();
      if (line.isEmpty || _lrcMetadataRegex.hasMatch(line)) continue;
      final match = _kugouLineRegex.firstMatch(line);
      if (match != null) {
        final startMs = int.tryParse(match.group(1) ?? '0') ?? 0;
        if (startMs > 999) return true;
      }
    }
    return false;
  }

  static SyncedLyrics _parseKugouLyrics({
    required String trackId,
    required String rawText,
    required String providerName,
  }) {
    final lines = <LyricLine>[];
    var isWordTimed = false;

    for (final raw in rawText.split(RegExp(r'\r?\n'))) {
      final line = raw.trim();
      if (line.isEmpty || _lrcMetadataRegex.hasMatch(line)) continue;
      final match = _kugouLineRegex.firstMatch(line);
      if (match == null) continue;

      final lineStartMs = int.tryParse(match.group(1) ?? '0') ?? 0;
      final lineDurationMs = int.tryParse(match.group(2) ?? '0') ?? 3000;
      final body = match.group(3) ?? '';

      final words = <LyricWord>[];
      for (final wMatch in _kugouWordRegex.allMatches(body)) {
        final offsetMs = int.tryParse(wMatch.group(1) ?? '0') ?? 0;
        final durMs = int.tryParse(wMatch.group(2) ?? '300') ?? 300;
        final wordText = (wMatch.group(4) ?? '').trim();
        if (wordText.isEmpty) continue;
        final wStart = lineStartMs + offsetMs;
        words.add(
          LyricWord(
            text: wordText,
            startMs: wStart,
            endMs: wStart + (durMs > 0 ? durMs : 300),
          ),
        );
      }

      final plainText = body
          .replaceAllMapped(_kugouWordRegex, (m) => m.group(4) ?? '')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      if (plainText.isEmpty && words.isEmpty) continue;

      if (words.isNotEmpty) isWordTimed = true;
      lines.add(
        LyricLine(
          startMs: lineStartMs,
          endMs: lineStartMs + lineDurationMs,
          text: plainText.isNotEmpty
              ? plainText
              : words.map((w) => w.text).join(' '),
          words: words,
        ),
      );
    }

    lines.sort((a, b) => a.startMs.compareTo(b.startMs));
    _fillLineEndTimestamps(lines);

    return SyncedLyrics(
      trackId: trackId,
      providerName: providerName,
      isWordTimed: isWordTimed,
      lines: lines,
    );
  }

  static void _fillLineEndTimestamps(List<LyricLine> lines) {
    for (var i = 0; i < lines.length; i++) {
      final current = lines[i];
      final nextStart =
          (i + 1 < lines.length) ? lines[i + 1].startMs : (current.startMs + 4000);
      final adjustedEnd = current.words.isNotEmpty
          ? (current.words.last.endMs > current.startMs
              ? current.words.last.endMs
              : nextStart)
          : (nextStart > current.startMs ? nextStart : current.startMs + 3500);

      if (adjustedEnd != current.endMs) {
        lines[i] = LyricLine(
          startMs: current.startMs,
          endMs: adjustedEnd,
          text: current.text,
          words: current.words,
        );
      }
    }
  }

  /// Parses TTML time expressions (`"00:12.34"`, `"01:02:03.450"`, `"12.34s"`, `"12.34"`).
  static int? parseTimeExpression(String? value) {
    final normalized = value?.trim() ?? '';
    if (normalized.isEmpty) return null;

    if (normalized.toLowerCase().endsWith('ms')) {
      final ms = double.tryParse(
        normalized.substring(0, normalized.length - 2),
      );
      return ms?.round();
    }

    if (normalized.toLowerCase().endsWith('s')) {
      final seconds = double.tryParse(
        normalized.substring(0, normalized.length - 1),
      );
      return seconds != null ? (seconds * 1000).round() : null;
    }

    final asNumber = double.tryParse(normalized);
    if (asNumber != null) {
      return (asNumber * 1000).round();
    }

    final parts = normalized.split(':');
    if (parts.length == 2) {
      final minutes = int.tryParse(parts[0]);
      final secMillis = _parseSecondsWithFraction(parts[1]);
      if (minutes == null || secMillis == null) return null;
      return minutes * 60000 + secMillis.$1 * 1000 + secMillis.$2;
    } else if (parts.length == 3) {
      final hours = int.tryParse(parts[0]);
      final minutes = int.tryParse(parts[1]);
      final secMillis = _parseSecondsWithFraction(parts[2]);
      if (hours == null || minutes == null || secMillis == null) return null;
      return hours * 3600000 +
          minutes * 60000 +
          secMillis.$1 * 1000 +
          secMillis.$2;
    }
    return null;
  }

  static (int, int)? _parseSecondsWithFraction(String value) {
    final dotIndex = value.indexOf('.');
    if (dotIndex < 0) {
      final sec = int.tryParse(value);
      return sec != null ? (sec, 0) : null;
    }
    final sec = int.tryParse(value.substring(0, dotIndex));
    if (sec == null) return null;
    final fracRaw = value.substring(dotIndex + 1);
    if (fracRaw.isEmpty) return (sec, 0);
    final digits =
        fracRaw.length >= 3 ? fracRaw.substring(0, 3) : fracRaw.padRight(3, '0');
    final millis = int.tryParse(digits);
    return millis != null ? (sec, millis) : null;
  }

  static String formatLrcTimestamp(int timeMs) {
    final safe = timeMs < 0 ? 0 : timeMs;
    final totalSeconds = safe ~/ 1000;
    final minutes = (totalSeconds ~/ 60).toString().padLeft(2, '0');
    final seconds = (totalSeconds % 60).toString().padLeft(2, '0');
    final hundredths = ((safe % 1000) ~/ 10).toString().padLeft(2, '0');
    return '$minutes:$seconds.$hundredths';
  }

  static String _stripLeadingNoise(String value) {
    return value.replaceFirst(RegExp(r'^[\s\uFEFF]+'), '');
  }

  static String _sanitizeLrcLine(String rawLine) {
    if (rawLine.isEmpty) return rawLine;
    final trimmed = rawLine.trim();
    final firstBracket = trimmed.indexOf('[');
    if (firstBracket > 0) {
      return trimmed.substring(firstBracket);
    }
    return trimmed;
  }

  static String _decodeXmlEntities(String input) {
    return input
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&apos;', "'")
        .replaceAll('&#39;', "'");
  }
}

class _RawTimedWord {
  const _RawTimedWord({
    required this.text,
    required this.startMs,
  });

  final String text;
  final int startMs;
}
