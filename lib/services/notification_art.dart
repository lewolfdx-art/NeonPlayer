import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

/// The picture shown in the media notification, the lock screen and the car:
/// the song's cover on a dark stage, framed by a glowing neon edge in the
/// song's colours, with a glass reflection and a little equalizer below.
/// Rendered once per song and colour pair, then reused from disk.
Future<String?> renderNotificationArt({
  required String coverPath,
  required Color c1,
  required Color c2,
  required Directory dir,
}) async {
  final key = '$coverPath|${c1.toARGB32()}|${c2.toARGB32()}'.hashCode.toUnsigned(32);
  final file = File('${dir.path}${Platform.pathSeparator}notif_$key.png');
  if (await file.exists()) return file.path;
  try {
    const px = 600.0;
    final codec = await ui.instantiateImageCodec(await File(coverPath).readAsBytes(), targetWidth: 480, targetHeight: 480);
    final cover = (await codec.getNextFrame()).image;

    final rec = ui.PictureRecorder();
    final canvas = Canvas(rec);
    const full = Rect.fromLTWH(0, 0, px, px);

    // Stage: near-black with the song's colours glowing from behind.
    canvas.drawRect(full, Paint()..color = const Color(0xFF07070F));
    canvas.drawRect(full, Paint()
      ..shader = ui.Gradient.radial(const Offset(px * 0.3, px * 0.25), px * 0.8, [c1.withValues(alpha: 0.45), const Color(0x00000000)]));
    canvas.drawRect(full, Paint()
      ..shader = ui.Gradient.radial(const Offset(px * 0.8, px * 0.85), px * 0.7, [c2.withValues(alpha: 0.4), const Color(0x00000000)]));

    final box = RRect.fromRectAndRadius(const Rect.fromLTWH(60, 50, 480, 480), const Radius.circular(44));
    // Neon glow around the cover.
    final edge = ui.Gradient.linear(box.outerRect.topLeft, box.outerRect.bottomRight, [c1, c2]);
    canvas.drawRRect(box.inflate(4), Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 16
      ..shader = edge
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 22));

    // The cover itself, with a glass reflection across the top-left.
    canvas.save();
    canvas.clipRRect(box);
    canvas.drawImageRect(cover, Rect.fromLTWH(0, 0, cover.width.toDouble(), cover.height.toDouble()), box.outerRect, Paint()..filterQuality = FilterQuality.medium);
    canvas.drawRect(box.outerRect, Paint()
      ..shader = ui.Gradient.linear(box.outerRect.topLeft, box.outerRect.center, [
        const Color(0x40FFFFFF),
        const Color(0x00FFFFFF),
      ]));
    canvas.restore();
    cover.dispose();

    // Crisp neon edge.
    canvas.drawRRect(box, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5
      ..shader = edge);

    // A small equalizer under the cover, NeonPlayer's signature.
    const bars = 9;
    for (var i = 0; i < bars; i++) {
      final h = 10 + 26 * (0.5 + 0.5 * sin(i * 1.7 + 0.6)).abs();
      final x = px / 2 - bars * 9 + i * 18 + 4;
      final r = RRect.fromRectAndRadius(Rect.fromLTWH(x, 578 - h, 9, h), const Radius.circular(4));
      canvas.drawRRect(r, Paint()..color = Color.lerp(c1, c2, i / (bars - 1))!);
    }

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
