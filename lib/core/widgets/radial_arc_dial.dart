import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../theme/app_colors.dart';
import '../theme/app_typography.dart';

/// Interactive Radial Arc Wheel Picker (inspired by `f34b66dca4b01ceb42908e30050fa990.jpg`)
/// used for selecting Sleep Timer presets (`Off`, `15m`, `30m`, `45m`, `60m`, `End of Track`)
/// or audio dial presets without generic dropdowns.
class RadialArcDial extends StatelessWidget {
  final List<String> presets;
  final int selectedIndex;
  final ValueChanged<int>? onSelected;
  final ValueChanged<String>? onPresetSelected;
  final String? centerSubtitle;
  final String? activeCountdownText;
  final double height;
  final Color accentColor;

  const RadialArcDial({
    super.key,
    this.presets = const ['Off', '15m', '30m', '45m', '60m', 'End of Track'],
    this.selectedIndex = 0,
    this.onSelected,
    this.onPresetSelected,
    this.centerSubtitle,
    this.activeCountdownText,
    this.height = 176,
    this.accentColor = AppColors.accentLime,
  });

  void _selectIndex(int index) {
    if (index < 0 || index >= presets.length) return;
    HapticFeedback.selectionClick();
    onSelected?.call(index);
    onPresetSelected?.call(presets[index]);
  }

  void _handleTouch(Offset localPosition, Size size) {
    if (presets.isEmpty) return;
    final center = Offset(size.width / 2, size.height * 0.92);
    final dx = localPosition.dx - center.dx;
    final dy = localPosition.dy - center.dy;
    final angle = math.atan2(dy, dx); // -pi .. 0 for upper semicircle

    const startAngle = -math.pi * 0.86;
    const endAngle = -math.pi * 0.14;
    final clampedAngle = angle.clamp(startAngle, endAngle);
    final normalized = (clampedAngle - startAngle) / (endAngle - startAngle);
    final idx = (normalized * (presets.length - 1)).round().clamp(
      0,
      presets.length - 1,
    ).toInt();
    if (idx != selectedIndex) {
      _selectIndex(idx);
    }
  }

