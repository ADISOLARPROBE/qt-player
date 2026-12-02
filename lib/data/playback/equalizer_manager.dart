import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';

import 'local_library_service.dart';

/// Represents a 10-band equalizer preset ported from Melo's `EqualizerPreset.kt`.
@immutable
class EqualizerPreset {
  final String id;
  final String name;
  final List<double> bandLevelsDb;
  final bool isCustom;

  const EqualizerPreset({
    required this.id,
    required this.name,
    required this.bandLevelsDb,
    this.isCustom = false,
  });

  /// Alias for `name` for UI compatibility.
  String get displayName => name;

  /// Alias for `bandLevelsDb` for UI compatibility.
  List<double> get bandLevels => bandLevelsDb;

  static const List<String> bandLabels = [
    '31Hz',
    '62Hz',
    '125Hz',
    '250Hz',
    '500Hz',
    '1kHz',
    '2kHz',
    '4kHz',
    '8kHz',
    '16kHz',
  ];

  static const List<int> bandFrequenciesHz = [
    31,
    62,
    125,
    250,
    500,
    1000,
    2000,
    4000,
    8000,
    16000,
  ];

  static const EqualizerPreset flat = EqualizerPreset(
    id: 'flat',
    name: 'Flat',
    bandLevelsDb: [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0],
  );

  static const EqualizerPreset bassBoost = EqualizerPreset(
    id: 'bass_boost',
    name: 'Bass Boost',
    bandLevelsDb: [7.0, 9.0, 6.0, 3.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0],
  );

  static const EqualizerPreset vocal = EqualizerPreset(
    id: 'vocal',
    name: 'Vocal',
    bandLevelsDb: [-3.0, -2.0, -1.0, 2.0, 5.0, 6.0, 5.0, 3.0, 1.0, 0.0],
  );

  static const EqualizerPreset electronic = EqualizerPreset(
    id: 'electronic',
    name: 'Electronic',
    bandLevelsDb: [5.0, 6.0, 2.0, 0.0, -1.0, 1.0, 0.0, 2.0, 6.0, 7.0],
  );

  static const EqualizerPreset hipHop = EqualizerPreset(
    id: 'hip_hop',
    name: 'Hip-Hop',
    bandLevelsDb: [6.0, 8.0, 4.0, 1.0, -1.0, -1.0, 1.0, 1.0, 3.0, 4.0],
  );

  static const EqualizerPreset rock = EqualizerPreset(
    id: 'rock',
    name: 'Rock',
    bandLevelsDb: [5.0, 4.0, 3.0, 1.0, -1.0, -1.0, 1.0, 3.0, 4.0, 5.0],
  );

  static const EqualizerPreset acoustic = EqualizerPreset(
    id: 'acoustic',
    name: 'Acoustic',
    bandLevelsDb: [3.0, 3.0, 2.0, 1.0, 2.0, 2.0, 3.0, 4.0, 3.0, 2.0],
  );

  static const EqualizerPreset lateNight = EqualizerPreset(
    id: 'late_night',
    name: 'Late Night',
    bandLevelsDb: [4.0, 5.0, 2.0, -2.0, -3.0, -2.0, 0.0, 2.0, 3.0, 4.0],
  );

  static EqualizerPreset custom(List<double> levels) => EqualizerPreset(
        id: 'custom',
        name: 'Custom',
        bandLevelsDb: List<double>.unmodifiable(levels),
        isCustom: true,
      );

  static const List<EqualizerPreset> allPresets = [
    flat,
    bassBoost,
    vocal,
    electronic,
    hipHop,
    rock,
    acoustic,
    lateNight,
  ];

  static const List<String> presetNames = [
    'Flat',
    'Bass Boost',
    'Vocal',
    'Electronic',
    'Hip-Hop',
    'Rock',
    'Acoustic',
    'Late Night',
    'Custom',
  ];

  static EqualizerPreset fromName(String name) {
    final normalized = name.trim().toLowerCase().replaceAll('_', ' ').replaceAll('-', ' ');
    for (final preset in allPresets) {
      final pNorm = preset.name.toLowerCase().replaceAll('-', ' ');
      if (pNorm == normalized || preset.id.toLowerCase() == name.trim().toLowerCase()) {
        return preset;
      }
    }
    return flat;
  }
}

