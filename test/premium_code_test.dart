import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:neon_player/services/premium_service.dart';

void main() {
  final codes = File('releases/codigos-premium.txt').readAsLinesSync().where((l) => l.trim().isNotEmpty).toList();

  test('there are at least 20 distinct codes', () {
    expect(codes.length, greaterThanOrEqualTo(20));
    expect(codes.toSet().length, codes.length);
  });

  test('every generated code is valid, however it is typed', () {
    for (final c in codes) {
      expect(PremiumService.validCode(c), isTrue, reason: c);
      expect(PremiumService.validCode(c.toLowerCase().replaceAll('-', ' ')), isTrue, reason: c);
    }
  });

  test('altered or made-up codes are rejected', () {
    final c = codes.first;
    final last = c[c.length - 1];
    expect(PremiumService.validCode(c.substring(0, c.length - 1) + (last == 'A' ? 'B' : 'A')), isFalse);
    expect(PremiumService.validCode('NEON-AAAA-BBBB-CCCC-DDDD'), isFalse);
    expect(PremiumService.validCode(''), isFalse);
  });
}
