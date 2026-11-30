import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/track.dart';
import '../services/player_service.dart';
import '../services/settings_service.dart';
import 'common.dart';

/// The big artwork on the "now playing" screen, in the style the user picked:
/// album carousel, spinning vinyl, or vinyl sliding out of its sleeve.
class NowPlayingCover extends StatelessWidget {
  const NowPlayingCover({super.key, required this.size});
  final double size;

  @override
  Widget build(BuildContext context) {
    final style = context.select<SettingsService, CoverStyle>((s) => s.coverStyle);
    final child = switch (style) {
      CoverStyle.carousel => _Carousel(size: size),
      CoverStyle.vinyl => _VinylDeck(size: size, withArm: true),
      CoverStyle.sleeve => _Sleeve(size: size),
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

// ------------------------------------------------------------------- vinyl ---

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

/// The record itself: grooves, cover as the center label, neon rim.
class _Record extends StatelessWidget {
  const _Record({required this.track, required this.size});
  final Track? track;
  final double size;

  @override
  Widget build(BuildContext context) {
    final s = context.watch<SettingsService>();
    final label = size * 0.4;
    return SizedBox.square(
      dimension: size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          CustomPaint(size: Size.square(size), painter: _RecordPainter(s.primary, s.secondary)),
          ClipOval(child: Cover(track: track, size: label, radius: 0)),
          // Spindle hole.
          Container(
            width: size * 0.035,
            height: size * 0.035,
            decoration: BoxDecoration(shape: BoxShape.circle, color: s.preset.base, border: Border.all(color: Colors.white24)),
          ),
        ],
      ),
    );
  }
}

class _RecordPainter extends CustomPainter {
  _RecordPainter(this.c1, this.c2);
  final Color c1, c2;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.width / 2;
    // Neon rim glow.
    canvas.drawCircle(c, r * 0.985, Paint()
      ..color = c1.withValues(alpha: 0.55)
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, r * 0.06));
    // Vinyl body.
    canvas.drawCircle(c, r * 0.97, Paint()
      ..shader = ui.Gradient.radial(c, r, [const Color(0xFF1B1B22), const Color(0xFF09090C)], [0.35, 1]));
    // Grooves.
    final groove = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = max(0.6, r / 220);
    for (var i = 0; i < 46; i++) {
      final rr = r * (0.24 + i * 0.0158);
      groove.color = Colors.white.withValues(alpha: i.isEven ? 0.05 : 0.025);
      canvas.drawCircle(c, rr, groove);
    }
    // A few brighter "track gaps".
    for (final f in [0.42, 0.6, 0.78]) {
      canvas.drawCircle(c, r * f, Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = r / 90
        ..color = Colors.black);
    }
    // Light catching the grooves (turns with the record, like the real thing).
    final sheen = Paint()
      ..shader = ui.Gradient.sweep(c, [
        Colors.white.withValues(alpha: 0),
        Colors.white.withValues(alpha: 0.13),
        Colors.white.withValues(alpha: 0),
        Colors.white.withValues(alpha: 0),
        c2.withValues(alpha: 0.12),
        Colors.white.withValues(alpha: 0),
      ], [0, 0.08, 0.2, 0.5, 0.58, 0.7]);
    canvas.drawCircle(c, r * 0.96, sheen);
    // Thin neon edge.
    canvas.drawCircle(c, r * 0.97, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = r / 70
      ..shader = ui.Gradient.sweep(c, [c1, c2, c1], [0, 0.5, 1]));
  }

  @override
  bool shouldRepaint(covariant _RecordPainter old) => old.c1 != c1 || old.c2 != c2;
}

/// Turntable view: spinning record with a tone arm that drops on play.
class _VinylDeck extends StatelessWidget {
  const _VinylDeck({required this.size, required this.withArm});
  final double size;
  final bool withArm;

  @override
  Widget build(BuildContext context) {
    final p = context.watch<PlayerService>();
    final record = size * 1.0;
    return SizedBox(
      width: size * 1.12,
      height: size * 1.06,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned(
            left: size * 0.02,
            top: size * 0.06,
            child: _Spinner(playing: p.playing, child: _Record(track: p.current, size: record)),
          ),
          if (withArm)
            Positioned(
              right: 0,
              top: 0,
              child: TweenAnimationBuilder<double>(
                tween: Tween(end: p.playing ? 1 : 0),
                duration: const Duration(milliseconds: 600),
                curve: Curves.easeInOutCubic,
                builder: (_, v, _) => _ToneArm(size: size, down: v),
              ),
            ),
        ],
      ),
    );
  }
}

class _ToneArm extends StatelessWidget {
  const _ToneArm({required this.size, required this.down});
  final double size;
  final double down; // 0 = resting, 1 = on the record

  @override
  Widget build(BuildContext context) {
    final s = context.watch<SettingsService>();
    final w = size * 0.42, h = size * 0.78;
    return SizedBox(
      width: w,
      height: h,
      child: CustomPaint(painter: _ArmPainter(down, s.primary)),
    );
  }
}

class _ArmPainter extends CustomPainter {
  _ArmPainter(this.down, this.accent);
  final double down;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    final pivot = Offset(size.width * 0.78, size.width * 0.18);
    final angle = ui.lerpDouble(-0.12, 0.42, down)!; // swings onto the record
    canvas.save();
    canvas.translate(pivot.dx, pivot.dy);
    canvas.rotate(angle);
    final len = size.height * 0.82;
    final arm = Paint()
      ..color = const Color(0xFFE8E8EE)
      ..strokeWidth = size.width * 0.055
      ..strokeCap = StrokeCap.round;
    // Shadow.
    canvas.drawLine(const Offset(6, 8), Offset(6, len + 8), Paint()
      ..color = Colors.black.withValues(alpha: 0.45)
      ..strokeWidth = size.width * 0.06
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6));
    canvas.drawLine(Offset.zero, Offset(0, len * 0.86), arm);
    // Angled headshell with the needle.
    final head = Path()
      ..moveTo(-size.width * 0.05, len * 0.84)
      ..lineTo(size.width * 0.07, len * 0.84)
      ..lineTo(size.width * 0.02, len)
      ..lineTo(-size.width * 0.09, len)
      ..close();
    canvas.drawPath(head, Paint()..color = const Color(0xFFCFCFD8));
    canvas.drawCircle(Offset(-size.width * 0.035, len), size.width * 0.018, Paint()..color = accent);
    canvas.restore();
    // Pivot base.
    canvas.drawCircle(pivot, size.width * 0.13, Paint()..color = const Color(0xFF2A2A33));
    canvas.drawCircle(pivot, size.width * 0.085, Paint()..color = const Color(0xFFE8E8EE));
    canvas.drawCircle(pivot, size.width * 0.035, Paint()..color = accent);
  }

  @override
  bool shouldRepaint(covariant _ArmPainter old) => old.down != down || old.accent != accent;
}

// ------------------------------------------------------------------ sleeve ---

/// "Picture disc": a single vinyl record with the album cover printed across
/// the whole disc, grooves and shine on top, spinning while the music plays.
class _Sleeve extends StatelessWidget {
  const _Sleeve({required this.size});
  final double size;

  @override
  Widget build(BuildContext context) {
    final p = context.watch<PlayerService>();
    final s = context.watch<SettingsService>();
    return PictureDisc(track: p.current, size: size * 1.02, playing: p.playing, color1: s.primary, color2: s.secondary);
  }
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
