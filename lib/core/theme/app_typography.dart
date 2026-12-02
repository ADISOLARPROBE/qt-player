import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'app_colors.dart';

/// Bespoke typography scale using `Plus Jakarta Sans` for UI/display and
/// `JetBrains Mono` with `tabularFigures` for timestamps, bitrates, and room codes.
class AppTypography {
  AppTypography._();

  static TextStyle jakarta({
    double fontSize = 14,
    FontWeight fontWeight = FontWeight.w500,
    Color color = AppColors.textPrimary,
    double? letterSpacing,
    double? height,
  }) {
    return GoogleFonts.plusJakartaSans(
      fontSize: fontSize,
      fontWeight: fontWeight,
      color: color,
      letterSpacing: letterSpacing,
      height: height,
    );
  }

  static TextStyle mono({
    double fontSize = 12,
    FontWeight fontWeight = FontWeight.w500,
    Color color = AppColors.textSecondary,
    double? letterSpacing,
    double? height,
  }) {
    return GoogleFonts.jetBrainsMono(
      fontSize: fontSize,
      fontWeight: fontWeight,
      color: color,
      letterSpacing: letterSpacing,
      height: height,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
  }

  // Greeting Header ("Hi, Samantha")
  static TextStyle get greetingHeader => jakarta(
        fontSize: 28,
        fontWeight: FontWeight.w700,
        color: AppColors.textPrimary,
        letterSpacing: -0.6,
        height: 1.15,
      );

  static TextStyle get displayHero => jakarta(
        fontSize: 32,
        fontWeight: FontWeight.w700,
        color: AppColors.textPrimary,
        letterSpacing: -0.8,
        height: 1.1,
      );

  // Section Header ("Curated & trending", "Top daily playlists")
  static TextStyle get sectionHeader => jakarta(
        fontSize: 20,
        fontWeight: FontWeight.w600,
        color: AppColors.textPrimary,
        letterSpacing: -0.4,
      );

  // Screen Top Bar Title ("Now Playing", "My Music", "Jamming Party")
  static TextStyle get topBarTitle => jakarta(
        fontSize: 16,
        fontWeight: FontWeight.w600,
        color: AppColors.textPrimary,
        letterSpacing: -0.2,
      );

  // Now Playing Title ("Starlit Reverie")
  static TextStyle get nowPlayingTitle => jakarta(
        fontSize: 24,
        fontWeight: FontWeight.w700,
        color: AppColors.textPrimary,
        letterSpacing: -0.5,
      );

  static TextStyle get nowPlayingSubtitle => jakarta(
        fontSize: 14,
        fontWeight: FontWeight.w500,
        color: AppColors.textSecondary,
      );

  // Curated Hero Card Title ("Discover weekly")
  static TextStyle get heroCardTitle => jakarta(
        fontSize: 22,
        fontWeight: FontWeight.w700,
        color: AppColors.textDark,
        letterSpacing: -0.4,
      );

  static TextStyle get heroCardSubtitle => jakarta(
        fontSize: 13,
        fontWeight: FontWeight.w500,
        color: AppColors.textDark.withOpacity(0.75),
        height: 1.35,
      );

  // Active & Adjacent Lyric Lines
  static TextStyle get activeLyricLine => jakarta(
        fontSize: 17,
        fontWeight: FontWeight.w600,
        color: AppColors.textPrimary,
        height: 1.35,
      );

  static TextStyle get adjacentLyricLine => jakarta(
        fontSize: 14,
        fontWeight: FontWeight.w500,
        color: AppColors.textMuted,
        height: 1.35,
      );

  static TextStyle get immersiveLyricActive => jakarta(
        fontSize: 24,
        fontWeight: FontWeight.w700,
        color: AppColors.textPrimary,
        letterSpacing: -0.4,
        height: 1.3,
      );

  static TextStyle get immersiveLyricInactive => jakarta(
        fontSize: 20,
        fontWeight: FontWeight.w600,
        color: AppColors.textMuted.withOpacity(0.55),
        letterSpacing: -0.3,
        height: 1.3,
      );

  // Track Row Title & Subtitle
  static TextStyle get trackTitle => jakarta(
        fontSize: 15.5,
        fontWeight: FontWeight.w600,
        color: AppColors.textPrimary,
        letterSpacing: -0.2,
      );

  static TextStyle get trackSubtitle => jakarta(
        fontSize: 13,
        fontWeight: FontWeight.w400,
        color: AppColors.textSecondary,
      );

  // Filter Pill Label
  static TextStyle filterPill({bool isActive = false}) => jakarta(
        fontSize: 13.5,
        fontWeight: FontWeight.w600,
        color: isActive ? AppColors.textDark : AppColors.textPrimary,
      );

  // Body & Captions
  static TextStyle get bodyMedium => jakarta(
        fontSize: 14,
        fontWeight: FontWeight.w500,
        color: AppColors.textPrimary,
      );

  static TextStyle get bodySmall => jakarta(
        fontSize: 12.5,
        fontWeight: FontWeight.w400,
        color: AppColors.textSecondary,
      );

  static TextStyle get labelSmall => jakarta(
        fontSize: 11,
        fontWeight: FontWeight.w600,
        color: AppColors.textSecondary,
        letterSpacing: 0.3,
      );

  // Monospace tabular styles for timestamps, bitrates, and room codes
  static TextStyle get timestamp => mono(
        fontSize: 12,
        fontWeight: FontWeight.w500,
        color: AppColors.textTimestamp,
      );

  static TextStyle get qualityBadge => mono(
        fontSize: 11,
        fontWeight: FontWeight.w600,
        color: AppColors.accentMint,
        letterSpacing: 0.2,
      );

  static TextStyle get roomCode => mono(
        fontSize: 13,
        fontWeight: FontWeight.w700,
        color: AppColors.accentLime,
        letterSpacing: 0.8,
      );
}

/// Global ThemeData configured for dark obsidian aesthetics with zero default Material 3 chrome.
class AppTheme {
  AppTheme._();

