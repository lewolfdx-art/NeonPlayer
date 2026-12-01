import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/track.dart';
import '../services/player_service.dart';
import '../services/settings_service.dart';
import 'common.dart';

/// The big artwork on the "now playing" screen, in the style the user picked:
/// album carousel, glass card, tunnel, atom orbits or eclipse.
class NowPlayingCover extends StatelessWidget {
  const NowPlayingCover({super.key, required this.size});
  final double size;

  @override
  Widget build(BuildContext context) {
    final style = context.select<SettingsService, CoverStyle>((s) => s.coverStyle);
    final child = switch (style) {
      CoverStyle.carousel => _Carousel(size: size),
      CoverStyle.glass => _GlassCard(size: size),
      CoverStyle.tunnel => _Painted(size: size, coverScale: 0.46, back: _TunnelPainter.new, square: true),
      CoverStyle.orbit => _Painted(size: size, coverScale: 0.4, back: _OrbitGlowPainter.new, front: _OrbitPainter.new),
      CoverStyle.eclipse => _Painted(size: size, coverScale: 0.46, back: _EclipsePainter.new, front: _EclipseRimPainter.new),
    };
    return AnimatedSwitcher(duration: const Duration(milliseconds: 350), child: KeyedSubtree(key: ValueKey(style), child: child));
  }
}

// ---------------------------------------------------------------- carousel ---

/// Covers in a row: the current one big, its neighbours turned away in 3D.
/// Swipe to change song.
class _Carousel extends StatefulWidget {
  const _Carousel({required this.size});
  final double size;

  @override
  State<_Carousel> createState() => _CarouselState();
}

class _CarouselState extends State<_Carousel> {
  late PageController _ctrl;
  int _shown = -1;
  bool _programmatic = false;

  @override
  void initState() {
    super.initState();
    final p = context.read<PlayerService>();
    _shown = max(0, p.index);
    _ctrl = PageController(viewportFraction: 0.66, initialPage: _shown);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _follow(int index) async {
    if (index == _shown || index < 0 || !_ctrl.hasClients) return;
    _shown = index;
    _programmatic = true;
    await _ctrl.animateToPage(index, duration: const Duration(milliseconds: 420), curve: Curves.easeOutCubic);
    _programmatic = false;
  }

  @override
  Widget build(BuildContext context) {
    final p = context.watch<PlayerService>();
    final order = p.playOrder;
    if (p.index != _shown) WidgetsBinding.instance.addPostFrameCallback((_) => _follow(p.index));
    final s = widget.size;
    return SizedBox(
      height: s * 1.06,
      child: order.isEmpty
          ? Center(child: Cover(track: null, size: s, radius: 22))
          : PageView.builder(
              controller: _ctrl,
              itemCount: order.length,
              onPageChanged: (i) {
                if (_programmatic) return;
                _shown = i;
                p.jumpTo(i);
              },
              itemBuilder: (_, i) => AnimatedBuilder(
                animation: _ctrl,
                builder: (_, child) {
                  final page = _ctrl.hasClients && _ctrl.position.haveDimensions ? (_ctrl.page ?? i.toDouble()) : _shown.toDouble();
                  final d = (page - i).clamp(-1.5, 1.5);
                  final t = d.abs().clamp(0.0, 1.0);
                  return Opacity(
                    opacity: 1 - 0.4 * t,
                    child: Transform(
                      alignment: d > 0 ? Alignment.centerRight : Alignment.centerLeft,
                      transform: Matrix4.identity()
                        ..setEntry(3, 2, 0.0018)
                        ..rotateY(d * 0.6)
                        ..scaleByDouble(1 - 0.2 * t, 1 - 0.2 * t, 1, 1),
                      child: child,
                    ),
                  );
                },
                child: Center(child: _Framed(track: order[i], size: s)),
              ),
            ),
    );
  }
}

/// A cover with a soft colored shadow, like a record sleeve on a shelf.
class _Framed extends StatelessWidget {
  const _Framed({required this.track, required this.size});
  final Track? track;
  final double size;

  @override
  Widget build(BuildContext context) {
    final glow = context.select<SettingsService, Color>((s) => s.primary);
    final opacity = context.select<SettingsService, double>((s) => s.coverOpacity);
    // The shadow fades with the cover, or it would show as a dark box through it.
    return Opacity(
      opacity: opacity,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          boxShadow: [
            if (opacity >= 0.95) BoxShadow(color: Colors.black.withValues(alpha: 0.55), blurRadius: 24, offset: const Offset(0, 14)),
            BoxShadow(color: glow.withValues(alpha: 0.25), blurRadius: 30),
          ],
        ),
        child: Cover(track: track, size: size, radius: 18),
      ),
    );
  }
}