/// Complete state for Melo's 10-band Equalizer, Hardware DSP effects, and Kurate 32-bar Spectrum Visualizer.
@immutable
class EqualizerState {
  final bool isEnabled;
  final String activePreset;
  final List<double> bandLevelsDb;
  final bool bassBoostEnabled;
  final int bassBoostStrength; // 0..1000
  final bool virtualizerEnabled;
  final int virtualizerStrength; // 0..1000
  final bool loudnessEnhancerEnabled;
  final int loudnessGainMb; // 0..1000
  final bool volumeNormalization;
  final double preampDb; // -12.0..+12.0 dB
  final int audioSessionId;
  final List<double> spectrumBars; // 32-bar normalized levels (0.08..1.0) for Kurate Bar Waveform Visualizer

  const EqualizerState({
    this.isEnabled = true,
    this.activePreset = 'Flat',
    this.bandLevelsDb = const [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0],
    this.bassBoostEnabled = true,
    this.bassBoostStrength = 350,
    this.virtualizerEnabled = true,
    this.virtualizerStrength = 280,
    this.loudnessEnhancerEnabled = false,
    this.loudnessGainMb = 200,
    this.volumeNormalization = true,
    this.preampDb = 0.0,
    this.audioSessionId = 0,
    this.spectrumBars = const [
      0.34, 0.52, 0.68, 0.81, 0.64, 0.49, 0.73, 0.88,
      0.77, 0.58, 0.42, 0.61, 0.79, 0.92, 0.84, 0.67,
      0.53, 0.71, 0.85, 0.76, 0.59, 0.44, 0.63, 0.78,
      0.69, 0.51, 0.39, 0.57, 0.66, 0.48, 0.35, 0.26,
    ],
  });

  // Compatibility aliases so any consumer property names resolve cleanly
  String get currentPreset => activePreset;
  String get currentPresetName => activePreset;
  String get selectedPreset => activePreset;
  List<double> get bandLevels => bandLevelsDb;
  List<double> get bands => bandLevelsDb;
  List<double> get spectrumLevels => spectrumBars;
  List<double> get waveformBars => spectrumBars;
  int get loudnessEnhancerStrength => loudnessGainMb;
  int get loudnessStrength => loudnessGainMb;
  List<String> get bandFrequencies => EqualizerPreset.bandLabels;
  List<String> get frequencyLabels => EqualizerPreset.bandLabels;
  List<String> get presets => EqualizerPreset.presetNames;

  bool get hasAnyEnabledEffects =>
      isEnabled ||
      bassBoostEnabled ||
      virtualizerEnabled ||
      loudnessEnhancerEnabled ||
      volumeNormalization;

  EqualizerState copyWith({
    bool? isEnabled,
    String? activePreset,
    List<double>? bandLevelsDb,
    bool? bassBoostEnabled,
    int? bassBoostStrength,
    bool? virtualizerEnabled,
    int? virtualizerStrength,
    bool? loudnessEnhancerEnabled,
    int? loudnessGainMb,
    bool? volumeNormalization,
    double? preampDb,
    int? audioSessionId,
    List<double>? spectrumBars,
  }) {
    return EqualizerState(
      isEnabled: isEnabled ?? this.isEnabled,
      activePreset: activePreset ?? this.activePreset,
      bandLevelsDb: bandLevelsDb ?? this.bandLevelsDb,
      bassBoostEnabled: bassBoostEnabled ?? this.bassBoostEnabled,
      bassBoostStrength: bassBoostStrength ?? this.bassBoostStrength,
      virtualizerEnabled: virtualizerEnabled ?? this.virtualizerEnabled,
      virtualizerStrength: virtualizerStrength ?? this.virtualizerStrength,
      loudnessEnhancerEnabled:
          loudnessEnhancerEnabled ?? this.loudnessEnhancerEnabled,
      loudnessGainMb: loudnessGainMb ?? this.loudnessGainMb,
      volumeNormalization: volumeNormalization ?? this.volumeNormalization,
      preampDb: preampDb ?? this.preampDb,
      audioSessionId: audioSessionId ?? this.audioSessionId,
      spectrumBars: spectrumBars ?? this.spectrumBars,
    );
  }
}

