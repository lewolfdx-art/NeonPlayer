import 'dart:io';
import 'dart:math';
import 'dart:ui';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/track.dart';
import '../services/library_service.dart';
import '../services/player_service.dart';
import '../services/settings_service.dart';
import 'garden_art.dart';
import 'ringtone_maker.dart';
import 'track_editor.dart';

String fmt(Duration d) {
  final h = d.inHours;
  final m = d.inMinutes.remainder(60).toString().padLeft(h > 0 ? 2 : 1, '0');
  final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
  return h > 0 ? '$h:$m:$s' : '$m:$s';
}

/// Frosted glass panel used everywhere so text stays readable over any background.
class Glass extends StatelessWidget {
  const Glass({
    super.key,
    required this.child,
    this.radius = 18,
    this.padding = EdgeInsets.zero,
    this.opacity,
    this.blur = true,
  });
  final Widget child;
  final double radius;
  final EdgeInsets padding;
  final double? opacity;

  /// Real frosted blur is expensive: turn it off for items repeated in grids.
  final bool blur;

  @override
  Widget build(BuildContext context) {
    final s = context.watch<SettingsService>();
    final dark = s.preset.brightness == Brightness.dark;
    if (s.uiStyle == UiStyle.crystal) return _crystal(s, dark);
    if (s.uiStyle == UiStyle.garden) return _garden(s);
    final box = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: s.preset.base.withValues(alpha: opacity ?? (blur ? (dark ? 0.55 : 0.7) : (dark ? 0.72 : 0.82))),
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: s.primary.withValues(alpha: 0.18)),
      ),
      child: child,
    );
    if (!blur) return box;
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: BackdropFilter(filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18), child: box),
    );
  }

  /// Enchanted glass: clear pane with a warm sheen, a golden double frame and
  /// little flourishes with a flower in the corners.
  Widget _garden(SettingsService s) {
    final r = BorderRadius.circular(6);
    final box = Container(
      padding: padding,
      decoration: BoxDecoration(
        borderRadius: r,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Colors.white.withValues(alpha: 0.13),
            s.preset.base.withValues(alpha: opacity != null ? opacity! * 0.6 : 0.42),
            s.primary.withValues(alpha: 0.07),
          ],
          stops: const [0, 0.5, 1],
        ),
        border: Border.all(color: s.primary.withValues(alpha: 0.75), width: 1.1),
      ),
      child: child,
    );
    return DecoratedBox(
      decoration: BoxDecoration(borderRadius: r, boxShadow: [
        BoxShadow(color: s.primary.withValues(alpha: 0.22), blurRadius: 18, spreadRadius: -3),
      ]),
      child: CustomPaint(
        foregroundPainter: GardenFramePainter(s.primary, s.secondary),
        child: ClipRRect(
          borderRadius: r,
          child: blur ? BackdropFilter(filter: ImageFilter.blur(sigmaX: 8, sigmaY: 8), child: box) : box,
        ),
      ),
    );
  }

  /// Holographic glass: almost clear, a light reflection across the top,
  /// and a neon edge that glows, like a see-through phone screen.
  Widget _crystal(SettingsService s, bool dark) {
    final r = BorderRadius.circular(radius);
    final tint = s.preset.base.withValues(alpha: opacity != null ? opacity! * 0.5 : (dark ? 0.28 : 0.45));
    final box = Container(
      padding: padding,
      decoration: BoxDecoration(
        borderRadius: r,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color.alphaBlend(Colors.white.withValues(alpha: dark ? 0.14 : 0.3), tint),
            tint,
            Color.alphaBlend(s.primary.withValues(alpha: 0.06), tint),
          ],
          stops: const [0, 0.45, 1],
        ),
        border: Border.all(color: s.primary.withValues(alpha: 0.6), width: 1.2),
      ),
      child: child,
    );
    return DecoratedBox(
      // The glow sits outside the clip, so it can spill around the edge.
      decoration: BoxDecoration(borderRadius: r, boxShadow: [
        BoxShadow(color: s.primary.withValues(alpha: 0.28), blurRadius: 16, spreadRadius: -2),
      ]),
      child: ClipRRect(
        borderRadius: r,
        child: blur ? BackdropFilter(filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10), child: box) : box,
      ),
    );
  }
}

