import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../services/player_service.dart';
import '../services/settings_service.dart';

/// Shared, per-frame analysed audio.
class _Frame extends ChangeNotifier {
  Float32List fft = Float32List(256);
  Float32List wave = Float32List(256);

  /// 48 log-spaced, smoothed bands in 0..1.
  final bands = Float32List(48);
  final peaks = Float32List(48);
  double bass = 0, level = 0;
  double time = 0;

  /// Heartbeat trace (y offsets, -1..1), scrolled left each frame.
  final ecg = List<double>.filled(360, 0, growable: true);
  final List<double> _pending = [];
  double _bassAvg = 0;
  double _sinceBeat = 1;

  static const _beat = [0.0, 0.08, 0.12, 0.05, 0.0, -0.12, 1.0, -0.55, 0.0, 0.04, 0.16, 0.22, 0.14, 0.04, 0.0];

  void update(Float32List f, Float32List w, double dt, double sens) {
    fft = f;
    wave = w;
    time += dt;
    // Log-spaced bands: most of the musical energy lives in the low bins.
    for (var b = 0; b < bands.length; b++) {
      final lo = (pow(256, b / bands.length) - 1).floor().clamp(0, 255);
      final hi = max(lo + 1, (pow(256, (b + 1) / bands.length) - 1).floor()).clamp(1, 256);
      var sum = 0.0;
      for (var i = lo; i < hi; i++) {
        sum += f[i];
      }
      final v = (sum / (hi - lo) * (1 + b / 12) * 3.2 * sens).clamp(0.0, 1.0);
      bands[b] = bands[b] * 0.55 + v * 0.45;
      peaks[b] = max(peaks[b] - dt * 0.6, bands[b]);
    }
    var bs = 0.0;
    for (var i = 0; i < 6; i++) {
      bs += bands[i];
    }
    bass = bs / 6;
    level = bands.reduce((a, c) => a + c) / bands.length;

    // Beat detection for the heartbeat trace.
    _bassAvg = _bassAvg * 0.93 + bass * 0.07;
    _sinceBeat += dt;
    if (bass > 0.18 && bass > _bassAvg * 1.25 && _sinceBeat > 0.28) {
      _sinceBeat = 0;
      final amp = (0.45 + bass).clamp(0.4, 1.0);
      _pending.addAll(_beat.map((v) => v * amp));
    }
    for (var k = 0; k < 3; k++) {
      final y = _pending.isNotEmpty ? _pending.removeAt(0) : (w[(k * 37 + time * 60).floor() % 256] * 0.06 * sens);
      ecg
        ..removeAt(0)
        ..add(y);
    }
    if (galaxy) _updateGalaxy(dt, beat: _sinceBeat == 0);
    notifyListeners();
  }

  // ---------------- "Galaxia" particles ----------------
  /// Only simulated while the Galaxia style is on (saves CPU otherwise).
  bool galaxy = false;
  final particles = <_Particle>[];
  final _rnd = Random();
  double _spawnAcc = 0;
  double flash = 0; // bright pulse right after a beat

  void _spawn(int n, double speed) {
    for (var i = 0; i < n && particles.length < 420; i++) {
      final a = _rnd.nextDouble() * pi * 2;
      final v = speed * (0.4 + _rnd.nextDouble() * 0.8);
      particles.add(_Particle(
        x: cos(a) * 0.12,
        y: sin(a) * 0.12,
        vx: cos(a) * v,
        vy: sin(a) * v,
        hue: _rnd.nextDouble(),
        size: 1 + _rnd.nextDouble() * 2.4,
      ));
    }
  }

  void _updateGalaxy(double dt, {required bool beat}) {
    // A steady stream that follows the overall level, and a burst on every beat.
    _spawnAcc += dt * (8 + level * 160);
    final n = _spawnAcc.floor();
    _spawnAcc -= n;
    _spawn(n, 0.25 + level * 0.6);
    if (beat) {
      _spawn(36 + (bass * 50).round(), 0.9 + bass * 1.2);
      flash = 1;
    }
    flash = max(0, flash - dt * 3);

    // Spiral: each particle's velocity turns a little every frame.
    final swirl = (0.9 + bass * 1.5) * dt;
    final cs = cos(swirl), sn = sin(swirl);
    final drag = pow(0.55, dt).toDouble();
    for (final p in particles) {
      final vx = p.vx * cs - p.vy * sn;
      final vy = p.vx * sn + p.vy * cs;
      p.vx = vx * drag;
      p.vy = vy * drag;
      p.x += p.vx * dt;
      p.y += p.vy * dt;
      p.life -= dt * 0.45;
    }
    particles.removeWhere((p) => p.life <= 0 || p.x.abs() > 1.6 || p.y.abs() > 1.6);
  }
}