  @override
  Widget build(BuildContext context) {
    final safeIndex =
        selectedIndex.clamp(0, math.max(0, presets.length - 1)).toInt();
    final activeLabel = presets.isNotEmpty ? presets[safeIndex] : 'Off';

    return SizedBox(
      height: height,
      width: double.infinity,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final size = Size(constraints.maxWidth, height);
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (details) => _handleTouch(details.localPosition, size),
            onPanUpdate: (details) => _handleTouch(details.localPosition, size),
            child: Stack(
              alignment: Alignment.bottomCenter,
              children: [
                CustomPaint(
                  size: size,
                  painter: _RadialArcDialPainter(
                    presets: presets,
                    selectedIndex: safeIndex,
                    accentColor: accentColor,
                  ),
                ),
                // Center readout inside the arc dome
                Positioned(
                  bottom: 16,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: accentColor.withOpacity(0.16),
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: accentColor.withOpacity(0.45),
                            width: 1,
                          ),
                        ),
                        child: Text(
                          activeCountdownText != null &&
                                  activeCountdownText!.isNotEmpty
                              ? '$activeLabel • $activeCountdownText'
                              : activeLabel,
                          style: AppTypography.mono(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: accentColor,
                          ),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        centerSubtitle ?? 'SLEEP TIMER DIAL',
                        style: AppTypography.labelSmall.copyWith(
                          color: AppColors.textSecondary,
                          letterSpacing: 1.1,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _RadialArcDialPainter extends CustomPainter {
  final List<String> presets;
  final int selectedIndex;
  final Color accentColor;

  const _RadialArcDialPainter({
    required this.presets,
    required this.selectedIndex,
    required this.accentColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (presets.isEmpty) return;

    final center = Offset(size.width / 2, size.height * 0.92);
    final radius = math.min(size.width * 0.43, size.height * 0.76);

    const startAngle = -math.pi * 0.86;
    const endAngle = -math.pi * 0.14;
    const sweepAngle = endAngle - startAngle;

    // Soft dark dome fill under the arc
    final domeRect = Rect.fromCircle(center: center, radius: radius);
    final domePaint = Paint()
      ..shader = RadialGradient(
        colors: [
          accentColor.withOpacity(0.14),
          AppColors.glassPill.withOpacity(0.4),
          Colors.transparent,
        ],
        stops: const [0.0, 0.72, 1.0],
      ).createShader(domeRect);
    canvas.drawArc(domeRect, -math.pi, math.pi, true, domePaint);

    // Base track arc
    final trackPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 6.0
      ..strokeCap = StrokeCap.round
      ..color = AppColors.seekTrackInactive;
    canvas.drawArc(domeRect, startAngle, sweepAngle, false, trackPaint);

    // Active arc up to selectedIndex
    final fraction =
        presets.length > 1 ? selectedIndex / (presets.length - 1) : 0.0;
    final activeSweep = sweepAngle * fraction;

    final activeArcPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 6.0
      ..strokeCap = StrokeCap.round
      ..color = accentColor;
    canvas.drawArc(domeRect, startAngle, activeSweep, false, activeArcPaint);

    // Draw minor tick marks along the dial
    const totalMinorTicks = 32;
    for (int i = 0; i <= totalMinorTicks; i++) {
      final t = i / totalMinorTicks;
      final angle = startAngle + sweepAngle * t;
      final isHighlighted = t <= fraction + 0.001;
      final innerR = radius - 14;
      final outerR = radius - 8;
      final p1 = Offset(
        center.dx + innerR * math.cos(angle),
        center.dy + innerR * math.sin(angle),
      );
      final p2 = Offset(
        center.dx + outerR * math.cos(angle),
        center.dy + outerR * math.sin(angle),
      );
      final tickPaint = Paint()
        ..strokeWidth = 1.5
        ..strokeCap = StrokeCap.round
        ..color = isHighlighted
            ? accentColor.withOpacity(0.55)
            : AppColors.textMuted.withOpacity(0.35);
      canvas.drawLine(p1, p2, tickPaint);
    }

    // Draw major preset stops, glowing active node, and labels
    for (int i = 0; i < presets.length; i++) {
      final t = presets.length > 1 ? i / (presets.length - 1) : 0.5;
      final angle = startAngle + sweepAngle * t;
      final isSelected = i == selectedIndex;

      final nodePos = Offset(
        center.dx + radius * math.cos(angle),
        center.dy + radius * math.sin(angle),
      );

      if (isSelected) {
        // Outer glow
        final glowPaint = Paint()
          ..color = accentColor.withOpacity(0.32)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8);
        canvas.drawCircle(nodePos, 13, glowPaint);

        // Thumb circle
        final thumbPaint = Paint()..color = accentColor;
        canvas.drawCircle(nodePos, 8.5, thumbPaint);

        final innerDot = Paint()..color = AppColors.textDark;
        canvas.drawCircle(nodePos, 3.2, innerDot);
      } else {
        final dotPaint = Paint()
          ..color = i < selectedIndex ? accentColor : AppColors.surfacePill;
        canvas.drawCircle(nodePos, 5.0, dotPaint);

        final borderPaint = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..color = AppColors.glassHighlight;
        canvas.drawCircle(nodePos, 5.0, borderPaint);
      }

      // Preset label positioned slightly outside the arc
      final labelRadius = radius + 24;
      final labelPos = Offset(
        center.dx + labelRadius * math.cos(angle),
        center.dy + labelRadius * math.sin(angle),
      );

      final textSpan = TextSpan(
        text: presets[i],
        style: isSelected
            ? AppTypography.jakarta(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: accentColor,
              )
            : AppTypography.jakarta(
                fontSize: 11,
                fontWeight: FontWeight.w500,
                color: AppColors.textSecondary,
              ),
      );

      final tp = TextPainter(
        text: textSpan,
        textAlign: TextAlign.center,
        textDirection: TextDirection.ltr,
      )..layout();

      tp.paint(
        canvas,
        Offset(labelPos.dx - tp.width / 2, labelPos.dy - tp.height / 2),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _RadialArcDialPainter oldDelegate) {
    return oldDelegate.selectedIndex != selectedIndex ||
        oldDelegate.accentColor != accentColor ||
        oldDelegate.presets != presets;
  }
}
