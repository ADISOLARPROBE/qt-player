import 'package:flutter/foundation.dart';

/// Origin source of a playable track across the unified multi-source playback pipeline.
enum TrackSource {
  youtube('YouTube'),
  matched('Matched Track'),
  addon('Lossless Add-on'),
  local('Local Storage');

  final String label;
  const TrackSource(this.label);

  static TrackSource fromName(String? value) {
    switch (value?.toLowerCase()) {
      case 'matched':
        return TrackSource.matched;
      case 'addon':
        return TrackSource.addon;
      case 'local':
        return TrackSource.local;
      case 'youtube':
      default:
        return TrackSource.youtube;
    }
  }
}

/// Technical audio stream quality metadata for Kurate-style inline credit breakdowns
/// and lossless badge indicators.
@immutable
class StreamQualityInfo {
  final String codec;
  final int bitrateKbps;
  final int bitDepth;
  final int sampleRateHz;
  final bool isLossless;

  const StreamQualityInfo({
    this.codec = 'AAC',
    this.bitrateKbps = 320,
    this.bitDepth = 16,
    this.sampleRateHz = 44100,
    this.isLossless = false,
  });

  static const StreamQualityInfo losslessFlac24 = StreamQualityInfo(
    codec: 'FLAC',
    bitrateKbps: 1411,
    bitDepth: 24,
    sampleRateHz: 96000,
    isLossless: true,
  );

  static const StreamQualityInfo losslessFlac16 = StreamQualityInfo(
    codec: 'FLAC',
    bitrateKbps: 1050,
    bitDepth: 16,
    sampleRateHz: 48000,
    isLossless: true,
  );

  static const StreamQualityInfo highAac320 = StreamQualityInfo(
    codec: 'AAC',
    bitrateKbps: 320,
    bitDepth: 16,
    sampleRateHz: 48000,
    isLossless: false,
  );

  static const StreamQualityInfo standardOpus160 = StreamQualityInfo(
    codec: 'OPUS',
    bitrateKbps: 160,
    bitDepth: 16,
    sampleRateHz: 48000,
    isLossless: false,
  );

  /// Compact badge summary (e.g. `FLAC • 24-bit / 96kHz` or `320kbps AAC`).
  String get summary {
    if (isLossless) {
      final khz = (sampleRateHz / 1000).toStringAsFixed(
        sampleRateHz % 1000 == 0 ? 0 : 1,
      );
      return '$codec • $bitDepth-bit / ${khz}kHz';
    }
    return '${bitrateKbps}kbps $codec';
  }

  /// Short pill text for Now Playing header (e.g. `FLAC • 24-bit` or `320kbps AAC`).
  String get shortBadge {
    if (isLossless) {
      return '$codec • $bitDepth-bit';
    }
    return '${bitrateKbps}kbps $codec';
  }

  /// Compares two [StreamQualityInfo] instances where `isLossless > bitDepth > sampleRateHz > bitrateKbps`.
  int compareQualityTo(StreamQualityInfo other) {
    if (isLossless != other.isLossless) {
      return isLossless ? 1 : -1;
    }
    if (bitDepth != other.bitDepth) {
      return bitDepth.compareTo(other.bitDepth);
    }
    if (sampleRateHz != other.sampleRateHz) {
      return sampleRateHz.compareTo(other.sampleRateHz);
    }
    return bitrateKbps.compareTo(other.bitrateKbps);
  }

  StreamQualityInfo copyWith({
    String? codec,
    int? bitrateKbps,
    int? bitDepth,
    int? sampleRateHz,
    bool? isLossless,
  }) {
    return StreamQualityInfo(
      codec: codec ?? this.codec,
      bitrateKbps: bitrateKbps ?? this.bitrateKbps,
      bitDepth: bitDepth ?? this.bitDepth,
      sampleRateHz: sampleRateHz ?? this.sampleRateHz,
      isLossless: isLossless ?? this.isLossless,
    );
  }

  Map<String, dynamic> toJson() => {
        'codec': codec,
        'bitrateKbps': bitrateKbps,
        'bitDepth': bitDepth,
        'sampleRateHz': sampleRateHz,
        'isLossless': isLossless,
      };

