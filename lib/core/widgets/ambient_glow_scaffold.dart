import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../theme/app_colors.dart';
import '../theme/artwork_palette.dart';
import '../theme/melo_glass.dart';

/// Ambient background canvas rendering `#0D0C14` obsidian (or AMOLED pure black)
/// with the top-left pink/purple radial spotlight (`#F869D5` -> `#6B2CF5`) or
/// an optional top-down `ArtworkPalette` atmospheric bleed (for `NowPlayingScreen`).
class AmbientGlowScaffold extends ConsumerWidget {
  final Widget body;
  final Widget? bottomNavigationBar;
  final Widget? floatingActionButton;
  final ArtworkPalette? artworkPalette;
  final bool useArtworkTopBleed;
  final bool showTopLeftSpotlight;
  final bool extendBody;
  final Color? backgroundColor;

  const AmbientGlowScaffold({
    super.key,
    required this.body,
    this.bottomNavigationBar,
    this.floatingActionButton,
    this.artworkPalette,
    this.useArtworkTopBleed = false,
    this.showTopLeftSpotlight = true,
    this.extendBody = true,
    this.backgroundColor,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final surfaceOpts = ref.watch(meloSurfaceProvider);
    final ArtworkPalette activePalette =
        artworkPalette ??
        ref.watch<ArtworkPalette>(artworkPaletteProvider);
    final baseBg = backgroundColor ??
        (surfaceOpts.pureBlackMode ? AppColors.pureBlack : AppColors.obsidian);

    return Scaffold(
      backgroundColor: baseBg,
      extendBody: extendBody,
      floatingActionButton: floatingActionButton,
      bottomNavigationBar: bottomNavigationBar,
      body: Stack(
        fit: StackFit.expand,
        children: [
          // Base obsidian / pureBlack canvas
          ColoredBox(color: baseBg),

          // Top-left pink/violet radial spotlight (Home / Library / Jam screens)
          if (showTopLeftSpotlight && !useArtworkTopBleed) ...[
            Positioned(
              top: -130,
              left: -110,
              width: 390,
              height: 390,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(
                      colors: [
                        AppColors.spotlightPink.withOpacity(0.26),
                        AppColors.spotlightViolet.withOpacity(0.16),
                        Colors.transparent,
                      ],
                      stops: const [0.0, 0.48, 1.0],
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              top: 60,
              right: -140,
              width: 300,
              height: 300,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(
                      colors: [
                        activePalette.dominantColor.withOpacity(0.14),
                        Colors.transparent,
                      ],
                      stops: const [0.0, 1.0],
                    ),
                  ),
                ),
              ),
            ),
          ],

          // Top-down warm atmospheric bleed (Now Playing screen reference)
          if (useArtworkTopBleed)
            Positioned.fill(
              child: IgnorePointer(
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 550),
                  curve: Curves.easeOutCubic,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        activePalette.ambientTopColor.withOpacity(0.88),
                        activePalette.dominantColor.withOpacity(0.52),
                        baseBg.withOpacity(0.95),
                        baseBg,
                      ],
                      stops: const [0.0, 0.28, 0.56, 1.0],
                    ),
                  ),
                ),
              ),
            ),

          // Main screen content
          body,
        ],
      ),
    );
  }
}
