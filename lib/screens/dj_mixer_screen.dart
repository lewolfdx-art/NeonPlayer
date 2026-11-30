import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../models/track.dart';
import '../services/dj_mixer.dart';
import '../services/library_service.dart';
import '../services/player_service.dart';
import '../services/settings_service.dart';
import '../widgets/background.dart';
import '../widgets/common.dart';
import '../widgets/cover_art.dart';
import '../widgets/visualizer.dart';

/// NeonPlayer's two-deck mixer. Opens sideways and takes over the audio until
/// it's closed.
class DjMixerScreen extends StatefulWidget {
  const DjMixerScreen({super.key});

  static Future<void> open(BuildContext context) =>
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => const DjMixerScreen()));

  @override
  State<DjMixerScreen> createState() => _DjMixerScreenState();
}

class _DjMixerScreenState extends State<DjMixerScreen> {
  late final DjMixer _mixer;
  late final PlayerService _player;

  @override
  void initState() {
    super.initState();
    SystemChrome.setPreferredOrientations([DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    _player = context.read<PlayerService>();
    final wasCurrent = _player.current;
    final next = _player.upNext;
    _player.pause();
    _player.externalAudio = true;
    _mixer = DjMixer(_player.analyzer);
    // Start with something on the decks: what was playing, and what's next.
    if (wasCurrent != null) _mixer.a.load(wasCurrent);
    if (next.isNotEmpty) _mixer.b.load(next.first);
  }

  @override
  void dispose() {
    _player.externalAudio = false;
    _mixer.shutdown();
    _mixer.dispose();
    SystemChrome.setPreferredOrientations(DeviceOrientation.values);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider.value(
      value: _mixer,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: Stack(children: [
          const AppBackground(),
          // Extra darkness so the console stays readable over any background.
          const ColoredBox(color: Color(0xC4000000), child: SizedBox.expand()),
          SafeArea(child: _Console(player: _player)),
        ]),
      ),
    );
  }
}

class _Console extends StatelessWidget {
  const _Console({required this.player});
  final PlayerService player;

  @override
  Widget build(BuildContext context) {
    final m = context.watch<DjMixer>();
    final s = context.watch<SettingsService>();
    final ca = s.primary, cb = s.secondary;
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 4, 8, 6),
      child: Column(children: [
        // Top: both waveforms, facing each other.
        SizedBox(
          height: 50,
          child: Row(children: [
            Expanded(child: _DeckHeader(deck: m.a, color: ca, mirrored: false)),
            IconButton(
              tooltip: 'Cerrar mezclador',
              icon: const Icon(Icons.close_rounded),
              onPressed: () => Navigator.pop(context),
            ),
            Expanded(child: _DeckHeader(deck: m.b, color: cb, mirrored: true)),
          ]),
        ),
        // Middle: faders, turntables and the mixing strip.
        Expanded(
          child: LayoutBuilder(builder: (context, c) {
            // Compact: the records leave room around them for the controls.
            final disc = min(c.maxHeight * 0.86, (c.maxWidth - 92 - 240) / 2).clamp(90.0, 280.0);
            return Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                _VerticalFader(value: m.a.volume, color: ca, label: 'VOL', onChanged: m.a.setVolume),
                _Turntable(deck: m.a, color: ca, accent: cb, size: disc),
                Expanded(child: _CenterStrip(mixer: m, player: player, ca: ca, cb: cb)),
                _Turntable(deck: m.b, color: cb, accent: ca, size: disc),
                _VerticalFader(value: m.b.volume, color: cb, label: 'VOL', onChanged: m.b.setVolume),
              ],
            );
          }),
        ),
        const SizedBox(height: 4),
        // Bottom: pads for each deck around the crossfader.
        SizedBox(
          height: 46,
          child: Row(children: [
            Expanded(child: _Pads(deck: m.a, other: m.b, color: ca)),
            SizedBox(width: 170, child: _Crossfader(mixer: m, ca: ca, cb: cb)),
            Expanded(child: _Pads(deck: m.b, other: m.a, color: cb)),
          ]),
        ),
      ]),
    );
  }
}

// ------------------------------------------------------------------ header ---

class _DeckHeader extends StatelessWidget {
  const _DeckHeader({required this.deck, required this.color, required this.mirrored});
  final Deck deck;
  final Color color;
  final bool mirrored;

