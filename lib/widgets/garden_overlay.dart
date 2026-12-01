import 'dart:math';

import 'package:flutter/material.dart';

import '../services/settings_service.dart';
import 'garden_art.dart';

/// "Jardín" style: woody golden vines with leaves, blossoms and buds framing
/// the screen (climbing both sides, hanging from the top corners). Nothing
/// moves: it is painted once and cached, so it costs nothing while the app
/// runs. It stays close to the edges and never takes touches.
class GardenOverlay extends StatelessWidget {
  const GardenOverlay({super.key});

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: RepaintBoundary(
          child: CustomPaint(painter: _VinesPainter(gardenPreset.primary, gardenPreset.secondary), size: Size.infinite),
        ),
      );
}

class _VinesPainter extends CustomPainter {
  _VinesPainter(this.gold, this.pink);
  final Color gold, pink;

  /// Bottom navigation bar plus the phone's gesture bar.
  static const _navSpace = 150.0;

  @override
  void paint(Canvas canvas, Size size) {
    _climber(canvas, size, left: true, reach: 0.74, seed: 3);
    _climber(canvas, size, left: false, reach: 0.6, seed: 8);
    _hanging(canvas, size, left: true, seed: 13);
    _hanging(canvas, size, left: false, seed: 21);
  }

  /// The edge position of a vine at height [y]: swings in and out from the side.
  List<Offset> _line(double edge, double dir, double from, double to, double phase, double sway) => [
        for (var y = from; (from > to) ? y > to : y < to; y += (from > to) ? -5 : 5)
          Offset(edge + dir * (9 + sway * sin(y / 34 + phase)), y),
      ];

  /// Two intertwined stems climbing from the bottom corner up one side.
  void _climber(Canvas canvas, Size size, {required bool left, required double reach, required int seed}) {
    final rnd = Random(seed);
    final edge = left ? 0.0 : size.width;
    final dir = left ? 1.0 : -1.0;
    final top = size.height * (1 - reach);
    // Grows from just above the bottom navigation bar, so its labels stay readable.
    final floor = size.height - _navSpace;
    final main = _line(edge, dir, floor, top, left ? 0 : 2, 7);
    final twin = _line(edge, dir, floor, top + size.height * 0.12, left ? 2.2 : 4.4, 7);
    drawGardenStem(canvas, twin, 4, gold);
    drawGardenStem(canvas, main, 6.5, gold);
    _dress(canvas, main, dir, rnd, every: 4);
    _dress(canvas, twin, dir, rnd, every: 7, flowers: false);
    // A cluster of blossoms where the main stem ends.
    final tip = main.last;
    drawGardenFlower(canvas, tip + Offset(dir * 4, -4), 9, pink, gold, turn: 0.3);
    drawGardenFlower(canvas, tip + Offset(dir * 18, 8), 6.5, pink, gold, turn: 1.1);
    drawGardenBud(canvas, tip + Offset(dir * 2, -12), 3.5, -pi / 2 - dir * 0.3, pink);
  }

  /// A short branch hanging down from a top corner.
  void _hanging(Canvas canvas, Size size, {required bool left, required int seed}) {
    final rnd = Random(seed);
    final edge = left ? 0.0 : size.width;
    final dir = left ? 1.0 : -1.0;
    final stem = _line(edge, dir, -10, size.height * (left ? 0.16 : 0.12), left ? 1 : 3, 5);
    drawGardenStem(canvas, stem, 4.5, gold);
    _dress(canvas, stem, dir, rnd, every: 5);
    drawGardenFlower(canvas, stem.last + Offset(dir * 5, 4), 7.5, pink, gold, turn: 0.7);
  }

  /// Leaves on alternating sides, tendrils, and now and then a flower or bud.
  void _dress(Canvas canvas, List<Offset> pts, double dir, Random rnd, {required int every, bool flowers = true}) {
    for (var i = 3; i < pts.length - 2; i += every) {
      final p = pts[i];
      final out = rnd.nextBool();
      // Leaves lean inward (toward the screen) or back toward the edge.
      final base = out ? (dir > 0 ? 0.0 : pi) : (dir > 0 ? pi : 0.0);
      drawGardenLeaf(canvas, p, 10 + rnd.nextDouble() * 8, base + (rnd.nextDouble() - 0.5) * 1.4 - 0.5);
      if (i % (every * 3) == 3) drawGardenTendril(canvas, p, 14, dir > 0 ? -0.6 : pi + 0.6, gold);
      if (!flowers) continue;
      final roll = rnd.nextDouble();
      if (roll < 0.22) {
        drawGardenFlower(canvas, p + Offset(dir * (7 + rnd.nextDouble() * 6), -3), 5.5 + rnd.nextDouble() * 3, pink, gold,
            turn: rnd.nextDouble() * pi);
      } else if (roll < 0.32) {
        drawGardenBud(canvas, p, 3, dir > 0 ? -0.5 : pi + 0.5, pink);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _VinesPainter old) => old.gold != gold || old.pink != pink;
}
