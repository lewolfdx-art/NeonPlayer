import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart' show Color, HSLColor;

/// Reads the real colors of an image: 12 swatches, ordered by hue.
Future<List<Color>> extractPalette(String path) async {
  try {
    final bytes = await File(path).readAsBytes();
    final codec = await ui.instantiateImageCodec(bytes, targetWidth: 120);
    final frame = await codec.getNextFrame();
    final data = await frame.image.toByteData(format: ui.ImageByteFormat.rawRgba);
    frame.image.dispose();
    codec.dispose();
    if (data == null) return const [];
    final rgba = data.buffer.asUint8List();
    final values = await Isolate.run(() => paletteFromRgba(rgba));
    return values.map(Color.new).toList();
  } catch (_) {
    return const [];
  }
}

const paletteSize = 12;

/// k-means over the pixels, then merge look-alikes and top up with shades if
/// the image has fewer than 12 distinct colors. Returns ARGB ints.
List<int> paletteFromRgba(Uint8List rgba) {
  final rnd = Random(42);
  final pts = <List<double>>[];
  final step = max(1, rgba.length ~/ 4 ~/ 6000);
  for (var i = 0; i + 3 < rgba.length; i += 4 * step) {
    if (rgba[i + 3] < 128) continue;
    pts.add([rgba[i].toDouble(), rgba[i + 1].toDouble(), rgba[i + 2].toDouble()]);
  }
  if (pts.isEmpty) return const [];

  double dist(List<double> a, List<double> b) {
    final dr = a[0] - b[0], dg = a[1] - b[1], db = a[2] - b[2];
    return 2 * dr * dr + 4 * dg * dg + 3 * db * db; // eyes are most sensitive to green
  }

  // k-means++ seeding: each new center far from the existing ones, so small
  // but striking areas (a red mouth, a neon eye) get their own color.
  const k = 22;
  final centers = <List<double>>[List.of(pts[rnd.nextInt(pts.length)])];
  while (centers.length < min(k, pts.length)) {
    final d = pts.map((p) => centers.map((c) => dist(p, c)).reduce(min)).toList();
    final total = d.reduce((a, b) => a + b);
    if (total <= 0) break;
    var r = rnd.nextDouble() * total;
    var pick = pts.length - 1;
    for (var i = 0; i < d.length; i++) {
      r -= d[i];
      if (r <= 0) {
        pick = i;
        break;
      }
    }
    centers.add(List.of(pts[pick]));
  }

  var counts = List.filled(centers.length, 0);
  for (var it = 0; it < 12; it++) {
    final sum = List.generate(centers.length, (_) => [0.0, 0.0, 0.0]);
    counts = List.filled(centers.length, 0);
    for (final p in pts) {
      var best = 0;
      var bd = double.infinity;
      for (var c = 0; c < centers.length; c++) {
        final v = dist(p, centers[c]);
        if (v < bd) {
          bd = v;
          best = c;
        }
      }
      counts[best]++;
      for (var ch = 0; ch < 3; ch++) {
        sum[best][ch] += p[ch];
      }
    }
    for (var c = 0; c < centers.length; c++) {
      if (counts[c] > 0) {
        for (var ch = 0; ch < 3; ch++) {
          centers[c][ch] = sum[c][ch] / counts[c];
        }
      }
    }
  }

  // Most useful first: vivid colors outrank big dull areas.
  final order = List.generate(centers.length, (i) => i)..sort((a, b) => _score(centers[b], counts[b]).compareTo(_score(centers[a], counts[a])));

  // Keep colors that are clearly different from those already chosen.
  final chosen = <List<double>>[];
  for (final minD in [5200.0, 2600.0, 1000.0]) {
    for (final i in order) {
      if (chosen.length >= paletteSize || counts[i] == 0) continue;
      if (chosen.every((c) => dist(c, centers[i]) > minD)) chosen.add(centers[i]);
    }
    if (chosen.length >= paletteSize) break;
  }

  final colors = chosen.map(_toArgb).toList();
  // Nearly single-color image: complete the set with shades of what it has.
  var i = 0;
  while (colors.isNotEmpty && colors.length < paletteSize && i < 60) {
    final hsl = HSLColor.fromColor(Color(colors[i % chosen.length]));
    final delta = (i ~/ chosen.length + 1) * 0.12 * (i.isEven ? 1 : -1);
    final shade = hsl.withLightness((hsl.lightness + delta).clamp(0.12, 0.9)).toColor().toARGB32();
    if (!colors.contains(shade)) colors.add(shade);
    i++;
  }
  colors.sort((a, b) => HSLColor.fromColor(Color(a)).hue.compareTo(HSLColor.fromColor(Color(b)).hue));
  return colors;
}

int _toArgb(List<double> c) => 0xFF000000 | (c[0].round() << 16) | (c[1].round() << 8) | c[2].round();

double _score(List<double> c, int count) {
  final hsl = HSLColor.fromColor(Color(_toArgb(c)));
  final usable = 1 - (hsl.lightness - 0.5).abs() * 1.6;
  return sqrt(count) * (0.15 + hsl.saturation) * max(0.05, usable);
}

/// The two best colors of a palette for the UI: the most vivid one, and the
/// vivid one whose hue is furthest from it.
(Color, Color)? bestPair(List<Color> palette) {
  if (palette.isEmpty) return null;
  double vivid(Color c) {
    final h = HSLColor.fromColor(c);
    return h.saturation * (1 - (h.lightness - 0.55).abs());
  }

  final first = palette.reduce((a, b) => vivid(a) >= vivid(b) ? a : b);
  final h0 = HSLColor.fromColor(first).hue;
  double score(Color c) {
    if (c == first) return -1;
    final d = (HSLColor.fromColor(c).hue - h0).abs();
    final hueGap = min(d, 360 - d) / 180;
    return vivid(c) * (0.25 + hueGap);
  }

  final second = palette.reduce((a, b) => score(a) >= score(b) ? a : b);
  return (first, second);
}