  @override
  Widget build(BuildContext context) {
    final remaining = deck.duration - deck.position;
    final peaks = deck.analysis?.peaks ?? const <double>[];
    final progress = deck.durSec <= 0 ? 0.0 : (deck.posSec / deck.durSec).clamp(0.0, 1.0);
    final title = deck.loading ? 'Cargando…' : (deck.error ?? deck.track?.title ?? 'Toca el disco para cargar una canción');
    return Column(
      crossAxisAlignment: mirrored ? CrossAxisAlignment.end : CrossAxisAlignment.start,
      children: [
        Row(children: [
          Expanded(
            child: Text(title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: mirrored ? TextAlign.right : TextAlign.left,
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
          ),
          const SizedBox(width: 8),
          Text('-${fmt(remaining.isNegative ? Duration.zero : remaining)}',
              style: TextStyle(fontSize: 12, color: color, fontFeatures: const [ui.FontFeature.tabularFigures()])),
        ]),
        const SizedBox(height: 2),
        Expanded(
          child: LayoutBuilder(builder: (context, c) {
            void seek(Offset o) {
              if (deck.durSec > 0) deck.seek((o.dx / c.maxWidth).clamp(0.0, 1.0) * deck.durSec);
            }

            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapUp: (d) => seek(d.localPosition),
              onHorizontalDragUpdate: (d) => seek(d.localPosition),
              child: CustomPaint(
                size: Size(c.maxWidth, c.maxHeight),
                painter: _MiniWave(peaks, progress, color),
              ),
            );
          }),
        ),
      ],
    );
  }
}

class _MiniWave extends CustomPainter {
  _MiniWave(this.peaks, this.progress, this.color);
  final List<double> peaks;
  final double progress;
  final Color color;

  @override
  void paint(Canvas canvas, Size s) {
    final mid = s.height / 2;
    final played = Paint()..color = color;
    final rest = Paint()..color = color.withValues(alpha: 0.28);
    if (peaks.isEmpty) {
      canvas.drawLine(Offset(0, mid), Offset(s.width, mid), rest..strokeWidth = 1);
    } else {
      const step = 2.5;
      final n = (s.width / step).floor();
      for (var i = 0; i < n; i++) {
        final v = peaks[(i * peaks.length / n).floor().clamp(0, peaks.length - 1)];
        final h = max(1.0, v * s.height * 0.95);
        canvas.drawRect(Rect.fromLTWH(i * step, mid - h / 2, 1.6, h), i / n <= progress ? played : rest);
      }
    }
    final x = progress * s.width;
    canvas.drawLine(Offset(x, 0), Offset(x, s.height), Paint()
      ..color = Colors.white
      ..strokeWidth = 1.5);
  }

  @override
  bool shouldRepaint(covariant _MiniWave o) => o.progress != progress || o.peaks != peaks || o.color != color;
}

// --------------------------------------------------------------- turntable ---

class _Turntable extends StatefulWidget {
  const _Turntable({required this.deck, required this.color, required this.accent, required this.size});
  final Deck deck;
  final Color color, accent;
  final double size;

  @override
  State<_Turntable> createState() => _TurntableState();
}

class _TurntableState extends State<_Turntable> {
  double? _lastAngle;

  double _angle(Offset local) {
    final c = Offset(widget.size / 2, widget.size / 2);
    return atan2(local.dy - c.dy, local.dx - c.dx);
  }

  @override
  Widget build(BuildContext context) {
    final deck = widget.deck;
    final size = widget.size;
    final bpm = deck.bpm;
    return GestureDetector(
      onTap: deck.loaded ? null : () => _pickSong(context, deck),
      onLongPress: () => _pickSong(context, deck),
      onPanStart: (d) => _lastAngle = _angle(d.localPosition),
      onPanUpdate: (d) {
        final a = _angle(d.localPosition);
        var delta = a - (_lastAngle ?? a);
        if (delta > pi) delta -= 2 * pi;
        if (delta < -pi) delta += 2 * pi;
        _lastAngle = a;
        // One full turn of a 33 rpm record is 1.8 s of music.
        deck.jog(delta / (2 * pi) * 1.8);
      },
      onPanEnd: (_) => deck.jogEnd(),
      child: SizedBox.square(
        dimension: size,
        child: Stack(alignment: Alignment.center, children: [
          PictureDisc(track: deck.track, size: size * 0.88, playing: deck.playing, color1: widget.color, color2: widget.accent),
          CustomPaint(size: Size.square(size), painter: _BeatRing(deck.beatIndex, deck.playing, widget.color)),
          // BPM readout in the middle of the record (it doesn't spin).
          Container(
            width: size * 0.3,
            height: size * 0.3,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.black.withValues(alpha: 0.72),
              border: Border.all(color: widget.color, width: 1.5),
            ),
            child: deck.loaded
                ? FittedBox(
                    child: Padding(
                      padding: const EdgeInsets.all(6),
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        Text(bpm == null ? '—' : bpm.toStringAsFixed(1),
                            style: const TextStyle(fontWeight: FontWeight.w800, fontFeatures: [ui.FontFeature.tabularFigures()])),
                        Text('BPM', style: TextStyle(fontSize: 9, color: widget.color, letterSpacing: 1.5)),
                      ]),
                    ),
                  )
                : Icon(Icons.add_rounded, color: widget.color),
          ),
        ]),
      ),
    );
  }

}

