// ignore_for_file: avoid_print
// Checks the DJ beat analyzer: a synthetic 128 BPM metronome, then real songs.
//   flutter test integration_test/beat_test.dart -d windows --dart-define=DIR=<music folder>
import 'dart:io';

import 'package:ffmpeg_kit_flutter_new_min/ffmpeg_kit.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:neon_player/services/beat_analyzer.dart';
import 'package:neon_player/services/json_store.dart';
import 'package:path_provider/path_provider.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('beat analysis', (tester) async {
    const dir = String.fromEnvironment('DIR');
    await tester.runAsync(() async {
      final store = await JsonStore.open();
      final analyzer = BeatAnalyzer(store);
      final tmp = await getTemporaryDirectory();

      // 30 s metronome at 128 BPM (a click every 0.46875 s) after 3 s of silence.
      final click = '${tmp.path}${Platform.pathSeparator}metro128.wav';
      await FFmpegKit.executeWithArguments([
        '-y', '-f', 'lavfi', '-i',
        'aevalsrc=if(gt(t\\,3)*lt(mod(t-3\\,0.46875)\\,0.03)\\,sin(2*PI*80*t)*0.9\\,0):s=44100:d=33',
        click,
      ]);
      final m = await analyzer.analyze(click);
      print('RESULT metronomo esperado=128 bpm -> bpm=${m?.bpm} conf=${m?.confidence} '
          'inicio=${m?.start.toStringAsFixed(2)}s (esperado ~3.0) beat0=${m?.beat0.toStringAsFixed(3)}');

      if (dir.isNotEmpty) {
        final files = Directory(dir).listSync().whereType<File>().where((f) => f.path.toLowerCase().endsWith('.mp3')).take(8);
        for (final f in files) {
          final sw = Stopwatch()..start();
          final r = await analyzer.analyze(f.path);
          final name = f.uri.pathSegments.last;
          print('RESULT ${name.length > 38 ? name.substring(0, 38) : name.padRight(38)} '
              'bpm=${r?.bpm} conf=${r?.confidence} inicio=${r?.start.toStringAsFixed(1)} '
              'fin=${r?.end.toStringAsFixed(1)} (${sw.elapsedMilliseconds} ms)');
        }
      }
      expect(m, isNotNull);
    });
  });
}
