import 'dart:io';

import 'package:flutter/foundation.dart' show LicenseEntryWithLineBreaks, LicenseRegistry;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'screens/home_shell.dart';
import 'services/alarm_service.dart';
import 'services/audio_fx_service.dart';
import 'services/beat_analyzer.dart';
import 'services/device_media.dart';
import 'services/json_store.dart';
import 'services/library_service.dart';
import 'services/media_session.dart';
import 'services/player_service.dart';
import 'services/premium_service.dart';
import 'services/settings_service.dart';
import 'widgets/garden_overlay.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await PlayerService.initEngine();

  final store = await JsonStore.open();
  final premium = PremiumService(store);
  await premium.load();
  final settings = SettingsService(store)..premium = premium.isPremium;
  final library = LibraryService(store);
  await Future.wait([settings.load(), library.load()]);
  final player = PlayerService(library)..analyzer = BeatAnalyzer(store);
  final audioFx = AudioFxService(store, player);
  await audioFx.load();
  if (!premium.isPremium) audioFx.applyFreeLimits();
  player
    ..canDjMix = (() => premium.canDjMix)
    ..onDjMix = premium.recordDjMix;
  var wasPremium = premium.isPremium;
  premium.addListener(() {
    if (premium.isPremium != wasPremium) {
      wasPremium = premium.isPremium;
      settings.onPremiumChanged(wasPremium);
      if (!wasPremium) audioFx.applyFreeLimits(); // e.g. the 2-day trial ended
    }
  });
  _registerLicenses();
  // Neon colors follow the cover of each song.
  player.addListener(() => settings.setCoverSource(player.current?.coverPath));
  await MediaSession.init(player, colors: () => (settings.primary, settings.secondary));
  _syncHomeWidget(player);
  final alarm = AlarmService(store, player)..navigator = _navigator;
  // Come back to the same song, second and queue as last time (paused).
  await player.restoreSession();
  AppLifecycleListener(
    onHide: () {
      player.setVisible(false);
      player.saveNow();
    },
    onShow: () => player.setVisible(true),
    onPause: player.saveNow,
    onDetach: player.saveNow,
  );

  runApp(MultiProvider(
    providers: [
      ChangeNotifierProvider.value(value: settings),
      ChangeNotifierProvider.value(value: library),
      ChangeNotifierProvider.value(value: player),
      ChangeNotifierProvider.value(value: audioFx),
      ChangeNotifierProvider.value(value: premium),
      ChangeNotifierProvider.value(value: alarm),
    ],
    child: const NeonPlayerApp(),
  ));
  // After the first frame, so the "good morning" dialog has somewhere to show.
  WidgetsBinding.instance.addPostFrameCallback((_) => alarm.load());

  // Pick up new or removed songs in the background. On Android the first
  // scan waits for the storage permission (see HomeShell).
  if (!Platform.isAndroid && (library.folders.isNotEmpty || library.autoScan)) library.rescan();
}

final _navigator = GlobalKey<NavigatorState>();

/// Keeps the home-screen widget showing the current song and play/pause.
void _syncHomeWidget(PlayerService player) {
  String? last;
  player.addListener(() {
    final t = player.current;
    final key = '${t?.path}|${t?.title}|${t?.coverPath}|${player.playing}';
    if (key == last) return;
    last = key;
    DeviceMedia.updateWidget(
      title: t?.title ?? 'NeonPlayer',
      artist: t?.artist ?? 'Toca para abrir',
      playing: player.playing,
      cover: t?.coverPath,
    );
  });
}

/// FFmpeg's LGPL requires telling users it's included and where its source is.
/// Every other package's license is collected by Flutter automatically.
void _registerLicenses() {
  LicenseRegistry.addLicense(() async* {
    yield const LicenseEntryWithLineBreaks(['FFmpeg', 'FFmpegKit'], '''
NeonPlayer uses FFmpeg (https://ffmpeg.org) through FFmpegKit, as separate
dynamic libraries, under the GNU Lesser General Public License version 3.

FFmpeg source code: https://ffmpeg.org/download.html
FFmpegKit source code: https://github.com/sk3llo/ffmpeg_kit_flutter
License text: https://www.gnu.org/licenses/lgpl-3.0.html

NeonPlayer's own code is not covered by this license.''');
  });
}

class NeonPlayerApp extends StatelessWidget {
  const NeonPlayerApp({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<SettingsService>();
    return MaterialApp(
      title: 'NeonPlayer',
      navigatorKey: _navigator,
      debugShowCheckedModeBanner: false,
      theme: s.theme,
      home: const HomeShell(),
      builder: (_, child) => switch (s.uiStyle) {
        UiStyle.garden => Stack(children: [child!, const Positioned.fill(child: GardenOverlay())]),
        _ => child!,
      },
    );
  }
}
