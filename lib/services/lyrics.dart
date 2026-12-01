import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:audio_metadata_reader/audio_metadata_reader.dart';
import 'package:path/path.dart' as p;

import 'name_parser.dart';

class LyricLine {
  final Duration time;
  final String text;
  const LyricLine(this.time, this.text);
}

/// Where a song's lyrics came from (shown as a small credit).
enum LyricsSource { file, embedded, lrclib, lyricsOvh, pasted }

/// Song lyrics, synced line by line when the source has timings. Looked for,
/// in order: a `.lrc` next to the song, lyrics saved earlier from LRCLIB, and
/// lyrics stored inside the music file itself.
class Lyrics {
  final List<LyricLine> lines;
  final bool synced;
  final LyricsSource source;
  const Lyrics(this.lines, {required this.synced, this.source = LyricsSource.file});

  /// First line of lyrics the user pasted (an LRC comment, ignored when shown).
  static const _pastedMark = '[re:NeonPlayer pegada]';

  /// First line of lyrics that came from lyrics.ovh.
  static const _ovhMark = '[re:lyrics.ovh]';

  static final _tag = RegExp(r'\[(\d{1,2}):(\d{2})(?:[.:](\d{1,3}))?\]');

  /// Where downloaded lyrics are kept, so they work offline next time.
  static File _cached(String audioPath, Directory dir) =>
      File(p.join(dir.path, 'lyrics', '${audioPath.hashCode.toUnsigned(32)}.lrc'));

  static Future<Lyrics?> forTrack(String audioPath, {Directory? cacheDir}) async {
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
    if (cacheDir != null) {
      final c = _cached(audioPath, cacheDir);
      if (await c.exists()) {
        final text = await c.readAsString();
        final source = text.startsWith(_pastedMark)
            ? LyricsSource.pasted
            : text.startsWith(_ovhMark)
                ? LyricsSource.lyricsOvh
                : LyricsSource.lrclib;
        return parse(text, source: source);
      }
    }
    // Lyrics written into the file's tags (ID3 USLT, Vorbis LYRICS, MP4 ©lyr).
    try {
      final text = await Isolate.run(() => readMetadata(File(audioPath)).lyrics);
      if (text != null && text.trim().isNotEmpty) return parse(text, source: LyricsSource.embedded);
    } catch (_) {}
    return null;
  }

  /// Looks the song up in LRCLIB (free, open lyrics database), preferring
  /// synced lyrics whose length matches the song. Saves what it finds.
  static Future<Lyrics?> fetchOnline({
    required String audioPath,
    required String title,
    required String artist,
    required Duration duration,
    required Directory cacheDir,
  }) async {
    final c = HttpClient()..connectionTimeout = const Duration(seconds: 6);
    try {
      final known = artist.isNotEmpty && artist != 'Artista desconocido';
      final cleanTitle = _cleanTitle(title);
      final mainArtist = known ? _mainArtist(artist) : '';
      // From exact to forgiving. Latin hits are often named "Song ft. X (Remix)"
      // or carry several artists, which finds nothing until it's trimmed.
      final attempts = <Map<String, String>>[
        if (known) {'track_name': title, 'artist_name': artist},
        if (known && (cleanTitle != title || mainArtist != artist)) {'track_name': cleanTitle, 'artist_name': mainArtist},
        if (known) {'q': '$cleanTitle $mainArtist'},
        {'q': cleanTitle},
      ];
      // With a known artist, a lyric by anyone else is never accepted: two
      // different songs can share a title and almost the same length.
      final mustBy = known ? normalizeName(mainArtist) : null;

      // Both sources search at the same time; LRCLIB wins when it has the song
      // because its lyrics are usually synced.
      Future<Lyrics?> lrclib() async {
        for (final params in attempts) {
          final found = await _search(c, params, duration, audioPath, cacheDir, mustBy);
          if (found != null) return found;
        }
        return null;
      }

      // Second source: lyrics.ovh (not synced, but knows many songs LRCLIB lacks).
      Future<String?> ovh() async {
        if (!known) return null;
        for (final (a, t) in {(mainArtist, cleanTitle), (artist, title)}) {
          final text = await _lyricsOvh(c, a, t);
          if (text != null) return text;
        }
        return null;
      }

      final fromOvh = ovh();
      final synced = await lrclib();
      if (synced != null) return synced;
      final text = await fromOvh;
      if (text == null) return null;
      final f = _cached(audioPath, cacheDir);
      await f.parent.create(recursive: true);
      await f.writeAsString('$_ovhMark\n$text');
      return parse(text, source: LyricsSource.lyricsOvh);
    } catch (_) {
      return null;
    } finally {
      c.close();
    }
  }

