import 'package:flutter/material.dart';
import 'music_track.dart';

/// Unified playlist representation for Curated Hero Cards (`Discover weekly`),
/// Top Daily Playlists rows, and Warm Glass Library Showcase Cards (`❤️ 23`, `💬 23`).
@immutable
class PlaylistModel {
  final String id;
  final String title;
  final String author;
  final String description;
  final String coverUrl;
  final Object accentColorHex;
  final List<MusicTrack> tracks;
  final bool isCurated;
  final int likeCount;
  final int commentCount;

  const PlaylistModel({
    required this.id,
    required this.title,
    required this.author,
    required this.description,
    required this.coverUrl,
    this.accentColorHex = 0xFFD5A8F8,
    this.tracks = const [],
    this.isCurated = false,
    this.likeCount = 23,
    this.commentCount = 23,
  });

  Color get accentColor {
    final raw = accentColorHex;
    if (raw is int) return Color(raw);
    if (raw is String) {
      final clean = raw.replaceFirst('#', '').trim();
      final parsed = int.tryParse(clean.length == 6 ? 'FF$clean' : clean, radix: 16);
      if (parsed != null) return Color(parsed);
    }
    return const Color(0xFFD5A8F8);
  }

  int get songCount => tracks.isNotEmpty ? tracks.length : 8;

  String get subtitle => 'By $author • $songCount Songs';