// ----------------------------------------------------- spinning (DJ decks) ---

/// Spins while the music plays and coasts to a stop when it pauses.
class _Spinner extends StatefulWidget {
  const _Spinner({required this.playing, required this.child});
  final bool playing;
  final Widget child;

  @override
  State<_Spinner> createState() => _SpinnerState();
}

class _SpinnerState extends State<_Spinner> with SingleTickerProviderStateMixin {
  // 33⅓ rpm = one turn every 1.8 s.
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1800));

  @override
  void initState() {
    super.initState();
    if (widget.playing) _c.repeat();
  }

  @override
  void didUpdateWidget(_Spinner old) {
    super.didUpdateWidget(old);
    if (widget.playing && !_c.isAnimating) _c.repeat();
    if (!widget.playing && _c.isAnimating) _c.stop();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RotationTransition(turns: _c, child: widget.child);
}

/// A vinyl with [track]'s cover printed on it. Also used by the mixer decks.
class PictureDisc extends StatelessWidget {
  const PictureDisc({
    super.key,
    required this.track,
    required this.size,
    required this.playing,
    required this.color1,
    required this.color2,
  });
  final Track? track;
  final double size;
  final bool playing;
  final Color color1, color2;

  @override
  Widget build(BuildContext context) {
    final base = context.select<SettingsService, Color>((s) => s.preset.base);
    final d = size;
    return SizedBox.square(
      dimension: d,
      child: _Spinner(
        playing: playing,
        child: Stack(
          alignment: Alignment.center,
          children: [
            // Neon glow behind the disc.
            Container(
              width: d * 0.97,
              height: d * 0.97,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(color: color1.withValues(alpha: 0.45), blurRadius: d * 0.08),
                  BoxShadow(color: Colors.black.withValues(alpha: 0.5), blurRadius: d * 0.06, offset: Offset(0, d * 0.03)),
                ],
              ),
            ),
            // The cover fills the whole record.
            ClipOval(child: Cover(track: track, size: d * 0.97, radius: 0)),
            CustomPaint(size: Size.square(d), painter: _PictureDiscPainter(color1, color2)),
            // Center: small clear label and spindle hole.
            Container(
              width: d * 0.16,
              height: d * 0.16,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.black.withValues(alpha: 0.35),
                border: Border.all(color: Colors.white.withValues(alpha: 0.35), width: 1.2),
              ),
            ),
            Container(
              width: d * 0.035,
              height: d * 0.035,
              decoration: BoxDecoration(shape: BoxShape.circle, color: base, border: Border.all(color: Colors.white38)),
            ),
          ],
        ),
      ),
    );
  }
}

/// Grooves, light sheen and rim drawn over the printed cover.
class _PictureDiscPainter extends CustomPainter {
  _PictureDiscPainter(this.c1, this.c2);
  final Color c1, c2;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.width / 2 * 0.97;
    // Slight darkening toward the edge, like light falling off a real disc.
    canvas.drawCircle(c, r, Paint()
      ..shader = ui.Gradient.radial(c, r, [Colors.transparent, Colors.black.withValues(alpha: 0.35)], [0.55, 1]));
    // Grooves.
    final groove = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = max(0.6, r / 240);
    for (var i = 0; i < 38; i++) {
      final rr = r * (0.2 + i * 0.021);
      groove.color = (i.isEven ? Colors.black : Colors.white).withValues(alpha: i.isEven ? 0.16 : 0.07);
      canvas.drawCircle(c, rr, groove);
    }
    // Track gaps.
    for (final f in [0.45, 0.64, 0.82]) {
      canvas.drawCircle(c, r * f, Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = r / 110
        ..color = Colors.black.withValues(alpha: 0.35));
    }
    // Light catching the grooves.
    canvas.drawCircle(c, r, Paint()
      ..shader = ui.Gradient.sweep(c, [
        Colors.white.withValues(alpha: 0),
        Colors.white.withValues(alpha: 0.18),
        Colors.white.withValues(alpha: 0),
        Colors.white.withValues(alpha: 0),
        Colors.white.withValues(alpha: 0.12),
        Colors.white.withValues(alpha: 0),
      ], [0, 0.07, 0.17, 0.5, 0.57, 0.67]));
    // Neon edge.
    canvas.drawCircle(c, r, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = r / 55
      ..shader = ui.Gradient.sweep(c, [c1, c2, c1], [0, 0.5, 1]));
  }

  @override
  bool shouldRepaint(covariant _PictureDiscPainter old) => old.c1 != c1 || old.c2 != c2;
}

