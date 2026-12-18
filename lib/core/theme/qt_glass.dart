import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'app_colors.dart';
import 'artwork_palette.dart';

/// Ported from `aarush-io/qt` (`GlassBox.kt`): surface rendering style.
enum QtSurfaceStyle {
  glass('Glass'),
  frost('Frost'),
  solid('Solid');

  final String label;
  const QtSurfaceStyle(this.label);
}

/// Ported from `aarush-io/qt`: user-selectable liquid glass tint palette.
enum QtGlassTint {
  song('Song Artwork'),
  lime('Acid Lime'),
  lavender('Soft Lavender'),
  mint('Lossless Mint'),
  iceBlue('Ice Blue'),
  amethyst('Amethyst'),
  white('Frost White'),
  black('Obsidian Monochrome');

  final String label;
  const QtGlassTint(this.label);

  Color resolveColor({ArtworkPalette? palette}) {
    switch (this) {
      case QtGlassTint.song:
        return palette?.dominantColor ?? AppColors.accentLavender;
      case QtGlassTint.lime:
        return AppColors.accentLime;
      case QtGlassTint.lavender:
        return AppColors.accentLavender;
      case QtGlassTint.mint:
        return AppColors.accentMint;
      case QtGlassTint.iceBlue:
        return AppColors.iceBlue;
      case QtGlassTint.amethyst:
        return AppColors.amethyst;
      case QtGlassTint.white:
        return Colors.white;
      case QtGlassTint.black:
        return AppColors.obsidian;
    }
  }
}

/// Configuration state for Qt's Liquid Glass engine ("Make It Yours" customization).
@immutable
class QtSurfaceOptions {
  final QtSurfaceStyle style;
  final double transparency; // 0.0 (opaque) .. 1.0 (ultra sheer)
  final double blur; // 0.0 .. 32.0 sigma
  final double saturation; // 0.0 .. 2.0
  final QtGlassTint tint;
  final double darkness; // 0.0 .. 1.0 (pure black mode intensity)
  final bool pureBlackMode;

  const QtSurfaceOptions({
    this.style = QtSurfaceStyle.glass,
    this.transparency = 0.34,
    this.blur = 24.0,
    this.saturation = 1.15,
    this.tint = QtGlassTint.song,
    this.darkness = 0.72,
    this.pureBlackMode = false,
  });

  QtSurfaceOptions copyWith({
    QtSurfaceStyle? style,
    double? transparency,
    double? blur,
    double? saturation,
    QtGlassTint? tint,
    double? darkness,
    bool? pureBlackMode,
  }) {
    return QtSurfaceOptions(
      style: style ?? this.style,
      transparency: (transparency ?? this.transparency).clamp(0.0, 1.0),
      blur: (blur ?? this.blur).clamp(0.0, 32.0),
      saturation: (saturation ?? this.saturation).clamp(0.0, 2.0),
      tint: tint ?? this.tint,
      darkness: (darkness ?? this.darkness).clamp(0.0, 1.0),
      pureBlackMode: pureBlackMode ?? this.pureBlackMode,
    );
  }
}

class QtSurfaceNotifier extends StateNotifier<QtSurfaceOptions> {
  QtSurfaceNotifier() : super(const QtSurfaceOptions());

  void setStyle(QtSurfaceStyle style) {
    switch (style) {
      case QtSurfaceStyle.glass:
        state = state.copyWith(style: style, blur: 24.0, transparency: 0.34);
        break;
      case QtSurfaceStyle.frost:
        state = state.copyWith(style: style, blur: 30.0, transparency: 0.22);
        break;
      case QtSurfaceStyle.solid:
        state = state.copyWith(style: style, blur: 0.0, transparency: 0.05);
        break;
    }
  }

  void setTransparency(double value) {
    state = state.copyWith(transparency: value);
  }

  void setBlur(double value) {
    state = state.copyWith(blur: value);
  }

  void setSaturation(double value) {
    state = state.copyWith(saturation: value);
  }

  void setTint(QtGlassTint tint) {
    state = state.copyWith(tint: tint);
  }

  void setDarkness(double value) {
    state = state.copyWith(darkness: value);
  }

  void togglePureBlackMode([bool? enabled]) {
    state = state.copyWith(
      pureBlackMode: enabled ?? !state.pureBlackMode,
    );
  }

  void resetDefaults() {
    state = const QtSurfaceOptions();
  }
}

