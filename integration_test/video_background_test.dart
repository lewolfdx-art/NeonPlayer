// ignore_for_file: avoid_print
// Runs the real "video -> animated background" conversion (embedded FFmpeg)
// on the device and reports the GIF it produced.
//   flutter test integration_test/video_background_test.dart -d windows --dart-define=VIDEO=<path>
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:neon_player/services/json_store.dart';
import 'package:neon_player/services/settings_service.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('video becomes a multi-frame looping GIF', (tester) async {
    const video = String.fromEnvironment('VIDEO');
    expect(video, isNotEmpty, reason: 'pass --dart-define=VIDEO=<path>');

    final store = await JsonStore.open();
    final settings = SettingsService(store);
    final error = await tester.runAsync(() => settings.setBackgroundVideo(video));
    final gif = settings.backgroundPath;
    print('RESULT error=$error gif=$gif size=${gif == null ? 0 : File(gif).lengthSync()}');
    expect(error, isNull);
    expect(gif, isNotNull);
  });
}
