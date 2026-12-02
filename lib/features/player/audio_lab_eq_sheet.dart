import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../core/widgets/press_bounce.dart';
import '../../data/playback/equalizer_manager.dart';
import '../../data/playback/melo_audio_handler.dart';

/// Tactile Studio Hardware Synth & Parametric Equalizer Sheet
/// - Matte slate-gunmetal studio rack (`#151922`) with chamfered hardware modules
/// - Recessed OLED Parametric Analyzer screen with live FFT silhouette + glowing overlapping EQ curves
/// - Left `IN` (Preamp) & Right `OUT` (Loudness) vertical dual-rail glowing faders
/// - 4 interactive 3D rotary knobs (`SUB 1`, `SUB 2`, `TONE`, `STABILISE`) with illuminated arcs & digital readouts
/// - 10-band studio frequency trim rail (`31Hz .. 16kHz`) + LED Sleep Timer strip.
class AudioLabEqSheet extends ConsumerStatefulWidget {
  const AudioLabEqSheet({super.key});

  static Future<void> show(BuildContext context) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      enableDrag: false,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withOpacity(0.82),
      builder: (_) => const AudioLabEqSheet(),
    );
  }

  @override
  ConsumerState<AudioLabEqSheet> createState() => _AudioLabEqSheetState();
}

class _AudioLabEqSheetState extends ConsumerState<AudioLabEqSheet> {
  int _activeControlDrags = 0;

  void _setControlDragging(bool active) {
    final next = math.max(0, _activeControlDrags + (active ? 1 : -1));
    if (next == _activeControlDrags) return;
    if ((next > 0) != (_activeControlDrags > 0)) {
      setState(() => _activeControlDrags = next);
    } else {
      _activeControlDrags = next;
    }
  }

  static const List<String> _sleepPresets = [
    'Off',
    '15m',
    '30m',
    '45m',
    '60m',
    'End of Track',
  ];

  Duration? _durationForPreset(String preset) {
    switch (preset) {
      case '15m':
        return const Duration(minutes: 15);
      case '30m':
        return const Duration(minutes: 30);
      case '45m':
        return const Duration(minutes: 45);
      case '60m':
        return const Duration(minutes: 60);
      default:
        return null;
    }
  }

  void _stepPreset(EqualizerState eqState, EqualizerNotifier eqCtrl, int delta) {
    const names = EqualizerPreset.presetNames;
    final idx = names.indexWhere(
      (n) => n.toLowerCase() == eqState.activePreset.toLowerCase(),
    );
    final nextIdx =
        (((idx < 0 ? 0 : idx) + delta) % names.length + names.length) %
            names.length;
    HapticFeedback.selectionClick();
    eqCtrl.applyPreset(names[nextIdx]);
  }

