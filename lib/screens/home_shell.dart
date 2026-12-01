import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../services/library_service.dart';
import '../services/player_service.dart';
import '../services/settings_service.dart';
import '../widgets/background.dart';
import '../widgets/player_bar.dart';
import 'collections.dart';
import 'folders.dart';
import 'library_screen.dart';
import 'now_playing.dart';
import 'settings_screen.dart';

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _tab = 0;

  @override
  void initState() {
    super.initState();
    // Android: ask for the music permission on start, then find every song on the phone.
    if (Platform.isAndroid) {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        final lib = context.read<LibraryService>();
        if (!lib.autoScan && lib.folders.isEmpty) return;
        if (await ensureMusicPermission(library: lib)) await lib.rescan();
      });
    }
  }

  static const _dest = [
    (Icons.library_music_outlined, Icons.library_music_rounded, 'Biblioteca'),
    (Icons.queue_music_outlined, Icons.queue_music_rounded, 'Listas'),
    (Icons.favorite_border, Icons.favorite_rounded, 'Favoritos'),
    (Icons.insights_outlined, Icons.insights_rounded, 'Estadísticas'),
    (Icons.tune_outlined, Icons.tune_rounded, 'Ajustes'),
  ];

  void _openNowPlaying() {
    Navigator.of(context).push(PageRouteBuilder(
      transitionDuration: const Duration(milliseconds: 380),
      pageBuilder: (_, _, _) => const Stack(children: [AppBackground(), NowPlayingScreen()]),
      transitionsBuilder: (_, a, _, child) => SlideTransition(
        position: Tween(begin: const Offset(0, 1), end: Offset.zero).animate(CurvedAnimation(parent: a, curve: Curves.easeOutCubic)),
        child: child,
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<SettingsService>();
    final p = context.read<PlayerService>();
    final wide = MediaQuery.sizeOf(context).width >= 760;

    final page = IndexedStack(
      index: _tab,
      children: const [LibraryScreen(), PlaylistsScreen(), FavoritesScreen(), StatsScreen(), SettingsScreen()],
    );

    final content = Column(
      children: [
        Expanded(child: page),
        Padding(padding: const EdgeInsets.fromLTRB(12, 4, 12, 12), child: PlayerBar(onOpenNowPlaying: _openNowPlaying)),
      ],
    );

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.mediaPlayPause): p.togglePlay,
        const SingleActivator(LogicalKeyboardKey.mediaTrackNext): p.next,
        const SingleActivator(LogicalKeyboardKey.mediaTrackPrevious): p.previous,
        const SingleActivator(LogicalKeyboardKey.space, control: true): p.togglePlay,
        const SingleActivator(LogicalKeyboardKey.arrowRight, control: true): p.next,
        const SingleActivator(LogicalKeyboardKey.arrowLeft, control: true): p.previous,
        const SingleActivator(LogicalKeyboardKey.arrowUp, control: true): () => p.setVolume(p.volume + 0.05),
        const SingleActivator(LogicalKeyboardKey.arrowDown, control: true): () => p.setVolume(p.volume - 0.05),
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          backgroundColor: Colors.transparent,
          body: Stack(
            children: [
              const AppBackground(),
              SafeArea(
                child: wide
                    ? Row(children: [
                        NavigationRail(
                          backgroundColor: Colors.transparent,
                          selectedIndex: _tab,
                          onDestinationSelected: (i) => setState(() => _tab = i),
                          labelType: NavigationRailLabelType.all,
                          indicatorColor: s.primary.withValues(alpha: 0.2),
                          leading: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 16),
                            child: ShaderMask(
                              shaderCallback: (r) => LinearGradient(colors: [s.primary, s.secondary]).createShader(r),
                              child: const Icon(Icons.graphic_eq_rounded, size: 38, color: Colors.white),
                            ),
                          ),
                          destinations: [
                            for (final d in _dest)
                              NavigationRailDestination(icon: Icon(d.$1), selectedIcon: Icon(d.$2, color: s.primary), label: Text(d.$3)),
                          ],
                        ),
                        Expanded(child: content),
                      ])
                    : content,
              ),
            ],
          ),
          bottomNavigationBar: wide
              ? null
              : NavigationBar(
                  backgroundColor: s.preset.base.withValues(alpha: 0.85),
                  selectedIndex: _tab,
                  onDestinationSelected: (i) => setState(() => _tab = i),
                  indicatorColor: s.primary.withValues(alpha: 0.25),
                  destinations: [
                    for (final d in _dest) NavigationDestination(icon: Icon(d.$1), selectedIcon: Icon(d.$2), label: d.$3),
                  ],
                ),
        ),
      ),
    );
  }
}
