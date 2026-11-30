/// Turns messy file names from converters / download sites into (artist, title).
///
///   "YTMP3GG_YouTube_Los-Shapis-Ambulante-Soy-Metrajes-de-Lim_Media_nCqxEhbkyvc_009_128k"
///     -> ("Los Shapis", "Ambulante Soy")
///   "Cholita de Ojos Azules - Lucio y Tomás Pacheco - [Video HQ]"
///     -> ("Lucio y Tomás Pacheco", "Cholita de Ojos Azules")
library;

/// Bump when the rules change, so the library re-reads names once.
const nameParserVersion = 3;

// Converter / site prefixes: "YTMP3GG_YouTube_", "y2mate.com - ", "[SPOTIFY-DOWNLOADER.COM] "...
final _sitePrefix = RegExp(
  r'^\s*[\[\(]?\s*(ytmp3gg|ytmp3|y2mate|y2meta|savefrom|ssyoutube|mp3juices?|spotifydown|spotify-?downloader|'
  r'x2convert|x2download|snaptube|tubidy|yt1s|onlymp3|flvto|loader\.to|ytbmp3|mp3convert|320ytmp3|notube|'
  r'cnvmp3|mp3y|tomp3|keepvid|convert2mp3|music\.?downloader)(\.\w{2,4})?\s*[\]\)]?\s*[-_.:]*\s*(youtube[\s_\-]*)?',
  caseSensitive: false,
);

// "_Media_nCqxEhbkyvc_009_128k", "_128k", "(320 kbps)", " [128]"
final _mediaSuffix = RegExp(r'_Media_[A-Za-z0-9_\-]{6,}?_\d+_\d+k$', caseSensitive: false);
final _bitrate = RegExp(r'[\s_\-]*[\(\[]?\s*\d{2,3}\s*k(bps)?\s*[\)\]]?$', caseSensitive: false);
final _ytId = RegExp(r'[\s_\-]*[\[\(][A-Za-z0-9_\-]{11}[\]\)]$'); // "[dQw4w9WgXcQ]"

// Words that mark a bracket / " - segment - " as noise.
const _noise = r'official|oficial|video|vídeo|lyric|lyrics|letra|audio|hq|hd|4k|1080p|720p|visualizer|remaster(ed)?|'
    r'remasterizado|en alta calidad|alta calidad|high quality|full|completo|clip|mv|m/v|karaoke|subtitulado|'
    r'original|metrajes de lim(a)?.*|ambulantes';

// Tail noise left in slugs cut by converters: "... Metrajes de Lim", "... Alta Calidad de".
final _noiseTail = RegExp(
  r'\s+(metrajes|alta calidad|en vivo hq|video oficial|official video|letra|lyrics|audio hq|full hd|hq)\b.*$',
  caseSensitive: false,
);
final _noiseBracket = RegExp(r'\s*[\(\[\{][^\)\]\}]*\b(' + _noise + r')\b[^\)\]\}]*[\)\]\}]', caseSensitive: false);
final _noiseSegment = RegExp(r'^\s*(' + _noise + r'|\d{4})(\s+(' + _noise + r'))*\s*$', caseSensitive: false);
final _trackNo = RegExp(r'^\d{1,3}\s*[-.)_]\s*');

String normalizeName(String s) => s
    .toLowerCase()
    .replaceAll(RegExp('[áàä]'), 'a')
    .replaceAll(RegExp('[éèë]'), 'e')
    .replaceAll(RegExp('[íìï]'), 'i')
    .replaceAll(RegExp('[óòö]'), 'o')
    .replaceAll(RegExp('[úùü]'), 'u')
    .replaceAll(RegExp(r'[^a-z0-9ñ ]'), ' ')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

/// "LOS SHAPIS" -> "Los Shapis" (only when the whole thing is shouting).
String _tidyCase(String s) {
  final letters = s.replaceAll(RegExp(r'[^A-Za-zÁÉÍÓÚÑáéíóúñ]'), '');
  if (letters.length < 4 || letters != letters.toUpperCase()) return s;
  const small = {'y', 'de', 'del', 'la', 'el', 'los', 'las', 'en', 'a', 'mi', 'tu', 'por', 'con'};
  var first = true;
  return s.toLowerCase().split(' ').map((w) {
    final keep = !first && small.contains(w);
    first = false;
    return keep || w.isEmpty ? w : w[0].toUpperCase() + w.substring(1);
  }).join(' ');
}