/// Opens the song list and loads the chosen song on [deck].
Future<void> _pickSong(BuildContext context, Deck deck) async {
  final picked = await showModalBottomSheet<Track>(
    context: context,
    isScrollControlled: true,
    builder: (_) => const FractionallySizedBox(heightFactor: 0.92, child: _SongPicker()),
  );
  if (picked != null) await deck.load(picked);
}

/// 16 lights around the record, one per beat: the running light shows where
/// the song is inside a 4-bar phrase.
class _BeatRing extends CustomPainter {
  _BeatRing(this.beat, this.playing, this.color);
  final int beat;
  final bool playing;
  final Color color;

  @override
  void paint(Canvas canvas, Size s) {
    final c = s.center(Offset.zero);
    final r = s.width / 2 - 4;
    for (var i = 0; i < 16; i++) {
      final a = -pi / 2 + i * pi / 8;
      final p = c + Offset(cos(a), sin(a)) * r;
      final on = playing && i == beat;
      final major = i % 4 == 0;
      if (on) {
        canvas.drawCircle(p, 7, Paint()
          ..color = color
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6));
      }
      canvas.drawCircle(p, major ? 3.2 : 2.2, Paint()..color = on ? Colors.white : color.withValues(alpha: major ? 0.55 : 0.28));
    }
  }

  @override
  bool shouldRepaint(covariant _BeatRing o) => o.beat != beat || o.playing != playing || o.color != color;
}

class _SongPicker extends StatefulWidget {
  const _SongPicker();

  @override
  State<_SongPicker> createState() => _SongPickerState();
}

class _SongPickerState extends State<_SongPicker> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final lib = context.watch<LibraryService>();
    final songs = lib.search(_q);
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
        child: TextField(
          onChanged: (v) => setState(() => _q = v),
          decoration: const InputDecoration(hintText: 'Buscar canción para cargar…', prefixIcon: Icon(Icons.search), isDense: true),
        ),
      ),
      Expanded(
        child: ListView.builder(
          itemExtent: 58,
          itemCount: songs.length,
          itemBuilder: (_, i) => ListTile(
            leading: Cover(track: songs[i], size: 40),
            title: Text(songs[i].title, maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: Text(songs[i].artist, maxLines: 1, overflow: TextOverflow.ellipsis),
            onTap: () => Navigator.pop(context, songs[i]),
          ),
        ),
      ),
    ]);
  }
}

// ------------------------------------------------------------ center strip ---

class _CenterStrip extends StatelessWidget {
  const _CenterStrip({required this.mixer, required this.player, required this.ca, required this.cb});
  final DjMixer mixer;
  final PlayerService player;
  final Color ca, cb;

  @override
  Widget build(BuildContext context) {
    final s = context.watch<SettingsService>();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Row(children: [
        _EqColumn(deck: mixer.a, color: ca),
        Expanded(
          child: Column(children: [
            Expanded(child: ClipRect(child: Visualizer(player: player, settings: s, style: VisualizerStyle.wave))),
            _TempoRow(mixer: mixer, ca: ca, cb: cb),
          ]),
        ),
        _EqColumn(deck: mixer.b, color: cb),
      ]),
    );
  }
}

class _TempoRow extends StatelessWidget {
  const _TempoRow({required this.mixer, required this.ca, required this.cb});
  final DjMixer mixer;
  final Color ca, cb;