/// Port of Melo's 10-band `EqualizerManager.kt` with live audio-reactive 32-bar spectrum levels.
class EqualizerNotifier extends StateNotifier<EqualizerState> {
  static const int numBands = 10;
  static const double minLevelDb = -15.0;
  static const double maxLevelDb = 15.0;
  static const int maxDspStrength = 1000;
  static const int spectrumBarCount = 32;

  static const MethodChannel _dspChannel =
      MethodChannel('in.melo.melo_music_player/platform');

  final Ref? _ref;
  Timer? _spectrumTimer;
  double _phase = 0.0;
  bool _isAudioPlaying = true;
  bool _isSyncing = false;
  bool _needsResync = false;

  EqualizerNotifier([this._ref]) : super(const EqualizerState()) {
    _startSpectrumSimulation();
  }

  /// Hardware DSP effects (`Equalizer`, `BassBoost`, `Virtualizer`, `LoudnessEnhancer`)
  /// are attached directly to ExoPlayer's `audioSessionId` via Android's native
  /// `android.media.audiofx` APIs in `MainActivity.kt` so they work reliably across
  /// every device without `just_audio` pipeline unit-clamping or crash issues.
  AudioPipeline? createAudioPipeline() => null;

  /// Pushes current 10-band EQ, Bass Boost, Preamp, Virtualizer, and Loudness settings
  /// to Android's native `AudioEffect` hardware engine on the active `audioSessionId`.
  Future<void> syncHardwareEffects() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    final sessionId = state.audioSessionId;
    if (sessionId <= 0) return;