class _Particle {
  _Particle({required this.x, required this.y, required this.vx, required this.vy, required this.hue, required this.size});
  double x, y, vx, vy; // position/velocity in "radius units" (1 = half the short side)
  final double hue; // 0 = primary color, 1 = secondary color
  final double size;
  double life = 1;
}

class Visualizer extends StatefulWidget {
  const Visualizer({super.key, required this.player, required this.settings, this.style});
  final PlayerService player;
  final SettingsService settings;

  /// Forces an animation style (narrow spaces like the mixer); null = the user's.
  final VisualizerStyle? style;

  @override
  State<Visualizer> createState() => _VisualizerState();
}

class _VisualizerState extends State<Visualizer> with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  final _frame = _Frame();
  Duration _last = Duration.zero;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker((elapsed) {
      final dt = ((elapsed - _last).inMicroseconds / 1e6).clamp(0.0, 0.1);
      _last = elapsed;
      final (f, w) = widget.player.readSamples();
      _frame.galaxy = (widget.style ?? widget.settings.visualizerStyle) == VisualizerStyle.bars;
      _frame.update(f, w, dt, widget.settings.sensitivity);
    })
      ..start();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _frame.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.settings;
    return RepaintBoundary(
      child: CustomPaint(
        size: Size.infinite,
        painter: _Painter(_frame, widget.style ?? s.visualizerStyle, s.primary, s.secondary),
      ),
    );
  }
}

class _Painter extends CustomPainter {
  _Painter(this.f, this.style, this.c1, this.c2) : super(repaint: f);
  final _Frame f;
  final VisualizerStyle style;
  final Color c1, c2;

  Paint _glow(double width, Shader shader, {double blur = 8}) => Paint()
    ..shader = shader
    ..style = PaintingStyle.stroke
    ..strokeWidth = width
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round
    ..maskFilter = MaskFilter.blur(BlurStyle.normal, blur);

  Paint _line(double width, Shader shader) => Paint()
    ..shader = shader
    ..style = PaintingStyle.stroke
    ..strokeWidth = width
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;


  @override
  void paint(Canvas canvas, Size size) {
    switch (style) {
      case VisualizerStyle.wave:
        _wave(canvas, size);
      case VisualizerStyle.bars:
        _bars(canvas, size);
      case VisualizerStyle.dots:
        _dots(canvas, size);
      case VisualizerStyle.pulse:
        _pulse(canvas, size);
      case VisualizerStyle.spikes:
        _spikes(canvas, size);
    }
  }

  /// Average of a slice of the 48 bands.
  double _range(int from, int to) {
    var s = 0.0;
    for (var i = from; i < to; i++) {
      s += f.bands[i];
    }
    return s / (to - from);
  }

  // "Aurora" ribbons: four translucent ribbons (bass, low-mid, mid, treble) that
  // breathe with their part of the spectrum and blend into each other, plus the
  // real waveform as a bright thread through the middle.
  void _wave(Canvas canvas, Size s) {
    final mid = s.height / 2;
    final layers = [
      (_range(0, 6), 1.3, 0.0, c1),
      (_range(6, 16), 2.1, 1.7, Color.lerp(c1, c2, 0.35)!),
      (_range(16, 30), 2.9, 3.1, Color.lerp(c1, c2, 0.7)!),
      (_range(30, 48), 3.7, 4.6, c2),
    ];
    const n = 72;
    for (final (energy, freq, phase, color) in layers) {
      final amp = s.height * (0.08 + sqrt(energy) * 0.38);
      final top = <Offset>[];
      for (var i = 0; i <= n; i++) {
        final t = i / n;
        final env = pow(sin(t * pi), 1.6).toDouble();
        final y = sin(t * pi * freq + f.time * (1.2 + freq * 0.35) + phase) * amp * env;
        top.add(Offset(t * s.width, y));
      }
      // Ribbon = the curve above the center line mirrored below it.
      final ribbon = Path()..moveTo(0, mid);
      for (final p in top) {
        ribbon.lineTo(p.dx, mid - p.dy.abs());
      }
      for (final p in top.reversed) {
        ribbon.lineTo(p.dx, mid + p.dy.abs());
      }
      ribbon.close();
      canvas.drawPath(ribbon, Paint()
        ..blendMode = BlendMode.plus
        ..shader = ui.Gradient.linear(Offset(0, mid - amp), Offset(0, mid + amp),
            [color.withValues(alpha: 0.0), color.withValues(alpha: 0.42), color.withValues(alpha: 0.0)], [0, 0.5, 1]));
      final edge = Path()..moveTo(0, mid);
      for (final p in top) {
        edge.lineTo(p.dx, mid - p.dy);
      }
      canvas.drawPath(edge, _glow(3, ui.Gradient.linear(Offset.zero, Offset(s.width, 0), [color, color]), blur: 6));
    }
    // Real waveform thread.
    final thread = Path();
    for (var i = 0; i <= 128; i++) {
      final t = i / 128;
      final y = mid + f.wave[i * 2 % 256] * s.height * 0.35 * sin(t * pi);
      i == 0 ? thread.moveTo(0, y) : thread.lineTo(t * s.width, y);
    }
    canvas.drawPath(thread, _line(1.6, ui.Gradient.linear(Offset.zero, Offset(s.width, 0),
        [Colors.white.withValues(alpha: 0), Colors.white.withValues(alpha: 0.9), Colors.white.withValues(alpha: 0)], [0, 0.5, 1])));
  }