// ------------------------------------------------- animated cover styles ---

/// Gives [builder] a time value (0..1, one loop every 12 s) that only moves
/// while the music plays, so the cover freezes on pause.
class _Animated extends StatefulWidget {
  const _Animated({required this.builder});
  final Widget Function(BuildContext context, double t) builder;

  @override
  State<_Animated> createState() => _AnimatedState();
}

class _AnimatedState extends State<_Animated> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(seconds: 12));

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final playing = context.select<PlayerService, bool>((p) => p.playing);
    if (playing && !_c.isAnimating) _c.repeat();
    if (!playing && _c.isAnimating) _c.stop();
    return AnimatedBuilder(animation: _c, builder: (ctx, _) => widget.builder(ctx, _c.value));
  }
}

typedef _PainterBuilder = CustomPainter Function(double t, Color c1, Color c2);

/// The cover in the middle, with light painted behind ([back]) and over ([front]) it.
class _Painted extends StatelessWidget {
  const _Painted({required this.size, required this.coverScale, this.back, this.front, this.square = false});
  final double size;
  final double coverScale;
  final _PainterBuilder? back, front;

  /// Square cover (tunnel) instead of a round one.
  final bool square;

  @override
  Widget build(BuildContext context) {
    final p = context.watch<PlayerService>();
    final s = context.watch<SettingsService>();
    final d = size * 1.06;
    final cover = d * coverScale;
    final art = square
        ? DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: s.primary.withValues(alpha: 0.8), width: 1.5),
              boxShadow: [BoxShadow(color: s.primary.withValues(alpha: 0.4), blurRadius: 22)],
            ),
            child: Cover(track: p.current, size: cover, radius: 9),
          )
        : ClipOval(child: Cover(track: p.current, size: cover, radius: 0));
    return SizedBox.square(
      dimension: d,
      child: _Animated(
        builder: (_, t) => Stack(alignment: Alignment.center, children: [
          if (back != null) CustomPaint(size: Size.square(d), painter: back!(t, s.primary, s.secondary)),
          art,
          if (front != null) CustomPaint(size: Size.square(d), painter: front!(t, s.primary, s.secondary)),
        ]),
      ),
    );
  }
}

/// "Cristal": the cover printed on a floating pane of glass with a neon edge,
/// slowly tilting in 3D while a reflection slides across it.
class _GlassCard extends StatelessWidget {
  const _GlassCard({required this.size});
  final double size;

  @override
  Widget build(BuildContext context) {
    final p = context.watch<PlayerService>();
    final s = context.watch<SettingsService>();
    final w = size * 0.8;
    final r = BorderRadius.circular(26);
    return SizedBox.square(
      dimension: size * 1.06,
      child: _Animated(builder: (_, t) {
        final a = t * 2 * pi;
        final shine = (t * 3) % 1; // the reflection crosses three times per loop
        return Center(
          child: Transform(
            alignment: Alignment.center,
            transform: Matrix4.identity()
              ..setEntry(3, 2, 0.0015)
              ..translateByDouble(0, sin(a * 2) * 6, 0, 1)
              ..rotateY(sin(a) * 0.3)
              ..rotateX(cos(a * 2) * 0.08),
            child: Container(
              width: w,
              height: w,
              decoration: BoxDecoration(
                borderRadius: r,
                border: Border.all(color: s.primary.withValues(alpha: 0.85), width: 1.6),
                boxShadow: [
                  BoxShadow(color: s.primary.withValues(alpha: 0.45), blurRadius: 26),
                  BoxShadow(color: Colors.black.withValues(alpha: 0.5), blurRadius: 30, offset: const Offset(0, 18)),
                ],
              ),
              child: ClipRRect(
                borderRadius: r,
                child: Stack(fit: StackFit.expand, children: [
                  Opacity(opacity: 0.88, child: Cover(track: p.current, size: w, radius: 0)),
                  // Glass: lighter at the top left, clear below.
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [Colors.white.withValues(alpha: 0.32), Colors.white.withValues(alpha: 0.04), s.primary.withValues(alpha: 0.12)],
                        stops: const [0, 0.5, 1],
                      ),
                    ),
                  ),
                  // Moving reflection band.
                  Transform.translate(
                    offset: Offset((shine * 2.6 - 1.3) * w, 0),
                    child: Transform.rotate(
                      angle: 0.5,
                      child: Center(
                        child: Container(
                          width: w * 0.22,
                          height: w * 2,
                          decoration: BoxDecoration(
                            gradient: LinearGradient(colors: [
                              Colors.white.withValues(alpha: 0),
                              Colors.white.withValues(alpha: 0.28),
                              Colors.white.withValues(alpha: 0),
                            ]),
                          ),
                        ),
                      ),
                    ),
                  ),
                ]),
              ),
            ),
          ),
        );
      }),
    );
  }
}