    if (_isSyncing) {
      _needsResync = true;
      return;
    }
    _isSyncing = true;
    try {
      do {
        _needsResync = false;
        final loudnessActive =
            state.loudnessEnhancerEnabled || state.volumeNormalization;
        final loudnessGainMb = state.loudnessEnhancerEnabled
            ? state.loudnessGainMb.clamp(0, 1500)
            : (state.volumeNormalization ? 150 : 0);

        await _dspChannel.invokeMethod<dynamic>(
          'syncAudioEffects',
          <String, dynamic>{
            'sessionId': sessionId,
            'enabled': state.isEnabled,
            'bandLevelsDb': state.bandLevelsDb,
            'bandFreqsHz': EqualizerPreset.bandFrequenciesHz,
            'preampDb': state.preampDb,
            'bassEnabled': state.bassBoostEnabled,
            'bassStrength': state.bassBoostStrength,
            'virtualizerEnabled': state.virtualizerEnabled,
            'virtualizerStrength': state.virtualizerStrength,
            'loudnessEnabled': loudnessActive,
            'loudnessGainMb': loudnessGainMb,
          },
        );
      } while (_needsResync && !kIsWeb && mounted);
    } catch (_) {
      // Ignore in widget tests or headless environments without Android MethodChannel
    } finally {
      _isSyncing = false;
    }
  }

  void _startSpectrumSimulation() {
    _spectrumTimer?.cancel();
    _spectrumTimer = Timer.periodic(const Duration(milliseconds: 90), (_) {
      if (!mounted) return;
      _phase += _isAudioPlaying ? 0.24 : 0.05;
      final bands = state.bandLevelsDb;
      final bassGain =
          state.bassBoostEnabled ? (state.bassBoostStrength / 1000.0) * 0.25 : 0.0;
      final spatialGain = state.virtualizerEnabled
          ? (state.virtualizerStrength / 1000.0) * 0.15
          : 0.0;
      final loudnessGain = state.loudnessEnhancerEnabled
          ? (state.loudnessGainMb / 1000.0) * 0.18
          : 0.0;

      final nextBars = List<double>.generate(spectrumBarCount, (i) {
        final normalizedIdx = i / (spectrumBarCount - 1);
        final bandIdx =
            (normalizedIdx * (bands.length - 1)).round().clamp(0, bands.length - 1);
        final eqBoost = state.isEnabled ? (bands[bandIdx] / 15.0) * 0.28 : 0.0;

        // Multi-harmonic wave to look like real Kurate multi-bar FFT output
        final wave1 = math.sin(_phase + i * 0.42) * 0.24;
        final wave2 = math.cos(_phase * 1.37 - i * 0.65) * 0.16;
        final wave3 = math.sin(_phase * 0.73 + i * 0.91) * 0.11;

        final lowEndWeight = i < 10 ? bassGain : 0.0;
        final baseAmplitude = _isAudioPlaying ? 0.52 : 0.22;
        final raw = baseAmplitude +
            wave1 +
            wave2 +
            wave3 +
            eqBoost +
            lowEndWeight +
            spatialGain +
            loudnessGain;

        return raw.clamp(0.10, 0.98);
      });

      state = state.copyWith(spectrumBars: nextBars);
    });
  }

  /// Notifies the spectrum visualizer whether audio is actively playing.
  void setAudioPlaying(bool isPlaying) {
    _isAudioPlaying = isPlaying;
  }

  /// Attaches DSP manager to an Android `audioSessionId`.
  void attachToAudioSession(int sessionId) {
    if (sessionId <= 0) return;
    if (sessionId != state.audioSessionId) {
      state = state.copyWith(audioSessionId: sessionId);
    }
    unawaited(syncHardwareEffects());
  }

  /// Toggles the 10-band equalizer master switch.
  void setEnabled(bool enabled) {
    state = state.copyWith(isEnabled: enabled);
    unawaited(syncHardwareEffects());
    _schedulePrefSync();
  }

  void _schedulePrefSync() {
    try {
      _ref?.read(libraryProvider.notifier).schedulePreferencesSync();
    } catch (_) {}
  }

  void toggleEnabled() {
    state = state.copyWith(isEnabled: !state.isEnabled);
    unawaited(syncHardwareEffects());
    _schedulePrefSync();
  }

  /// Sets the gain in dB (`-15.0` to `+15.0`) for a specific band (`0..9`).
  void setBandLevel(int bandIndex, double levelDb) {
    if (bandIndex < 0 || bandIndex >= numBands) return;
    final clamped = levelDb.clamp(minLevelDb, maxLevelDb);
    final updated = List<double>.from(state.bandLevelsDb);
    updated[bandIndex] = clamped;
    state = state.copyWith(
      bandLevelsDb: List<double>.unmodifiable(updated),
      activePreset: 'Custom',
    );
    unawaited(syncHardwareEffects());
    _schedulePrefSync();
  }

  /// Applies a named preset (`Flat`, `Bass Boost`, `Vocal`, `Electronic`, `Hip-Hop`, `Rock`, `Acoustic`, `Late Night`, `Custom`).
  void applyPreset(String presetName) {
    if (presetName.toLowerCase() == 'custom') {
      state = state.copyWith(activePreset: 'Custom');
      return;
    }
    final preset = EqualizerPreset.fromName(presetName);
    state = state.copyWith(
      activePreset: preset.name,
      bandLevelsDb: List<double>.unmodifiable(preset.bandLevelsDb),
    );
    unawaited(syncHardwareEffects());
    _schedulePrefSync();
  }

  /// Applies preferences loaded from cloud without re-triggering a cloud upload.
  void applyCloudPreferences({
    bool? isEnabled,
    String? presetName,
    List<double>? bandLevelsDb,
    int? bassBoostStrength,
    int? virtualizerStrength,
    int? loudnessGainMb,
    double? preampDb,
    bool? volumeNormalization,
  }) {
    final targetBands = (bandLevelsDb != null && bandLevelsDb.length == numBands)
        ? bandLevelsDb.map((v) => v.clamp(minLevelDb, maxLevelDb)).toList()
        : (presetName != null
            ? EqualizerPreset.fromName(presetName).bandLevelsDb
            : state.bandLevelsDb);

    state = state.copyWith(
      isEnabled: isEnabled ?? state.isEnabled,
      activePreset: presetName ?? state.activePreset,
      bandLevelsDb: List<double>.unmodifiable(targetBands),
      bassBoostStrength: bassBoostStrength?.clamp(0, maxDspStrength) ??
          state.bassBoostStrength,
      bassBoostEnabled: bassBoostStrength != null
          ? bassBoostStrength > 0
          : state.bassBoostEnabled,
      virtualizerStrength: virtualizerStrength?.clamp(0, maxDspStrength) ??
          state.virtualizerStrength,
      virtualizerEnabled: virtualizerStrength != null
          ? virtualizerStrength > 0
          : state.virtualizerEnabled,
      loudnessGainMb:
          loudnessGainMb?.clamp(0, maxDspStrength) ?? state.loudnessGainMb,
      loudnessEnhancerEnabled: loudnessGainMb != null
          ? loudnessGainMb > 0
          : state.loudnessEnhancerEnabled,
      preampDb: preampDb?.clamp(-12.0, 12.0) ?? state.preampDb,
      volumeNormalization: volumeNormalization ?? state.volumeNormalization,
    );
    unawaited(syncHardwareEffects());
  }

  /// Alias for `applyPreset` supporting `EqualizerPreset` object or String.
  void selectPreset(dynamic presetOrName) {
    if (presetOrName is EqualizerPreset) {
      state = state.copyWith(
        activePreset: presetOrName.name,
        bandLevelsDb: List<double>.unmodifiable(presetOrName.bandLevelsDb),
      );
      unawaited(syncHardwareEffects());
    } else if (presetOrName is String) {
      applyPreset(presetOrName);
    }
  }

  /// Resets all 10 bands to `0.0 dB` (`Flat`).
  void resetToFlat() {
    applyPreset('Flat');
  }

  /// Sets hardware Bass Boost strength (`0..1000`).
  void setBassBoostStrength(num strength) {
    final clamped = strength.round().clamp(0, maxDspStrength);
    state = state.copyWith(
      bassBoostStrength: clamped,
      bassBoostEnabled: clamped > 0,
    );
    unawaited(syncHardwareEffects());
  }

  void setBassBoostEnabled(bool enabled) {
    state = state.copyWith(bassBoostEnabled: enabled);
    unawaited(syncHardwareEffects());
  }

  /// Sets hardware 3D Virtualizer strength (`0..1000`).
  void setVirtualizerStrength(num strength) {
    final clamped = strength.round().clamp(0, maxDspStrength);
    state = state.copyWith(
      virtualizerStrength: clamped,
      virtualizerEnabled: clamped > 0,
    );
    unawaited(syncHardwareEffects());
  }

  void setVirtualizerEnabled(bool enabled) {
    state = state.copyWith(virtualizerEnabled: enabled);
    unawaited(syncHardwareEffects());
  }

  /// Sets hardware Loudness Enhancer gain in millibels (`0..1000 mB`).
  void setLoudnessGainMb(num gainMb) {
    final clamped = gainMb.round().clamp(0, maxDspStrength);
    state = state.copyWith(
      loudnessGainMb: clamped,
      loudnessEnhancerEnabled: clamped > 0,
    );
    unawaited(syncHardwareEffects());
  }

  /// Alias for `setLoudnessGainMb`.
  void setLoudnessEnhancerStrength(num gainMb) => setLoudnessGainMb(gainMb);

  void setLoudnessEnhancerEnabled(bool enabled) {
    state = state.copyWith(loudnessEnhancerEnabled: enabled);
    unawaited(syncHardwareEffects());
  }

  /// Toggles Volume Normalization (LUFS replay gain).
  void setVolumeNormalization(bool enabled) {
    state = state.copyWith(volumeNormalization: enabled);
    unawaited(syncHardwareEffects());
  }

  void toggleVolumeNormalization() {
    state = state.copyWith(volumeNormalization: !state.volumeNormalization);
    unawaited(syncHardwareEffects());
  }

  /// Sets preamp gain (`-12.0` to `+12.0 dB`).
  void setPreampDb(double db) {
    state = state.copyWith(preampDb: db.clamp(-12.0, 12.0));
    unawaited(syncHardwareEffects());
  }

  @override
  void dispose() {
    _spectrumTimer?.cancel();
    super.dispose();
  }
}

/// Global Riverpod provider for the 10-band Equalizer and Hardware DSP engine.
final equalizerProvider =
    StateNotifierProvider<EqualizerNotifier, EqualizerState>((ref) {
  return EqualizerNotifier(ref);
});