  @override
  Widget build(BuildContext context) {
    final eqState = ref.watch(equalizerProvider);
    final eqCtrl = ref.read(equalizerProvider.notifier);
    final playerState = ref.watch(meloPlayerProvider);
    final playerCtrl = ref.read(meloPlayerProvider.notifier);

    final sub1Norm = (eqState.bassBoostStrength / 1000.0).clamp(0.0, 1.0);
    final sub2Db =
        eqState.bandLevelsDb.length > 2 ? eqState.bandLevelsDb[2] : 0.0;
    final sub2Norm = ((sub2Db + 15.0) / 30.0).clamp(0.0, 1.0);
    final toneDb =
        eqState.bandLevelsDb.length > 6 ? eqState.bandLevelsDb[6] : 0.0;
    final toneNorm = ((toneDb + 15.0) / 30.0).clamp(0.0, 1.0);
    final spaceNorm = (eqState.virtualizerStrength / 1000.0).clamp(0.0, 1.0);

    final inNorm = ((eqState.preampDb + 12.0) / 24.0).clamp(0.0, 1.0);
    final outNorm = (eqState.loudnessGainMb / 1000.0).clamp(0.0, 1.0);

    final sheetHeight = MediaQuery.of(context).size.height * 0.90;

    return Container(
      height: sheetHeight,
      decoration: BoxDecoration(
        color: const Color(0xFF151922),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(30)),
        border: Border(
          top: BorderSide(color: Colors.white.withOpacity(0.16), width: 1.2),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.68),
            blurRadius: 34,
            offset: const Offset(0, -8),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: Column(
          children: [
            const SizedBox(height: 10),
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.white.withOpacity(0.18),
                borderRadius: BorderRadius.circular(99),
              ),
            ),
            const SizedBox(height: 12),

            // 1. Studio Rack Header: Back + Preset Capsule (< Preset >) + Illuminated ON/BYPASS
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  PressBounce(
                    onTap: () => Navigator.of(context).maybePop(),
                    child: Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: const Color(0xFF1D2330),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: Colors.white.withOpacity(0.10),
                        ),
                      ),
                      child: const Icon(
                        Icons.keyboard_arrow_down_rounded,
                        color: Colors.white,
                        size: 22,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Container(
                      height: 36,
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      decoration: BoxDecoration(
                        color: const Color(0xFF0E1118),
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(
                          color: const Color(0xFF2D3648),
                        ),
                      ),
                      child: Row(
                        children: [
                          GestureDetector(
                            onTap: () => _stepPreset(eqState, eqCtrl, -1),
                            child: const Icon(
                              Icons.chevron_left_rounded,
                              size: 18,
                              color: Color(0xFF8E9AB0),
                            ),
                          ),
                          Expanded(
                            child: PopupMenuButton<String>(
                              color: const Color(0xFF151922),
                              onSelected: (preset) {
                                HapticFeedback.selectionClick();
                                eqCtrl.applyPreset(preset);
                              },
                              itemBuilder: (_) => EqualizerPreset.presetNames
                                  .map(
                                    (p) => PopupMenuItem<String>(
                                      value: p,
                                      child: Text(
                                        p,
                                        style: GoogleFonts.jetBrainsMono(
                                          fontSize: 12,
                                          fontWeight: eqState.activePreset == p
                                              ? FontWeight.w700
                                              : FontWeight.w500,
                                          color: eqState.activePreset == p
                                              ? const Color(0xFF38BDF8)
                                              : Colors.white,
                                        ),
                                      ),
                                    ),
                                  )
                                  .toList(),
                              child: Text(
                                eqState.activePreset.toUpperCase(),
                                textAlign: TextAlign.center,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.jetBrainsMono(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 0.8,
                                  color: const Color(0xFFDCE4F2),
                                ),
                              ),
                            ),
                          ),
                          GestureDetector(
                            onTap: () => _stepPreset(eqState, eqCtrl, 1),
                            child: const Icon(
                              Icons.chevron_right_rounded,
                              size: 18,
                              color: Color(0xFF8E9AB0),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  PressBounce(
                    onTap: () {
                      HapticFeedback.mediumImpact();
                      eqCtrl.toggleEnabled();
                    },
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      height: 36,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: const Color(0xFF1A212E),
                        borderRadius: BorderRadius.circular(9),
                        border: Border.all(
                          color: eqState.isEnabled
                              ? const Color(0xFF38BDF8)
                              : const Color(0xFF333C4E),
                          width: 1.2,
                        ),
                        boxShadow: eqState.isEnabled
                            ? [
                                BoxShadow(
                                  color:
                                      const Color(0xFF38BDF8).withOpacity(0.28),
                                  blurRadius: 10,
                                ),
                              ]
                            : null,
                      ),
                      child: Text(
                        eqState.isEnabled ? 'ON' : 'BYPASS',
                        style: GoogleFonts.jetBrainsMono(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: eqState.isEnabled
                              ? const Color(0xFF38BDF8)
                              : const Color(0xFF7B8598),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 14),

            Expanded(
              child: SingleChildScrollView(
                physics: _activeControlDrags > 0
                    ? const NeverScrollableScrollPhysics()
                    : const BouncingScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(14, 0, 14, 24),
                child: Column(
                  children: [
                    // 2. Recessed Studio OLED Parametric Analyzer Screen
                    Container(
                      height: 158,
                      width: double.infinity,
                      decoration: BoxDecoration(
                        color: const Color(0xFF0A0C12),
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(
                          color: const Color(0xFF283142),
                          width: 1.4,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withOpacity(0.55),
                            blurRadius: 12,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(16),
                        child: CustomPaint(
                          painter: _StudioParametricAnalyzerPainter(
                            spectrumBars: eqState.spectrumBars,
                            bandLevelsDb: eqState.bandLevelsDb,
                            subBoost: sub1Norm,
                            midBoost: sub2Norm,
                            spaceBoost: spaceNorm,
                            isEnabled: eqState.isEnabled,
                          ),
                        ),
                      ),
                    ),

                    const SizedBox(height: 14),

                    // 3. Hardware Synth Deck with generous fixed height
                    SizedBox(
                      height: 256,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _VerticalHardwareFader(
                            label: 'IN',
                            valueNormalized: inNorm,
                            railColor: const Color(0xFF38BDF8),
                            readout:
                                '${eqState.preampDb >= 0 ? '+' : ''}${eqState.preampDb.toStringAsFixed(0)}',
                            onDragActiveChanged: _setControlDragging,
                            onChanged: (norm) {
                              final db = -12.0 + norm * 24.0;
                              eqCtrl.setPreampDb(
                                double.parse(db.toStringAsFixed(1)),
                              );
                            },
                          ),
                          const SizedBox(width: 8),

                          Expanded(
                            child: Column(
                              children: [
                                Expanded(
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: _HardwareKnobModule(
                                          title: 'SUB 1',
                                          subtitle: 'BASS',
                                          value: sub1Norm,
                                          arcColor: const Color(0xFF38BDF8),
                                          readoutPrimary:
                                              '${(sub1Norm * 100).round()}%',
                                          readoutUnit: '62 Hz',
                                          isActive: eqState.bassBoostEnabled,
                                          onDragActiveChanged: _setControlDragging,
                                          onTogglePower: () =>
                                              eqCtrl.setBassBoostEnabled(
                                            !eqState.bassBoostEnabled,
                                          ),
                                          onChanged: (v) => eqCtrl
                                              .setBassBoostStrength(v * 1000),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: _HardwareKnobModule(
                                          title: 'SUB 2',
                                          subtitle: 'PUNCH',
                                          value: sub2Norm,
                                          arcColor: const Color(0xFFFB923C),
                                          readoutPrimary:
                                              '${sub2Db >= 0 ? '+' : ''}${sub2Db.toStringAsFixed(0)}dB',
                                          readoutUnit: '125 Hz',
                                          isActive: eqState.isEnabled,
                                          onDragActiveChanged: _setControlDragging,
                                          onTogglePower: eqCtrl.toggleEnabled,
                                          onChanged: (v) {
                                            final db = -15.0 + v * 30.0;
                                            eqCtrl.setBandLevel(1, db * 0.75);
                                            eqCtrl.setBandLevel(2, db);
                                          },
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(height: 8),
                                Expanded(
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: _HardwareKnobModule(
                                          title: 'TONE',
                                          subtitle: 'TUBE',
                                          value: toneNorm,
                                          arcColor: const Color(0xFFF59E0B),
                                          readoutPrimary:
                                              '${toneDb >= 0 ? '+' : ''}${toneDb.toStringAsFixed(0)}dB',
                                          readoutUnit: '2 kHz',
                                          isActive:
                                              eqState.volumeNormalization,
                                          onDragActiveChanged: _setControlDragging,
                                          onTogglePower:
                                              eqCtrl.toggleVolumeNormalization,
                                          onChanged: (v) {
                                            final db = -15.0 + v * 30.0;
                                            eqCtrl.setBandLevel(5, db * 0.8);
                                            eqCtrl.setBandLevel(6, db);
                                          },
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: _HardwareKnobModule(
                                          title: 'STABILISE',
                                          subtitle: '3D AIR',
                                          value: spaceNorm,
                                          arcColor: const Color(0xFFA855F7),
                                          readoutPrimary:
                                              '${(spaceNorm * 100).round()}%',
                                          readoutUnit: 'WIDE',
                                          isActive: eqState.virtualizerEnabled,
                                          onDragActiveChanged: _setControlDragging,
                                          onTogglePower: () =>
                                              eqCtrl.setVirtualizerEnabled(
                                            !eqState.virtualizerEnabled,
                                          ),
                                          onChanged: (v) => eqCtrl
                                              .setVirtualizerStrength(v * 1000),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),

                          const SizedBox(width: 8),

                          _VerticalHardwareFader(
                            label: 'OUT',
                            valueNormalized: outNorm,
                            railColor: const Color(0xFFA855F7),
                            readout: '${(outNorm * 100).round()}',
                            onDragActiveChanged: _setControlDragging,
                            onChanged: (norm) {
                              eqCtrl.setLoudnessGainMb(norm * 1000);
                            },
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 14),

                    // 4. 10-Band Studio Parametric Trim Rack (`31Hz .. 16kHz`)
                    Container(
                      padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
                      decoration: BoxDecoration(
                        color: const Color(0xFF1B202C),
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: const Color(0xFF2B3345)),
                      ),
                      child: Column(
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                '20HZ • 10-BAND TRIM',
                                style: GoogleFonts.jetBrainsMono(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                  color: const Color(0xFF8A96AC),
                                ),
                              ),
                              GestureDetector(
                                onTap: () {
                                  HapticFeedback.lightImpact();
                                  eqCtrl.resetToFlat();
                                },
                                child: Text(
                                  'RESET 0dB',
                                  style: GoogleFonts.jetBrainsMono(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w700,
                                    color: const Color(0xFF38BDF8),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          SizedBox(
                            height: 142,
                            child: Row(
                              children: List.generate(
                                EqualizerPreset.bandLabels.length,
                                (index) {
                                  final db = index < eqState.bandLevelsDb.length
                                      ? eqState.bandLevelsDb[index]
                                      : 0.0;
                                  return Expanded(
                                    child: _StudioBandFader(
                                      label: EqualizerPreset.bandLabels[index],
                                      gainDb: db,
                                      isEnabled: eqState.isEnabled,
                                      onDragActiveChanged: _setControlDragging,
                                      onChanged: (v) =>
                                          eqCtrl.setBandLevel(index, v),
                                    ),
                                  );
                                },
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 12),

                    // 5. Hardware LED Sleep Timer Strip
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFF1B202C),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: const Color(0xFF2B3345)),
                      ),
                      child: Row(
                        children: [
                          Text(
                            'SLEEP',
                            style: GoogleFonts.jetBrainsMono(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              color: const Color(0xFF8A96AC),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: SizedBox(
                              height: 28,
                              child: ListView.separated(
                                scrollDirection: Axis.horizontal,
                                itemCount: _sleepPresets.length,
                                separatorBuilder: (_, __) =>
                                    const SizedBox(width: 6),
                                itemBuilder: (context, index) {
                                  final label = _sleepPresets[index];
                                  final active = playerState.sleepTimerLabel
                                          .toLowerCase() ==
                                      label.toLowerCase();
                                  return PressBounce(
                                    onTap: () => playerCtrl.setSleepTimer(
                                      label,
                                      _durationForPreset(label),
                                    ),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                      ),
                                      alignment: Alignment.center,
                                      decoration: BoxDecoration(
                                        color: const Color(0xFF12161F),
                                        borderRadius: BorderRadius.circular(7),
                                        border: Border.all(
                                          color: active
                                              ? const Color(0xFF38BDF8)
                                              : const Color(0xFF2B3345),
                                        ),
                                      ),
                                      child: Text(
                                        label == 'End of Track'
                                            ? 'END'
                                            : label.toUpperCase(),
                                        style: GoogleFonts.jetBrainsMono(
                                          fontSize: 10,
                                          fontWeight: FontWeight.w700,
                                          color: active
                                              ? const Color(0xFF38BDF8)
                                              : const Color(0xFF8A96AC),
                                        ),
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StudioParametricAnalyzerPainter extends CustomPainter {
  final List<double> spectrumBars;
  final List<double> bandLevelsDb;
  final double subBoost;
  final double midBoost;
  final double spaceBoost;
  final bool isEnabled;

  const _StudioParametricAnalyzerPainter({
    required this.spectrumBars,
    required this.bandLevelsDb,
    required this.subBoost,
    required this.midBoost,
    required this.spaceBoost,
    required this.isEnabled,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    const freqLabels = ['20', '40', '80', '160', '500', '2k', '8k'];
    final gridPaint = Paint()
      ..color = Colors.white.withOpacity(0.06)
      ..strokeWidth = 1.0;

    for (int i = 0; i < freqLabels.length; i++) {
      final x = w * ((i + 0.6) / freqLabels.length);
      canvas.drawLine(Offset(x, 18), Offset(x, h), gridPaint);
      final tp = TextPainter(
        text: TextSpan(
          text: freqLabels[i],
          style: const TextStyle(
            fontSize: 8.5,
            color: Color(0xFF5D677B),
            fontFamily: 'monospace',
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(x - tp.width / 2, 5));
    }

    if (spectrumBars.isNotEmpty) {
      final fftPath = Path()..moveTo(0, h);
      for (int i = 0; i < spectrumBars.length; i++) {
        final x = (i / (spectrumBars.length - 1)) * w;
        final level = isEnabled ? spectrumBars[i] : 0.14;
        final y = h - (level.clamp(0.06, 0.95) * (h * 0.72));
        fftPath.lineTo(x, y);
      }
      fftPath.lineTo(w, h);
      fftPath.close();

      final fftFill = Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            const Color(0xFF475569).withOpacity(0.36),
            const Color(0xFF0F172A).withOpacity(0.05),
          ],
        ).createShader(Rect.fromLTWH(0, 0, w, h));
      canvas.drawPath(fftPath, fftFill);

      final tracePath = Path();
      for (int i = 0; i < spectrumBars.length; i++) {
        final x = (i / (spectrumBars.length - 1)) * w;
        final level = isEnabled ? spectrumBars[i] : 0.14;
        final y = h - (level.clamp(0.06, 0.95) * (h * 0.68));
        if (i == 0) {
          tracePath.moveTo(x, y);
        } else {
          tracePath.lineTo(x, y);
        }
      }
      final tracePaint = Paint()
        ..shader = const LinearGradient(
          colors: [
            Color(0xFF38BDF8),
            Color(0xFF818CF8),
            Color(0xFFC084FC),
          ],
        ).createShader(Rect.fromLTWH(0, 0, w, h))
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4;
      canvas.drawPath(tracePath, tracePaint);
    }

    if (!isEnabled) return;

    _drawBellCurve(
      canvas: canvas,
      size: size,
      centerNormX: 0.24,
      sigma: 0.11,
      peakHeightFactor: 0.30 + subBoost * 0.48,
      topColor: const Color(0xFF6366F1),
      bottomColor: const Color(0xFF3B82F6),
    );

    _drawBellCurve(
      canvas: canvas,
      size: size,
      centerNormX: 0.44,
      sigma: 0.14,
      peakHeightFactor: 0.24 + midBoost * 0.44,
      topColor: const Color(0xFFFB923C),
      bottomColor: const Color(0xFFEC4899),
    );

    _drawBellCurve(
      canvas: canvas,
      size: size,
      centerNormX: 0.76,
      sigma: 0.13,
      peakHeightFactor: 0.18 + spaceBoost * 0.42,
      topColor: const Color(0xFF38BDF8),
      bottomColor: const Color(0xFF8B5CF6),
    );
  }

  void _drawBellCurve({
    required Canvas canvas,
    required Size size,
    required double centerNormX,
    required double sigma,
    required double peakHeightFactor,
    required Color topColor,
    required Color bottomColor,
  }) {
    final w = size.width;
    final h = size.height;
    final path = Path()..moveTo(0, h);
    final strokePath = Path();

    const steps = 64;
    for (int i = 0; i <= steps; i++) {
      final nx = i / steps;
      final diff = (nx - centerNormX) / sigma;
      final bell = math.exp(-0.5 * diff * diff);
      final y = h - (bell * h * peakHeightFactor.clamp(0.08, 0.84));
      final x = nx * w;
      path.lineTo(x, y);
      if (i == 0) {
        strokePath.moveTo(x, y);
      } else {
        strokePath.lineTo(x, y);
      }
    }
    path.lineTo(w, h);
    path.close();

    final fillPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          topColor.withOpacity(0.58),
          bottomColor.withOpacity(0.18),
        ],
      ).createShader(Rect.fromLTWH(0, 0, w, h));
    canvas.drawPath(path, fillPaint);

    final rimPaint = Paint()
      ..color = topColor.withOpacity(0.85)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    canvas.drawPath(strokePath, rimPaint);
  }

  @override
  bool shouldRepaint(covariant _StudioParametricAnalyzerPainter oldDelegate) {
    return oldDelegate.spectrumBars != spectrumBars ||
        oldDelegate.bandLevelsDb != bandLevelsDb ||
        oldDelegate.subBoost != subBoost ||
        oldDelegate.midBoost != midBoost ||
        oldDelegate.spaceBoost != spaceBoost ||
        oldDelegate.isEnabled != isEnabled;
  }
}

class _HardwareKnobModule extends StatelessWidget {
  final String title;
  final String subtitle;
  final double value;
  final Color arcColor;
  final String readoutPrimary;
  final String readoutUnit;
  final bool isActive;
  final VoidCallback onTogglePower;
  final ValueChanged<double> onChanged;
  final ValueChanged<bool>? onDragActiveChanged;

  const _HardwareKnobModule({
    required this.title,
    required this.subtitle,
    required this.value,
    required this.arcColor,
    required this.readoutPrimary,
    required this.readoutUnit,
    required this.isActive,
    required this.onTogglePower,
    required this.onChanged,
    this.onDragActiveChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: const Color(0xFF1D222E),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: const Color(0xFF2D3547),
          width: 1.1,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.32),
            blurRadius: 8,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                title,
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.6,
                  color: Colors.white,
                ),
              ),
              GestureDetector(
                onTap: () {
                  HapticFeedback.selectionClick();
                  onTogglePower();
                },
                child: Container(
                  width: 20,
                  height: 20,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: const Color(0xFF12161F),
                    border: Border.all(
                      color: isActive ? arcColor : const Color(0xFF364054),
                      width: 1.1,
                    ),
                  ),
                  child: Icon(
                    Icons.power_settings_new_rounded,
                    size: 11,
                    color: isActive ? arcColor : const Color(0xFF667187),
                  ),
                ),
              ),
            ],
          ),
          Row(
            children: [
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onPanStart: (_) => onDragActiveChanged?.call(true),
                onPanUpdate: (d) {
                  final delta = (d.delta.dx - d.delta.dy) / 85.0;
                  final next = (value + delta).clamp(0.0, 1.0);
                  onChanged(next);
                },
                onPanEnd: (_) => onDragActiveChanged?.call(false),
                onPanCancel: () => onDragActiveChanged?.call(false),
                child: SizedBox(
                  width: 54,
                  height: 54,
                  child: CustomPaint(
                    painter: _TactileRotaryKnobPainter(
                      value: value,
                      arcColor: arcColor,
                      isActive: isActive,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
                  decoration: BoxDecoration(
                    color: const Color(0xFF0C0F16),
                    borderRadius: BorderRadius.circular(9),
                    border: Border.all(
                      color: arcColor.withOpacity(0.24),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        subtitle,
                        maxLines: 1,
                        style: GoogleFonts.jetBrainsMono(
                          fontSize: 8,
                          fontWeight: FontWeight.w700,
                          height: 1.15,
                          color: arcColor.withOpacity(0.85),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        readoutPrimary,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.jetBrainsMono(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          height: 1.15,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        readoutUnit,
                        maxLines: 1,
                        style: GoogleFonts.jetBrainsMono(
                          fontSize: 7.5,
                          height: 1.15,
                          color: const Color(0xFF7B869C),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _TactileRotaryKnobPainter extends CustomPainter {
  final double value;
  final Color arcColor;
  final bool isActive;

  const _TactileRotaryKnobPainter({
    required this.value,
    required this.arcColor,
    required this.isActive,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final outerRadius = size.width / 2 - 3;
    final knobRadius = outerRadius - 6;

    const startAngle = 135 * math.pi / 180.0;
    const totalSweep = 270 * math.pi / 180.0;

    final groovePaint = Paint()
      ..color = const Color(0xFF0E1118)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.0
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: outerRadius),
      startAngle,
      totalSweep,
      false,
      groovePaint,
    );

    final activeSweep = totalSweep * value.clamp(0.0, 1.0);
    if (isActive && activeSweep > 0.02) {
      final glowArc = Paint()
        ..color = arcColor.withOpacity(0.42)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 5.0
        ..strokeCap = StrokeCap.round
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4);
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: outerRadius),
        startAngle,
        activeSweep,
        false,
        glowArc,
      );

      final arcPaint = Paint()
        ..color = arcColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.8
        ..strokeCap = StrokeCap.round;
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: outerRadius),
        startAngle,
        activeSweep,
        false,
        arcPaint,
      );
    }

    canvas.drawCircle(
      center.translate(0, 3),
      knobRadius,
      Paint()
        ..color = Colors.black.withOpacity(0.55)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
    );

    final capRect = Rect.fromCircle(center: center, radius: knobRadius);
    final bevelPaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          Color(0xFF3E4759),
          Color(0xFF1A202B),
        ],
      ).createShader(capRect);
    canvas.drawCircle(center, knobRadius, bevelPaint);

    final topCapPaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Color(0xFF2B3242),
          Color(0xFF1D222E),
        ],
      ).createShader(capRect);
    canvas.drawCircle(center, knobRadius - 2.0, topCapPaint);

    final pointerAngle = startAngle + activeSweep;
    final pInner = Offset(
      center.dx + math.cos(pointerAngle) * (knobRadius * 0.34),
      center.dy + math.sin(pointerAngle) * (knobRadius * 0.34),
    );
    final pOuter = Offset(
      center.dx + math.cos(pointerAngle) * (knobRadius - 3.2),
      center.dy + math.sin(pointerAngle) * (knobRadius - 3.2),
    );
    final pointerPaint = Paint()
      ..color = isActive ? arcColor : Colors.white54
      ..strokeWidth = 2.2
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(pInner, pOuter, pointerPaint);
  }

  @override
  bool shouldRepaint(covariant _TactileRotaryKnobPainter oldDelegate) {
    return oldDelegate.value != value ||
        oldDelegate.arcColor != arcColor ||
        oldDelegate.isActive != isActive;
  }
}

class _VerticalHardwareFader extends StatelessWidget {
  final String label;
  final double valueNormalized;
  final Color railColor;
  final String readout;
  final ValueChanged<double> onChanged;
  final ValueChanged<bool>? onDragActiveChanged;

  const _VerticalHardwareFader({
    required this.label,
    required this.valueNormalized,
    required this.railColor,
    required this.readout,
    required this.onChanged,
    this.onDragActiveChanged,
  });

  static const double _faderTrackHeight = 164.0;

  void _handleDrag(double dy) {
    final norm = (1.0 - (dy / _faderTrackHeight)).clamp(0.0, 1.0);
    onChanged(norm);
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 36,
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFF12161F),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFF283042)),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: GoogleFonts.jetBrainsMono(
              fontSize: 9.5,
              fontWeight: FontWeight.w700,
              color: const Color(0xFF9AA6BC),
            ),
          ),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onVerticalDragStart: (d) {
              onDragActiveChanged?.call(true);
              _handleDrag(d.localPosition.dy);
            },
            onVerticalDragUpdate: (d) => _handleDrag(d.localPosition.dy),
            onVerticalDragEnd: (_) => onDragActiveChanged?.call(false),
            onVerticalDragCancel: () => onDragActiveChanged?.call(false),
            onTapDown: (d) => _handleDrag(d.localPosition.dy),
            child: SizedBox(
              width: 34,
              height: _faderTrackHeight,
              child: CustomPaint(
                painter: _DualRailFaderPainter(
                  value: valueNormalized,
                  railColor: railColor,
                ),
              ),
            ),
          ),
          Text(
            readout,
            style: GoogleFonts.jetBrainsMono(
              fontSize: 9,
              fontWeight: FontWeight.w700,
              color: Colors.white,
            ),
          ),
        ],
      ),
    );
  }
}

class _DualRailFaderPainter extends CustomPainter {
  final double value;
  final Color railColor;

  const _DualRailFaderPainter({
    required this.value,
    required this.railColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    const padY = 10.0;
    final usable = math.max(1.0, size.height - padY * 2);
    final thumbY = padY + (1.0 - value.clamp(0.0, 1.0)) * usable;

    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(cx, size.height / 2),
          width: 4,
          height: usable,
        ),
        const Radius.circular(2),
      ),
      Paint()..color = const Color(0xFF080A0F),
    );

    final railPaint = Paint()
      ..color = railColor
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round;
    if (padY + usable > thumbY + 6) {
      canvas.drawLine(
        Offset(cx - 5, thumbY + 6),
        Offset(cx - 5, padY + usable),
        railPaint,
      );
      canvas.drawLine(
        Offset(cx + 5, thumbY + 6),
        Offset(cx + 5, padY + usable),
        railPaint,
      );
    }

    final capRect = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset(cx, thumbY), width: 18, height: 14),
      const Radius.circular(3.5),
    );
    canvas.drawRRect(
      capRect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color(0xFF424C60),
            Color(0xFF232936),
          ],
        ).createShader(capRect.outerRect),
    );
    canvas.drawLine(
      Offset(cx - 6, thumbY),
      Offset(cx + 6, thumbY),
      Paint()
        ..color = Colors.white70
        ..strokeWidth = 1.2,
    );
  }

  @override
  bool shouldRepaint(covariant _DualRailFaderPainter oldDelegate) {
    return oldDelegate.value != value || oldDelegate.railColor != railColor;
  }
}

class _StudioBandFader extends StatelessWidget {
  final String label;
  final double gainDb;
  final bool isEnabled;
  final ValueChanged<double> onChanged;
  final ValueChanged<bool>? onDragActiveChanged;

  const _StudioBandFader({
    required this.label,
    required this.gainDb,
    required this.isEnabled,
    required this.onChanged,
    this.onDragActiveChanged,
  });

  static const double _trackHeight = 114.0;

  void _update(double dy) {
    if (!isEnabled) return;
    final norm = (1.0 - (dy / _trackHeight)).clamp(0.0, 1.0);
    final db = -15.0 + norm * 30.0;
    onChanged(double.parse(db.toStringAsFixed(1)));
  }

  @override
  Widget build(BuildContext context) {
    final norm = ((gainDb + 15.0) / 30.0).clamp(0.0, 1.0);
    final thumbY = (1.0 - norm) * (_trackHeight - 14);
    return Column(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onVerticalDragStart: (d) {
            onDragActiveChanged?.call(true);
            _update(d.localPosition.dy);
          },
          onVerticalDragUpdate: (d) => _update(d.localPosition.dy),
          onVerticalDragEnd: (_) => onDragActiveChanged?.call(false),
          onVerticalDragCancel: () => onDragActiveChanged?.call(false),
          onTapDown: (d) => _update(d.localPosition.dy),
          child: SizedBox(
            width: 30,
            height: _trackHeight,
            child: Stack(
              alignment: Alignment.topCenter,
              children: [
                Positioned(
                  top: 6,
                  bottom: 6,
                  width: 3,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: const Color(0xFF0D1017),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                if (isEnabled)
                  Positioned(
                    top: thumbY + 7,
                    bottom: 6,
                    width: 3,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: const Color(0xFF38BDF8),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                Positioned(
                  top: thumbY,
                  child: Container(
                    width: 14,
                    height: 14,
                    decoration: BoxDecoration(
                      color: const Color(0xFF2D3648),
                      borderRadius: BorderRadius.circular(3),
                      border: Border.all(
                        color: isEnabled
                            ? const Color(0xFF38BDF8).withOpacity(0.65)
                            : Colors.white24,
                        width: 1,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        Text(
          label.replaceAll('Hz', ''),
          maxLines: 1,
          style: GoogleFonts.jetBrainsMono(
            fontSize: 8.5,
            color: const Color(0xFF8A96AC),
          ),
        ),
      ],
    );
  }
}
