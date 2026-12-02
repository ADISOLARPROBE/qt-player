import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/press_bounce.dart';

class TopDailyPlaylistTile extends StatelessWidget {
  final String title;
  final String subtitle;
  final String coverUrl;
  final bool isPlaying;
  final VoidCallback onTap;
  final VoidCallback? onPlayTap;
  final Widget? trailingBadge;

  const TopDailyPlaylistTile({
    super.key,
    required this.title,
    required this.subtitle,
    required this.coverUrl,
    this.isPlaying = false,
    required this.onTap,
    this.onPlayTap,
    this.trailingBadge,
  });

  @override
  Widget build(BuildContext context) {
    return PressBounce(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 20),
        child: Row(
          children: [
            // 56x56 rounded-square cover (borderRadius: 16)
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
                color: const Color(0xFF1C1B24),
                border: Border.all(
                  color: isPlaying
                      ? AppColors.accentLime.withValues(alpha: 0.7)
                      : Colors.white.withValues(alpha: 0.08),
                  width: isPlaying ? 1.5 : 1,
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.35),
                    blurRadius: 12,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(15),
                child: CachedNetworkImage(
                  imageUrl: coverUrl,
                  fit: BoxFit.cover,
                  placeholder: (context, url) => Container(
                    color: const Color(0xFF23222E),
                    child: const Center(
                      child: Icon(
                        Icons.music_note_rounded,
                        color: AppColors.textMuted,
                        size: 22,
                      ),
                    ),
                  ),
                  errorWidget: (context, url, error) => Container(
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [
                          Color(0xFF3A125E),
                          Color(0xFF1C1B24),
                        ],
                      ),
                    ),
                    child: const Center(
                      child: Icon(
                        Icons.album_rounded,
                        color: AppColors.accentLavender,
                        size: 24,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 14),
            // Title (16sp SemiBold) & "By Budiarti • 8 Songs" subtitle
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                            letterSpacing: -0.25,
                            color: isPlaying
                                ? AppColors.accentLime
                                : AppColors.textPrimary,
                          ),
                        ),
                      ),
                      if (trailingBadge != null) ...[
                        const SizedBox(width: 8),
                        trailingBadge!,
                      ],
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 13,
                      fontWeight: FontWeight.w400,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            // 38x38 circular dark glass Play button on the right
            PressBounce(
              onTap: onPlayTap ?? onTap,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: isPlaying
                      ? AppColors.accentLime
                      : const Color(0xFF1C1B24),
                  border: Border.all(
                    color: isPlaying
                        ? AppColors.accentLime
                        : Colors.white.withValues(alpha: 0.1),
                    width: 1,
                  ),
                ),
                child: Icon(
                  isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                  size: 20,
                  color: isPlaying
                      ? AppColors.textDark
                      : AppColors.textPrimary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