class Cover extends StatelessWidget {
  const Cover({super.key, required this.track, this.size = 48, this.radius = 8});
  final Track? track;
  final double size;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final path = track?.coverPath;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final placeholder = GeneratedCover(seed: _seedText, label: _label, size: size);
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: SizedBox.square(
        dimension: size,
        child: path != null
            ? Image.file(File(path), fit: BoxFit.cover, cacheWidth: (size * dpr).round(), gaplessPlayback: true,
                errorBuilder: (_, _, _) => placeholder)
            : placeholder,
      ),
    );
  }

  String get _seedText => coverSeed(track);
  String get _label => coverLabel(track);
}

String coverSeed(Track? t) {
  if (t == null) return 'neon';
  return t.album != 'Álbum desconocido' ? '${t.artist}|${t.album}' : '${t.artist}|${t.title}';
}

String coverLabel(Track? t) {
  if (t == null) return '';
  final src = (t.artist != 'Artista desconocido' ? t.artist : t.title).trim();
  return src.runes.isEmpty ? '' : String.fromCharCode(src.runes.first).toUpperCase();
}

/// Renders the generated neon cover of [t] to a PNG (cached on disk), so the
/// phone's media player / lock screen can show it like a real album cover.
Future<String?> renderGeneratedCover(Track t, Directory dir) async {
  final seed = coverSeed(t);
  final file = File('${dir.path}${Platform.pathSeparator}gen_${seed.hashCode.toUnsigned(32)}.png');
  if (await file.exists()) return file.path;
  try {
    const px = 512.0;
    final rec = ui.PictureRecorder();
    _CoverArtPainter(seed, coverLabel(t)).paint(Canvas(rec), const Size.square(px));
    final img = await rec.endRecording().toImage(px.toInt(), px.toInt());
    final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
    img.dispose();
    if (bytes == null) return null;
    await file.writeAsBytes(bytes.buffer.asUint8List());
    return file.path;
  } catch (_) {
    return null;
  }
}

/// Unique neon artwork for songs without a cover: colors, grooves and wave come
/// from a hash of the album/artist, so the same album always looks the same.
class GeneratedCover extends StatelessWidget {
  const GeneratedCover({super.key, required this.seed, required this.label, required this.size});
  final String seed;
  final String label;
  final double size;

  @override
  Widget build(BuildContext context) =>
      RepaintBoundary(child: CustomPaint(size: Size.square(size), painter: _CoverArtPainter(seed, label)));
}

class _CoverArtPainter extends CustomPainter {
  _CoverArtPainter(this.seed, this.label);
  final String seed;
  final String label;

  // FNV-1a: stable across runs (String.hashCode is not guaranteed to be).
  int get _hash {
    var h = 0x811C9DC5;
    for (final c in seed.codeUnits) {
      h = ((h ^ c) * 0x01000193) & 0xFFFFFFFF;
    }
    return h;
  }

  @override
  void paint(Canvas canvas, Size s) {
    final h = _hash;
    final hue1 = (h % 360).toDouble();
    final hue2 = (hue1 + 60 + (h >> 9) % 120) % 360;
    final c1 = HSLColor.fromAHSL(1, hue1, 0.95, 0.58).toColor();
    final c2 = HSLColor.fromAHSL(1, hue2, 0.95, 0.6).toColor();
    final r = Offset.zero & s;
    final w = s.width;

    // Deep background with a colored glow in one corner.
    canvas.drawRect(r, Paint()..color = const Color(0xFF0A0716));
    final corner = Offset(((h >> 3) & 1) == 0 ? 0 : w, ((h >> 4) & 1) == 0 ? 0 : w);
    canvas.drawRect(r, Paint()..shader = ui.Gradient.radial(corner, w * 1.2, [c1.withValues(alpha: 0.75), c2.withValues(alpha: 0.25), Colors.transparent], [0, 0.55, 1]));

    // Vinyl grooves.
    final center = Offset(w * 0.5, w * 0.5);
    final grooves = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = max(0.6, w / 160)
      ..color = Colors.white.withValues(alpha: 0.07);
    for (var i = 1; i <= 7; i++) {
      canvas.drawCircle(center, w * (0.12 + i * 0.055), grooves);
    }

    // Glowing wave across the middle, shape picked from the hash.
    final path = Path();
    final freq = 2 + (h >> 12) % 3;
    final amp = w * (0.08 + ((h >> 15) % 5) * 0.015);
    for (var i = 0; i <= 48; i++) {
      final t = i / 48;
      final env = sin(t * pi);
      final y = w * 0.62 + sin(t * pi * freq + (h % 7)) * amp * env;
      i == 0 ? path.moveTo(0, y) : path.lineTo(t * w, y);
    }
    final shader = ui.Gradient.linear(Offset.zero, Offset(w, 0), [c1, c2]);
    canvas.drawPath(path, Paint()
      ..shader = shader
      ..style = PaintingStyle.stroke
      ..strokeWidth = max(2, w / 22)
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, max(2, w / 18)));
    canvas.drawPath(path, Paint()
      ..color = Colors.white.withValues(alpha: 0.9)
      ..style = PaintingStyle.stroke
      ..strokeWidth = max(1, w / 70));

