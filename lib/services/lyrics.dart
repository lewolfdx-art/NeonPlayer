import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

class LyricLine {
  final Duration time;
  final String text;
  const LyricLine(this.time, this.text);
}

/// Synced lyrics read from a `.lrc` file next to the song (same name).
class Lyrics {
  final List<LyricLine> lines;
  final bool synced;
  const Lyrics(this.lines, {required this.synced});

  static final _tag = RegExp(r'\[(\d{1,2}):(\d{2})(?:[.:](\d{1,3}))?\]');

  static Future<Lyrics?> forTrack(String audioPath) async {
    final base = p.withoutExtension(audioPath);
    for (final ext in ['.lrc', '.LRC', '.txt']) {
      final f = File('$base$ext');
      if (await f.exists()) {
        try {
          final raw = await f.readAsBytes();
          return parse(utf8.decode(raw, allowMalformed: true));
        } catch (_) {}
      }
    }
    return null;
  }

  static Lyrics parse(String content) {
    final out = <LyricLine>[];
    var anyTime = false;
    for (final line in const LineSplitter().convert(content)) {
      final matches = _tag.allMatches(line).toList();
      final text = line.replaceAll(_tag, '').trim();
      if (matches.isEmpty) {
        if (text.isNotEmpty && !text.startsWith('[')) out.add(LyricLine(Duration.zero, text));
        continue;
      }
      anyTime = true;
      for (final m in matches) {
        final frac = m.group(3) ?? '0';
        final ms = int.parse(frac.padRight(3, '0').substring(0, 3));
        out.add(LyricLine(
          Duration(minutes: int.parse(m.group(1)!), seconds: int.parse(m.group(2)!), milliseconds: ms),
          text,
        ));
      }
    }
    out.sort((a, b) => a.time.compareTo(b.time));
    return Lyrics(out, synced: anyTime);
  }

  /// Index of the line being sung at [pos], or -1.
  int indexAt(Duration pos) {
    if (!synced) return -1;
    var idx = -1;
    for (var i = 0; i < lines.length; i++) {
      if (lines[i].time <= pos) {
        idx = i;
      } else {
        break;
      }
    }
    return idx;
  }
}