/// "Túnel": square frames flying out of the cover into the distance, like
/// looking up through concrete beams.
class _TunnelPainter extends CustomPainter {
  _TunnelPainter(this.t, this.c1, this.c2);
  final double t;
  final Color c1, c2;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final full = size.width;
    const inner = 0.46; // cover size, as a share of the box
    // Perspective lines from the cover's corners and sides to the edge.
    final rail = Paint()
      ..strokeWidth = 1
      ..color = Colors.white.withValues(alpha: 0.18);
    for (var i = 0; i < 8; i++) {
      final ang = i * pi / 4 + pi / 4;
      final k = i.isEven ? sqrt2 : 1.0; // corners sit farther out
      final from = c + Offset(cos(ang), sin(ang)) * (full * inner / 2 * k);
      final to = c + Offset(cos(ang), sin(ang)) * (full / 2 * k);
      canvas.drawLine(from, to, rail);
    }
    // Frames: born at the cover, growing and fading toward the edge.
    const n = 9;
    for (var i = 0; i < n; i++) {
      final f = (i / n + t * 3) % 1;
      final side = full * (inner + (1 - inner) * pow(f, 1.4));
      final alpha = sin(pi * f) * 0.75;
      canvas.save();
      canvas.translate(c.dx, c.dy);
      canvas.rotate(f * 0.35);
      final rect = Rect.fromCenter(center: Offset.zero, width: side, height: side);
      final rr = RRect.fromRectAndRadius(rect, Radius.circular(side * 0.04));
      canvas.drawRRect(rr, Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2 + f * 6
        ..color = Color.lerp(c1, c2, f)!.withValues(alpha: alpha * 0.35)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5));
      canvas.drawRRect(rr, Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1 + f * 2
        ..color = Colors.white.withValues(alpha: alpha * 0.7));
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _TunnelPainter old) => old.t != t || old.c1 != c1 || old.c2 != c2;
}

/// "Eclipse": the cover is the moon in front of the sun. A pulsing corona,
/// rays of light, and a bright "diamond ring" running around the edge.
class _EclipsePainter extends CustomPainter {
  _EclipsePainter(this.t, this.c1, this.c2);
  final double t;
  final Color c1, c2;

  static const coverShare = 0.46;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.width / 2;
    final moon = r * coverShare;
    final a = t * 2 * pi;
    final pulse = 0.85 + 0.15 * sin(a * 6);
    // Corona.
    canvas.drawCircle(c, r, Paint()
      ..shader = ui.Gradient.radial(c, r * 0.95 * pulse, [
        Colors.white.withValues(alpha: 0.9),
        c1.withValues(alpha: 0.55),
        c2.withValues(alpha: 0.15),
        Colors.transparent,
      ], [coverShare, coverShare + 0.08, 0.7, 1]));
    // Rays of different lengths that breathe.
    for (var i = 0; i < 60; i++) {
      final ang = i * 2 * pi / 60 + a * 0.2;
      final len = 0.1 + 0.18 * (0.5 + 0.5 * sin(a * 3 + i * 1.7));
      final p1 = c + Offset(cos(ang), sin(ang)) * (moon * 1.04);
      final p2 = c + Offset(cos(ang), sin(ang)) * (moon + r * len);
      canvas.drawLine(p1, p2, Paint()
        ..strokeWidth = i.isEven ? 1.6 : 0.8
        ..color = Colors.white.withValues(alpha: 0.35));
    }
    // The diamond ring: a burst of light sliding around the rim.
    final spot = c + Offset(cos(a), sin(a)) * moon;
    canvas.drawCircle(spot, r * 0.12, Paint()
      ..color = Colors.white.withValues(alpha: 0.8)
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, r * 0.08));
    canvas.drawCircle(spot, r * 0.025, Paint()..color = Colors.white);
    // Lens flare streak.
    canvas.drawLine(spot - Offset(r * 0.35, 0), spot + Offset(r * 0.35, 0), Paint()
      ..strokeWidth = 2
      ..shader = ui.Gradient.linear(spot - Offset(r * 0.35, 0), spot + Offset(r * 0.35, 0),
          [Colors.transparent, Colors.white, Colors.transparent]));
  }

  @override
  bool shouldRepaint(covariant _EclipsePainter old) => old.t != t || old.c1 != c1 || old.c2 != c2;
}