/// Global Riverpod provider for Qt's Liquid Glass tuning.
final qtSurfaceProvider =
    StateNotifierProvider<QtSurfaceNotifier, QtSurfaceOptions>((ref) {
  return QtSurfaceNotifier();
});

/// Reusable Liquid Glass container with `ClipRRect`, `BackdropFilter`,
/// subtle tint blending, and a 1px top-left-to-bottom-right specular border gradient.
class QtGlassContainer extends ConsumerWidget {
  final Widget child;
  final double borderRadius;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;
  final double? width;
  final double? height;
  final Color? fillColor;
  final Color? borderColor;
  final double? blurSigma;
  final double? opacity;
  final List<BoxShadow>? boxShadow;
  final Gradient? customGradient;
  final VoidCallback? onTap;
  final AlignmentGeometry? alignment;

  const QtGlassContainer({
    super.key,
    required this.child,
    this.borderRadius = 24.0,
    this.padding,
    this.margin,
    this.width,
    this.height,
    this.fillColor,
    this.borderColor,
    this.blurSigma,
    this.opacity,
    this.boxShadow,
    this.customGradient,
    this.onTap,
    this.alignment,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final surfaceOpts = ref.watch(qtSurfaceProvider);
    final palette = ref.watch(artworkPaletteProvider);

    final effectiveBlur = surfaceOpts.style == QtSurfaceStyle.solid
        ? 0.0
        : (blurSigma ?? surfaceOpts.blur);

    final baseFill = fillColor ??
        (surfaceOpts.pureBlackMode ? AppColors.pureBlack : AppColors.glassPill);
    final tintColor = surfaceOpts.tint.resolveColor(palette: palette);

    final effectiveAlpha =
        (opacity ?? (1.0 - surfaceOpts.transparency * 0.45)).clamp(0.45, 0.96);

    final blendedSurface = Color.lerp(
          baseFill,
          tintColor,
          surfaceOpts.style == QtSurfaceStyle.solid ? 0.04 : 0.11,
        ) ??
        baseFill;

    final radius = BorderRadius.circular(borderRadius);

    Widget content = Container(
      width: width,
      height: height,
      alignment: alignment,
      padding: padding,
      decoration: BoxDecoration(
        borderRadius: radius,
        gradient: customGradient ??
            LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                blendedSurface.withOpacity(effectiveAlpha),
                baseFill.withOpacity((effectiveAlpha + 0.08).clamp(0.5, 0.98)),
              ],
            ),
        border: Border.all(
          color: borderColor ?? AppColors.glassStroke,
          width: 1.0,
        ),
      ),
      child: child,
    );

    // Add 1px top-left specular sheen border overlay
    content = CustomPaint(
      foregroundPainter: _SpecularGlassBorderPainter(
        borderRadius: borderRadius,
        highlightColor: borderColor ?? AppColors.glassHighlight,
        lowlightColor: AppColors.glassShadowStroke,
      ),
      child: content,
    );

    if (effectiveBlur > 0.5) {
      content = ClipRRect(
        borderRadius: radius,
        child: BackdropFilter(
          filter: ImageFilter.blur(
            sigmaX: effectiveBlur,
            sigmaY: effectiveBlur,
          ),
          child: content,
        ),
      );
    } else {
      content = ClipRRect(
        borderRadius: radius,
        child: content,
      );
    }

    if (onTap != null) {
      content = GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: content,
      );
    }

    if (margin != null || boxShadow != null) {
      content = Container(
        margin: margin,
        decoration: boxShadow != null
            ? BoxDecoration(
                borderRadius: radius,
                boxShadow: boxShadow,
              )
            : null,
        child: content,
      );
    }

    return content;
  }
}

class _SpecularGlassBorderPainter extends CustomPainter {
  final double borderRadius;
  final Color highlightColor;
  final Color lowlightColor;

  const _SpecularGlassBorderPainter({
    required this.borderRadius,
    required this.highlightColor,
    required this.lowlightColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(
      rect.deflate(0.5),
      Radius.circular(borderRadius),
    );
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          highlightColor,
          highlightColor.withOpacity(0.06),
          lowlightColor,
        ],
        stops: const [0.0, 0.45, 1.0],
      ).createShader(rect);

    canvas.drawRRect(rrect, paint);
  }

  @override
  bool shouldRepaint(covariant _SpecularGlassBorderPainter oldDelegate) {
    return oldDelegate.borderRadius != borderRadius ||
        oldDelegate.highlightColor != highlightColor ||
        oldDelegate.lowlightColor != lowlightColor;
  }
}
