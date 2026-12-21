import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/models/app_settings.dart';
import '../core/providers/core_providers.dart';
import '../features/discover/discover_screen.dart';
import '../features/home/home_screen.dart';
import '../features/library/library_screen.dart';
import '../features/player/mini_player.dart';
import '../features/player/now_playing_screen.dart';
import '../features/search/search_screen.dart';
import '../widgets/catalog_setup_dialog.dart';

class AppShell extends ConsumerStatefulWidget {
  const AppShell({super.key});

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell> {
  int _selectedIndex = 0;
  bool _onboardingPromptShown = false;
  bool _browserFullscreen = false;
  StreamSubscription<String>? _shareSub;

  @override
  void initState() {
    super.initState();
    final shareService = ref.read(shareIntentServiceProvider);
    shareService.ensureListening();
    _shareSub = shareService.sharedUrls.listen(_handleSharedUrl);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      ref.read(audioPermissionProvider.notifier).checkPermission();
      _maybeShowOnboarding(ref.read(settingsProvider));
      final initialUrl = await shareService.getInitialSharedUrl();
      if (initialUrl != null && mounted) {
        _handleSharedUrl(initialUrl);
      }
    });
  }

  @override
  void dispose() {
    _shareSub?.cancel();
    super.dispose();
  }

  void _handleSharedUrl(String url) {
    if (!mounted) return;
    ref.read(pendingSharedUrlProvider.notifier).setUrl(url);
    _openTab(2);
  }

  void _maybeShowOnboarding(AppSettings settings) {
    if (_onboardingPromptShown || !mounted) return;
    if (settings.isHydrated && !settings.catalogOnboardingDone) {
      _onboardingPromptShown = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          showCatalogSetupDialog(context, ref, isFirstLaunch: true);
        }
      });
    }
  }

  void _openTab(int index) {
    setState(() {
      _selectedIndex = index;
      if (index != 2 || _browserFullscreen) {
        _browserFullscreen = false;
      }
    });
  }

  void _setBrowserFullscreen(bool hidden) {
    final next = hidden && _selectedIndex == 2;
    if (next != _browserFullscreen) {
      setState(() => _browserFullscreen = next);
    }
  }

  void _openNowPlaying() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: false,
      showDragHandle: false,
      backgroundColor: Colors.transparent,
      builder: (_) => const NowPlayingScreen(),
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<AppSettings>(settingsProvider, (_, next) {
      _maybeShowOnboarding(next);
    });

    final pages = [
      HomeScreen(onSwitchTab: _openTab),
      SearchScreen(onOpenDiscover: () => _openTab(2)),
      DiscoverScreen(
        isFullscreen: _browserFullscreen,
        onFullscreenChanged: _setBrowserFullscreen,
      ),
      const LibraryScreen(),
    ];

    return Scaffold(
      extendBody: true,
      body: IndexedStack(
        index: _selectedIndex,
        children: pages,
      ),
      bottomNavigationBar: ClipRect(
        child: AnimatedAlign(
          alignment: Alignment.bottomCenter,
          heightFactor: _browserFullscreen ? 0.0 : 1.0,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          child: Container(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: [0.0, 0.35, 1.0],
                colors: [
                  Color(0x00000000),
                  Color(0xCC000000),
                  Color(0xF5000000),
                ],
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                MiniPlayer(onTap: _openNowPlaying),
                BottomNavigationBar(
                  currentIndex: _selectedIndex,
                  onTap: _openTab,
                  type: BottomNavigationBarType.fixed,
                  backgroundColor: Colors.transparent,
                  elevation: 0,
                  selectedItemColor: Colors.white,
                  unselectedItemColor: Colors.white60,
                  selectedFontSize: 11,
                  unselectedFontSize: 11,
                  selectedLabelStyle:
                      const TextStyle(fontWeight: FontWeight.w600),
                  items: const [
                    BottomNavigationBarItem(
                      icon: Icon(Icons.home_outlined),
                      activeIcon: Icon(Icons.home_rounded),
                      label: 'Home',
                    ),
                    BottomNavigationBarItem(
                      icon: Icon(Icons.search_rounded),
                      activeIcon: Icon(Icons.search_rounded),
                      label: 'Search',
                    ),
                    BottomNavigationBarItem(
                      icon: Icon(Icons.download_for_offline_outlined),
                      activeIcon: Icon(Icons.download_for_offline_rounded),
                      label: 'Discover',
                    ),
                    BottomNavigationBarItem(
                      icon: Icon(Icons.library_music_outlined),
                      activeIcon: Icon(Icons.library_music_rounded),
                      label: 'Your Library',
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