    // Initial of the artist.
    if (label.isNotEmpty && w >= 36) {
      final tp = TextPainter(
        text: TextSpan(
          text: label,
          style: TextStyle(
            fontSize: w * 0.34,
            fontWeight: FontWeight.w900,
            color: Colors.white,
            shadows: [Shadow(color: c1, blurRadius: w / 10)],
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset((w - tp.width) / 2, w * 0.36 - tp.height / 2));
    }
  }

  @override
  bool shouldRepaint(covariant _CoverArtPainter old) => old.seed != seed || old.label != label;
}

class QualityBadge extends StatelessWidget {
  const QualityBadge(this.track, {super.key});
  final Track track;

  @override
  Widget build(BuildContext context) {
    final s = context.watch<SettingsService>();
    final c = track.isLossless ? s.secondary : s.primary.withValues(alpha: 0.7);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(6), border: Border.all(color: c)),
      child: Text(
        track.isHiRes ? 'HI-RES · ${track.qualityLabel}' : track.qualityLabel,
        style: TextStyle(fontSize: 10, color: c, fontWeight: FontWeight.w600, letterSpacing: 0.5),
      ),
    );
  }
}

/// Song row used by every list.
class TrackTile extends StatelessWidget {
  const TrackTile({super.key, required this.track, required this.onTap, this.playlist});
  final Track track;
  final VoidCallback onTap;
  final String? playlist;

  @override
  Widget build(BuildContext context) {
    // select(): rebuild only when *this* row starts/stops being the current song,
    // not on every position tick (5x per second x hundreds of rows).
    final isCurrent = context.select<PlayerService, bool>((p) => p.current?.path == track.path);
    final lib = context.watch<LibraryService>();
    final s = context.watch<SettingsService>();
    return ListTile(
      onTap: onTap,
      leading: Cover(track: track, size: 44),
      title: Text(track.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(color: isCurrent ? s.primary : null, fontWeight: isCurrent ? FontWeight.w700 : null)),
      subtitle: Text('${track.artist} · ${track.album}', maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (MediaQuery.sizeOf(context).width > 700) ...[QualityBadge(track), const SizedBox(width: 12)],
          Text(fmt(track.duration), style: Theme.of(context).textTheme.bodySmall),
          IconButton(
            tooltip: 'Favorito',
            icon: Icon(lib.isFavorite(track) ? Icons.favorite : Icons.favorite_border,
                color: lib.isFavorite(track) ? s.secondary : null, size: 20),
            onPressed: () => lib.toggleFavorite(track),
          ),
          _TrackMenu(track: track, playlist: playlist),
        ],
      ),
    );
  }
}

class _TrackMenu extends StatelessWidget {
  const _TrackMenu({required this.track, this.playlist});
  final Track track;
  final String? playlist;

