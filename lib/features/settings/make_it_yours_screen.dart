import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../core/theme/artwork_palette.dart';
import '../../core/theme/melo_glass.dart';
import '../../core/widgets/press_bounce.dart';
import '../../data/addons/addon_resolver.dart';
import '../../data/discord/discord_rpc_service.dart';
import '../../data/playback/equalizer_manager.dart';
import '../../data/playback/melo_audio_handler.dart';
import '../../data/youtube/youtube_music_service.dart';
import '../player/audio_lab_eq_sheet.dart';

/// Port of Melo's `"Make It Yours"` customization screen (`SPEC.md` §4.5):
/// - **Liquid Glass Tuner**: Live interactive sliders for `Style` (`Glass`, `Frost`, `Solid`),
///   `Transparency` (`0.0..1.0`), `Blur Radius` (`0..32 dp`), `Saturation` (`0.0..2.0`),
///   and `Glass Tint` color circles (`Song Artwork`, `Lime #C8E05B`, `Lavender #D5A8F8`,
///   `Mint #8FE3BC`, `Ice Blue`, `Amethyst`, `Monochrome`) updating `meloSurfaceProvider` in real time.
/// - **Audio Quality & Lossless Add-ons**: Wi-Fi vs. Mobile Data quality pickers
///   (`Low 96kbps`, `Normal 160kbps`, `High 320kbps AAC`, `Lossless 24-bit FLAC`) +
///   Direct Source Stream toggle (`AddonResolver`).
/// - **Discord Rich Presence (`KizzyRPC`)**: Toggle, status preview card showing current track &
///   Jam room button, and token/account connection dialog.
/// - **Quick Launch to Audio Lab (10-Band EQ & Radial Sleep Timer)**.
class MakeItYoursScreen extends ConsumerWidget {
  const MakeItYoursScreen({super.key});