  factory StreamQualityInfo.fromJson(Map<String, dynamic> json) {
    return StreamQualityInfo(
      codec: json['codec'] as String? ?? 'AAC',
      bitrateKbps: (json['bitrateKbps'] as num?)?.toInt() ?? 320,
      bitDepth: (json['bitDepth'] as num?)?.toInt() ?? 16,
      sampleRateHz: (json['sampleRateHz'] as num?)?.toInt() ?? 44100,
      isLossless: json['isLossless'] as bool? ?? false,
    );
  }
}

/// Core immutable track representation unifying local device files,
/// on-demand YouTube tracks, and metadata-matched external tracks.
@immutable
class MusicTrack {
  final String id;
  final String title;
  final String artist;
  final String album;
  final Duration duration;
  final String coverUrl;
  final String streamUrl;
  final TrackSource source;
  final String genre;
  final String? canvasVideoUrl;
  final StreamQualityInfo qualityInfo;
  final bool isLiked;
  final bool isDownloaded;
  final String channelId;
  final String channelTitle;
  final String? matchedVideoId;

  const MusicTrack({
    required this.id,
    required this.title,
    required this.artist,
    this.album = 'Single',
    this.duration = const Duration(minutes: 2, seconds: 43),
    required this.coverUrl,
    required this.streamUrl,
    this.source = TrackSource.youtube,
    this.genre = 'Ambient, Easy Listening',
    this.canvasVideoUrl,
    this.qualityInfo = StreamQualityInfo.losslessFlac24,
    this.isLiked = false,
    this.isDownloaded = false,
    this.channelId = '',
    this.channelTitle = '',
    this.matchedVideoId,
  });

  /// Constructs a local device audio track (file path or `content://` URI).
  factory MusicTrack.local({
    required String id,
    required String title,
    required String artist,
    required String filePathOrUri,
    String album = 'Local Music',
    Duration duration = Duration.zero,
    String coverUrl = '',
    String genre = 'Local',
  }) {
    return MusicTrack(
      id: id,
      title: title,
      artist: artist,
      album: album,
      duration: duration,
      coverUrl: coverUrl,
      streamUrl: filePathOrUri,
      source: TrackSource.local,
      genre: genre,
      qualityInfo: StreamQualityInfo.highAac320,
      isDownloaded: true,
    );
  }

  /// Constructs an online YouTube track identified by [videoId].
  /// Never stores a raw expiring stream URL; stream resolution happens on demand.
  factory MusicTrack.youtube({
    required String videoId,
    required String title,
    required String artist,
    String album = 'YouTube',
    Duration duration = Duration.zero,
    String coverUrl = '',
    String channelId = '',
    String channelTitle = '',
    String genre = 'YouTube',
  }) {
    final cleanId = extractCanonicalVideoId(videoId) ?? videoId.trim();
    return MusicTrack(
      id: 'ytm:track:$cleanId',
      title: title,
      artist: artist,
      album: album,
      duration: duration,
      coverUrl: coverUrl.isNotEmpty
          ? coverUrl
          : 'https://i.ytimg.com/vi/$cleanId/hqdefault.jpg',
      streamUrl: 'ytm:track:$cleanId',
      source: TrackSource.youtube,
      genre: genre,
      qualityInfo: StreamQualityInfo.standardOpus160,
      channelId: channelId,
      channelTitle: channelTitle.isNotEmpty ? channelTitle : artist,
    );
  }

  /// Constructs a metadata-only track (e.g. from Spotify or external catalog)
  /// that resolves to the best matching YouTube `videoId` just before playback.
  factory MusicTrack.matched({
    required String id,
    required String title,
    required String artist,
    String album = 'Single',
    Duration duration = Duration.zero,
    String coverUrl = '',
    String genre = 'Music',
    String? matchedVideoId,
  }) {
    final cleanKey = id.startsWith('matched:') ? id : 'matched:$id';
    return MusicTrack(
      id: cleanKey,
      title: title,
      artist: artist,
      album: album,
      duration: duration,
      coverUrl: coverUrl,
      streamUrl: cleanKey,
      source: TrackSource.matched,
      genre: genre,
      qualityInfo: StreamQualityInfo.standardOpus160,
      matchedVideoId: matchedVideoId,
    );
  }

  bool get isLocalTrack => source == TrackSource.local;
  bool get isYouTubeTrack => source == TrackSource.youtube;
  bool get isMatchedTrack => source == TrackSource.matched;

