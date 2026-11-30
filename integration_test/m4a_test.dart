// ignore_for_file: avoid_print
// Makes an M4A (AAC) like Snaptube does, then checks NeonPlayer can read its
// tags and play it through the converter.
//   flutter test integration_test/m4a_test.dart -d windows --dart-define=MP3=<path>
import 'dart:io';

import 'package:audio_metadata_reader/audio_metadata_reader.dart';
import 'package:ffmpeg_kit_flutter_new_min/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new_min/return_code.dart';
import 'package:flutter_soloud/flutter_soloud.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:neon_player/services/transcoder.dart';
import 'package:path_provider/path_provider.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('M4A from Snaptube plays', (tester) async {
    const mp3 = String.fromEnvironment('MP3');
    await tester.runAsync(() async {
      final tmp = await getTemporaryDirectory();
      final m4a = '${tmp.path}${Platform.pathSeparator}snaptube_test.m4a';
      final make = await FFmpegKit.executeWithArguments(
          ['-y', '-t', '20', '-i', mp3, '-vn', '-c:a', 'aac', '-b:a', '128k', '-metadata', 'title=Prueba M4A', m4a]);
      final made = ReturnCode.isSuccess(await make.getReturnCode());
      print('RESULT m4a_created=$made size=${File(m4a).existsSync() ? File(m4a).lengthSync() : 0}');

      final meta = readMetadata(File(m4a));
      print('RESULT tags title=${meta.title} duration=${meta.duration}');

      final sw = Stopwatch()..start();
      final playable = await Transcoder.playablePath(m4a);
      print('RESULT converted=$playable in ${sw.elapsedMilliseconds} ms');

      await SoLoud.instance.init();
      final src = await SoLoud.instance.loadFile(playable!, mode: LoadMode.disk);
      final len = SoLoud.instance.getLength(src);
      print('RESULT engine_length=$len');
      SoLoud.instance.deinit();
      expect(len.inSeconds, greaterThan(15));
    });
  });
}
