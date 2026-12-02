import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/press_bounce.dart';
import '../../../data/models/playlist_model.dart';

class CuratedHeroCardData {
  final String id;
  final String title;
  final String subtitle;
  final Color backgroundColor;
  final Color playButtonColor;
  final Color playIconColor;
  final String portraitUrl;
  final PlaylistModel? playlist;

  const CuratedHeroCardData({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.backgroundColor,
    required this.playButtonColor,
    required this.playIconColor,
    required this.portraitUrl,
    this.playlist,
  });
}

class CuratedHeroCarousel extends StatefulWidget {
  final List<PlaylistModel> playlists;
  final ValueChanged<PlaylistModel?> onPlayCard;
  final ValueChanged<PlaylistModel?>? onLikeCard;
  final ValueChanged<PlaylistModel?>? onDownloadCard;
  final ValueChanged<PlaylistModel?>? onMoreCard;

  const CuratedHeroCarousel({
    super.key,
    this.playlists = const [],
    required this.onPlayCard,
    this.onLikeCard,
    this.onDownloadCard,
    this.onMoreCard,
  });

  @override
  State<CuratedHeroCarousel> createState() => _CuratedHeroCarouselState();
}

class _CuratedHeroCarouselState extends State<CuratedHeroCarousel> {
  late final PageController _pageController;
  final Set<String> _likedIds = {};
  final Set<String> _downloadedIds = {};