  /// Extracts the 11-character YouTube `videoId` when available.
  String? get youtubeVideoId {
    if (matchedVideoId != null && matchedVideoId!.trim().isNotEmpty) {
      return extractCanonicalVideoId(matchedVideoId!) ?? matchedVideoId!.trim();
    }
    if (source == TrackSource.local) return null;
    return extractCanonicalVideoId(id) ??
        (isEphemeralStreamUrl(streamUrl)
            ? null
            : extractCanonicalVideoId(streamUrl));
  }

  static final RegExp _videoIdRegex = RegExp(r'^[a-zA-Z0-9_-]{11}$');

  static String? extractCanonicalVideoId(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    for (final prefix in const ['ytm:track:', 'yt:track:', 'yt:']) {
      if (trimmed.startsWith(prefix)) {
        final candidate = trimmed.substring(prefix.length).trim();
        if (_videoIdRegex.hasMatch(candidate)) return candidate;
      }
    }
    if (_videoIdRegex.hasMatch(trimmed)) return trimmed;
    final uri = Uri.tryParse(trimmed);
    if (uri != null) {
      final vParam = uri.queryParameters['v'];
      if (vParam != null && _videoIdRegex.hasMatch(vParam)) return vParam;
      if (uri.host.contains('youtu.be') && uri.pathSegments.isNotEmpty) {
        final seg = uri.pathSegments.first;
        if (_videoIdRegex.hasMatch(seg)) return seg;
      }
    }
    return null;
  }

  /// Returns true if [url] is a temporary signed media stream URL that must never be persisted.
  static bool isEphemeralStreamUrl(String url) {
    final lower = url.trim().toLowerCase();
    if (lower.isEmpty) return false;
    return lower.contains('googlevideo.com') ||
        lower.contains('expire=') ||
        lower.contains('itag=');
  }

  /// Safe, non-expiring logical locator suitable for local/cloud persistence.
  String get persistedStreamLocator {
    if (source == TrackSource.local) {
      return streamUrl;
    }
    if (source == TrackSource.matched) {
      return id.startsWith('matched:') ? id : 'matched:$id';
    }
    if (source == TrackSource.youtube) {
      final vid = youtubeVideoId;
      if (vid != null && vid.isNotEmpty) {
        return 'ytm:track:$vid';
      }
      return isEphemeralStreamUrl(streamUrl) ? id : streamUrl;
    }
    return isEphemeralStreamUrl(streamUrl) ? id : streamUrl;
  }

  String get channelName => channelTitle.isNotEmpty ? channelTitle : artist;

