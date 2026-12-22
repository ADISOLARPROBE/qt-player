import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../core/utils/platform_bridge.dart';
import '../../core/widgets/avatar_image.dart';
import '../../core/widgets/press_bounce.dart';
import '../../data/auth/auth_provider.dart';
import '../../data/models/music_track.dart';
import '../../data/models/playlist_model.dart';
import '../../data/playback/local_library_service.dart';
import '../../data/playback/qt_audio_handler.dart';
import '../../data/youtube/youtube_music_service.dart';
import '../library/connected_services_sheet.dart';
import '../library/playlist_detail_screen.dart';
import '../player/audio_lab_eq_sheet.dart';

/// Profile Screen featuring:
/// - Gallery avatar picker (`PlatformBridge.pickProfileImage`)
/// - 3 Metrics (`Playlists` | `Liked` | `Recent`)
/// - 2-Tab Underline Switcher (`Saved Songs` | `My Playlists`)
/// - Settings gear menu
/// - "Created by @solarprobe.raw" Instagram link (`https://www.instagram.com/solarprobe.raw`).
class ProfileScreen extends ConsumerStatefulWidget {
  final VoidCallback? onOpenLibrary;
  final VoidCallback? onOpenJam;

  const ProfileScreen({
    super.key,
    this.onOpenLibrary,
    this.onOpenJam,
  });

