import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../theme/app_colors.dart';
import 'press_bounce.dart';

/// Responsive 5-item Music OS bottom dock (`Home`, `Library`, glowing center `Jam` orb, `Search`, `Profile`)
/// engineered with `Expanded` items so it never overflows on narrow or compact phone viewports.
class FloatingGlassDock extends StatelessWidget {
  final int currentIndex;
  final ValueChanged<int> onTabSelected;
  final bool hasActiveJam;
  final Color? glowColor;

  const FloatingGlassDock({
    super.key,
    required this.currentIndex,
    required this.onTabSelected,
    this.hasActiveJam = false,
    this.glowColor,
  });

  @override
  Widget build(BuildContext context) {
    final orbAccent = glowColor ?? const Color(0xFFD9468F);

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(34),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
            child: Container(
              height: 66,
              padding: const EdgeInsets.symmetric(horizontal: 6),
              decoration: BoxDecoration(
                color: const Color(0xFF101016).withOpacity(0.92),
                borderRadius: BorderRadius.circular(34),
                border: Border.all(
                  color: Colors.white.withOpacity(0.09),
                  width: 1,
                ),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: _NavItem(
                      label: 'Home',
                      icon: Icons.home_outlined,
                      activeIcon: Icons.home_rounded,
                      isSelected: currentIndex == 0,
                      onTap: () => onTabSelected(0),
                    ),
                  ),
                  Expanded(
                    child: _NavItem(
                      label: 'Library',
                      icon: Icons.library_music_outlined,
                      activeIcon: Icons.library_music_rounded,
                      isSelected: currentIndex == 1,
                      onTap: () => onTabSelected(1),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: PressBounce(
                      onTap: () => onTabSelected(2),
                      child: Semantics(
                        label: 'Jam',
                        selected: currentIndex == 2,
                        button: true,
                        child: Container(
                          width: 46,
                          height: 46,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: [
                                orbAccent,
                                Color.lerp(
                                  orbAccent,
                                  const Color(0xFF6342E8),
                                  0.55,
                                )!,
                              ],
                            ),
                            border: Border.all(
                              color: Colors.white.withOpacity(
                                currentIndex == 2 ? 0.55 : 0.22,
                              ),
                              width: currentIndex == 2 ? 1.5 : 1.0,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: orbAccent.withOpacity(
                                  currentIndex == 2 ? 0.48 : 0.28,
                                ),
                                blurRadius: currentIndex == 2 ? 16 : 10,
                                spreadRadius: 1,
                              ),
                            ],
                          ),
                          child: Stack(
                            alignment: Alignment.center,
                            children: [
                              const Icon(
                                Icons.podcasts_rounded,
                                size: 21,
                                color: Colors.white,
                              ),
                              if (hasActiveJam)
                                Positioned(
                                  top: 8,
                                  right: 8,
                                  child: Container(
                                    width: 7,
                                    height: 7,
                                    decoration: const BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: Color(0xFF8FE3BC),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: _NavItem(
                      label: 'Search',
                      icon: Icons.search_rounded,
                      activeIcon: Icons.search_rounded,
                      isSelected: currentIndex == 3,
                      onTap: () => onTabSelected(3),
                    ),
                  ),
                  Expanded(
                    child: _NavItem(
                      label: 'Profile',
                      icon: Icons.person_outline_rounded,
                      activeIcon: Icons.person_rounded,
                      isSelected: currentIndex == 4,
                      onTap: () => onTabSelected(4),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  final String label;
  final IconData icon;
  final IconData activeIcon;
  final bool isSelected;
  final VoidCallback onTap;

  const _NavItem({
    required this.label,
    required this.icon,
    required this.activeIcon,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return PressBounce(
      onTap: onTap,
      child: Semantics(
        label: label,
        selected: isSelected,
        button: true,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          margin: const EdgeInsets.symmetric(horizontal: 2),
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
          decoration: BoxDecoration(
            color: isSelected
                ? Colors.white.withOpacity(0.09)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(18),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                isSelected ? activeIcon : icon,
                size: 20,
                color: isSelected ? Colors.white : AppColors.textSecondary,
              ),
              const SizedBox(height: 2),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 10.2,
                  height: 1.1,
                  fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                  color: isSelected ? Colors.white : AppColors.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