  // "Galaxia": a glowing core that breathes with the bass and throws neon
  // particles out in a spiral; every beat fires a burst.
  void _bars(Canvas canvas, Size s) {
    final center = Offset(s.width / 2, s.height / 2);
    // Wider than tall: stretch the galaxy horizontally so it fills the strip.
    final ry = s.height / 2;
    final rx = max(ry, s.width / 2.2);

    // Core.
    final core = ry * (0.16 + f.bass * 0.14 + f.flash * 0.06);
    canvas.drawCircle(center, core * 3.2, Paint()
      ..shader = ui.Gradient.radial(center, core * 3.2,
          [c1.withValues(alpha: 0.35 + f.flash * 0.3), c2.withValues(alpha: 0.12), c2.withValues(alpha: 0)], [0, 0.45, 1]));
    canvas.drawCircle(center, core, Paint()
      ..shader = ui.Gradient.radial(center, core, [Colors.white, c1, c1.withValues(alpha: 0)], [0, 0.45, 1]));

    // Particles, batched by color: one glow pass + one sharp pass per batch.
    final a = <Offset>[], b = <Offset>[], sparks = <Offset>[];
    for (final p in f.particles) {
      final o = Offset(center.dx + p.x * rx, center.dy + p.y * ry);
      (p.hue < 0.5 ? a : b).add(o);
      if (p.size > 2.8 && p.life > 0.6) sparks.add(o);
    }
    void batch(List<Offset> pts, Color c) {
      if (pts.isEmpty) return;
      canvas.drawPoints(ui.PointMode.points, pts, Paint()
        ..color = c.withValues(alpha: 0.55)
        ..strokeWidth = 7
        ..strokeCap = StrokeCap.round
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5));
      canvas.drawPoints(ui.PointMode.points, pts, Paint()
        ..color = Color.lerp(c, Colors.white, 0.35)!
        ..strokeWidth = 2.6
        ..strokeCap = StrokeCap.round);
    }
    batch(a, c1);
    batch(b, c2);
    canvas.drawPoints(ui.PointMode.points, sparks, Paint()
      ..color = Colors.white
      ..strokeWidth = 3.6
      ..strokeCap = StrokeCap.round);

