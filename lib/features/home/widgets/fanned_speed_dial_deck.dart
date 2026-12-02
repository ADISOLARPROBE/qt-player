import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/press_bounce.dart';
import '../../../data/models/music_track.dart';

class FannedSpeedDialDeck extends StatefulWidget {
  final List<MusicTrack> tracks;
  final VoidCallback onFeelingLuckyTap;
  final ValueChanged<MusicTrack>? onTrackSelected;

  const FannedSpeedDialDeck({
    super.key,
    required this.tracks,
    required this.onFeelingLuckyTap,
    this.onTrackSelected,
  });

  @override
  State<FannedSpeedDialDeck> createState() => _FannedSpeedDialDeckState();
}

class _FannedSpeedDialDeckState extends State<FannedSpeedDialDeck> {
  int _frontIndex = 0;

  void _cycleFrontCard() {
    setState(() {
      _frontIndex = (_frontIndex + 1) % 3;
    });
  }

  @override
  Widget build(BuildContext context) {
    final deckTracks = widget.tracks.isNotEmpty
        ? widget.tracks
        : MusicTrack.demoTracks;

    final track0 = deckTracks[_frontIndex % deckTracks.length];
    final track1 = deckTracks[(_frontIndex + 1) % deckTracks.length];
    final track2 = deckTracks[(_frontIndex + 2) % deckTracks.length];

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: SizedBox(
        height: 214,
        child: Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.center,
          children: [
            // Back card 1: -12° rotation in #F5F5F7 Ivory (peeking on the left like f34b66dca4b01ceb42908e30050fa990.jpg)
            Positioned(
              left: 4,
              top: 18,
              bottom: 10,
              width: 220,
              child: Transform.rotate(
                angle: -12 * math.pi / 180,
                alignment: Alignment.bottomLeft,
                child: _buildBackDeckCard(
                  backgroundColor: const Color(0xFFF5F5F7),
                  title: track2.title,
                  subtitle: track2.artist,
                  badgeText: 'Vinyl Cut',
                ),
              ),
            ),
            // Middle card 2: -6° rotation in #7CE89B Mint
            Positioned(
              left: 22,
              top: 12,
              bottom: 6,
              width: 245,
              child: Transform.rotate(
                angle: -6 * math.pi / 180,
                alignment: Alignment.bottomLeft,
                child: _buildBackDeckCard(
                  backgroundColor: const Color(0xFF7CE89B),
                  title: track1.title,
                  subtitle: track1.artist,
                  badgeText: 'Lossless Mix',
                ),
              ),
            ),
            // Front card 3: 0° rotation in #B8B5FF Periwinkle (matching f34b66dca4b01ceb42908e30050fa990.jpg)
            Positioned(
              left: 42,
              right: 0,
              top: 4,
              bottom: 4,
              child: Transform.rotate(
                angle: 0,
                child: PressBounce(
                  onTap: () {
                    if (widget.onTrackSelected != null) {
                      widget.onTrackSelected!(track0);
                    } else {
                      widget.onFeelingLuckyTap();
                    }
                  },
                  child: Container(
                    decoration: BoxDecoration(
                      color: AppColors.accentPeriwinkle,
                      borderRadius: BorderRadius.circular(28),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.35),
                        width: 1,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.42),
                          blurRadius: 22,
                          offset: const Offset(-6, 10),
                        ),
                      ],
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(28),
                      child: Stack(
                        children: [
                          // Right-aligned portrait / cover art flush with bottom-right
                          Positioned(
                            right: -8,
                            bottom: -8,
                            top: 16,
                            width: 138,
                            child: ClipRRect(
                              borderRadius: const BorderRadius.only(
                                topLeft: Radius.circular(64),
                                bottomLeft: Radius.circular(24),
                              ),
                              child: CachedNetworkImage(
                                imageUrl: track0.coverUrl,
                                fit: BoxFit.cover,
                                errorWidget: (_, __, ___) => Container(
                                  color: AppColors.deepPlum.withValues(
                                    alpha: 0.2,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          // Subtle gradient scrim on right edge for text legibility
                          Positioned.fill(
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.centerLeft,
                                  end: Alignment.centerRight,
                                  stops: const [0.0, 0.58, 1.0],
                                  colors: [
                                    AppColors.accentPeriwinkle,
                                    AppColors.accentPeriwinkle.withValues(
                                      alpha: 0.92,
                                    ),
                                    AppColors.accentPeriwinkle.withValues(
                                      alpha: 0.0,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          // Left content stack
                          Padding(
                            padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                // Top dark pill badge ("Speed Dial • Instant Mix")
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF111018),
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        'Speed Dial • ',
                                        style: GoogleFonts.plusJakartaSans(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w600,
                                          color: AppColors.textPrimary,
                                        ),
                                      ),
                                      Text(
                                        'Instant Mix',
                                        style: GoogleFonts.plusJakartaSans(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w700,
                                          color: const Color(0xFF7CE89B),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const Spacer(),
                                ConstrainedBox(
                                  constraints: const BoxConstraints(
                                    maxWidth: 185,
                                  ),
                                  child: Text(
                                    track0.title,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: GoogleFonts.plusJakartaSans(
                                      fontSize: 21,
                                      fontWeight: FontWeight.w800,
                                      height: 1.12,
                                      letterSpacing: -0.5,
                                      color: AppColors.textDark,
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 4),
                                ConstrainedBox(
                                  constraints: const BoxConstraints(
                                    maxWidth: 175,
                                  ),
                                  child: Text(
                                    '⊙ ${track0.artist} • ${track0.genre}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: GoogleFonts.plusJakartaSans(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: AppColors.textDark.withValues(
                                        alpha: 0.72,
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 12),
                                // Bottom action row: one-tap "I'm Feeling Lucky" shuffle trigger + card cycle button
                                Row(
                                  children: [
                                    PressBounce(
                                      onTap: widget.onFeelingLuckyTap,
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 13,
                                          vertical: 8,
                                        ),
                                        decoration: BoxDecoration(
                                          color: AppColors.textDark,
                                          borderRadius: BorderRadius.circular(
                                            999,
                                          ),
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            const Icon(
                                              Icons.shuffle_rounded,
                                              size: 14,
                                              color: AppColors.accentLime,
                                            ),
                                            const SizedBox(width: 6),
                                            Text(
                                              "I'm Feeling Lucky",
                                              style:
                                                  GoogleFonts.plusJakartaSans(
                                                    fontSize: 11.5,
                                                    fontWeight: FontWeight.w700,
                                                    color:
                                                        AppColors.textPrimary,
                                                  ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    PressBounce(
                                      onTap: _cycleFrontCard,
                                      child: Container(
                                        width: 34,
                                        height: 34,
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          color: Colors.white.withValues(
                                            alpha: 0.45,
                                          ),
                                          border: Border.all(
                                            color: AppColors.textDark
                                                .withValues(alpha: 0.14),
                                          ),
                                        ),
                                        child: const Icon(
                                          Icons.layers_rounded,
                                          size: 16,
                                          color: AppColors.textDark,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBackDeckCard({
    required Color backgroundColor,
    required String title,
    required String subtitle,
    required String badgeText,
  }) {
    return GestureDetector(
      onTap: _cycleFrontCard,
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: backgroundColor,
          borderRadius: BorderRadius.circular(26),
          border: Border.all(
            color: Colors.black.withValues(alpha: 0.12),
            width: 1,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.26),
              blurRadius: 16,
              offset: const Offset(-4, 6),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: AppColors.textDark.withValues(alpha: 0.85),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                badgeText,
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 9.5,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
            ),
            const Spacer(),
            Text(
              title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 16,
                fontWeight: FontWeight.w800,
                height: 1.1,
                color: AppColors.textDark,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: AppColors.textDark.withValues(alpha: 0.7),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