  /// Plain lyrics from lyrics.ovh, or null.
  static Future<String?> _lyricsOvh(HttpClient c, String artist, String title) async {
    try {
      final url = Uri.https('api.lyrics.ovh', '/v1/${Uri.encodeComponent(artist)}/${Uri.encodeComponent(title)}');
      final req = await c.getUrl(url);
      final res = await req.close().timeout(const Duration(seconds: 9));
      if (res.statusCode != 200) {
        await res.drain<void>();
        return null;
      }
      final body = jsonDecode(await res.transform(utf8.decoder).join().timeout(const Duration(seconds: 9))) as Map<String, dynamic>;
      // Their text starts with "Paroles de la chanson … par …" on some songs: drop it.
      final firstLine = RegExp(r'^Paroles de la chanson.*$', multiLine: true);
      final raw = (body['lyrics'] as String? ?? '').trim();
      final text = raw.startsWith('Paroles de la chanson') ? raw.replaceFirst(firstLine, '').trim() : raw;
      return text.isEmpty ? null : text;
    } catch (_) {
      return null;
    }
  }

  /// "Me Prefieres A Mi ft. Don Omar (Remix)" -> "Me Prefieres A Mi".
  static String _cleanTitle(String t) {
    var s = t.replaceAll(RegExp(r'\s*[\(\[][^\)\]]*[\)\]]'), '');
    s = s.replaceAll(RegExp(r'\s+(ft\.?|feat\.?|featuring|con|with)\s+.*$', caseSensitive: false), '');
    return s.trim().isEmpty ? t : s.trim();
  }

  /// "Wisin & Yandel, Romeo Santos" -> "Wisin & Yandel" (the first credit).
  static String _mainArtist(String a) {
    final s = a.split(RegExp(r'\s*(,|;| x | feat\.? | ft\.? | y )\s*', caseSensitive: false)).first.trim();
    return s.isEmpty ? a : s;
  }

  static Future<Lyrics?> _search(
      HttpClient c, Map<String, String> params, Duration duration, String audioPath, Directory cacheDir, String? mustBy) async {
    try {
      final req = await c.getUrl(Uri.https('lrclib.net', '/api/search', params));
      req.headers.set(HttpHeaders.userAgentHeader, 'NeonPlayer 1.0 (https://github.com/lewolfdx-art/NeonPlayer)');
      final res = await req.close().timeout(const Duration(seconds: 9));
      if (res.statusCode != 200) {
        await res.drain<void>();
        return null;
      }
      final list = (jsonDecode(await res.transform(utf8.decoder).join().timeout(const Duration(seconds: 9))) as List).cast<Map<String, dynamic>>();
      final secs = duration.inMilliseconds / 1000;
      double off(Map<String, dynamic> m) => ((m['duration'] as num? ?? 0) - secs).abs();
      // Synced first, then the closest length; ignore versions far longer or shorter.
      bool sameArtist(Map<String, dynamic> m) {
        if (mustBy == null || mustBy.isEmpty) return true;
        final a = normalizeName(m['artistName'] as String? ?? '');
        return a.contains(mustBy) || mustBy.contains(a);
      }

      final good = list.where((m) => (secs <= 0 || off(m) <= 12) && sameArtist(m)).toList()
        ..sort((a, b) {
          final sa = a['syncedLyrics'] != null ? 0 : 1, sb = b['syncedLyrics'] != null ? 0 : 1;
          return sa != sb ? sa - sb : off(a).compareTo(off(b));
        });
      for (final m in good) {
        final text = (m['syncedLyrics'] ?? m['plainLyrics']) as String?;
        if (text == null || text.trim().isEmpty) continue;
        final f = _cached(audioPath, cacheDir);
        await f.parent.create(recursive: true);
        await f.writeAsString(text);
        return parse(text, source: LyricsSource.lrclib);
      }
      return null;
    } catch (_) {
      return null; // try the next, looser search
    }
  }

  /// Saves lyrics the user pasted (plain text, or LRC with timings).
  static Future<Lyrics> savePasted(String audioPath, Directory cacheDir, String text) async {
    final f = _cached(audioPath, cacheDir);
    await f.parent.create(recursive: true);
    await f.writeAsString('$_pastedMark\n$text');
    return parse(text, source: LyricsSource.pasted);
  }

  /// Forgets downloaded or pasted lyrics (e.g. they were for another song).
  static Future<void> forget(String audioPath, Directory cacheDir) async {
    final f = _cached(audioPath, cacheDir);
    if (await f.exists()) await f.delete();
  }

  static Lyrics parse(String content, {LyricsSource source = LyricsSource.file}) {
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
    return Lyrics(out, synced: anyTime, source: source);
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