  void _showDiscordTokenDialog(
    BuildContext context,
    WidgetRef ref,
    DiscordRpcState rpcState,
  ) {
    final tokenCtrl = TextEditingController(text: rpcState.username);

    showDialog<void>(
      context: context,
      builder: (dialogCtx) {
        return Dialog(
          backgroundColor: Colors.transparent,
          child: MeloGlassContainer(
            borderRadius: 26,
            fillColor: AppColors.elevatedCard,
            opacity: 0.96,
            padding: const EdgeInsets.all(22),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: AppColors.accentPeriwinkle.withOpacity(0.18),
                      ),
                      child: const Icon(
                        Icons.discord_rounded,
                        color: AppColors.accentPeriwinkle,
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Connect Discord',
                            style: AppTypography.sectionHeader.copyWith(
                              fontSize: 17,
                            ),
                          ),
                          Text(
                            'Discord Token or Handle',
                            style: AppTypography.bodySmall,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: tokenCtrl,
                  style: AppTypography.jakarta(
                    fontSize: 14,
                    color: AppColors.textPrimary,
                  ),
                  decoration: InputDecoration(
                    labelText: 'Discord Handle or Kizzy Token',
                    labelStyle: AppTypography.bodySmall,
                    hintText: 'samantha.wav',
                    filled: true,
                    fillColor: AppColors.obsidian,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: const BorderSide(
                        color: AppColors.glassStroke,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                Row(
                  children: [
                    Expanded(
                      child: PressBounce(
                        onTap: () => Navigator.of(dialogCtx).pop(),
                        child: Container(
                          height: 44,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: AppColors.surfacePill,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Text(
                            'Cancel',
                            style: AppTypography.jakarta(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: PressBounce(
                        onTap: () {
                          ref
                              .read(discordRpcProvider.notifier)
                              .connectWithToken(tokenCtrl.text);
                          Navigator.of(dialogCtx).pop();
                        },
                        child: Container(
                          height: 44,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: AppColors.accentLime,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Text(
                            'Connect RPC',
                            style: AppTypography.jakarta(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              color: AppColors.textDark,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _showYouTubeApiKeyDialog(BuildContext context, WidgetRef ref) {
    final ytm = ref.read(youtubeMusicServiceProvider);
    final keyCtrl = TextEditingController(text: ytm.dataApiV3Key);

    showDialog<void>(
      context: context,
      builder: (dialogCtx) {
        return Dialog(
          backgroundColor: Colors.transparent,
          child: MeloGlassContainer(
            borderRadius: 26,
            fillColor: AppColors.elevatedCard,
            opacity: 0.96,
            padding: const EdgeInsets.all(22),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'YouTube Data API v3 Key',
                  style: AppTypography.sectionHeader.copyWith(fontSize: 17),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: keyCtrl,
                  style: AppTypography.mono(
                    fontSize: 13,
                    color: AppColors.textPrimary,
                  ),
                  decoration: InputDecoration(
                    hintText: 'AIzaSy...',
                    hintStyle: AppTypography.bodySmall,
                    filled: true,
                    fillColor: AppColors.obsidian,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: PressBounce(
                        onTap: () => Navigator.of(dialogCtx).pop(),
                        child: Container(
                          height: 44,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: AppColors.surfacePill,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Text(
                            'Cancel',
                            style: AppTypography.jakarta(
                              fontSize: 13.5,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: PressBounce(
                        onTap: () {
                          ytm.setDataApiV3Key(keyCtrl.text);
                          Navigator.of(dialogCtx).pop();
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('YouTube Data API v3 key updated'),
                            ),
                          );
                        },
                        child: Container(
                          height: 44,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: AppColors.accentLime,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Text(
                            'Save Key',
                            style: AppTypography.jakarta(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              color: AppColors.textDark,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _showAddCustomAddonDialog(BuildContext context, WidgetRef ref) {
    final nameCtrl = TextEditingController();
    final urlCtrl = TextEditingController(text: 'https://');

    showDialog<void>(
      context: context,
      builder: (dialogCtx) {
        return Dialog(
          backgroundColor: Colors.transparent,
          child: MeloGlassContainer(
            borderRadius: 26,
            fillColor: AppColors.elevatedCard,
            opacity: 0.96,
            padding: const EdgeInsets.all(22),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Add Lossless / 320kbps Add-on',
                  style: AppTypography.sectionHeader.copyWith(fontSize: 17),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: nameCtrl,
                  style: AppTypography.jakarta(color: AppColors.textPrimary),
                  decoration: InputDecoration(
                    labelText: 'Add-on Name (e.g. Tidal FLAC Mirror)',
                    labelStyle: AppTypography.bodySmall,
                    filled: true,
                    fillColor: AppColors.obsidian,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: urlCtrl,
                  style: AppTypography.mono(color: AppColors.textPrimary),
                  decoration: InputDecoration(
                    labelText: 'Manifest or Endpoint URL',
                    labelStyle: AppTypography.bodySmall,
                    filled: true,
                    fillColor: AppColors.obsidian,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: PressBounce(
                        onTap: () => Navigator.of(dialogCtx).pop(),
                        child: Container(
                          height: 44,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: AppColors.surfacePill,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Text(
                            'Cancel',
                            style: AppTypography.jakarta(
                              fontSize: 13.5,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: PressBounce(
                        onTap: () {
                          ref.read(addonResolverProvider).addAddon(
                                url: urlCtrl.text,
                                name: nameCtrl.text,
                              );
                          Navigator.of(dialogCtx).pop();
                        },
                        child: Container(
                          height: 44,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: AppColors.accentLime,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Text(
                            'Save Add-on',
                            style: AppTypography.jakarta(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              color: AppColors.textDark,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final surfaceOpts = ref.watch(meloSurfaceProvider);
    final surfaceCtrl = ref.read(meloSurfaceProvider.notifier);
    final palette = ref.watch(artworkPaletteProvider);

    final playerState = ref.watch(meloPlayerProvider);
    final playerCtrl = ref.read(meloPlayerProvider.notifier);

    final addonResolver = ref.watch(addonResolverProvider);
    final eqState = ref.watch(equalizerProvider);

    final discordState = ref.watch(discordRpcProvider);
    final discordCtrl = ref.read(discordRpcProvider.notifier);

    return SafeArea(
      bottom: false,
      child: CustomScrollView(
        physics: const BouncingScrollPhysics(),
        slivers: [
          // Top Header
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 18),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Make It Yours',
                          style: AppTypography.greetingHeader.copyWith(
                            fontSize: 26,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Liquid Glass Engine • Lossless Add-ons • KizzyRPC',
                          style: AppTypography.mono(
                            fontSize: 11,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  PressBounce(
                    onTap: surfaceCtrl.resetDefaults,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.surfacePill,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: AppColors.glassStroke),
                      ),
                      child: Text(
                        'Reset Glass',
                        style: AppTypography.jakarta(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),

          // 1. Quick Launch to Audio Lab (10-Band EQ & Radial Sleep Timer)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 18),
              child: PressBounce(
                onTap: () => AudioLabEqSheet.show(context),
                child: MeloGlassContainer(
                  borderRadius: 26,
                  padding: const EdgeInsets.all(18),
                  child: Row(
                    children: [
                      Container(
                        width: 48,
                        height: 48,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: AppColors.accentLime.withOpacity(0.18),
                          border: Border.all(
                            color: AppColors.accentLime.withOpacity(0.55),
                          ),
                        ),
                        child: const Icon(
                          Icons.equalizer_rounded,
                          color: AppColors.accentLime,
                          size: 24,
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Text(
                                  'Audio Lab & Radial Sleep Timer',
                                  style: AppTypography.jakarta(
                                    fontSize: 15.5,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.textPrimary,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 7,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: AppColors.accentLime,
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    eqState.activePreset.toUpperCase(),
                                    style: AppTypography.mono(
                                      fontSize: 9.5,
                                      fontWeight: FontWeight.w700,
                                      color: AppColors.textDark,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 3),
                            Text(
                              '10-Band Parametric EQ • Bass Boost • Kurate Spectrum • Sleep Dial (${playerState.sleepTimerLabel})',
                              style: AppTypography.bodySmall.copyWith(
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      const Icon(
                        Icons.arrow_forward_ios_rounded,
                        size: 16,
                        color: AppColors.accentLime,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),

          // 2. Liquid Glass Tuner Section
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 18),
              child: _buildLiquidGlassTunerCard(
                surfaceOpts: surfaceOpts,
                surfaceCtrl: surfaceCtrl,
                palette: palette,
              ),
            ),
          ),

          // 3. Audio Quality & Lossless Add-ons Section
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 18),
              child: _buildAudioQualityAndAddonsCard(
                context: context,
                ref: ref,
                playerState: playerState,
                playerCtrl: playerCtrl,
                addonResolver: addonResolver,
              ),
            ),
          ),

          // 4. Discord Rich Presence (KizzyRPC) Section
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 195),
              child: _buildDiscordRichPresenceCard(
                context: context,
                ref: ref,
                discordState: discordState,
                discordCtrl: discordCtrl,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLiquidGlassTunerCard({
    required MeloSurfaceOptions surfaceOpts,
    required MeloSurfaceNotifier surfaceCtrl,
    required ArtworkPalette palette,
  }) {
    return MeloGlassContainer(
      borderRadius: 28,
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.blur_on_rounded,
                color: AppColors.accentLavender,
                size: 20,
              ),
              const SizedBox(width: 8),
              Text(
                'Liquid Glass Tuner',
                style: AppTypography.sectionHeader.copyWith(fontSize: 18),
              ),
              const Spacer(),
              Text(
                surfaceOpts.style.label.toUpperCase(),
                style: AppTypography.mono(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: AppColors.accentLime,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),

          // Style Selector: Glass | Frost | Solid
          Row(
            children: MeloSurfaceStyle.values.map((style) {
              final isSelected = surfaceOpts.style == style;
              return Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: PressBounce(
                    onTap: () => surfaceCtrl.setStyle(style),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 180),
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: isSelected
                            ? AppColors.accentLime
                            : AppColors.surfacePill,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: isSelected
                              ? AppColors.accentLime
                              : AppColors.glassStroke,
                        ),
                      ),
                      child: Text(
                        style.label,
                        style: AppTypography.jakarta(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: isSelected
                              ? AppColors.textDark
                              : AppColors.textPrimary,
                        ),
                      ),
                    ),
                  ),
                ),
              );
            }).toList(),
          ),

          const SizedBox(height: 16),

          // Transparency Slider (0.0 .. 1.0)
          _buildGlassSliderRow(
            label: 'Transparency',
            valueText: '${(surfaceOpts.transparency * 100).round()}%',
            value: surfaceOpts.transparency,
            min: 0.0,
            max: 1.0,
            onChanged: surfaceCtrl.setTransparency,
          ),

          // Blur Radius Slider (0 .. 32 dp)
          _buildGlassSliderRow(
            label: 'Blur Radius',
            valueText: '${surfaceOpts.blur.toStringAsFixed(0)} dp',
            value: surfaceOpts.blur,
            min: 0.0,
            max: 32.0,
            onChanged: surfaceCtrl.setBlur,
          ),

          // Saturation Slider (0.0 .. 2.0)
          _buildGlassSliderRow(
            label: 'Saturation',
            valueText: '${surfaceOpts.saturation.toStringAsFixed(2)}x',
            value: surfaceOpts.saturation,
            min: 0.0,
            max: 2.0,
            onChanged: surfaceCtrl.setSaturation,
          ),

          const SizedBox(height: 10),
          Text(
            'GLASS TINT PALETTE',
            style: AppTypography.labelSmall.copyWith(letterSpacing: 0.9),
          ),
          const SizedBox(height: 10),

          // Glass Tint color circles (Song Artwork, Lime #C8E05B, Lavender #D5A8F8, Mint #8FE3BC, Ice Blue, Amethyst, Monochrome)
          SizedBox(
            height: 64,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              physics: const BouncingScrollPhysics(),
              itemCount: MeloGlassTint.values.length,
              separatorBuilder: (_, __) => const SizedBox(width: 12),
              itemBuilder: (context, index) {
                final tint = MeloGlassTint.values[index];
                final isSelected = surfaceOpts.tint == tint;
                final swatchColor = tint.resolveColor(palette: palette);

                return PressBounce(
                  onTap: () => surfaceCtrl.setTint(tint),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 180),
                        width: 38,
                        height: 38,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: swatchColor,
                          border: Border.all(
                            color: isSelected
                                ? AppColors.textPrimary
                                : Colors.white.withOpacity(0.2),
                            width: isSelected ? 2.5 : 1.0,
                          ),
                          boxShadow: isSelected
                              ? [
                                  BoxShadow(
                                    color: swatchColor.withOpacity(0.45),
                                    blurRadius: 12,
                                  ),
                                ]
                              : null,
                        ),
                        child: isSelected
                            ? Icon(
                                Icons.check_rounded,
                                size: 18,
                                color: tint == MeloGlassTint.black
                                    ? AppColors.textPrimary
                                    : AppColors.textDark,
                              )
                            : null,
                      ),
                      const SizedBox(height: 5),
                      Text(
                        tint.label.split(' ').first,
                        style: AppTypography.jakarta(
                          fontSize: 10.5,
                          fontWeight: isSelected
                              ? FontWeight.w700
                              : FontWeight.w500,
                          color: isSelected
                              ? AppColors.accentLime
                              : AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),

          const SizedBox(height: 10),
          // AMOLED Pure Black Mode Toggle
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'AMOLED Pure Black Canvas (#000000)',
                      style: AppTypography.jakarta(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      'Replaces #0D0C14 obsidian with zero-power OLED black',
                      style: AppTypography.bodySmall.copyWith(fontSize: 11.5),
                    ),
                  ],
                ),
              ),
              Switch.adaptive(
                value: surfaceOpts.pureBlackMode,
                activeColor: AppColors.accentLime,
                onChanged: surfaceCtrl.togglePureBlackMode,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildGlassSliderRow({
    required String label,
    required String valueText,
    required double value,
    required double min,
    required double max,
    required ValueChanged<double> onChanged,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              label,
              style: AppTypography.jakarta(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary,
              ),
            ),
            Text(
              valueText,
              style: AppTypography.mono(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: AppColors.accentLime,
              ),
            ),
          ],
        ),
        Slider(
          value: value.clamp(min, max),
          min: min,
          max: max,
          onChanged: onChanged,
        ),
      ],
    );
  }

  Widget _buildAudioQualityAndAddonsCard({
    required BuildContext context,
    required WidgetRef ref,
    required PlayerUiState playerState,
    required MeloPlayerController playerCtrl,
    required AddonResolver addonResolver,
  }) {
    return MeloGlassContainer(
      borderRadius: 28,
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.high_quality_rounded,
                color: AppColors.accentMint,
                size: 20,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Audio Quality & Lossless Add-ons',
                  style: AppTypography.sectionHeader.copyWith(fontSize: 17.5),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 3,
                ),
                decoration: BoxDecoration(
                  color: AppColors.accentMint.withOpacity(0.16),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  playerState.activeStreamQuality.shortBadge,
                  style: AppTypography.qualityBadge,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),

          // Wi-Fi Quality Picker
          Text(
            'WI-FI STREAMING QUALITY',
            style: AppTypography.labelSmall.copyWith(letterSpacing: 0.8),
          ),
          const SizedBox(height: 8),
          _buildQualityTierSelector(
            selectedTier: playerState.wifiQuality,
            onSelect: playerCtrl.setWifiQuality,
          ),

          const SizedBox(height: 14),

          // Mobile Data Quality Picker
          Text(
            'MOBILE DATA STREAMING QUALITY',
            style: AppTypography.labelSmall.copyWith(letterSpacing: 0.8),
          ),
          const SizedBox(height: 8),
          _buildQualityTierSelector(
            selectedTier: playerState.mobileQuality,
            onSelect: playerCtrl.setMobileQuality,
          ),

          const SizedBox(height: 14),
          const Divider(color: AppColors.glassStroke, height: 1),
          const SizedBox(height: 12),

          // Direct Source Stream Toggle (AddonResolver)
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Direct Source Stream (AddonResolver)',
                      style: AppTypography.jakarta(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      'Upgrades tracks to 24-bit FLAC / 320kbps AAC with instant YouTube Music fallback',
                      style: AppTypography.bodySmall.copyWith(fontSize: 11.5),
                    ),
                  ],
                ),
              ),
              Switch.adaptive(
                value: playerState.directSourceStreamEnabled,
                activeColor: AppColors.accentMint,
                onChanged: (val) {
                  playerCtrl.setDirectSourceStreamEnabled(val);
                  addonResolver.setDirectSourceStream(val);
                },
              ),
            ],
          ),

          const SizedBox(height: 10),

          // YouTube Data API v3 Key row
          PressBounce(
            onTap: () => _showYouTubeApiKeyDialog(context, ref),
            child: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 11,
              ),
              decoration: BoxDecoration(
                color: AppColors.obsidian.withOpacity(0.55),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.glassStroke),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.vpn_key_rounded,
                    size: 18,
                    color: ref
                            .read(youtubeMusicServiceProvider)
                            .dataApiV3Key
                            .isNotEmpty
                        ? AppColors.accentLime
                        : AppColors.textSecondary,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'YouTube Data API v3',
                      style: AppTypography.jakarta(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Text(
                    ref
                            .read(youtubeMusicServiceProvider)
                            .dataApiV3Key
                            .isNotEmpty
                        ? 'Configured'
                        : 'Set Key',
                    style: AppTypography.mono(
                      fontSize: 11.5,
                      color: ref
                              .read(youtubeMusicServiceProvider)
                              .dataApiV3Key
                              .isNotEmpty
                          ? AppColors.accentLime
                          : AppColors.textSecondary,
                    ),
                  ),
                  const SizedBox(width: 4),
                  const Icon(
                    Icons.chevron_right_rounded,
                    size: 18,
                    color: AppColors.textSecondary,
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 10),
          ...addonResolver.addons.map((addon) {
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: AppColors.obsidian.withOpacity(0.55),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppColors.glassStroke),
                ),
                child: Row(
                  children: [
                    Icon(
                      addon.enabled
                          ? Icons.verified_rounded
                          : Icons.circle_outlined,
                      size: 16,
                      color: addon.enabled
                          ? AppColors.accentMint
                          : AppColors.textMuted,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            addon.name,
                            style: AppTypography.jakarta(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Text(
                            '${addon.url} • ${addon.pickedQuality ?? "HI-RES"}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTypography.mono(
                              fontSize: 10,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Switch.adaptive(
                      value: addon.enabled,
                      activeColor: AppColors.accentLime,
                      onChanged: (enabled) =>
                          addonResolver.setAddonEnabled(addon.id, enabled),
                    ),
                  ],
                ),
              ),
            );
          }),

          const SizedBox(height: 4),
          PressBounce(
            onTap: () => _showAddCustomAddonDialog(context, ref),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 10),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: AppColors.surfacePill,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.glassStroke),
              ),
              child: Text(
                '+ Add Custom Add-on Resolver URL',
                style: AppTypography.jakarta(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: AppColors.accentMint,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildQualityTierSelector({
    required AudioQualityTier selectedTier,
    required ValueChanged<AudioQualityTier> onSelect,
  }) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: AudioQualityTier.values.map((tier) {
        final isSelected = selectedTier == tier;
        return PressBounce(
          onTap: () => onSelect(tier),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: isSelected
                  ? (tier.isLossless
                        ? AppColors.accentMint
                        : AppColors.accentLime)
                  : AppColors.surfacePill,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                color: isSelected
                    ? Colors.transparent
                    : AppColors.glassStroke,
              ),
            ),
            child: Text(
              tier.label,
              style: AppTypography.jakarta(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: isSelected
                    ? AppColors.textDark
                    : AppColors.textPrimary,
              ),
            ),
          ),
        );
      }).toList(),
    );
  }

  Widget _buildDiscordRichPresenceCard({
    required BuildContext context,
    required WidgetRef ref,
    required DiscordRpcState discordState,
    required DiscordRpcNotifier discordCtrl,
  }) {
    return MeloGlassContainer(
      borderRadius: 28,
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: const Color(0xFF5865F2).withOpacity(0.22),
                ),
                child: const Icon(
                  Icons.discord_rounded,
                  color: Color(0xFF8EA1E1),
                  size: 19,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Discord Rich Presence (KizzyRPC)',
                      style: AppTypography.sectionHeader.copyWith(fontSize: 17),
                    ),
                    Text(
                      discordState.isConnected
                          ? 'Connected as @${discordState.username}'
                          : 'Disconnected from gateway',
                      style: AppTypography.mono(
                        fontSize: 10.5,
                        color: discordState.isConnected
                            ? AppColors.accentLime
                            : AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              Switch.adaptive(
                value: discordState.isConnected,
                activeColor: AppColors.accentLime,
                onChanged: discordCtrl.toggleConnection,
              ),
            ],
          ),
          const SizedBox(height: 14),

          // Live Discord Rich Presence Preview Card
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFF11121A),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: const Color(0xFF5865F2).withOpacity(0.35),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      'LISTENING NOW',
                      style: AppTypography.mono(
                        fontSize: 9.5,
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFF99AAB5),
                        letterSpacing: 0.7,
                      ),
                    ),
                    const Spacer(),
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: discordState.isConnected
                            ? AppColors.accentMint
                            : AppColors.textMuted,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: CachedNetworkImage(
                        imageUrl:
                            discordState.activeTrackCoverUrl ??
                            'https://images.unsplash.com/photo-1534528741775-53994a69daeb?w=300&q=80',
                        width: 54,
                        height: 54,
                        fit: BoxFit.cover,
                        errorWidget: (_, __, ___) => Container(
                          width: 54,
                          height: 54,
                          color: AppColors.surfacePill,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            discordState.activeTrackTitle ?? 'Starlit Reverie',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTypography.jakarta(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            'by ${discordState.activeTrackArtist ?? "Budiarti x Lil magrib"}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTypography.bodySmall,
                          ),
                          const SizedBox(height: 2),
                          Text(
                            discordState.currentActivitySummary,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTypography.mono(
                              fontSize: 10,
                              color: AppColors.accentMint,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                if (discordState.showJamButton) ...[
                  const SizedBox(height: 12),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: const Color(0xFF2B2D31),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      'Join Jamming Party (${discordState.activeJamRoomCode ?? "JAM-842"})',
                      style: AppTypography.jakarta(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),

          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: PressBounce(
                  onTap: discordCtrl.toggleShowJamButton,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.surfacePill,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: discordState.showJamButton
                            ? AppColors.accentLime.withOpacity(0.5)
                            : AppColors.glassStroke,
                      ),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          discordState.showJamButton
                              ? Icons.check_circle_rounded
                              : Icons.radio_button_unchecked_rounded,
                          size: 16,
                          color: discordState.showJamButton
                              ? AppColors.accentLime
                              : AppColors.textSecondary,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          'Show Jam Button',
                          style: AppTypography.jakarta(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: PressBounce(
                  onTap: () =>
                      _showDiscordTokenDialog(context, ref, discordState),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: AppColors.accentPeriwinkle.withOpacity(0.16),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: AppColors.accentPeriwinkle.withOpacity(0.45),
                      ),
                    ),
                    child: Text(
                      'Account / Token',
                      style: AppTypography.jakarta(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: AppColors.accentPeriwinkle,
                      ),
                    ),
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
