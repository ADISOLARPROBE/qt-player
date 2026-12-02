import 'package:flutter/material.dart';

/// Bespoke color tokens for the Android Music Player (`SPEC.md`).
/// Zero generic Material 3 defaults; strictly adheres to the curated references in `ui refrance/`.
class AppColors {
  AppColors._();

  // Primary Obsidian & AMOLED Canvases
  static const Color obsidian = Color(0xFF0D0C14);
  static const Color pureBlack = Color(0xFF000000);

  // Aliases matching SPEC.md Section 2.1 table
  static const Color bgObsidian = obsidian;
  static const Color bgPureBlack = pureBlack;

  // Elevated Cards & Glass Surfaces
  static const Color elevatedCard = Color(0xFF15141F);
  static const Color glassPill = Color(0xFF1E1D28);
  static const Color surfacePill = Color(0xFF1C1B24);
  static const Color surfaceGlass = Color(0xAD24232E); // #24232E @ 68%
  static const Color dualActionGlass = Color(0xFF252430);
  static const Color seekTrackInactive = Color(0xFF2C2B36);

  // Specular Borders & Strokes
  static const Color glassStroke = Color(0x1AFFFFFF); // #FFFFFF @ 10%
  static const Color glassHighlight = Color(0x2EFFFFFF); // #FFFFFF @ 18%
  static const Color glassShadowStroke = Color(0x08FFFFFF); // #FFFFFF @ 3%

  // Primary & Editorial Brand Accents
  static const Color accentLime = Color.fromARGB(255, 224, 91, 153);
  static const Color accentLavender = Color(0xFFD5A8F8);
  static const Color deepPlum = Color(0xFF3A125E);
  static const Color accentDeepPlum = deepPlum;
  static const Color accentMint = Color(0xFF8FE3BC);
  static const Color accentPeriwinkle = Color(0xFFB8B5FF);
  static const Color liveCoral = Color(0xFFFF4F79);
  static const Color accentCoral = Color(0xFFF48FB1);
  static const Color iceBlue = Color(0xFF8CD3FF);
  static const Color amethyst = Color(0xFF9D6BFF);
  static const Color warmIvory = Color(0xFFF5F5F7);

  // Atmospheric Spotlight Gradient Stops (Home Top-Left Mesh Glow)
  static const Color spotlightPink = Color(0xFFF869D5);
  static const Color spotlightViolet = Color(0xFF6B2CF5);

  // Typography Hierarchy
  static const Color textPrimary = Color(0xFFFAFAFA);
  static const Color textSecondary = Color(0xFF9E9CA8);
  static const Color textMuted = Color(0xFF52505E);
  static const Color textDark = Color(0xFF111018);
  static const Color textOnAccent = textDark;
  static const Color textTimestamp = Color(0xFF8E8C99);
}
