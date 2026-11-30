// ignore_for_file: avoid_print
// Dev helper: saves a few still frames of a video (to look at its mood).
//   flutter test integration_test/frames_test.dart -d windows --dart-define=VIDEO=<path> --dart-define=OUT=<prefix>
import 'package:ffmpeg_kit_flutter_new_min/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new_min/return_code.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('frames', (tester) async {
    const video = String.fromEnvironment('VIDEO');
    const out = String.fromEnvironment('OUT');
    await tester.runAsync(() async {
      final s = await FFmpegKit.executeWithArguments(
          ['-y', '-i', video, '-vf', 'fps=1/2,scale=300:-2', '-frames:v', '6', '-q:v', '4', '${out}_%d.jpg']);
      print('RESULT ok=${ReturnCode.isSuccess(await s.getReturnCode())}');
    });
  });
}