  @override
  void initState() {
    super.initState();
    // viewportFraction < 1.0 so Card 2 (#C8E05B Acid Lime) peeks cleanly on the right edge
    _pageController = PageController(viewportFraction: 0.89);
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  List<CuratedHeroCardData> _buildCards() {
    final p0 = widget.playlists.isNotEmpty ? widget.playlists[0] : null;
    final p1 = widget.playlists.length > 1 ? widget.playlists[1] : null;
    final p2 = widget.playlists.length > 2 ? widget.playlists[2] : null;

    return [
      // Card 1: Soft Lavender #D5A8F8 background, Deep Plum #3A125E circular Play button
      CuratedHeroCardData(
        id: p0?.id ?? 'discover_weekly',
        title: p0?.title ?? 'Discover weekly',
        subtitle: p0?.description ?? 'Trending picks from YouTube Music.',
        backgroundColor: AppColors.accentLavender,
        playButtonColor: AppColors.deepPlum,
        playIconColor: AppColors.textPrimary,
        portraitUrl:
            p0?.coverUrl ??
            'https://images.unsplash.com/photo-1534528741775-53994a69daeb?auto=format&fit=crop&w=600&q=85',
        playlist: p0,
      ),
      // Card 2: Acid Lime #C8E05B background peeking on the right
      CuratedHeroCardData(
        id: p1?.id ?? 'midnight_acid_mix',
        title: p1?.title ?? 'Midnight Acid Mix',
        subtitle: p1?.description ?? 'Top charts and fresh releases.',
        backgroundColor: AppColors.accentLime,
        playButtonColor: AppColors.textDark,
        playIconColor: AppColors.accentLime,
        portraitUrl:
            p1?.coverUrl ??
            'https://images.unsplash.com/photo-1508700115892-45ecd05ae2ad?auto=format&fit=crop&w=600&q=85',
        playlist: p1,
      ),
      // Card 3 (Synthwave Odyssey): Periwinkle #B8B5FF background
      CuratedHeroCardData(
        id: p2?.id ?? 'synthwave_odyssey',
        title: 'Synthwave Odyssey',
        subtitle: 'Analog arpeggios, neon horizons,\nand warm tape saturation.',
        backgroundColor: AppColors.accentPeriwinkle,
        playButtonColor: AppColors.deepPlum,
        playIconColor: AppColors.textPrimary,
        portraitUrl:
            p2?.coverUrl ??
            'https://images.unsplash.com/photo-1511671782779-c97d3d27a1d4?auto=format&fit=crop&w=600&q=85',
        playlist: p2,
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final cards = _buildCards();

    return SizedBox(
      height: 180,
      child: PageView.builder(
        controller: _pageController,
        padEnds: false,
        physics: const BouncingScrollPhysics(),
        itemCount: cards.length,
        itemBuilder: (context, index) {
          final card = cards[index];
          final isFirst = index == 0;
          final isLiked = _likedIds.contains(card.id);
          final isDownloaded = _downloadedIds.contains(card.id);

          return Padding(
            padding: EdgeInsets.only(
              left: isFirst ? 20 : 12,
              right: index == cards.length - 1 ? 20 : 0,
            ),
            child: PressBounce(
              onTap: () => widget.onPlayCard(card.playlist),
              child: Container(
                height: 180,
                decoration: BoxDecoration(
                  color: card.backgroundColor,
                  borderRadius: BorderRadius.circular(28),
                  boxShadow: [
                    BoxShadow(
                      color: card.backgroundColor.withValues(alpha: 0.22),
                      blurRadius: 24,
                      offset: const Offset(0, 10),
                    ),
                  ],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(28),
                  child: Stack(
                    children: [
                      // Soft atmospheric highlight inside card
                      Positioned(
                        top: -30,
                        right: 40,
                        child: Container(
                          width: 140,
                          height: 140,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: Colors.white.withValues(alpha: 0.22),
                          ),
                        ),
                      ),
                      // Right-aligned high-contrast headphone portrait artwork flush with right/bottom edges
                      Positioned(
                        right: -4,
                        bottom: 0,
                        top: 8,
                        width: 132,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            ClipRRect(
                              borderRadius: const BorderRadius.only(
                                topLeft: Radius.circular(64),
                              ),
                              child: CachedNetworkImage(
                                imageUrl: card.portraitUrl,
                                fit: BoxFit.cover,
                                alignment: Alignment.topCenter,
                                errorWidget: (context, url, error) => Container(
                                  color: AppColors.deepPlum.withValues(
                                    alpha: 0.15,
                                  ),
                                  child: const Icon(
                                    Icons.headphones_rounded,
                                    size: 56,
                                    color: AppColors.deepPlum,
                                  ),
                                ),
                              ),
                            ),
                            // Left edge blend into the pastel surface
                            Align(
                              alignment: Alignment.centerLeft,
                              child: Container(
                                width: 32,
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    begin: Alignment.centerLeft,
                                    end: Alignment.centerRight,
                                    colors: [
                                      card.backgroundColor,
                                      card.backgroundColor.withValues(
                                        alpha: 0.0,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      // Left editorial text & action bar
                      Padding(
                        padding: const EdgeInsets.fromLTRB(22, 22, 128, 18),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              card.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 20,
                                fontWeight: FontWeight.w700,
                                letterSpacing: -0.5,
                                color: AppColors.textDark,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              card.subtitle,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w500,
                                height: 1.32,
                                color: AppColors.textDark.withValues(
                                  alpha: 0.76,
                                ),
                              ),
                            ),
                            const Spacer(),
                            // Bottom action row: 46x46 Deep Plum #3A125E circular Play button + ♡, ↓, •••
                            Row(
                              children: [
                                PressBounce(
                                  onTap: () => widget.onPlayCard(card.playlist),
                                  child: Container(
                                    width: 46,
                                    height: 46,
                                    decoration: BoxDecoration(
                                      color: card.playButtonColor,
                                      shape: BoxShape.circle,
                                      boxShadow: [
                                        BoxShadow(
                                          color: card.playButtonColor
                                              .withValues(alpha: 0.35),
                                          blurRadius: 12,
                                          offset: const Offset(0, 4),
                                        ),
                                      ],
                                    ),
                                    child: Icon(
                                      Icons.play_arrow_rounded,
                                      color: card.playIconColor,
                                      size: 24,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 14),
                                // Outlined Heart (♡)
                                PressBounce(
                                  onTap: () {
                                    setState(() {
                                      if (isLiked) {
                                        _likedIds.remove(card.id);
                                      } else {
                                        _likedIds.add(card.id);
                                      }
                                    });
                                    widget.onLikeCard?.call(card.playlist);
                                  },
                                  child: Icon(
                                    isLiked
                                        ? Icons.favorite_rounded
                                        : Icons.favorite_border_rounded,
                                    size: 21,
                                    color: isLiked
                                        ? AppColors.deepPlum
                                        : AppColors.textDark.withValues(
                                            alpha: 0.85,
                                          ),
                                  ),
                                ),
                                const SizedBox(width: 14),
                                // Offline Download (↓)
                                PressBounce(
                                  onTap: () {
                                    setState(() {
                                      if (isDownloaded) {
                                        _downloadedIds.remove(card.id);
                                      } else {
                                        _downloadedIds.add(card.id);
                                      }
                                    });
                                    widget.onDownloadCard?.call(card.playlist);
                                  },
                                  child: Container(
                                    width: 22,
                                    height: 22,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: isDownloaded
                                          ? AppColors.deepPlum
                                          : Colors.transparent,
                                      border: Border.all(
                                        color: AppColors.textDark.withValues(
                                          alpha: 0.82,
                                        ),
                                        width: 1.4,
                                      ),
                                    ),
                                    child: Icon(
                                      isDownloaded
                                          ? Icons.check_rounded
                                          : Icons.arrow_downward_rounded,
                                      size: 13,
                                      color: isDownloaded
                                          ? AppColors.textPrimary
                                          : AppColors.textDark,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                // More (•••)
                                PressBounce(
                                  onTap: () =>
                                      widget.onMoreCard?.call(card.playlist),
                                  child: Icon(
                                    Icons.more_horiz_rounded,
                                    size: 21,
                                    color: AppColors.textDark.withValues(
                                      alpha: 0.82,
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
          );
        },
      ),
    );
  }
}