/// Dark edge over the cover, so it reads as the moon's shadow.
class _EclipseRimPainter extends CustomPainter {
  _EclipseRimPainter(this.t, this.c1, this.c2);
  final double t;
  final Color c1, c2;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final moon = size.width / 2 * _EclipsePainter.coverShare;
    canvas.drawCircle(c, moon, Paint()
      ..shader = ui.Gradient.radial(c, moon, [Colors.transparent, Colors.black.withValues(alpha: 0.55)], [0.7, 1]));
  }

  @override
  bool shouldRepaint(covariant _EclipseRimPainter old) => false;
}

/// Orbit draws its core glow behind the cover.
class _OrbitGlowPainter extends CustomPainter {
  _OrbitGlowPainter(this.t, this.c1, this.c2);
  final double t;
  final Color c1, c2;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.width / 2;
    canvas.drawCircle(c, r * 0.5, Paint()
      ..shader = ui.Gradient.radial(c, r * 0.5, [Colors.white.withValues(alpha: 0.55), Colors.transparent], [0.7, 1]));
  }

  @override
  bool shouldRepaint(covariant _OrbitGlowPainter old) => false;
}

/// Atom: tilted orbits with particles of light circling a glowing core,
/// over a field of twinkling dust.
class _OrbitPainter extends CustomPainter {
  _OrbitPainter(this.t, this.c1, this.c2);
  final double t;
  final Color c1, c2;

  static final _dust = List.generate(70, (i) {
    final rnd = Random(i * 7919);
    return (rnd.nextDouble() * 2 * pi, 0.25 + rnd.nextDouble() * 0.75, rnd.nextDouble());
  });

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.width / 2;
    final a = t * 2 * pi;

    // Twinkling dust.
    for (final (ang, dist, phase) in _dust) {
      final twinkle = 0.3 + 0.7 * (0.5 + 0.5 * sin(a * 4 + phase * 2 * pi));
      final pos = c + Offset(cos(ang + a * 0.1), sin(ang + a * 0.1)) * (r * dist);
      canvas.drawCircle(pos, 0.6 + phase * 1.2, Paint()..color = Colors.white.withValues(alpha: 0.5 * twinkle));
    }

    // Core flare.
    canvas.drawCircle(c, r * 0.24, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..color = Colors.white.withValues(alpha: 0.85)
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, r * 0.02));

    // Three tilted orbits, each with a particle and a short tail.
    const tilts = [0.0, pi / 3, 2 * pi / 3];
    const speeds = [1.0, -1.4, 1.8];
    for (var i = 0; i < 3; i++) {
      canvas.save();
      canvas.translate(c.dx, c.dy);
      canvas.rotate(tilts[i] + a * 0.15);
      final rect = Rect.fromCenter(center: Offset.zero, width: r * 1.8, height: r * 0.62);
      final col = i == 1 ? c2 : c1;
      canvas.drawOval(rect, Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4
        ..color = col.withValues(alpha: 0.35)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, 4));
      canvas.drawOval(rect, Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = Colors.white.withValues(alpha: 0.7));
      final pa = a * speeds[i] * 2 + i * 2.1;
      for (var k = 0; k < 8; k++) {
        final q = pa - k * 0.06 * speeds[i].sign;
        final pos = Offset(cos(q) * rect.width / 2, sin(q) * rect.height / 2);
        canvas.drawCircle(pos, r * (0.03 - k * 0.003), Paint()
          ..color = Colors.white.withValues(alpha: 1 - k / 8)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, r * 0.015));
      }
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _OrbitPainter old) => old.t != t || old.c1 != c1 || old.c2 != c2;
}