  String get formattedDuration {
    final totalSeconds = duration.inSeconds;
    final minutes = totalSeconds ~/ 60;
    final seconds = (totalSeconds % 60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  MusicTrack copyWith({
    String? id,
    String? title,
    String? artist,
    String? album,
    Duration? duration,
    String? coverUrl,
    String? streamUrl,
    TrackSource? source,
    String? genre,
    String? canvasVideoUrl,
    StreamQualityInfo? qualityInfo,
    bool? isLiked,
    bool? isDownloaded,
    String? channelId,
    String? channelTitle,
    String? matchedVideoId,
  }) {
    return MusicTrack(
      id: id ?? this.id,
      title: title ?? this.title,
      artist: artist ?? this.artist,
      album: album ?? this.album,
      duration: duration ?? this.duration,
      coverUrl: coverUrl ?? this.coverUrl,
      streamUrl: streamUrl ?? this.streamUrl,
      source: source ?? this.source,
      genre: genre ?? this.genre,
      canvasVideoUrl: canvasVideoUrl ?? this.canvasVideoUrl,
      qualityInfo: qualityInfo ?? this.qualityInfo,
      isLiked: isLiked ?? this.isLiked,
      isDownloaded: isDownloaded ?? this.isDownloaded,
      channelId: channelId ?? this.channelId,
      channelTitle: channelTitle ?? this.channelTitle,
      matchedVideoId: matchedVideoId ?? this.matchedVideoId,
    );
  }

  /// Serializes track metadata while strictly stripping ephemeral YouTube stream URLs.
  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'artist': artist,
        'album': album,
        'durationMs': duration.inMilliseconds,
        'coverUrl': coverUrl,
        'streamUrl': persistedStreamLocator,
        'source': source.name,
        'genre': genre,
        'canvasVideoUrl': canvasVideoUrl,
        'qualityInfo': qualityInfo.toJson(),
        'isLiked': isLiked,
        'isDownloaded': isDownloaded,
        'channelId': channelId,
        'channelTitle': channelTitle,
        if (matchedVideoId != null && matchedVideoId!.isNotEmpty)
          'matchedVideoId': matchedVideoId,
      };

  factory MusicTrack.fromJson(Map<String, dynamic> json) {
    final parsedSource = TrackSource.fromName(json['source'] as String?);
    final rawStream = json['streamUrl'] as String? ?? '';
    final parsedId = json['id'] as String? ?? 'unknown_id';
    final safeStream = (parsedSource != TrackSource.local &&
            isEphemeralStreamUrl(rawStream))
        ? parsedId
        : rawStream;

    return MusicTrack(
      id: parsedId,
      title: json['title'] as String? ?? 'Untitled Track',
      artist: json['artist'] as String? ?? 'Unknown Artist',
      album: json['album'] as String? ?? 'Single',
      duration: Duration(
        milliseconds: (json['durationMs'] as num?)?.toInt() ?? 163000,
      ),
      coverUrl: json['coverUrl'] as String? ?? '',
      streamUrl: safeStream,
      source: parsedSource,
      genre: json['genre'] as String? ?? 'Music',
      canvasVideoUrl: json['canvasVideoUrl'] as String?,
      qualityInfo: json['qualityInfo'] is Map<String, dynamic>
          ? StreamQualityInfo.fromJson(
              json['qualityInfo'] as Map<String, dynamic>,
            )
          : StreamQualityInfo.losslessFlac24,
      isLiked: json['isLiked'] as bool? ?? false,
      isDownloaded: json['isDownloaded'] as bool? ?? false,
      channelId: json['channelId'] as String? ?? '',
      channelTitle: json['channelTitle'] as String? ?? '',
      matchedVideoId: json['matchedVideoId'] as String?,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is MusicTrack &&
          other.id == id &&
          other.isLiked == isLiked &&
          other.isDownloaded == isDownloaded &&
          other.streamUrl == streamUrl);

  @override
  int get hashCode => Object.hash(id, isLiked, isDownloaded, streamUrl);

  /// Curated default tracks matching `SPEC.md` and `ui refrance/` with reliable royalty-free
  /// HTTPS audio streams and high-res photography.
  static const List<MusicTrack> demoTracks = [
    MusicTrack(
      id: 'track_1_starlit_reverie',
      title: 'Starlit Reverie',
      artist: 'Budiarti x Lil magrib',
      album: 'Nocturnal Botanica',
      duration: Duration(minutes: 2, seconds: 43),
      coverUrl:
          'https://images.unsplash.com/photo-1534528741775-53994a69daeb?auto=format&fit=crop&w=900&q=85',
      streamUrl:
          'https://www.soundhelix.com/examples/mp3/SoundHelix-Song-1.mp3',
      source: TrackSource.addon,
      genre: 'Ambient, Lo-fi, Dream Pop',
      canvasVideoUrl:
          'https://flutter.github.io/assets-for-api-docs/assets/videos/bee.mp4',
      qualityInfo: StreamQualityInfo.losslessFlac24,
      isLiked: true,
      isDownloaded: true,
    ),
    MusicTrack(
      id: 'track_2_midnight_confessions',
      title: 'Midnight Confessions',
      artist: 'Alexiao',
      album: 'Velvet Echoes',
      duration: Duration(minutes: 3, seconds: 18),
      coverUrl:
          'https://images.unsplash.com/photo-1518609878373-06d740f60d8b?auto=format&fit=crop&w=900&q=85',
      streamUrl:
          'https://www.soundhelix.com/examples/mp3/SoundHelix-Song-2.mp3',
      source: TrackSource.addon,
      genre: 'Neo-soul, Electronic',
      canvasVideoUrl:
          'https://flutter.github.io/assets-for-api-docs/assets/videos/butterfly.mp4',
      qualityInfo: StreamQualityInfo.losslessFlac24,
      isLiked: true,
      isDownloaded: false,
    ),
    MusicTrack(
      id: 'track_3_lost_in_the_echo',
      title: 'Lost in the Echo',
      artist: 'Kurate Ensemble',
      album: 'Analog Horizons',
      duration: Duration(minutes: 3, seconds: 54),
      coverUrl:
          'https://images.unsplash.com/photo-1508700115892-45ecd05ae2ad?auto=format&fit=crop&w=900&q=85',
      streamUrl:
          'https://www.soundhelix.com/examples/mp3/SoundHelix-Song-3.mp3',
      source: TrackSource.youtube,
      genre: 'Synthwave, Electronic',
      canvasVideoUrl:
          'https://flutter.github.io/assets-for-api-docs/assets/videos/bee.mp4',
      qualityInfo: StreamQualityInfo.highAac320,
      isLiked: false,
      isDownloaded: true,
    ),
    MusicTrack(
      id: 'track_4_orange_peel',
      title: 'Orange Peel',
      artist: 'Oneheart, Reidenshi',
      album: 'Dusk Tapes Vol. 4',
      duration: Duration(minutes: 2, seconds: 14),
      coverUrl:
          'https://images.unsplash.com/photo-1511671782779-c97d3d27a1d4?auto=format&fit=crop&w=900&q=85',
      streamUrl:
          'https://www.soundhelix.com/examples/mp3/SoundHelix-Song-4.mp3',
      source: TrackSource.addon,
      genre: 'Ambient, Easy Listening',
      canvasVideoUrl:
          'https://flutter.github.io/assets-for-api-docs/assets/videos/butterfly.mp4',
      qualityInfo: StreamQualityInfo.losslessFlac24,
      isLiked: true,
      isDownloaded: true,
    ),
    MusicTrack(
      id: 'track_5_snowfall',
      title: 'Snowfall',
      artist: 'Øneheart x Reidenshi',
      album: 'Winter Solitude',
      duration: Duration(minutes: 2, seconds: 4),
      coverUrl:
          'https://images.unsplash.com/photo-1470225620780-dba8ba36b745?auto=format&fit=crop&w=900&q=85',
      streamUrl:
          'https://www.soundhelix.com/examples/mp3/SoundHelix-Song-5.mp3',
      source: TrackSource.addon,
      genre: 'Ambient, Original Piano',
      canvasVideoUrl:
          'https://flutter.github.io/assets-for-api-docs/assets/videos/bee.mp4',
      qualityInfo: StreamQualityInfo.losslessFlac24,
      isLiked: true,
      isDownloaded: false,
    ),
    MusicTrack(
      id: 'track_6_golden_hour_glow',
      title: 'Empire State of Glow',
      artist: 'Alicia Keys',
      album: 'Unplugged Sessions',
      duration: Duration(minutes: 3, seconds: 42),
      coverUrl:
          'https://images.unsplash.com/photo-1514525253161-7a46d19cd819?auto=format&fit=crop&w=900&q=85',
      streamUrl:
          'https://www.soundhelix.com/examples/mp3/SoundHelix-Song-6.mp3',
      source: TrackSource.youtube,
      genre: 'Neo-soul, R&B, Collaborations',
      qualityInfo: StreamQualityInfo.highAac320,
      isLiked: false,
      isDownloaded: false,
    ),
    MusicTrack(
      id: 'track_7_velvet_stay',
      title: 'Velvet Stay With Me',
      artist: 'Sam Smith',
      album: 'In The Lonely Hour (Deluxe)',
      duration: Duration(minutes: 3, seconds: 12),
      coverUrl:
          'https://images.unsplash.com/photo-1493225457124-a3eb161ffa5f?auto=format&fit=crop&w=900&q=85',
      streamUrl:
          'https://www.soundhelix.com/examples/mp3/SoundHelix-Song-7.mp3',
      source: TrackSource.addon,
      genre: 'Soul, Easy Listening',
      qualityInfo: StreamQualityInfo.losslessFlac16,
      isLiked: true,
      isDownloaded: false,
    ),
    MusicTrack(
      id: 'track_8_neon_drift',
      title: 'Neon Drift 1984',
      artist: 'QT Modular',
      album: 'Cybernetic Bloom',
      duration: Duration(minutes: 4, seconds: 5),
      coverUrl:
          'https://images.unsplash.com/photo-1501386761578-eac5c94b800a?auto=format&fit=crop&w=900&q=85',
      streamUrl:
          'https://www.soundhelix.com/examples/mp3/SoundHelix-Song-8.mp3',
      source: TrackSource.local,
      genre: 'Synthwave, Electronic, Drill',
      qualityInfo: StreamQualityInfo.losslessFlac24,
      isLiked: false,
      isDownloaded: true,
    ),
  ];
}

/// Top-level convenience getter so files can reference either `MusicTrack.demoTracks` or `demoTracks`.
const List<MusicTrack> demoTracks = MusicTrack.demoTracks;