  PlaylistModel copyWith({
    String? id,
    String? title,
    String? author,
    String? description,
    String? coverUrl,
    Object? accentColorHex,
    List<MusicTrack>? tracks,
    bool? isCurated,
    int? likeCount,
    int? commentCount,
  }) {
    return PlaylistModel(
      id: id ?? this.id,
      title: title ?? this.title,
      author: author ?? this.author,
      description: description ?? this.description,
      coverUrl: coverUrl ?? this.coverUrl,
      accentColorHex: accentColorHex ?? this.accentColorHex,
      tracks: tracks ?? this.tracks,
      isCurated: isCurated ?? this.isCurated,
      likeCount: likeCount ?? this.likeCount,
      commentCount: commentCount ?? this.commentCount,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'title': title,
        'author': author,
        'description': description,
        'coverUrl': coverUrl,
        'tracks': tracks.map((t) => t.toJson()).toList(),
      };

  factory PlaylistModel.fromJson(
    Map<String, dynamic> json, {
    String fallbackAuthor = 'You',
  }) {
    final rawTracks = json['tracks'];
    final parsedTracks = rawTracks is List
        ? rawTracks
            .whereType<Map<dynamic, dynamic>>()
            .map((m) => MusicTrack.fromJson(Map<String, dynamic>.from(m)))
            .toList()
        : const <MusicTrack>[];
    return PlaylistModel(
      id: (json['id'] ?? '').toString(),
      title: (json['title'] ?? 'My Playlist').toString(),
      author: (json['author'] ?? fallbackAuthor).toString(),
      description: (json['description'] ?? '').toString(),
      coverUrl: (json['coverUrl'] ??
              (parsedTracks.isNotEmpty ? parsedTracks.first.coverUrl : ''))
          .toString(),
      tracks: parsedTracks,
    );
  }

  /// Curated hero carousel cards matching the left phone of `cf838086a48d34d4ba6d66850208b52d.jpg`.
  static List<PlaylistModel> get curatedPlaylists => [
        PlaylistModel(
          id: 'curated_discover_weekly',
          title: 'Discover weekly',
          author: 'Melo Editorial',
          description: 'The original slow instrumental best playlists.',
          coverUrl:
              'https://images.unsplash.com/photo-1534528741775-53994a69daeb?auto=format&fit=crop&w=900&q=85',
          accentColorHex: 0xFFD5A8F8, // Soft Lavender
          tracks: MusicTrack.demoTracks,
          isCurated: true,
          likeCount: 148,
          commentCount: 34,
        ),
        PlaylistModel(
          id: 'curated_midnight_acid',
          title: 'Midnight Acid Mix',
          author: 'Budiarti x Melo',
          description: 'Hypnotic late-night breakbeats & lossless synth textures.',
          coverUrl:
              'https://images.unsplash.com/photo-1518609878373-06d740f60d8b?auto=format&fit=crop&w=900&q=85',
          accentColorHex: 0xFFC8E05B, // Acid Lime
          tracks: [
            MusicTrack.demoTracks[1],
            MusicTrack.demoTracks[2],
            MusicTrack.demoTracks[7],
            MusicTrack.demoTracks[0],
          ],
          isCurated: true,
          likeCount: 92,
          commentCount: 19,
        ),
        PlaylistModel(
          id: 'curated_synthwave_odyssey',
          title: 'Synthwave Odyssey',
          author: 'Oneheart & Friends',
          description: 'Warm analog tape saturation & panoramic ambient horizons.',
          coverUrl:
              'https://images.unsplash.com/photo-1508700115892-45ecd05ae2ad?auto=format&fit=crop&w=900&q=85',
          accentColorHex: 0xFFB8B5FF, // Periwinkle
          tracks: [
            MusicTrack.demoTracks[3],
            MusicTrack.demoTracks[4],
            MusicTrack.demoTracks[2],
            MusicTrack.demoTracks[5],
          ],
          isCurated: true,
          likeCount: 64,
          commentCount: 23,
        ),
      ];

  /// Top daily playlists matching `cf838086a48d34d4ba6d66850208b52d.jpg` (Left & Right phones).
  static List<PlaylistModel> get dailyPlaylists => [
        PlaylistModel(
          id: 'daily_starlit_reverie',
          title: 'Starlit Reverie',
          author: 'Budiarti',
          description: 'Dreamy twilight instrumentals and warm vinyl crackle.',
          coverUrl:
              'https://images.unsplash.com/photo-1534528741775-53994a69daeb?auto=format&fit=crop&w=900&q=85',
          accentColorHex: 0xFFC8E05B,
          tracks: MusicTrack.demoTracks,
          isCurated: false,
          likeCount: 23,
          commentCount: 23,
        ),
        PlaylistModel(
          id: 'daily_midnight_confessions',
          title: 'Midnight Confessions',
          author: 'Alexiao',
          description: 'Velvet neo-soul chords for quiet post-midnight drives.',
          coverUrl:
              'https://images.unsplash.com/photo-1518609878373-06d740f60d8b?auto=format&fit=crop&w=900&q=85',
          accentColorHex: 0xFFD5A8F8,
          tracks: [
            MusicTrack.demoTracks[1],
            MusicTrack.demoTracks[3],
            MusicTrack.demoTracks[4],
            MusicTrack.demoTracks[6],
          ],
          isCurated: false,
          likeCount: 41,
          commentCount: 17,
        ),
        PlaylistModel(
          id: 'daily_lost_in_the_echo',
          title: 'Lost in the Echo',
          author: 'Kurate',
          description: 'Deep space synth arpeggios and 24-bit acoustic chambers.',
          coverUrl:
              'https://images.unsplash.com/photo-1508700115892-45ecd05ae2ad?auto=format&fit=crop&w=900&q=85',
          accentColorHex: 0xFF8FE3BC,
          tracks: [
            MusicTrack.demoTracks[2],
            MusicTrack.demoTracks[7],
            MusicTrack.demoTracks[0],
            MusicTrack.demoTracks[5],
          ],
          isCurated: false,
          likeCount: 37,
          commentCount: 14,
        ),
        PlaylistModel(
          id: 'daily_orange_peel',
          title: 'Orange Peel Sessions',
          author: 'Oneheart',
          description: 'Lo-fi ambient cassettes and rain-soaked piano motifs.',
          coverUrl:
              'https://images.unsplash.com/photo-1511671782779-c97d3d27a1d4?auto=format&fit=crop&w=900&q=85',
          accentColorHex: 0xFFB8B5FF,
          tracks: [
            MusicTrack.demoTracks[3],
            MusicTrack.demoTracks[4],
            MusicTrack.demoTracks[0],
            MusicTrack.demoTracks[1],
          ],
          isCurated: false,
          likeCount: 54,
          commentCount: 28,
        ),
      ];
}

final List<PlaylistModel> curatedPlaylists = PlaylistModel.curatedPlaylists;
final List<PlaylistModel> dailyPlaylists = PlaylistModel.dailyPlaylists;
