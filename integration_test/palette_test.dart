// ignore_for_file: avoid_print
// Prints the 12-color palette and the automatic pair for some images.
//   flutter test integration_test/palette_test.dart -d windows --dart-define=DIR=<folder>
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:neon_player/services/palette.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('palette', (tester) async {
    const dir = String.fromEnvironment('DIR');
    await tester.runAsync(() async {
      final files = Directory(dir).listSync().whereType<File>().where((f) => f.path.contains('pinterest')).toList()
        ..sort((a, b) => a.path.compareTo(b.path));
      String hex(int v) => '#${(v & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';
      for (final f in files) {
        final p = await extractPalette(f.path);
        final b = bestPair(p);
        print('RESULT ${f.uri.pathSegments.last} n=${p.length} '
            'auto=${b == null ? '-' : '${hex(b.$1.toARGB32())}/${hex(b.$2.toARGB32())}'} '
            '${p.map((c) => hex(c.toARGB32())).join(' ')}');
      }
    });
  });
}
