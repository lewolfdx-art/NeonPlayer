import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// Drawing pieces for the "Jardín" style: woody vines, leaves, flowers and
/// buds, shaded so they look painted rather than flat.

const _leafDark = Color(0xFF2F4A22);
const _leafLight = Color(0xFF8DB35E);
const _bark = Color(0xFF5A3D17);

/// A pointed leaf at [at], [len] long, turned by [angle] (0 = pointing right).
void drawGardenLeaf(Canvas canvas, Offset at, double len, double angle) {
  canvas.save();
  canvas.translate(at.dx, at.dy);
  canvas.rotate(angle);
  final w = len * 0.42;
  final shape = Path()
    ..moveTo(0, 0)
    ..cubicTo(len * 0.25, -w, len * 0.7, -w * 0.9, len, 0)
    ..cubicTo(len * 0.7, w * 0.9, len * 0.25, w, 0, 0)
    ..close();
  canvas.drawPath(shape, Paint()
    ..shader = ui.Gradient.linear(Offset(0, -w), Offset(len, w), [_leafLight, _leafDark]));
  // Midrib and a few veins.
  final vein = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = max(0.6, len / 22)
    ..color = const Color(0xFFD8E6A8).withValues(alpha: 0.55);
  canvas.drawLine(Offset(len * 0.05, 0), Offset(len * 0.92, 0), vein);
  for (final f in [0.3, 0.5, 0.7]) {
    canvas.drawLine(Offset(len * f, 0), Offset(len * (f + 0.14), -w * 0.5), vein);
    canvas.drawLine(Offset(len * f, 0), Offset(len * (f + 0.14), w * 0.5), vein);
  }
  canvas.restore();
}

/// An open five-petal blossom: teardrop petals shaded from pale centre to deep
/// pink edge, a golden heart with stamens, and a soft glow behind.
void drawGardenFlower(Canvas canvas, Offset c, double r, Color pink, Color gold, {double turn = 0}) {
  canvas.drawCircle(c, r * 1.9, Paint()
    ..color = pink.withValues(alpha: 0.3)
    ..maskFilter = MaskFilter.blur(BlurStyle.normal, r * 1.1));
  final deep = Color.lerp(pink, const Color(0xFF9E2A55), 0.45)!;
  final pale = Color.lerp(pink, Colors.white, 0.65)!;
  for (var i = 0; i < 5; i++) {
    final a = turn + i * 2 * pi / 5;
    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.rotate(a);
    final petal = Path()
      ..moveTo(0, 0)
      ..cubicTo(r * 0.45, -r * 0.55, r * 1.15, -r * 0.5, r * 1.05, 0)
      ..cubicTo(r * 1.15, r * 0.5, r * 0.45, r * 0.55, 0, 0)
      ..close();
    canvas.drawPath(petal, Paint()..shader = ui.Gradient.radial(Offset.zero, r * 1.1, [pale, pink, deep], [0, 0.55, 1]));
    // A fine crease down the middle of the petal.
    canvas.drawLine(Offset(r * 0.25, 0), Offset(r * 0.85, 0), Paint()
      ..strokeWidth = max(0.5, r / 14)
      ..color = deep.withValues(alpha: 0.5));
    canvas.restore();
  }
  // Stamens.
  final stem = Paint()
    ..strokeWidth = max(0.5, r / 16)
    ..color = gold.withValues(alpha: 0.9);
  for (var i = 0; i < 8; i++) {
    final a = turn + i * 2 * pi / 8 + 0.2;
    final tip = c + Offset(cos(a), sin(a)) * r * 0.42;
    canvas.drawLine(c, tip, stem);
    canvas.drawCircle(tip, r * 0.07, Paint()..color = const Color(0xFFFFE9A3));
  }
  canvas.drawCircle(c, r * 0.2, Paint()..shader = ui.Gradient.radial(c, r * 0.2, [const Color(0xFFFFF1B8), gold]));
}

