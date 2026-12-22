import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../core/widgets/press_bounce.dart';
import '../../data/services/connected_services.dart';

/// Matte-black modal sheet to link Spotify & YouTube Music profiles or playlists
/// so QT Player can pull in the user's playlists and personalized recommendations
/// without requiring any API keys.
class ConnectedServicesSheet extends ConsumerStatefulWidget {
  const ConnectedServicesSheet({super.key});

  static Future<void> show(BuildContext context) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const ConnectedServicesSheet(),
    );
  }

  @override
  ConsumerState<ConnectedServicesSheet> createState() =>
      _ConnectedServicesSheetState();
}

class _ConnectedServicesSheetState
    extends ConsumerState<ConnectedServicesSheet> {
  final TextEditingController _spotifyCtrl = TextEditingController();
  final TextEditingController _youtubeCtrl = TextEditingController();
  String? _statusMessage;
  bool _statusIsError = false;

  @override
  void initState() {
    super.initState();
    final s = ref.read(connectedServicesProvider);
    _spotifyCtrl.text = s.spotifyHandle;
    _youtubeCtrl.text = s.youtubeHandle;
  }

  @override
  void dispose() {
    _spotifyCtrl.dispose();
    _youtubeCtrl.dispose();
    super.dispose();
  }

  Future<void> _pasteInto(TextEditingController ctrl) async {
    HapticFeedback.selectionClick();
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim() ?? '';
    if (text.isNotEmpty && mounted) {
      setState(() => ctrl.text = text);
    }
  }

  Future<void> _connectSpotify() async {
    FocusScope.of(context).unfocus();
    setState(() {
      _statusMessage = 'Connecting Spotify & matching tracks...';
      _statusIsError = false;
    });
    try {
      final msg = await ref
          .read(connectedServicesProvider.notifier)
          .connectSpotify(_spotifyCtrl.text);
      if (!mounted) return;
      setState(() {
        _statusMessage = msg;
        _statusIsError = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _statusMessage = e.toString().replaceFirst('Exception: ', '');
        _statusIsError = true;
      });
    }
  }

  Future<void> _connectYouTube() async {
    FocusScope.of(context).unfocus();
    setState(() {
      _statusMessage = 'Connecting YouTube Music & syncing songs...';
      _statusIsError = false;
    });
    try {
      final msg = await ref
          .read(connectedServicesProvider.notifier)
          .connectYouTubeMusic(_youtubeCtrl.text);
      if (!mounted) return;
      setState(() {
        _statusMessage = msg;
        _statusIsError = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _statusMessage = e.toString().replaceFirst('Exception: ', '');
        _statusIsError = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(connectedServicesProvider);
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: Container(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.88,
        ),
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 26),
        decoration: BoxDecoration(
          color: const Color(0xFF0E0E12),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
          border: Border(
            top: BorderSide(color: Colors.white.withValues(alpha: 0.10)),
          ),
        ),
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.22),
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                Text(
                  'Connect Music Services',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                    letterSpacing: -0.3,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Bring your playlists & recommendations from Spotify and YouTube Music — no API keys needed.',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 12.5,
                    color: const Color(0xFF8A8E9E),
                  ),
                ),
                const SizedBox(height: 18),
                _ServiceCard(
                  title: 'Spotify',
                  accentColor: const Color(0xFF1DB954),
                  icon: Icons.graphic_eq_rounded,
                  connected: s.spotifyConnected,
                  connectedLabel: s.spotifyDisplayLabel.isNotEmpty
                      ? '${s.spotifyDisplayLabel} • ${s.spotifyPlaylistsSynced} synced'
                      : 'Connected',
                  hintText: 'Profile URL, @user ID, or playlist link',
                  controller: _spotifyCtrl,
                  isLoading: s.spotifySyncing,
                  onPaste: () => _pasteInto(_spotifyCtrl),
                  onConnect: _connectSpotify,
                  onDisconnect: () {
                    ref
                        .read(connectedServicesProvider.notifier)
                        .disconnectSpotify();
                    _spotifyCtrl.clear();
                  },
                ),
                const SizedBox(height: 14),
                _ServiceCard(
                  title: 'YouTube Music',
                  accentColor: const Color(0xFFFF2D3B),
                  icon: Icons.play_circle_fill_rounded,
                  connected: s.youtubeConnected,
                  connectedLabel: s.youtubeDisplayLabel.isNotEmpty
                      ? '${s.youtubeDisplayLabel} • ${s.youtubePlaylistsSynced} synced'
                      : 'Connected',
                  hintText: '@handle, channel URL, or playlist link',
                  controller: _youtubeCtrl,
                  isLoading: s.youtubeSyncing,
                  onPaste: () => _pasteInto(_youtubeCtrl),
                  onConnect: _connectYouTube,
                  onDisconnect: () {
                    ref
                        .read(connectedServicesProvider.notifier)
                        .disconnectYouTubeMusic();
                    _youtubeCtrl.clear();
                  },
                ),
                if (_statusMessage != null && _statusMessage!.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 11,
                    ),
                    decoration: BoxDecoration(
                      color: _statusIsError
                          ? const Color(0xFFFF2D3B).withValues(alpha: 0.14)
                          : Colors.white.withValues(alpha: 0.06),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: _statusIsError
                            ? const Color(0xFFFF2D3B).withValues(alpha: 0.45)
                            : Colors.white.withValues(alpha: 0.10),
                      ),
                    ),
                    child: Text(
                      _statusMessage!,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 12.2,
                        fontWeight: FontWeight.w500,
                        color: _statusIsError
                            ? const Color(0xFFFF8A93)
                            : Colors.white.withValues(alpha: 0.88),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ServiceCard extends StatelessWidget {
  const _ServiceCard({
    required this.title,
    required this.accentColor,
    required this.icon,
    required this.connected,
    required this.connectedLabel,
    required this.hintText,
    required this.controller,
    required this.isLoading,
    required this.onPaste,
    required this.onConnect,
    required this.onDisconnect,
  });

  final String title;
  final Color accentColor;
  final IconData icon;
  final bool connected;
  final String connectedLabel;
  final String hintText;
  final TextEditingController controller;
  final bool isLoading;
  final VoidCallback onPaste;
  final VoidCallback onConnect;
  final VoidCallback onDisconnect;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF141418),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: connected
              ? accentColor.withValues(alpha: 0.48)
              : Colors.white.withValues(alpha: 0.08),
        ),
      ),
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
                  color: accentColor.withValues(alpha: 0.16),
                ),
                child: Icon(icon, color: accentColor, size: 19),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                    if (connected)
                      Text(
                        connectedLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 11.2,
                          color: accentColor,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                  ],
                ),
              ),
              if (connected)
                GestureDetector(
                  onTap: onDisconnect,
                  child: Text(
                    'Unlink',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF8A8E9E),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            height: 42,
            padding: const EdgeInsets.only(left: 12, right: 6),
            decoration: BoxDecoration(
              color: const Color(0xFF0C0C10),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.08),
              ),
            ),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: controller,
                    enabled: !isLoading,
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 12.8,
                      color: Colors.white,
                    ),
                    cursorColor: accentColor,
                    decoration: InputDecoration(
                      hintText: hintText,
                      hintStyle: GoogleFonts.plusJakartaSans(
                        fontSize: 12.2,
                        color: const Color(0xFF6B6F7E),
                      ),
                      border: InputBorder.none,
                      isDense: true,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: isLoading ? null : onPaste,
                  style: TextButton.styleFrom(
                    minimumSize: const Size(0, 30),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    foregroundColor: Colors.white70,
                  ),
                  child: Text(
                    'Paste',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: PressBounce(
              onTap: isLoading ? () {} : onConnect,
              child: Container(
                height: 38,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: accentColor,
                  borderRadius: BorderRadius.circular(11),
                ),
                child: isLoading
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.black,
                        ),
                      )
                    : Text(
                        connected ? 'Sync Again' : 'Connect & Sync',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 12.8,
                          fontWeight: FontWeight.w700,
                          color: title == 'Spotify'
                              ? const Color(0xFF08080A)
                              : Colors.white,
                        ),
                      ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