  @override
  ConsumerState<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends ConsumerState<ProfileScreen> {
  static const String _instaHandle = 'solarprobe.raw';
  static const String _instaUrl = 'https://www.instagram.com/solarprobe.raw';

  int _selectedSegment = 1; // 0 = Saved Songs (Liked/Recent), 1 = Playlists
  String _songFilter = 'All';

  Future<void> _pickAvatarFromGallery() async {
    HapticFeedback.selectionClick();
    final path = await PlatformBridge.pickProfileImage();
    if (!mounted || path == null || path.isEmpty) return;
    await ref
        .read(authControllerProvider.notifier)
        .updateUserProfile(avatarUrl: path);
  }

  Future<void> _openInstagramProfile(BuildContext context) async {
    HapticFeedback.selectionClick();
    final opened = await PlatformBridge.openUrl(_instaUrl);
    if (!opened && mounted) {
      await Clipboard.setData(const ClipboardData(text: _instaUrl));
      if (!mounted) return;
      ScaffoldMessenger.of(this.context).showSnackBar(
        SnackBar(
          backgroundColor: const Color(0xFF171820),
          content: Text(
            'Copied Instagram link: $_instaUrl',
            style: GoogleFonts.plusJakartaSans(color: Colors.white),
          ),
        ),
      );
    }
  }

  void _showEditProfileDialog(BuildContext context, LibraryState libState) {
    final nameCtrl = TextEditingController(text: libState.userDisplayName);
    final bioCtrl = TextEditingController(text: libState.userBio);

    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: const Color(0xFF14151C),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Edit Profile',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                ),
              ),
              const SizedBox(height: 14),
              Center(
                child: PressBounce(
                  onTap: () async {
                    await _pickAvatarFromGallery();
                    if (ctx.mounted) Navigator.of(ctx).pop();
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFF1E202B),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: Colors.white.withOpacity(0.14),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.photo_library_outlined,
                          size: 16,
                          color: Colors.white,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          'Pick Photo from Gallery',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: Colors.white,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: nameCtrl,
                style: GoogleFonts.plusJakartaSans(color: Colors.white),
                decoration: InputDecoration(
                  labelText: 'Name',
                  labelStyle: GoogleFonts.plusJakartaSans(
                    color: const Color(0xFF8A8A96),
                  ),
                  filled: true,
                  fillColor: const Color(0xFF1C1D27),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: bioCtrl,
                style: GoogleFonts.plusJakartaSans(color: Colors.white),
                decoration: InputDecoration(
                  labelText: 'Bio',
                  labelStyle: GoogleFonts.plusJakartaSans(
                    color: const Color(0xFF8A8A96),
                  ),
                  filled: true,
                  fillColor: const Color(0xFF1C1D27),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Align(
                alignment: Alignment.centerRight,
                child: PressBounce(
                  onTap: () {
                    ref.read(authControllerProvider.notifier).updateUserProfile(
                          name: nameCtrl.text,
                          bio: bioCtrl.text,
                        );
                    Navigator.of(ctx).pop();
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      'Save',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFF09090C),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showYouTubeApiKeyDialog(BuildContext context) {
    final ytm = ref.read(youtubeMusicServiceProvider);
    final keyCtrl = TextEditingController(text: ytm.dataApiV3Key);

    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: const Color(0xFF14151C),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'YouTube Data API Key',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: keyCtrl,
                style: GoogleFonts.jetBrainsMono(
                  fontSize: 13,
                  color: Colors.white,
                ),
                decoration: InputDecoration(
                  hintText: 'Optional API v3 key',
                  hintStyle: GoogleFonts.plusJakartaSans(
                    color: const Color(0xFF7D7D89),
                  ),
                  filled: true,
                  fillColor: const Color(0xFF1C1D27),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Align(
                alignment: Alignment.centerRight,
                child: PressBounce(
                  onTap: () {
                    ytm.setDataApiV3Key(keyCtrl.text);
                    ref.invalidate(youtubeTrendingProvider);
                    ref.invalidate(youtubeChannelsProvider);
                    Navigator.of(ctx).pop();
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      'Apply',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFF09090C),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showSettingsSheet(BuildContext context, LibraryState libState) {
    final playerState = ref.watch(qtPlayerProvider);
    final playerCtrl = ref.read(qtPlayerProvider.notifier);

    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
        decoration: BoxDecoration(
          color: const Color(0xFF13141B),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
          border: Border(
            top: BorderSide(color: Colors.white.withOpacity(0.10)),
          ),
        ),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 38,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.22),
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
              const SizedBox(height: 16),
              _SettingsSheetTile(
                icon: Icons.photo_library_outlined,
                title: 'Change Profile Picture',
                subtitle: 'Choose from device gallery',
                onTap: () {
                  Navigator.of(ctx).pop();
                  _pickAvatarFromGallery();
                },
              ),
              _SettingsSheetTile(
                icon: Icons.edit_outlined,
                title: 'Edit Profile',
                subtitle: libState.userDisplayName,
                onTap: () {
                  Navigator.of(ctx).pop();
                  _showEditProfileDialog(context, libState);
                },
              ),
              _SettingsSheetTile(
                icon: Icons.hub_rounded,
                title: 'Connected Music Services',
                subtitle: 'Link Spotify & YouTube Music playlists',
                onTap: () {
                  Navigator.of(ctx).pop();
                  ConnectedServicesSheet.show(context);
                },
              ),
              _SettingsSheetTile(
                icon: Icons.graphic_eq_rounded,
                title: 'Sound Setting & Equalizer',
                subtitle: 'Studio parametric EQ & knobs',
                onTap: () {
                  Navigator.of(ctx).pop();
                  AudioLabEqSheet.show(context);
                },
              ),
              _SettingsSheetTile(
                icon: Icons.high_quality_rounded,
                title: 'Streaming Quality',
                subtitle: playerState.wifiQuality.label,
                onTap: () {
                  const tiers = AudioQualityTier.values;
                  final nextIdx =
                      (tiers.indexOf(playerState.wifiQuality) + 1) %
                          tiers.length;
                  playerCtrl.setWifiQuality(tiers[nextIdx]);
                  Navigator.of(ctx).pop();
                },
              ),
              _SettingsSheetTile(
                icon: Icons.key_rounded,
                title: 'YouTube API Key',
                subtitle: 'Configure optional YouTube Data API v3',
                onTap: () {
                  Navigator.of(ctx).pop();
                  _showYouTubeApiKeyDialog(context);
                },
              ),
              _SettingsSheetTile(
                icon: Icons.logout_rounded,
                title: 'Logout',
                subtitle: ref.read(authControllerProvider).user?.email ??
                    'Sign out of your account',
                onTap: () {
                  Navigator.of(ctx).pop();
                  ref.read(authControllerProvider.notifier).logout();
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showCreatePlaylistDialog(BuildContext context) {
    final titleCtrl = TextEditingController();
    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: const Color(0xFF14151C),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'New Playlist',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: titleCtrl,
                autofocus: true,
                style: GoogleFonts.plusJakartaSans(color: Colors.white),
                decoration: InputDecoration(
                  hintText: 'Playlist name',
                  hintStyle: GoogleFonts.plusJakartaSans(
                    color: const Color(0xFF7D7D89),
                  ),
                  filled: true,
                  fillColor: const Color(0xFF1D1E28),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Align(
                alignment: Alignment.centerRight,
                child: PressBounce(
                  onTap: () {
                    ref
                        .read(libraryProvider.notifier)
                        .createPlaylist(titleCtrl.text, '');
                    Navigator.of(ctx).pop();
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      'Create',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFF09090C),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final libState = ref.watch(libraryProvider);
    final authState = ref.watch(authControllerProvider);
    final authUser = authState.user;
    final playerCtrl = ref.read(qtPlayerProvider.notifier);

    final displayName =
        (authUser != null && authUser.name.trim().isNotEmpty)
            ? authUser.name
            : libState.userDisplayName;
    final displayBio =
        (authUser != null && authUser.bio.trim().isNotEmpty)
            ? authUser.bio
            : libState.userBio;

    final fallbackCover = libState.recentlyPlayed.isNotEmpty
        ? libState.recentlyPlayed.first.coverUrl
        : '';
    final avatarPathOrUrl = libState.userAvatarUrl.isNotEmpty
        ? libState.userAvatarUrl
        : fallbackCover;

    final savedSongs = _songFilter == 'Liked'
        ? libState.likedTracks
        : (_songFilter == 'Recent'
            ? libState.recentlyPlayed
            : libState.allTracks);

    return Scaffold(
      backgroundColor: const Color(0xFF050507),
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            // 1. Top Header: Bold "Profile" + Gear Settings Icon
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 10),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Flexible(
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: Text(
                            'Profile',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 26,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.6,
                              color: Colors.white,
                            ),
                          ),
                        ),
                        Text(
                          '.',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 26,
                            fontWeight: FontWeight.w800,
                            color: const Color(0xFFFF2D3B),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      PressBounce(
                        onTap: () =>
                            ref.read(authControllerProvider.notifier).logout(),
                        child: Container(
                          key: const Key('profile_logout_button'),
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: const Color(0xFF15161D),
                            border: Border.all(
                              color: Colors.white.withOpacity(0.10),
                            ),
                          ),
                          child: const Icon(
                            Icons.logout_rounded,
                            color: Colors.white,
                            size: 18,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      PressBounce(
                        onTap: () => _showSettingsSheet(context, libState),
                        child: Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: const Color(0xFF15161D),
                            border: Border.all(
                              color: Colors.white.withOpacity(0.10),
                            ),
                          ),
                          child: const Icon(
                            Icons.settings_outlined,
                            color: Colors.white,
                            size: 20,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),

            // 2. Centered Circular Gallery Avatar + Bold Name + Subtitle
            Column(
              children: [
                PressBounce(
                  onTap: _pickAvatarFromGallery,
                  child: Stack(
                    alignment: Alignment.bottomRight,
                    children: [
                      Container(
                        width: 86,
                        height: 86,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: const Color(0xFF171820),
                          border: Border.all(
                            color: Colors.white.withOpacity(0.22),
                            width: 1.5,
                          ),
                        ),
                        child: ClipOval(
                          child: AvatarImage(
                            pathOrUrl: avatarPathOrUrl,
                            size: 86,
                            iconSize: 38,
                          ),
                        ),
                      ),
                      Container(
                        width: 26,
                        height: 26,
                        decoration: const BoxDecoration(
                          shape: BoxShape.circle,
                          color: Colors.white,
                        ),
                        child: const Icon(
                          Icons.photo_library_outlined,
                          size: 14,
                          color: Color(0xFF09090C),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                GestureDetector(
                  onTap: () => _showEditProfileDialog(context, libState),
                  child: Column(
                    children: [
                      Text(
                        displayName,
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 17.5,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                      if (authUser != null && authUser.email.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          authUser.email,
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 12,
                            color: const Color(0xFF9EA2B3),
                          ),
                        ),
                      ],
                      const SizedBox(height: 2),
                      Text(
                        displayBio,
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 12.5,
                          color: const Color(0xFF7D8090),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),

            const SizedBox(height: 14),

            // Created by @solarprobe.raw Instagram Link Badge
            PressBounce(
              onTap: () => _openInstagramProfile(context),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 13, vertical: 6),
                decoration: BoxDecoration(
                  color: const Color(0xFF14151C),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(
                    color: Colors.white.withOpacity(0.10),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.camera_alt_outlined,
                      size: 14,
                      color: Color(0xFFF472B6),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      'Created by @$_instaHandle',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: Colors.white.withOpacity(0.88),
                      ),
                    ),
                  ],
                ),
              ),
            ),

            const SizedBox(height: 16),

            // 3. 3-Column Centered Metrics (`Playlists` | `Liked` | `Recent`)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 28),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  _MetricItem(
                    value: '${libState.userPlaylists.length}',
                    label: 'Playlists',
                    onTap: () => setState(() => _selectedSegment = 1),
                  ),
                  _MetricItem(
                    value: '${libState.likedTracks.length}',
                    label: 'Liked',
                    onTap: () => setState(() {
                      _selectedSegment = 0;
                      _songFilter = 'Liked';
                    }),
                  ),
                  _MetricItem(
                    value: '${libState.recentlyPlayed.length}',
                    label: 'Recent',
                    onTap: () => setState(() {
                      _selectedSegment = 0;
                      _songFilter = 'Recent';
                    }),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 18),

            // 4. 2-Tab Underline Switcher (`Saved Songs` | `My Playlists`)
            Row(
              children: [
                Expanded(
                  child: _UnderlineTab(
                    icon: Icons.music_note_outlined,
                    label: 'Saved Songs',
                    isSelected: _selectedSegment == 0,
                    onTap: () => setState(() => _selectedSegment = 0),
                  ),
                ),
                Expanded(
                  child: _UnderlineTab(
                    icon: Icons.queue_music_rounded,
                    label: 'My Playlists',
                    isSelected: _selectedSegment == 1,
                    onTap: () => setState(() => _selectedSegment = 1),
                  ),
                ),
              ],
            ),

            // 5. Lower Section Header + Dark Cards List
            Expanded(
              child: Container(
                color: const Color(0xFF0A0B0F),
                child: Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 14, 20, 10),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Text(
                              _selectedSegment == 1 ? 'Playlists' : 'Songs',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                                color: Colors.white,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Flexible(
                            child: PressBounce(
                              onTap: () {
                                if (_selectedSegment == 1) {
                                  _showCreatePlaylistDialog(context);
                                } else {
                                  setState(() {
                                    _songFilter = _songFilter == 'All'
                                        ? 'Liked'
                                        : (_songFilter == 'Liked'
                                            ? 'Recent'
                                            : 'All');
                                  });
                                }
                              },
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 6,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF16171F),
                                  borderRadius: BorderRadius.circular(18),
                                  border: Border.all(
                                    color: Colors.white.withOpacity(0.10),
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Flexible(
                                      child: Text(
                                        _selectedSegment == 1
                                            ? '+ New Playlist'
                                            : _songFilter,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: GoogleFonts.plusJakartaSans(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w500,
                                          color: Colors.white.withOpacity(0.88),
                                        ),
                                      ),
                                    ),
                                    if (_selectedSegment == 0) ...[
                                      const SizedBox(width: 4),
                                      const Icon(
                                        Icons.keyboard_arrow_down_rounded,
                                        size: 15,
                                        color: Colors.white70,
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: _selectedSegment == 1
                          ? _buildPlaylistsList(
                              context,
                              libState.userPlaylists,
                            )
                          : _buildSongsList(
                              context,
                              savedSongs,
                              playerCtrl,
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

  Widget _buildPlaylistsList(
    BuildContext context,
    List<PlaylistModel> playlists,
  ) {
    if (playlists.isEmpty) {
      return ListView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 175),
        children: [
          PressBounce(
            onTap: () => _showCreatePlaylistDialog(context),
            child: Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: const Color(0xFF14151C),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: Colors.white.withOpacity(0.08)),
              ),
              child: Row(
                children: [
                  Container(
                    width: 46,
                    height: 46,
                    decoration: BoxDecoration(
                      color: const Color(0xFF1F202A),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(Icons.add_rounded, color: Colors.white),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Create your first playlist',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w600,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Save YouTube songs into custom playlists',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 12,
                            color: const Color(0xFF7D8090),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Icon(
                    Icons.chevron_right_rounded,
                    color: Colors.white54,
                  ),
                ],
              ),
            ),
          ),
        ],
      );
    }

    return ListView.separated(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 175),
      itemCount: playlists.length,
      separatorBuilder: (_, __) => const SizedBox(height: 12),
      itemBuilder: (context, index) {
        final pl = playlists[index];
        final hasSongs = pl.tracks.isNotEmpty;
        final badgeColor = hasSongs
            ? const Color(0xFF4ADE80)
            : const Color(0xFFF59E0B);

        return PressBounce(
          onTap: () {
            Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => PlaylistDetailScreen(playlistId: pl.id),
              ),
            );
          },
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFF14151C),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Colors.white.withOpacity(0.07)),
            ),
            child: Column(
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'PLAYLIST • ${pl.id.split('_').last}',
                      style: GoogleFonts.jetBrainsMono(
                        fontSize: 10.5,
                        color: const Color(0xFF8A8E9E),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: badgeColor,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        hasSongs ? '${pl.tracks.length} Songs' : 'Empty',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: const Color(0xFF09090C),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: pl.coverUrl.isNotEmpty
                          ? CachedNetworkImage(
                              imageUrl: pl.coverUrl,
                              width: 52,
                              height: 52,
                              fit: BoxFit.cover,
                              errorWidget: (_, __, ___) => _thumbBox(),
                            )
                          : _thumbBox(),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            pl.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                              color: Colors.white,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            hasSongs
                                ? '${pl.tracks.first.title} • Tap to edit'
                                : 'Tap to add songs',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 12,
                              color: const Color(0xFF8A8E9E),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Icon(
                      Icons.chevron_right_rounded,
                      color: Colors.white54,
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

  Widget _buildSongsList(
    BuildContext context,
    List<MusicTrack> songs,
    QtPlayerController playerCtrl,
  ) {
    if (songs.isEmpty) {
      return ListView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 175),
        children: [
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: const Color(0xFF14151C),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Colors.white.withOpacity(0.08)),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.favorite_border_rounded,
                  color: Colors.white70,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Like or play any YouTube song to see it here',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 13.5,
                      color: Colors.white70,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      );
    }

    return ListView.separated(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 175),
      itemCount: songs.length,
      separatorBuilder: (_, __) => const SizedBox(height: 12),
      itemBuilder: (context, index) {
        final track = songs[index];

        return PressBounce(
          onTap: () => playerCtrl.playTrack(track, newQueue: songs),
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFF14151C),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Colors.white.withOpacity(0.07)),
            ),
            child: Column(
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      track.qualityInfo.codec,
                      style: GoogleFonts.jetBrainsMono(
                        fontSize: 10.5,
                        color: const Color(0xFF8A8E9E),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFF38BDF8),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        'YouTube',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: const Color(0xFF09090C),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: track.coverUrl.isNotEmpty
                          ? CachedNetworkImage(
                              imageUrl: track.coverUrl,
                              width: 52,
                              height: 52,
                              fit: BoxFit.cover,
                              errorWidget: (_, __, ___) => _thumbBox(),
                            )
                          : _thumbBox(),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            track.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                              color: Colors.white,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            '${track.formattedDuration} • ${track.channelName}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 12,
                              color: const Color(0xFF8A8E9E),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Icon(
                      Icons.chevron_right_rounded,
                      color: Colors.white54,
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

  Widget _thumbBox() {
    return Container(
      width: 52,
      height: 52,
      color: const Color(0xFF1F202A),
      child: const Icon(
        Icons.music_note_rounded,
        color: Colors.white54,
      ),
    );
  }
}

class _MetricItem extends StatelessWidget {
  final String value;
  final String label;
  final VoidCallback onTap;

  const _MetricItem({
    required this.value,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Column(
        children: [
          Text(
            value,
            style: GoogleFonts.plusJakartaSans(
              fontSize: 20,
              fontWeight: FontWeight.w700,
              color: Colors.white,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            label,
            style: GoogleFonts.plusJakartaSans(
              fontSize: 11.5,
              color: const Color(0xFF7D8090),
            ),
          ),
        ],
      ),
    );
  }
}

class _UnderlineTab extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool isSelected;
  final VoidCallback onTap;

  const _UnderlineTab({
    required this.icon,
    required this.label,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 11),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  icon,
                  size: 17,
                  color: isSelected ? Colors.white : const Color(0xFF6E7180),
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 13.5,
                      fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                      color: isSelected ? Colors.white : const Color(0xFF6E7180),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Container(
            height: 2,
            color: isSelected ? Colors.white : Colors.white.withOpacity(0.08),
          ),
        ],
      ),
    );
  }
}

class _SettingsSheetTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  const _SettingsSheetTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return PressBounce(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: const Color(0xFF1C1D27),
                borderRadius: BorderRadius.circular(11),
              ),
              child: Icon(icon, color: Colors.white, size: 19),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w600,
                      color: Colors.white,
                    ),
                  ),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 12,
                      color: const Color(0xFF8A8E9E),
                    ),
                  ),
                ],
              ),
            ),
            const Icon(Icons.chevron_right_rounded, color: Colors.white54),
          ],
        ),
      ),
    );
  }
}
