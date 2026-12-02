import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/press_bounce.dart';

class JamStoryFriend {
  final String name;
  final String avatarUrl;
  final String currentTrack;
  final Color backdropColor;
  final Color ringColor;
  final bool isLiveJamming;

  const JamStoryFriend({
    required this.name,
    required this.avatarUrl,
    required this.currentTrack,
    required this.backdropColor,
    required this.ringColor,
    this.isLiveJamming = true,
  });
}

class ActiveJamStoriesRow extends StatelessWidget {
  final VoidCallback onHostOrJoinTap;
  final ValueChanged<JamStoryFriend>? onFriendTap;
  final String? activeRoomCode;

  const ActiveJamStoriesRow({
    super.key,
    required this.onHostOrJoinTap,
    this.onFriendTap,
    this.activeRoomCode,
  });

  static const List<JamStoryFriend> _defaultFriends = [
    JamStoryFriend(
      name: 'Mary',
      avatarUrl:
          'https://images.unsplash.com/photo-1534528741775-53994a69daeb?auto=format&fit=crop&w=300&q=80',
      currentTrack: 'Starlit Reverie',
      backdropColor: Color(0xFFE7D6C4),
      ringColor: AppColors.accentLime,
      isLiveJamming: true,
    ),
    JamStoryFriend(
      name: 'Penny',
      avatarUrl:
          'https://images.unsplash.com/photo-1517841905240-472988babdf9?auto=format&fit=crop&w=300&q=80',
      currentTrack: 'Midnight Confessions',
      backdropColor: Color(0xFFF39C8B),
      ringColor: AppColors.liveCoral,
      isLiveJamming: true,
    ),
    JamStoryFriend(
      name: 'John',
      avatarUrl:
          'https://images.unsplash.com/photo-1507003211169-0a1dd7228f2d?auto=format&fit=crop&w=300&q=80',
      currentTrack: 'Orange Peel',
      backdropColor: Color(0xFFD9D8DF),
      ringColor: AppColors.accentMint,
      isLiveJamming: true,
    ),
    JamStoryFriend(
      name: 'Alex',
      avatarUrl:
          'https://images.unsplash.com/photo-1539571696357-5a69c17a67c6?auto=format&fit=crop&w=300&q=80',
      currentTrack: 'Snowfall',
      backdropColor: Color(0xFFB8B5FF),
      ringColor: AppColors.accentLavender,
      isLiveJamming: false,
    ),
  ];

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 92,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        physics: const BouncingScrollPhysics(),
        children: [
          // "+ You" rounded-square host button (borderRadius: 18, thin border) from Muzira
          PressBounce(
            onTap: onHostOrJoinTap,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 62,
                  height: 62,
                  decoration: BoxDecoration(
                    color: const Color(0xFF171A26),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: activeRoomCode != null
                          ? AppColors.accentLime
                          : const Color(0xFF4C6FFF).withValues(alpha: 0.45),
                      width: 1.3,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: (activeRoomCode != null
                                ? AppColors.accentLime
                                : const Color(0xFF4C6FFF))
                            .withValues(alpha: 0.14),
                        blurRadius: 12,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      Icon(
                        Icons.add_rounded,
                        size: 24,
                        color: activeRoomCode != null
                            ? AppColors.accentLime
                            : const Color(0xFF7B93FF),
                      ),
                      if (activeRoomCode != null)
                        Positioned(
                          bottom: 4,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 5,
                              vertical: 1,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.accentLime,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              'LIVE',
                              style: GoogleFonts.jetBrainsMono(
                                fontSize: 8,
                                fontWeight: FontWeight.w700,
                                color: AppColors.textDark,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  activeRoomCode ?? 'You',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                    color: activeRoomCode != null
                        ? AppColors.accentLime
                        : AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 16),
          // Circular live friend/jammer avatars (Mary, Penny, John, Alex) with live status rings
          ..._defaultFriends.map((friend) {
            return Padding(
              padding: const EdgeInsets.only(right: 16),
              child: PressBounce(
                onTap: () {
                  if (onFriendTap != null) {
                    onFriendTap!(friend);
                  } else {
                    onHostOrJoinTap();
                  }
                },
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 62,
                      height: 62,
                      padding: const EdgeInsets.all(2.2),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(18),
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            friend.ringColor,
                            friend.ringColor.withValues(alpha: 0.35),
                          ],
                        ),
                      ),
                      child: Container(
                        decoration: BoxDecoration(
                          color: friend.backdropColor,
                          borderRadius: BorderRadius.circular(15.5),
                        ),
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(15.5),
                              child: CachedNetworkImage(
                                imageUrl: friend.avatarUrl,
                                fit: BoxFit.cover,
                                errorWidget: (_, __, ___) => Center(
                                  child: Text(
                                    friend.name[0],
                                    style: GoogleFonts.plusJakartaSans(
                                      fontSize: 20,
                                      fontWeight: FontWeight.w700,
                                      color: AppColors.textDark,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            if (friend.isLiveJamming)
                              Positioned(
                                right: 3,
                                bottom: 3,
                                child: Container(
                                  width: 12,
                                  height: 12,
                                  decoration: BoxDecoration(
                                    color: friend.ringColor,
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: AppColors.obsidian,
                                      width: 2,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      friend.name,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w500,
                        color: AppColors.textPrimary.withValues(alpha: 0.9),
                      ),
                    ),
                  ],
                ),
              ),
            );
          }),
        ],
      ),
    );
  }
}
