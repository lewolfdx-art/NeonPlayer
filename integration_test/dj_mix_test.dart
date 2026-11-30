// ignore_for_file: avoid_print
// Plays two real songs in DJ mode, jumps near the end of the first one and logs
// the transition second by second.
//   flutter test integration_test/dj_mix_test.dart -d windows --dart-define=A=<song> --dart-define=B=<song>
import 'package:flutter_soloud/flutter_soloud.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:neon_player/models/track.dart';
import 'package:neon_player/services/beat_analyzer.dart';
import 'package:neon_player/services/json_store.dart';
import 'package:neon_player/services/library_service.dart';
import 'package:neon_player/services/player_service.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('DJ transition', (tester) async {
    const a = String.fromEnvironment('A');
    const b = String.fromEnvironment('B');
    await tester.runAsync(() async {
      await PlayerService.initEngine();
      final store = await JsonStore.open();
      final lib = LibraryService(store);
      final analyzer = BeatAnalyzer(store);
      final player = PlayerService(lib)
        ..analyzer = analyzer
        ..djMode = true
        ..djBeats = 16
        ..djTempoMatch = true;
      player.setVolume(0); // silent test

      final ta = await analyzer.analyze(a);
      final tb = await analyzer.analyze(b);
      print('RESULT A bpm=${ta?.bpm} fin=${ta?.end.toStringAsFixed(1)}  B bpm=${tb?.bpm} '
          'primer_tiempo=${tb?.beatAtOrAfter(tb.start).toStringAsFixed(2)}s');

      Track t(String path, String title) => Track(
          path: path, title: title, artist: 'test', album: 'test', genre: 'test', duration: Duration.zero);
      await player.playList([t(a, 'A'), t(b, 'B')]);
      await Future.delayed(const Duration(seconds: 1));
      final mixLen = 16 * ta!.period;
      final seekTo = ta.end - mixLen - 4;
      player.seek(Duration(milliseconds: (seekTo * 1000).round()));
      print('RESULT mezcla esperada de ${mixLen.toStringAsFixed(1)} s, salto a ${seekTo.toStringAsFixed(1)} s');

      for (var i = 0; i < 26; i++) {
        await Future.delayed(const Duration(seconds: 1));
        print('RESULT t+${(i + 1).toString().padLeft(2)}s cancion=${player.current?.title} '
            'pos=${(player.position.inMilliseconds / 1000).toStringAsFixed(1)} mezclando=${player.mixing} '
            'velocidad=${player.speed.toStringAsFixed(3)} voces=${SoLoud.instance.getActiveVoiceCount()}');
      }
      expect(player.current?.title, 'B');
      SoLoud.instance.deinit();
    });
  });
}
