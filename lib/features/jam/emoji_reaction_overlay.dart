import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../data/jam/jam_sync_service.dart';
import '../../data/models/jam_session_model.dart';

/// Transparent `IgnorePointer` overlay that animates floating emoji bursts (`JamEmojiBurst`)
/// drifting upward with sine-wave horizontal oscillation and fade-out across the screen
/// whenever a participant taps a reaction in the Jamming Party room.
class EmojiReactionOverlay extends ConsumerWidget {
  const EmojiReactionOverlay({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final activeBursts = ref.watch(
      jamSessionProvider.select((s) => s.activeEmojiBursts),
    );

    if (activeBursts.isEmpty) {
      return const SizedBox.shrink();
    }

    return IgnorePointer(
      ignoring: true,
      child: Stack(
        fit: StackFit.expand,
        children: [
          for (final burst in activeBursts)
            _FloatingEmojiParticle(
              key: ValueKey<String>(burst.id),
              burst: burst,
            ),
        ],
      ),
    );
  }
}

class _FloatingEmojiParticle extends StatefulWidget {
  final JamEmojiBurst burst;

  const _FloatingEmojiParticle({
    super.key,
    required this.burst,
  });

  @override
  State<_FloatingEmojiParticle> createState() => _FloatingEmojiParticleState();
}

class _FloatingEmojiParticleState extends State<_FloatingEmojiParticle>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final double _horizontalAnchor;
  late final double _swayAmplitude;
  late final double _swayFrequency;
  late final double _phaseOffset;
  late final double _maxRiseHeight;
  late final double _targetScale;

  @override
  void initState() {
    super.initState();
    final seed = widget.burst.id.hashCode;
    final rng = math.Random(seed);

    // Anchor along the right/center stage area with natural variance
    _horizontalAnchor = 0.18 + rng.nextDouble() * 0.68;
    _swayAmplitude = 18.0 + rng.nextDouble() * 24.0;
    _swayFrequency = 1.6 + rng.nextDouble() * 1.4;
    _phaseOffset = rng.nextDouble() * math.pi * 2;
    _maxRiseHeight = 320.0 + rng.nextDouble() * 160.0;
    _targetScale = 0.92 + rng.nextDouble() * 0.38;

    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2700),
    )..forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width =
            constraints.maxWidth > 0 ? constraints.maxWidth : 390.0;
        final height =
            constraints.maxHeight > 0 ? constraints.maxHeight : 800.0;
        final baseLeft = (width * _horizontalAnchor).clamp(24.0, width - 72.0);
        final startBottom = (height * 0.16).clamp(96.0, 220.0);

        return AnimatedBuilder(
          animation: _controller,
          builder: (context, child) {
            final t = _controller.value;
            final easedRise = Curves.easeOutCubic.transform(t);
            final verticalOffset = easedRise * _maxRiseHeight;
            final sineWave =
                math.sin(t * math.pi * _swayFrequency + _phaseOffset) *
                    _swayAmplitude;

            // Pop in smoothly, stay bright, then fade out over the final 35%
            final double opacity;
            if (t < 0.14) {
              opacity = (t / 0.14).clamp(0.0, 1.0);
            } else if (t > 0.65) {
              opacity = (1.0 - ((t - 0.65) / 0.35)).clamp(0.0, 1.0);
            } else {
              opacity = 1.0;
            }

            final double scale = t < 0.18
                ? Curves.easeOutBack.transform((t / 0.18).clamp(0.0, 1.0)) *
                    _targetScale
                : _targetScale * (1.0 - t * 0.15);

            return Positioned(
              left: (baseLeft + sineWave).clamp(12.0, width - 64.0),
              bottom: startBottom + verticalOffset,
              child: Opacity(
                opacity: opacity,
                child: Transform.scale(
                  scale: scale,
                  child: child,
                ),
              ),
            );
          },
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: AppColors.glassPill.withOpacity(0.55),
                  border: Border.all(
                    color: AppColors.accentLime.withOpacity(0.32),
                    width: 1,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: AppColors.accentLime.withOpacity(0.18),
                      blurRadius: 16,
                      spreadRadius: 1,
                    ),
                  ],
                ),
                child: Text(
                  widget.burst.emoji,
                  style: const TextStyle(fontSize: 26),
                ),
              ),
              const SizedBox(height: 3),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 6,
                  vertical: 2,
                ),
                decoration: BoxDecoration(
                  color: AppColors.obsidian.withOpacity(0.76),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  widget.burst.senderName,
                  style: AppTypography.labelSmall.copyWith(
                    fontSize: 9.5,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