  @override
  Widget build(BuildContext context) {
    final lib = context.read<LibraryService>();
    final player = context.read<PlayerService>();
    return PopupMenuButton<String>(
      icon: const Icon(Icons.more_vert, size: 20),
      onSelected: (v) async {
        switch (v) {
          case 'next':
            player.playNext(track);
          case 'queue':
            player.addToQueue(track);
          case 'remove':
            await lib.removeFromPlaylist(playlist!, track);
          case 'edit':
            await showTrackEditor(context, track);
          case 'ringtone':
            await showRingtoneMaker(context, track);
          default:
            if (v.startsWith('pl:')) await lib.addToPlaylist(v.substring(3), track);
            if (v == 'newpl' && context.mounted) {
              final name = await askText(context, 'Nueva lista', 'Nombre de la lista');
              if (name != null) await lib.addToPlaylist(name, track);
            }
        }
      },
      itemBuilder: (_) => [
        const PopupMenuItem(value: 'next', child: Text('Reproducir a continuación')),
        const PopupMenuItem(value: 'queue', child: Text('Añadir a la cola')),
        const PopupMenuDivider(),
        for (final name in lib.playlists.keys) PopupMenuItem(value: 'pl:$name', child: Text('Añadir a "$name"')),
        const PopupMenuItem(value: 'newpl', child: Text('Añadir a nueva lista…')),
        if (playlist != null) const PopupMenuItem(value: 'remove', child: Text('Quitar de esta lista')),
        const PopupMenuDivider(),
        const PopupMenuItem(value: 'edit', child: Text('Editar canción…')),
        if (Platform.isAndroid) const PopupMenuItem(value: 'ringtone', child: Text('Crear tono o alarma…')),
      ],
    );
  }
}

Future<String?> askText(BuildContext context, String title, String hint) {
  final c = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: TextField(controller: c, autofocus: true, decoration: InputDecoration(hintText: hint),
          onSubmitted: (v) => Navigator.pop(ctx, v.trim().isEmpty ? null : v.trim())),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
        FilledButton(
            onPressed: () => Navigator.pop(ctx, c.text.trim().isEmpty ? null : c.text.trim()),
            child: const Text('Aceptar')),
      ],
    ),
  );
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key, this.trailing});
  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final s = context.watch<SettingsService>();
    final title = Text(text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, letterSpacing: 0.5, shadows: [
          Shadow(color: s.primary.withValues(alpha: 0.7), blurRadius: 18),
        ]));
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
      child: LayoutBuilder(builder: (context, c) {
        // On phones the actions go under the title instead of squeezing beside it.
        if (trailing == null) return Align(alignment: Alignment.centerLeft, child: title);
        if (c.maxWidth < 600) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              title,
              const SizedBox(height: 10),
              SingleChildScrollView(scrollDirection: Axis.horizontal, child: trailing),
            ],
          );
        }
        return Row(children: [Expanded(child: title), const SizedBox(width: 12), trailing!]);
      }),
    );
  }
}


/// "Jardín" frame: a thin inner gold line, and on larger panels a curl of
/// woody vine with leaves, a flower and a bud in the top-left and bottom-right
/// corners.
class GardenFramePainter extends CustomPainter {
  GardenFramePainter(this.gold, this.pink);
  final Color gold, pink;

  @override
  void paint(Canvas canvas, Size size) {
    final inner = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.8
      ..color = gold.withValues(alpha: 0.4);
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(5, 5, size.width - 10, size.height - 10), const Radius.circular(3)), inner);
    if (size.height < 70 || size.width < 120) return;
    _corner(canvas, Offset.zero, 1);
    _corner(canvas, Offset(size.width, size.height), -1);
  }

  /// [dir] = 1 grows right/down from the top-left corner, -1 left/up from the bottom-right.
  void _corner(Canvas canvas, Offset at, double dir) {
    Offset o(double x, double y) => at + Offset(x * dir, y * dir);
    final flip = dir < 0 ? pi : 0.0;
    // Stem along the top edge, around the corner and down the side.
    final pts = <Offset>[
      for (var i = 0; i <= 12; i++) o(62 - i * 4.4, 2 + sin(i / 2) * 1.5),
      for (var i = 1; i <= 12; i++) o(2 + sin(i / 2) * 1.5, 6 + i * 4.6),
    ];
    drawGardenStem(canvas, pts, 3.2, gold);
    drawGardenTendril(canvas, o(9, 9), 16, flip + 0.3, gold);
    drawGardenLeaf(canvas, o(44, 3), 13, flip - 0.5);
    drawGardenLeaf(canvas, o(3, 40), 12, flip + 1.2);
    drawGardenLeaf(canvas, o(30, 3), 9, flip - 2.4);
    drawGardenBud(canvas, o(4, 54), 3.2, flip + 1.4, pink);
    drawGardenFlower(canvas, o(20, 9), 7.5, pink, gold, turn: dir);
  }

  @override
  bool shouldRepaint(covariant GardenFramePainter old) => old.gold != gold || old.pink != pink;
}
