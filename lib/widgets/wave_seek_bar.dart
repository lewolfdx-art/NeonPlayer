import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../services/player_service.dart';
import '../services/settings_service.dart';
import 'common.dart';
import 'player_bar.dart';

/// Progress bar drawn as the song's own waveform: the played part glows in the
/// theme colors. Tap or drag to seek. Falls back to the plain slider until the
/// song's outline is ready.
class WaveSeekBar extends StatefulWidget {
  const WaveSeekBar({super.key});

  @override
  State<WaveSeekBar> createState() => _WaveSeekBarState();
}

class _WaveSeekBarState extends State<WaveSeekBar> {
  double? _drag; // 0..1 while dragging

  @override
  Widget build(BuildContext context) {
    final p = context.watch<PlayerService>();
    final s = context.watch<SettingsService>();
    final peaks = p.currentAnalysis?.peaks ?? const <double>[];
    if (peaks.isEmpty) return const SeekBar();

    final total = p.duration.inMilliseconds;
    final played = total <= 0 ? 0.0 : (_drag ?? p.position.inMilliseconds / total).clamp(0.0, 1.0);
    final small = Theme.of(context).textTheme.bodySmall?.copyWith(fontFeatures: const [ui.FontFeature.tabularFigures()]);
    final muted = Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.22);

    return Row(
      children: [
        SizedBox(width: 44, child: Text(fmt(Duration(milliseconds: (played * total).round())), style: small)),
        Expanded(
          child: LayoutBuilder(builder: (context, c) {
            double frac(Offset local) => (local.dx / c.maxWidth).clamp(0.0, 1.0);
            void seek(double f) => p.seek(Duration(milliseconds: (f * total).round()));
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapUp: (d) => seek(frac(d.localPosition)),
              onHorizontalDragStart: (d) => setState(() => _drag = frac(d.localPosition)),
              onHorizontalDragUpdate: (d) => setState(() => _drag = frac(d.localPosition)),
              onHorizontalDragEnd: (_) {
                if (_drag != null) seek(_drag!);
                setState(() => _drag = null);
              },
              child: SizedBox(
                height: 48,
                child: CustomPaint(
                  size: Size(c.maxWidth, 48),
                  painter: _WavePainter(peaks, played, s.primary, s.secondary, muted, dragging: _drag != null),
                ),
              ),
            );
          }),
        ),
        SizedBox(width: 44, child: Text(fmt(p.duration), style: small, textAlign: TextAlign.right)),
      ],
    );
  }
}

class _WavePainter extends CustomPainter {
  _WavePainter(this.peaks, this.played, this.c1, this.c2, this.muted, {required this.dragging});
  final List<double> peaks;
  final double played;
  final Color c1, c2, muted;
  final bool dragging;

  @override
  void paint(Canvas canvas, Size size) {
    const barW = 2.6, gap = 1.6;
    final n = max(8, (size.width / (barW + gap)).floor());
    final mid = size.height / 2;
    final playedPath = Path();
    final restPath = Path();
    for (var i = 0; i < n; i++) {
      // Resample the stored outline to the number of bars that fit.
      final v = peaks[(i * peaks.length / n).floor().clamp(0, peaks.length - 1)];
      final h = max(2.0, v * (size.height * 0.92));
      final x = i * (barW + gap);
      final r = RRect.fromRectAndRadius(Rect.fromLTWH(x, mid - h / 2, barW, h), const Radius.circular(1.3));
      ((x + barW / 2) / size.width <= played ? playedPath : restPath).addRRect(r);
    }
    canvas.drawPath(restPath, Paint()..color = muted);
    final shader = ui.Gradient.linear(Offset.zero, Offset(size.width, 0), [c1, c2]);
    canvas.drawPath(playedPath, Paint()
      ..shader = shader
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4));
    canvas.drawPath(playedPath, Paint()..shader = shader);
    // Playhead.
    final x = played * size.width;
    canvas.drawLine(Offset(x, 2), Offset(x, size.height - 2), Paint()
      ..color = Colors.white.withValues(alpha: dragging ? 1 : 0.85)
      ..strokeWidth = dragging ? 2.5 : 1.6);
  }

  @override
  bool shouldRepaint(covariant _WavePainter old) =>
      old.played != played || old.peaks != peaks || old.c1 != c1 || old.c2 != c2 || old.dragging != dragging;
}