  @override
  Widget build(BuildContext context) {
    Widget nudge(Deck d, Color c) => SizedBox(
          width: 48,
          child: _Knob(
            label: 'TEMPO',
            value: d.pitch / 0.16,
            color: c,
            size: 30,
            onChanged: (v) => d.setPitch(v * 0.16),
          ),
        );
    return Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [nudge(mixer.a, ca), nudge(mixer.b, cb)]);
  }
}

class _EqColumn extends StatelessWidget {
  const _EqColumn({required this.deck, required this.color});
  final Deck deck;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 44,
      child: Column(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
        _Knob(label: 'AGUD', value: deck.high, color: color, onChanged: (v) => deck.setEq(high: v)),
        _Knob(label: 'MED', value: deck.mid, color: color, onChanged: (v) => deck.setEq(mid: v)),
        _Knob(label: 'BAJO', value: deck.low, color: color, onChanged: (v) => deck.setEq(low: v)),
        _Knob(label: 'FILTRO', value: deck.filter, color: color, onChanged: deck.setFilter),
      ]),
    );
  }
}

/// Round knob: drag up/down to turn, double-tap to return to the center.
class _Knob extends StatelessWidget {
  const _Knob({required this.label, required this.value, required this.color, required this.onChanged, this.size = 30});
  final String label;
  final double value; // -1..1
  final Color color;
  final ValueChanged<double> onChanged;
  final double size;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onDoubleTap: () => onChanged(0),
      onVerticalDragUpdate: (d) => onChanged((value - d.delta.dy / 70).clamp(-1.0, 1.0)),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        CustomPaint(size: Size.square(size), painter: _KnobPainter(value, color)),
        Text(label, style: const TextStyle(fontSize: 8, letterSpacing: 0.5)),
      ]),
    );
  }
}

class _KnobPainter extends CustomPainter {
  _KnobPainter(this.v, this.color);
  final double v;
  final Color color;

  @override
  void paint(Canvas canvas, Size s) {
    final c = s.center(Offset.zero);
    final r = s.width / 2;
    const span = 1.5 * pi; // the knob turns through 270°
    const start = 0.75 * pi;
    final rect = Rect.fromCircle(center: c, radius: r - 2);
    canvas.drawArc(rect, start, span, false, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round
      ..color = color.withValues(alpha: 0.22));
    // The lit arc grows from 12 o'clock towards the knob's position.
    canvas.drawArc(rect, -pi / 2, v * span / 2, false, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round
      ..color = color);
    canvas.drawCircle(c, r - 6, Paint()..color = const Color(0xFF1A1826));
    final a = -pi / 2 + v * span / 2;
    canvas.drawLine(c + Offset(cos(a), sin(a)) * (r * 0.2), c + Offset(cos(a), sin(a)) * (r - 7), Paint()
      ..color = Colors.white
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round);
  }

  @override
  bool shouldRepaint(covariant _KnobPainter o) => o.v != v || o.color != color;
}

// ------------------------------------------------------------------ faders ---

class _VerticalFader extends StatelessWidget {
  const _VerticalFader({required this.value, required this.color, required this.label, required this.onChanged});
  final double value;
  final Color color;
  final String label;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 40,
      child: Column(children: [
        Expanded(
          child: LayoutBuilder(builder: (context, c) {
            void set(Offset o) => onChanged(1 - (o.dy / c.maxHeight).clamp(0.0, 1.0));
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapDown: (d) => set(d.localPosition),
              onVerticalDragUpdate: (d) => set(d.localPosition),
              child: CustomPaint(size: Size(40, c.maxHeight), painter: _FaderPainter(value, color)),
            );
          }),
        ),
        Text(label, style: const TextStyle(fontSize: 8, letterSpacing: 0.5)),
      ]),
    );
  }
}

class _FaderPainter extends CustomPainter {
  _FaderPainter(this.v, this.color);
  final double v;
  final Color color;

  @override
  void paint(Canvas canvas, Size s) {
    final x = s.width / 2;
    final y = (1 - v) * (s.height - 14) + 7;
    final track = RRect.fromLTRBR(x - 3, 4, x + 3, s.height - 4, const Radius.circular(3));
    canvas.drawRRect(track, Paint()..color = color.withValues(alpha: 0.2));
    canvas.drawRRect(RRect.fromLTRBR(x - 3, y, x + 3, s.height - 4, const Radius.circular(3)), Paint()..color = color);
    final cap = RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(x, y), width: 30, height: 13), const Radius.circular(3));
    canvas.drawRRect(cap, Paint()
      ..color = color.withValues(alpha: 0.6)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6));
    canvas.drawRRect(cap, Paint()..color = const Color(0xFFE8E8EE));
    canvas.drawLine(Offset(x - 12, y), Offset(x + 12, y), Paint()
      ..color = Colors.black
      ..strokeWidth = 1.5);
  }

  @override
  bool shouldRepaint(covariant _FaderPainter o) => o.v != v || o.color != color;
}