    // Thin orbit rings that flash on the beat.
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..color = c2.withValues(alpha: 0.12 + f.flash * 0.35);
    for (var i = 1; i <= 2; i++) {
      canvas.drawOval(Rect.fromCenter(center: center, width: rx * 0.7 * i, height: ry * 0.7 * i), ring);
    }
  }

  // Dotted sine ribbon whose amplitude follows the spectrum.
  void _dots(Canvas canvas, Size s) {
    const count = 64;
    final mid = s.height / 2;
    for (var row = 0; row < 2; row++) {
      for (var i = 0; i < count; i++) {
        final t = i / (count - 1);
        final band = f.bands[(t * (f.bands.length - 1)).round()];
        final phase = t * pi * 4 + f.time * 2.2 + row * pi;
        final y = mid + sin(phase) * s.height * (0.18 + band * 0.25);
        final x = t * s.width;
        final r = 2.5 + band * 6;
        final color = Color.lerp(c1, c2, (sin(phase) + 1) / 2)!;
        canvas.drawCircle(Offset(x, y), r * 1.8, Paint()
          ..color = color.withValues(alpha: 0.35)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6));
        canvas.drawCircle(Offset(x, y), r, Paint()..color = color);
      }
    }
  }

  // Heartbeat line with music notes and a treble clef that beat with the bass.
  void _pulse(Canvas canvas, Size s) {
    final mid = s.height * 0.58;
    final amp = s.height * 0.38;
    final pts = f.ecg;
    final step = s.width / (pts.length - 1);
    final path = Path();
    for (var i = 0; i < pts.length; i++) {
      final x = i * step;
      final y = mid - pts[i] * amp;
      i == 0 ? path.moveTo(x, y) : path.lineTo(x, y);
    }
    // Fade the trace in from the left like a monitor sweep.
    final shader = ui.Gradient.linear(Offset.zero, Offset(s.width, 0),
        [c1.withValues(alpha: 0.0), c1, c2], [0.0, 0.25, 1.0]);
    canvas.drawPath(path, _glow(7, shader, blur: 12));
    canvas.drawPath(path, _line(2.6, shader));

    final head = Offset(s.width, mid - pts.last * amp);
    canvas.drawCircle(head, 10, Paint()
      ..color = c2.withValues(alpha: 0.6)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10));
    canvas.drawCircle(head, 3.5, Paint()..color = Colors.white);

    final beat = f.bass.clamp(0.0, 1.0);
    _glyph(canvas, '♪', Offset(s.width * 0.16, mid - amp * 0.35), s.height * (0.32 + beat * 0.12), c1, -0.12);
    _glyph(canvas, '♫', Offset(s.width * 0.40, mid - amp * 0.55), s.height * (0.22 + beat * 0.08), Color.lerp(c1, c2, 0.4)!, 0.08);
    _glyph(canvas, '𝄞', Offset(s.width * 0.80, mid - amp * 0.30), s.height * (0.62 + beat * 0.14), c2, 0);
  }

  /// Laid-out glyphs, reused every frame (laying out text 60x/s is expensive).
  /// Laid out once at 100 px and scaled, so the beat "bounce" costs nothing.
  static final _glyphCache = <String, (TextPainter, TextPainter)>{};

  void _glyph(Canvas canvas, String g, Offset center, double size, Color color, double rot) {
    final key = '$g|${color.toARGB32()}';
    if (_glyphCache.length > 24) _glyphCache.clear(); // colors change with covers
    final (glow, solid) = _glyphCache.putIfAbsent(key, () {
      TextPainter make(bool isGlow) => TextPainter(
            text: TextSpan(
              text: g,
              style: TextStyle(
                fontSize: 100,
                height: 1,
                fontFamilyFallback: const ['Segoe UI Symbol', 'Noto Music', 'Noto Sans Symbols 2'],
                foreground: Paint()
                  ..color = isGlow ? color.withValues(alpha: 0.6) : color
                  ..maskFilter = isGlow ? const MaskFilter.blur(BlurStyle.normal, 12) : null,
              ),
            ),
            textDirection: TextDirection.ltr,
          )..layout();
      return (make(true), make(false));
    });
    final k = size / 100;
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(rot);
    canvas.scale(k);
    for (final tp in [glow, solid]) {
      tp.paint(canvas, Offset(-tp.width / 2, -tp.height / 2));
    }
    canvas.restore();
  }

  // Circular spectrum: rays around a ring that swells with the bass and turns slowly.
  void _spikes(Canvas canvas, Size s) {
    final center = Offset(s.width / 2, s.height / 2);
    final base = min(s.width, s.height) * 0.2 * (1 + f.bass * 0.15);
    final maxLen = min(s.width, s.height) * 0.24;
    const rays = 96;
    final rot = f.time * 0.25;

    // Soft glowing disc + ring.
    canvas.drawCircle(center, base * 0.95, Paint()
      ..shader = ui.Gradient.radial(center, base, [c1.withValues(alpha: 0.25 + f.bass * 0.3), c2.withValues(alpha: 0.05)]));
    final ringShader = ui.Gradient.sweep(center, [c1, c2, c1], [0, 0.5, 1], TileMode.clamp, rot, rot + pi * 2);
    canvas.drawCircle(center, base, _glow(6, ringShader, blur: 10));
    canvas.drawCircle(center, base, _line(2.2, ringShader));

    // Rays: mirrored so bass sits at the top and bottom, highs at the sides.
    final glowPath = Path();
    final thin = Path();
    for (var i = 0; i < rays; i++) {
      final half = i < rays / 2 ? i : rays - 1 - i;
      final band = f.bands[(half / (rays / 2) * (f.bands.length - 1)).round()];
      final len = 3 + band * maxLen;
      final a = rot + i / rays * pi * 2 - pi / 2;
      final dir = Offset(cos(a), sin(a));
      final p0 = center + dir * (base + 5);
      final p1 = center + dir * (base + 5 + len);
      glowPath
        ..moveTo(p0.dx, p0.dy)
        ..lineTo(p1.dx, p1.dy);
      thin
        ..moveTo(p0.dx, p0.dy)
        ..lineTo(p1.dx, p1.dy);
    }
    canvas.drawPath(glowPath, _glow(5, ringShader, blur: 7));
    canvas.drawPath(thin, _line(2.4, ringShader));
  }

  @override
  bool shouldRepaint(covariant _Painter old) =>
      old.style != style || old.c1 != c1 || old.c2 != c2;
}