/// Strips converter junk and returns the clean " - " separated parts.
List<String> cleanParts(String fileName) {
  var s = fileName.trim();
  s = s.replaceFirst(_sitePrefix, '');
  s = s.replaceFirst(_mediaSuffix, '');
  s = s.replaceFirst(_ytId, '');
  s = s.replaceFirst(_bitrate, '');
  // Slugs like "Los-Shapis-Ambulante-Soy" have no spaces at all.
  if (!s.contains(' ')) s = s.replaceAll(RegExp(r'[_\-]+'), ' ');
  s = s.replaceAll('_', ' ');
  for (var i = 0; i < 3; i++) {
    s = s.replaceAll(_noiseBracket, '');
  }
  s = s.replaceFirst(_trackNo, '');
  s = s.replaceAll(RegExp(r'\s+'), ' ').trim();
  final parts = s
      .split(RegExp(r'\s+[-–—|]\s+|\s*[-–—]{2,}\s*'))
      .map(_trimSeparators)
      .where((p) => p.isNotEmpty && !_noiseSegment.hasMatch(p))
      .map((p) {
        // "... Metrajes de Lim" / "... Alta Calidad de" / a lone letter cut from "HD".
        var q = p.split(' ').length > 2 ? p.replaceFirst(_noiseTail, '') : p;
        q = q.replaceFirst(RegExp(r'\s+[A-Za-z]$'), '');
        return _tidyCase(q.trim());
      })
      .where((p) => p.isNotEmpty)
      .toList();
  return parts.isEmpty ? [fileName] : parts;
}

String _trimSeparators(String s) => s.replaceAll(RegExp(r'^[\s\-–—|.,]+|[\s\-–—|.,]+$'), '');

String _capFirst(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

/// True when [n] (normalized) names the same artist as the known [k]:
/// equal, one starts/ends with the other, or both share k's surname pair
/// ("tomas pacheco claros" ~ "lucio y tomas pacheco").
bool _related(String n, String k) {
  if (n == k || n.startsWith('$k ') || n.endsWith(' $k')) return true;
  if (n.length >= 8 && (k.endsWith(' $n') || k.startsWith('$n '))) return true;
  final kw = k.split(' ');
  if (kw.length >= 3) {
    final core = kw.sublist(kw.length - 2).join(' ');
    if (core.length >= 8 && (' $n ').contains(' $core ')) return true;
  }
  return false;
}

/// Artists that show up in several file names (or in real tags) are "known".
/// Returned normalized, longest first so "lucio y tomas pacheco" beats "tomas pacheco".
List<String> knownArtists(Iterable<String> fileNames, Iterable<String> tagArtists) {
  final count = <String, int>{};
  for (final name in fileNames) {
    final parts = cleanParts(name);
    if (parts.length < 2) continue;
    for (final p in parts.toSet()) {
      final n = normalizeName(p);
      if (n.length >= 3) count[n] = (count[n] ?? 0) + 1;
    }
  }
  final out = {
    for (final e in count.entries)
      if (e.value >= 2) e.key,
    for (final a in tagArtists)
      if (normalizeName(a).length >= 3) normalizeName(a),
  }.toList()
    ..sort((a, b) => b.length.compareTo(a.length));
  return out;
}

/// Best guess of (artist or null, title) for a file name.
(String?, String) guessArtistTitle(String fileName, List<String> known) {
  final parts = cleanParts(fileName);
  bool isKnown(String p) {
    final n = normalizeName(p);
    return known.any((k) => _related(n, k));
  }

  if (parts.length >= 2) {
    // Whichever side is a known artist wins; otherwise the usual "Artist - Title".
    final idx = parts.indexWhere(isKnown);
    if (idx > 0) {
      final rest = [...parts]..removeAt(idx);
      return (parts[idx], _capFirst(rest.join(' - ')));
    }
    return (parts.first, _capFirst(parts.sublist(1).join(' - ')));
  }

  // One part: a known artist glued to the start or the end of the title
  // ("Los Shapis Ambulante Soy", "chofercito carretero los shapis").
  final only = parts.first;
  final words = only.split(RegExp(r'\s+'));
  final n = normalizeName(only);
  for (final k in known) {
    final kWords = k.split(' ').length;
    if (words.length <= kWords) continue;
    if (n.startsWith('$k ')) {
      return (_tidyTitleCase(words.take(kWords).join(' ')), _capFirst(words.skip(kWords).join(' ')));
    }
    if (n.endsWith(' $k')) {
      return (
        _tidyTitleCase(words.skip(words.length - kWords).join(' ')),
        _capFirst(words.take(words.length - kWords).join(' ')),
      );
    }
  }
  return (null, _capFirst(only));
}

/// "los shapis" -> "Los Shapis" (for artist names pulled out of lowercase slugs).
String _tidyTitleCase(String s) =>
    s == s.toLowerCase() ? s.split(' ').map(_capFirst).join(' ') : s;
