import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

/// Finds official album artwork in two free, open databases: MusicBrainz
/// (which release a song belongs to) and the Cover Art Archive (its cover).
/// Only the song's title and artist are sent.
class CoverFinder {
  /// MusicBrainz asks every app to name itself and to make at most one
  /// request per second.
  static const _agent = 'NeonPlayer/1.0 ( https://github.com/lewolfdx-art/NeonPlayer )';
  static DateTime _last = DateTime(2000);

  static Future<void> _politeWait() async {
    final wait = const Duration(milliseconds: 1100) - DateTime.now().difference(_last);
    if (wait > Duration.zero) await Future.delayed(wait);
    _last = DateTime.now();
  }

  static Future<HttpClientResponse> _get(HttpClient c, Uri url) async {
    final req = await c.getUrl(url);
    req.headers.set(HttpHeaders.userAgentHeader, _agent);
    req.headers.set(HttpHeaders.acceptHeader, 'application/json');
    return req.close().timeout(const Duration(seconds: 20));
  }

  /// Downloads the cover into [dir] and returns its path, or null if nothing
  /// trustworthy was found (or there is no internet).
  static Future<String?> find({required String title, required String artist, required Directory dir}) async {
    if (title.trim().isEmpty) return null;
    final c = HttpClient()..connectionTimeout = const Duration(seconds: 12);
    try {
      await _politeWait();
      String q(String s) => s.replaceAll('"', '');
      final query = artist.isEmpty || artist == 'Artista desconocido'
          ? 'recording:"${q(title)}"'
          : 'recording:"${q(title)}" AND artist:"${q(artist)}"';
      final url = Uri.https('musicbrainz.org', '/ws/2/recording/', {'query': query, 'fmt': 'json', 'limit': '5'});
      final res = await _get(c, url);
      if (res.statusCode != 200) return null;
      final body = jsonDecode(await res.transform(utf8.decoder).join()) as Map<String, dynamic>;
      // Try the releases of good matches until one has a front cover.
      for (final r in (body['recordings'] as List? ?? []).cast<Map<String, dynamic>>()) {
        if ((r['score'] as num? ?? 0) < 85) continue;
        for (final rel in (r['releases'] as List? ?? []).cast<Map<String, dynamic>>().take(3)) {
          final id = rel['id'] as String?;
          if (id == null) continue;
          final img = await _get(c, Uri.https('coverartarchive.org', '/release/$id/front-500'));
          if (img.statusCode != 200) {
            await img.drain<void>();
            continue;
          }
          final bytes = await img.fold<List<int>>([], (a, b) => a..addAll(b));
          final file = File(p.join(dir.path, 'mb_$id.jpg'));
          await file.writeAsBytes(bytes);
          return file.path;
        }
      }
      return null;
    } catch (_) {
      return null;
    } finally {
      c.close();
    }
  }
}