  static ThemeData get darkTheme {
    final baseTextTheme = GoogleFonts.plusJakartaSansTextTheme(
      ThemeData.dark().textTheme,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      scaffoldBackgroundColor: AppColors.obsidian,
      canvasColor: AppColors.obsidian,
      cardColor: AppColors.elevatedCard,
      primaryColor: AppColors.accentLime,
      splashColor: Colors.transparent,
      highlightColor: Colors.transparent,
      hoverColor: Colors.transparent,
      colorScheme: const ColorScheme.dark(
        primary: AppColors.accentLime,
        onPrimary: AppColors.textDark,
        secondary: AppColors.accentLavender,
        onSecondary: AppColors.textDark,
        tertiary: AppColors.accentMint,
        surface: AppColors.elevatedCard,
        onSurface: AppColors.textPrimary,
        error: AppColors.liveCoral,
      ),
      textTheme: baseTextTheme.copyWith(
        displayLarge: AppTypography.displayHero,
        headlineMedium: AppTypography.greetingHeader,
        titleLarge: AppTypography.nowPlayingTitle,
        titleMedium: AppTypography.sectionHeader,
        titleSmall: AppTypography.trackTitle,
        bodyLarge: AppTypography.bodyMedium,
        bodyMedium: AppTypography.trackSubtitle,
        bodySmall: AppTypography.bodySmall,
        labelSmall: AppTypography.timestamp,
      ),
      iconTheme: const IconThemeData(
        color: AppColors.textPrimary,
        size: 22,
      ),
      sliderTheme: SliderThemeData(
        activeTrackColor: AppColors.accentLime,
        inactiveTrackColor: AppColors.seekTrackInactive,
        thumbColor: AppColors.accentLime,
        overlayColor: AppColors.accentLime.withOpacity(0.18),
        trackHeight: 2.5,
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6.0),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        modalBackgroundColor: Colors.transparent,
      ),
    );
  }
}