class _Crossfader extends StatelessWidget {
  const _Crossfader({required this.mixer, required this.ca, required this.cb});
  final DjMixer mixer;
  final Color ca, cb;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10),
      child: LayoutBuilder(builder: (context, c) {
        void set(Offset o) => mixer.setCrossfader((o.dx / c.maxWidth).clamp(0.0, 1.0) * 2 - 1);
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (d) => set(d.localPosition),
          onHorizontalDragUpdate: (d) => set(d.localPosition),
          onDoubleTap: () => mixer.setCrossfader(0),
          child: CustomPaint(size: Size(c.maxWidth, c.maxHeight), painter: _XfadePainter(mixer.crossfader, ca, cb)),
        );
      }),
    );
  }
}

class _XfadePainter extends CustomPainter {
  _XfadePainter(this.v, this.ca, this.cb);
  final double v;
  final Color ca, cb;

  @override
  void paint(Canvas canvas, Size s) {
    final y = s.height / 2;
    final track = RRect.fromLTRBR(0, y - 3, s.width, y + 3, const Radius.circular(3));
    final shader = ui.Gradient.linear(Offset.zero, Offset(s.width, 0), [ca, cb]);
    canvas.drawRRect(track, Paint()..shader = shader);
    final x = (v + 1) / 2 * (s.width - 26) + 13;
    final cap = RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(x, y), width: 26, height: 34), const Radius.circular(4));
    canvas.drawRRect(cap, Paint()
      ..color = Color.lerp(ca, cb, (v + 1) / 2)!.withValues(alpha: 0.7)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8));
    canvas.drawRRect(cap, Paint()..color = const Color(0xFFE8E8EE));
    canvas.drawLine(Offset(x, y - 11), Offset(x, y + 11), Paint()
      ..color = Colors.black
      ..strokeWidth = 2);
  }

  @override
  bool shouldRepaint(covariant _XfadePainter o) => o.v != v || o.ca != ca || o.cb != cb;
}

// -------------------------------------------------------------------- pads ---

class _Pads extends StatelessWidget {
  const _Pads({required this.deck, required this.other, required this.color});
  final Deck deck, other;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Row(children: [
      _Pad(icon: Icons.library_music_rounded, color: color, onTap: () => _pickSong(context, deck)),
      _Pad(icon: deck.playing ? Icons.pause_rounded : Icons.play_arrow_rounded, color: color, solid: true, onTap: deck.togglePlay),
      _Pad(text: 'CUE', color: color, onTap: deck.pressCue),
      _Pad(text: 'SYNC', color: color, onTap: () => deck.syncTo(other)),
      _Pad(text: 'LOOP', color: color, active: deck.loopOn, onTap: deck.toggleLoop),
      _Pad(text: 'ECO', color: color, active: deck.echo, onTap: deck.toggleEcho),
      _Pad(text: 'REV', color: color, active: deck.reverb, onTap: deck.toggleReverb),
    ]);
  }
}

class _Pad extends StatelessWidget {
  const _Pad({this.text, this.icon, required this.color, required this.onTap, this.active = false, this.solid = false});
  final String? text;
  final IconData? icon;
  final Color color;
  final VoidCallback onTap;
  final bool active, solid;

  @override
  Widget build(BuildContext context) {
    final lit = active || solid;
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2),
        child: GestureDetector(
          onTapDown: (_) {
            HapticFeedback.lightImpact();
            onTap();
          },
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(8),
              color: lit ? color : color.withValues(alpha: 0.12),
              border: Border.all(color: color.withValues(alpha: 0.7)),
              boxShadow: active ? [BoxShadow(color: color.withValues(alpha: 0.7), blurRadius: 12)] : null,
            ),
            child: icon != null
                ? Icon(icon, size: 20, color: lit ? Colors.black : Colors.white)
                : Text(text!, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: lit ? Colors.black : Colors.white)),
          ),
        ),
      ),
    );
  }
}
