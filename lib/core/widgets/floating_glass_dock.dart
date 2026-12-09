import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import 'press_bounce.dart';

/// Clean, consistent matte-black bottom navigation bar inspired by the N-Music / monochrome
/// streaming design system (`Home`, `Library`, `Party`, `Search`, `Profile`).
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
    final bottomInset = MediaQuery.of(context).padding.bottom;

    return Container(
      padding: EdgeInsets.only(
        left: 6,
        right: 6,
        top: 6,
        bottom: bottomInset > 0 ? bottomInset : 10,
      ),
      decoration: BoxDecoration(
        color: const Color(0xFF0B0B0E),
        border: Border(
          top: BorderSide(
            color: Colors.white.withValues(alpha: 0.08),
            width: 0.8,
          ),
        ),
      ),
      child: SizedBox(
        height: 54,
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
                icon: Icons.equalizer_rounded,
                activeIcon: Icons.equalizer_rounded,
                isSelected: currentIndex == 1,
                onTap: () => onTabSelected(1),
              ),
            ),
            Expanded(
              child: _NavItem(
                label: 'Party',
                icon: Icons.podcasts_rounded,
                activeIcon: Icons.podcasts_rounded,
                isSelected: currentIndex == 2,
                showRedDot: hasActiveJam,
                onTap: () => onTabSelected(2),
              ),
            ),
            Expanded(
              child: _NavItem(
                label: 'Search',
                icon: Icons.explore_outlined,
                activeIcon: Icons.explore_rounded,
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
    );
  }
}

class _NavItem extends StatelessWidget {
  final String label;
  final IconData icon;
  final IconData activeIcon;
  final bool isSelected;
  final bool showRedDot;
  final VoidCallback onTap;

  const _NavItem({
    required this.label,
    required this.icon,
    required this.activeIcon,
    required this.isSelected,
    this.showRedDot = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    const activeColor = Colors.white;
    const inactiveColor = Color(0xFF6B6D78);

    return PressBounce(
      onTap: onTap,
      child: Semantics(
        label: label,
        selected: isSelected,
        button: true,
        child: ColoredBox(
          color: Colors.transparent,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  Icon(
                    isSelected ? activeIcon : icon,
                    size: 22,
                    color: isSelected ? activeColor : inactiveColor,
                  ),
                  if (showRedDot)
                    Positioned(
                      top: -1,
                      right: -3,
                      child: Container(
                        width: 7,
                        height: 7,
                        decoration: const BoxDecoration(
                          shape: BoxShape.circle,
                          color: Color(0xFFFF2D3B),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 10.5,
                  height: 1.1,
                  fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                  color: isSelected ? activeColor : inactiveColor,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