/// A closed bud on a short stalk.
void drawGardenBud(Canvas canvas, Offset at, double r, double angle, Color pink) {
  canvas.save();
  canvas.translate(at.dx, at.dy);
  canvas.rotate(angle);
  canvas.drawLine(Offset.zero, Offset(r * 1.2, 0), Paint()
    ..strokeWidth = max(0.8, r / 4)
    ..color = _leafDark);
  final bud = Rect.fromCenter(center: Offset(r * 1.9, 0), width: r * 1.6, height: r * 1.1);
  canvas.drawOval(bud, Paint()
    ..shader = ui.Gradient.linear(bud.topLeft, bud.bottomRight, [Color.lerp(pink, Colors.white, 0.4)!, Color.lerp(pink, Colors.black, 0.25)!]));
  // Green sepals hugging the base.
  final sepal = Paint()..color = _leafDark;
  canvas.drawPath(Path()
    ..moveTo(r * 1.1, -r * 0.45)
    ..quadraticBezierTo(r * 1.7, -r * 0.2, r * 1.5, 0)
    ..quadraticBezierTo(r * 1.7, r * 0.2, r * 1.1, r * 0.45)
    ..close(), sepal);
  canvas.restore();
}

/// A woody vine along [points] (bottom first), [width] thick at the base and
/// thinning to the tip: dark bark, a gold highlight on one side, and a glow.
void drawGardenStem(Canvas canvas, List<Offset> points, double width, Color gold) {
  if (points.length < 2) return;
  final n = points.length;
  // Unit normal at each point, from its neighbours.
  Offset normal(int i) {
    final d = points[min(i + 1, n - 1)] - points[max(i - 1, 0)];
    final len = d.distance == 0 ? 1.0 : d.distance;
    return Offset(-d.dy / len, d.dx / len);
  }

  double w(int i) => width * (1 - i / n * 0.75);

  // One continuous tapered ribbon (no beads where segments meet).
  final left = <Offset>[], right = <Offset>[], shine = <Offset>[];
  for (var i = 0; i < n; i++) {
    final nn = normal(i);
    left.add(points[i] + nn * (w(i) / 2));
    right.add(points[i] - nn * (w(i) / 2));
    shine.add(points[i] + nn * (w(i) * 0.2));
  }
  final ribbon = Path()..addPolygon([...left, ...right.reversed], true);
  final centre = Path()..addPolygon(points, false);

  canvas.drawPath(centre, Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = width * 2
    ..strokeJoin = StrokeJoin.round
    ..color = gold.withValues(alpha: 0.18)
    ..maskFilter = MaskFilter.blur(BlurStyle.normal, width * 0.9));
  canvas.drawPath(ribbon, Paint()
    ..shader = ui.Gradient.linear(points.first, points.last, [_bark, Color.lerp(_bark, gold, 0.35)!]));
  // Gold light running along one side, like light from the left.
  canvas.drawPath(Path()..addPolygon(shine, false), Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = max(0.8, width * 0.3)
    ..strokeJoin = StrokeJoin.round
    ..strokeCap = StrokeCap.round
    ..color = gold.withValues(alpha: 0.9));
  // Darker bark line on the other side for depth.
  canvas.drawPath(Path()..addPolygon([for (var i = 0; i < n; i++) points[i] - normal(i) * (w(i) * 0.3)], false), Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = max(0.5, width * 0.15)
    ..strokeJoin = StrokeJoin.round
    ..color = Colors.black.withValues(alpha: 0.35));
}

/// A curling tendril starting at [at], heading [angle], [size] across.
void drawGardenTendril(Canvas canvas, Offset at, double size, double angle, Color gold) {
  final path = Path()..moveTo(at.dx, at.dy);
  var p = at;
  var a = angle;
  var step = size / 7;
  for (var i = 0; i < 26; i++) {
    a += 0.32;
    step *= 0.93;
    p += Offset(cos(a), sin(a)) * step;
    path.lineTo(p.dx, p.dy);
  }
  canvas.drawPath(path, Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1.1
    ..strokeCap = StrokeCap.round
    ..color = gold.withValues(alpha: 0.85));
}
