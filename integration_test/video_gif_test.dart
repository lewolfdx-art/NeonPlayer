// ignore_for_file: avoid_print
// Dev helper: converts a video into a background GIF with the same settings
// the app uses.
//   flutter test integration_test/video_gif_test.dart -d windows --dart-define=VIDEO=<path> --dart-define=OUT=<file.gif>
import 'dart:io';

import 'package:ffmpeg_kit_flutter_new_min/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new_min/return_code.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('video to gif', (tester) async {
    const video = String.fromEnvironment('VIDEO');
    const out = String.fromEnvironment('OUT');
    await tester.runAsync(() async {
      final s = await FFmpegKit.executeWithArguments([
        '-y', '-t', '6', '-i', video,
        '-vf', "fps=10,scale='if(gt(iw,ih),480,-2)':'if(gt(iw,ih),-2,480)':flags=lanczos,"
            'split[a][b];[a]palettegen=max_colors=96:stats_mode=diff[p];'
            '[b][p]paletteuse=dither=bayer:bayer_scale=4:diff_mode=rectangle',
        '-loop', '0', '-an', out,
      ]);
      print('RESULT ok=${ReturnCode.isSuccess(await s.getReturnCode())} size=${File(out).existsSync() ? File(out).lengthSync() : 0}');
    });
  });
}
