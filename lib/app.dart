import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/theme/app_typography.dart';
import 'core/theme/artwork_palette.dart';
import 'core/widgets/floating_glass_dock.dart';
import 'data/jam/jam_sync_service.dart';
import 'data/playback/melo_audio_handler.dart';
import 'data/youtube/youtube_music_service.dart';
import 'features/auth/auth_gate.dart';
import 'features/home/home_screen.dart';
import 'features/jam/emoji_reaction_overlay.dart';
import 'features/jam/jam_party_screen.dart';
import 'features/library/my_music_screen.dart';
import 'features/library/unified_search_screen.dart';
import 'features/player/capsule_mini_player.dart';
import 'features/profile/profile_screen.dart';

class MeloMusicApp extends ConsumerWidget {
  const MeloMusicApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return MaterialApp(
      title: 'QT Player',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.darkTheme.copyWith(
        scaffoldBackgroundColor: const Color(0xFF09090C),
      ),
      home: const AuthGate(
        authenticatedChild: MainShellScreen(),
      ),
    );
  }
}

class MainShellScreen extends ConsumerStatefulWidget {
  const MainShellScreen({super.key});

  @override
  ConsumerState<MainShellScreen> createState() => _MainShellScreenState();
}

class _MainShellScreenState extends ConsumerState<MainShellScreen> {
  int _currentTabIndex = 0;
  String _libraryInitialFilter = 'Playlists';
  int _libraryFilterSeq = 0;

  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      if (!mounted) return;
      ref.read(youtubeWorldTrendingProvider);
      ref.read(youtubeTrendingProvider);
      ref.read(youtubeChannelsProvider);
      ref.read(youtubePlaylistsProvider);
    });
  }

  void _selectTab(int index, {String? libraryFilter}) {
    if (_currentTabIndex == index && libraryFilter == null) return;
    setState(() {
      if (libraryFilter != null) {
        _libraryInitialFilter = libraryFilter;
        _libraryFilterSeq++;
      }
      _currentTabIndex = index;
    });
  }

  @override
  Widget build(BuildContext context) {
    final showMiniPlayer = ref.watch(
      meloPlayerProvider.select(
        (s) => s.currentTrack != null && (s.isPlaying || s.hasPlaybackStarted),
      ),
    );
    final isJamConnected = ref.watch(
      jamSessionProvider.select((s) => s.isActive),
    );
    final accentColor = ref.watch(
      artworkPaletteProvider.select((p) => p.accentColor),
    );

    // Hide mini-player and bottom dock smoothly whenever the soft keyboard opens
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final isKeyboardVisible = bottomInset > 48;

    return Scaffold(
      backgroundColor: const Color(0xFF08080A),
      resizeToAvoidBottomInset: false,
      body: Stack(
        fit: StackFit.expand,
        children: [
          // Preserve tab scroll positions, text inputs, and loaded data with IndexedStack
          IndexedStack(
            index: _currentTabIndex,
            children: [
              RepaintBoundary(
                child: HomeScreen(
                  onOpenSearch: () => _selectTab(3),
                  onOpenLikedSongs: () => _selectTab(1, libraryFilter: 'Liked'),
                  onSeeAllPlaylists: () =>
                      _selectTab(1, libraryFilter: 'Channels'),
                  onOpenJamParty: () => _selectTab(2),
                  onOpenProfile: () => _selectTab(4),
                ),
              ),
              RepaintBoundary(
                child: MyMusicScreen(
                  initialFilter: _libraryInitialFilter,
                  filterRequestSeq: _libraryFilterSeq,
                  onBackTap: () => _selectTab(0),
                ),
              ),
              const RepaintBoundary(
                child: JamPartyScreen(),
              ),
              const RepaintBoundary(
                child: UnifiedSearchScreen(),
              ),
              RepaintBoundary(
                child: ProfileScreen(
                  onOpenLibrary: () =>
                      _selectTab(1, libraryFilter: 'Playlists'),
                  onOpenJam: () => _selectTab(2),
                ),
              ),
            ],
          ),
          const EmojiReactionOverlay(),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: IgnorePointer(
              ignoring: isKeyboardVisible,
              child: AnimatedSlide(
                offset: isKeyboardVisible
                    ? const Offset(0, 1.15)
                    : Offset.zero,
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                child: AnimatedOpacity(
                  opacity: isKeyboardVisible ? 0.0 : 1.0,
                  duration: const Duration(milliseconds: 170),
                  curve: Curves.easeOut,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      AnimatedSize(
                        duration: const Duration(milliseconds: 200),
                        curve: Curves.easeOutCubic,
                        child: showMiniPlayer
                            ? const Padding(
                                padding: EdgeInsets.only(bottom: 6),
                                child: CapsuleMiniPlayer(),
                              )
                            : const SizedBox.shrink(),
                      ),
                      FloatingGlassDock(
                        currentIndex: _currentTabIndex,
                        onTabSelected: _selectTab,
                        hasActiveJam: isJamConnected,
                        glowColor: accentColor,
                      ),
                    ],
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
