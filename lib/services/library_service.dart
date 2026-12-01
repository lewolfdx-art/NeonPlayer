import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:audio_metadata_reader/audio_metadata_reader.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../models/track.dart';
import 'device_media.dart';
import 'name_parser.dart';
import 'json_store.dart';

/// Formats the audio engine (SoLoud) can decode.
/// Formats the library shows. SoLoud plays the first four directly; the rest
/// (typical of Snaptube, WhatsApp, iPhone/YouTube downloads) go through
/// [Transcoder] first.
const supportedExtensions = {'.mp3', '.flac', '.wav', '.ogg', '.m4a', '.aac', '.opus', '.webm', '.mp4a'};

/// Owns the music library: folders, tracks, favorites, playlists and stats.
class LibraryService extends ChangeNotifier {
  LibraryService(this.store);
  final JsonStore store;

  List<String> folders = [];
  List<Track> tracks = [];
  Set<String> favorites = {};

  /// playlist name -> list of track paths
  Map<String, List<String>> playlists = {};

  /// One entry per finished listen: {path, at(ms since epoch), ms listened}
  List<Map<String, dynamic>> history = [];

  /// Corrections made in the song editor: path -> {title, artist, album, genre, cover}.
  /// Kept inside the app; the music files themselves are never changed.
  Map<String, Map<String, String>> edits = {};

  /// Songs hidden from the library (e.g. duplicates the user cleaned up).
  Set<String> hidden = {};

  /// Find music anywhere on the device (phone storage, SD card, Windows "Música"),
  /// not only in the folders the user picked.
  bool autoScan = true;

  bool scanning = false;

  /// True once a scan finished in this session (so "nothing found" is real).
  bool scannedOnce = false;

  /// The user said no to the music permission (Android).
  bool permissionDenied = false;

  void setPermissionDenied(bool v) {
    if (permissionDenied == v) return;
    permissionDenied = v;
    notifyListeners();
  }

  int scanDone = 0;
  int scanTotal = 0;

  final Map<String, Track> _byPath = {};
  Track? byPath(String path) => _byPath[path];

  Future<void> load() async {
    final f = await store.read('folders');
    if (f is List) folders = f.cast<String>();
    final opts = await store.read('library');
    if (opts is Map) autoScan = opts['auto'] as bool? ?? autoScan;
    final t = await store.read('tracks');
    if (t is List) {
      tracks = t.map((e) => Track.fromJson(Map<String, dynamic>.from(e as Map))).toList();
    }
    final fav = await store.read('favorites');
    if (fav is List) favorites = fav.cast<String>().toSet();
    final pl = await store.read('playlists');
    if (pl is Map) {
      playlists = pl.map((k, v) => MapEntry(k as String, (v as List).cast<String>()));
    }
    final h = await store.read('history');
    if (h is List) history = h.map((e) => Map<String, dynamic>.from(e as Map)).toList();
    final ed = await store.read('edits');
    if (ed is Map) edits = ed.map((k, v) => MapEntry(k as String, Map<String, String>.from(v as Map)));
    final hid = await store.read('hidden');
    if (hid is List) hidden = hid.cast<String>().toSet();
    tracks = _applyEdits(tracks);
    _reindex();
    notifyListeners();
  }

  void _reindex() {
    tracks.sort((a, b) {
      final c = a.artist.toLowerCase().compareTo(b.artist.toLowerCase());
      if (c != 0) return c;
      final d = a.album.toLowerCase().compareTo(b.album.toLowerCase());
      if (d != 0) return d;
      return (a.trackNumber ?? 0).compareTo(b.trackNumber ?? 0);
    });
    _byPath
      ..clear()
      ..addEntries(tracks.map((t) => MapEntry(t.path, t)));
  }

  Future<void> addFolder(String path) async {
    if (!folders.contains(path)) {
      folders.add(path);
      await store.write('folders', folders);
    }
    await rescan();
  }

  Future<void> removeFolder(String path) async {
    folders.remove(path);
    await store.write('folders', folders);
    await rescan();
  }

  Future<void> setAutoScan(bool v) async {
    autoScan = v;
    await store.write('library', {'auto': autoScan});
    await rescan();
  }

  /// Where to look for music automatically on this device.
  static Future<List<String>> deviceRoots() async {
    final roots = <String>[];
    if (Platform.isAndroid) {
      // Internal storage + every SD card / USB drive mounted under /storage.
      roots.add('/storage/emulated/0');
      try {
        await for (final e in Directory('/storage').list().handleError((_) {})) {
          final name = p.basename(e.path);
          if (e is Directory && name != 'emulated' && name != 'self') roots.add(e.path);
        }
      } catch (_) {}
    } else if (Platform.isWindows) {
      final home = Platform.environment['USERPROFILE'];
      if (home != null) {
        for (final name in ['Music', 'Música']) {
          final d = p.join(home, name);
          if (await Directory(d).exists()) roots.add(d);
        }
      }
    }
    return roots;
  }

  /// Folders that hold system sounds or app data, never real music.
  static const _skipDirs = {
    'android', 'notifications', 'ringtones', 'alarms', 'ui', 'audiobooks',
    'whatsapp voice notes', 'whatsapp audio', 'call', 'callrecordings', 'recordings',
    'telegram audio', 'miui', 'cache', 'thumbnails', r'$recycle.bin', 'system volume information',
  };

  /// System folders, plus anything from WhatsApp (voice notes, audios, documents,
  /// WhatsApp Business...): chat audio is not the user's music.
  static bool _skipDir(String name) {
    final n = name.toLowerCase();
    return n.startsWith('.') || _skipDirs.contains(n) || n.contains('whatsapp');
  }

  /// Shorter files are usually beeps, voice notes or app sounds.
  static const _minBytes = 150 * 1024;

  /// Same rules as the folder walk, for a path that came from Android's media list.
  static Future<bool> _isMusicFile(String path) async {
    if (!supportedExtensions.contains(p.extension(path).toLowerCase())) return false;
    if (p.split(p.dirname(path)).any(_skipDir)) return false;
    try {
      return await File(path).length() >= _minBytes;
    } catch (_) {
      return false;
    }
  }

  /// Recursive walk that skips hidden and system folders.
  Future<void> _walk(Directory dir, Set<String> out, {int depth = 0}) async {
    if (depth > 12) return;
    final subdirs = <Directory>[];
    try {
      await for (final e in dir.list(followLinks: false).handleError((_) {})) {
        final name = p.basename(e.path);
        if (name.startsWith('.')) continue;
        if (e is Directory) {
          if (!_skipDir(name)) subdirs.add(e);
        } else if (e is File && supportedExtensions.contains(p.extension(name).toLowerCase())) {
          try {
            if (await e.length() >= _minBytes) out.add(e.path);
          } catch (_) {}
        }
      }
    } catch (_) {
      return; // folder we are not allowed to read
    }
    for (final d in subdirs) {
      await _walk(d, out, depth: depth + 1);
    }
  }

  /// Re-reads every folder. Tracks already known (same path & size) are reused.
  Future<void> rescan() async {
    if (scanning) return;
    scanning = true;
    scanDone = 0;
    scanTotal = 0;
    notifyListeners();

    final roots = <String>{...folders, if (autoScan) ...await deviceRoots()};
    final found = <String>{}; // a Set, so overlapping folders don't duplicate songs
    // Android already knows every song on the phone: start from its list.
    if (autoScan) {
      for (final f in await DeviceMedia.audio()) {
        if (await _isMusicFile(f)) found.add(f);
      }
    }
    for (final root in roots) {
      final dir = Directory(root);
      if (await dir.exists()) await _walk(dir, found);
    }
    final files = found.toList();
    scanTotal = files.length;
    notifyListeners();

    // When the name rules improve, re-read every song once to pick up the new names.
    final parserChanged = await store.read('parser') != nameParserVersion;
    final known = {for (final t in tracks) t.path: t};
    final result = <Track>[];
    final toRead = <String>[];
    for (final f in files) {
      final k = known[f];
      if (k != null && !parserChanged && k.artist != 'Artista desconocido') {
        result.add(k);
      } else {
        toRead.add(f);
      }
    }
    scanDone = result.length;
    notifyListeners();

    final coversDir = store.coversDir.path;
    // Artists that repeat across file names help tell "Artist - Title" from "Title - Artist".
    final artistsFromNames = knownArtists(
      files.map((f) => p.basenameWithoutExtension(f)),
      result.where((t) => t.artist != 'Artista desconocido').map((t) => t.artist),
    );
    const batch = 40;
    for (var i = 0; i < toRead.length; i += batch) {
      final chunk = toRead.sublist(i, (i + batch).clamp(0, toRead.length));
      final read = await Isolate.run(() => chunk.map((f) => _readTrack(f, coversDir, artistsFromNames)).toList());
      result.addAll(read);
      scanDone += chunk.length;
      notifyListeners();
    }

    tracks = _applyEdits(_unifyArtists(result));
    await store.write('parser', nameParserVersion);
    _reindex();
    await store.write('tracks', tracks.map((t) => t.toJson()).toList());
    scanning = false;
    scannedOnce = true;
    notifyListeners();
  }

  // ---------- song editor ----------

  /// The user's corrections win over what the file says; hidden songs drop out.
  List<Track> _applyEdits(List<Track> list) => [
        for (final t in list)
          if (!hidden.contains(t.path))
            if (edits[t.path] case final e?)
              t.copyWith(title: e['title'], artist: e['artist'], album: e['album'], genre: e['genre'], coverPath: e['cover'])
            else
              t,
      ];

  bool isEdited(Track t) => edits.containsKey(t.path);

  /// Saves corrections for one song. Empty fields keep what the file says.
  Future<void> editTrack(Track t, {String? title, String? artist, String? album, String? genre, String? cover}) async {
    final e = Map<String, String>.from(edits[t.path] ?? {});
    void put(String k, String? v) {
      if (v == null) return;
      if (v.trim().isEmpty) {
        e.remove(k);
      } else {
        e[k] = v.trim();
      }
    }

    put('title', title);
    put('artist', artist);
    put('album', album);
    put('genre', genre);
    put('cover', cover);
    edits[t.path] = e;
    _replace(t.copyWith(title: e['title'], artist: e['artist'], album: e['album'], genre: e['genre'], coverPath: e['cover']));
    await store.write('edits', edits);
  }

  /// Forgets the corrections; the original names come back on the next scan.
  Future<void> resetEdits(Track t) async {
    edits.remove(t.path);
    await store.write('edits', edits);
    await rescan();
  }

  void _replace(Track t) {
    final i = tracks.indexWhere((x) => x.path == t.path);
    if (i >= 0) tracks[i] = t;
    _reindex();
    notifyListeners();
    unawaited(store.write('tracks', tracks.map((t) => t.toJson()).toList()));
  }

  /// Removes songs from the library without touching the files.
  Future<void> hide(Iterable<String> paths) async {
    hidden.addAll(paths);
    tracks.removeWhere((t) => hidden.contains(t.path));
    _reindex();
    notifyListeners();
    await store.write('hidden', hidden.toList());
    await store.write('tracks', tracks.map((t) => t.toJson()).toList());
  }

  // ---------- duplicates ----------

  /// Groups of songs that look like the same recording: same title and artist
  /// (ignoring case, accents and "(Official Video)"-style extras) and lengths
  /// within 3 seconds. The best-quality copy comes first in each group.
  List<List<Track>> findDuplicates() {
    final groups = <String, List<Track>>{};
    for (final t in tracks) {
      groups.putIfAbsent('${normalizeName(t.title)}|${normalizeName(t.artist)}', () => []).add(t);
    }
    final out = <List<Track>>[];
    for (final g in groups.values.where((g) => g.length > 1)) {
      g.sort((a, b) => (b.bitrate ?? 0).compareTo(a.bitrate ?? 0));
      final same = g.where((t) => (t.duration - g.first.duration).abs() <= const Duration(seconds: 3)).toList();
      if (same.length > 1) out.add(same);
    }
    return out;
  }

  // ---------- favorites ----------
  bool isFavorite(Track t) => favorites.contains(t.path);

  Future<void> toggleFavorite(Track t) async {
    if (!favorites.remove(t.path)) favorites.add(t.path);
    notifyListeners();
    await store.write('favorites', favorites.toList());
  }

  List<Track> get favoriteTracks => favorites.map(byPath).whereType<Track>().toList();

  // ---------- playlists ----------
  Future<void> createPlaylist(String name) async {
    playlists.putIfAbsent(name, () => []);
    await _savePlaylists();
  }

  Future<void> deletePlaylist(String name) async {
    playlists.remove(name);
    await _savePlaylists();
  }

  Future<void> addToPlaylist(String name, Track t) async {
    final list = playlists.putIfAbsent(name, () => []);
    if (!list.contains(t.path)) list.add(t.path);
    await _savePlaylists();
  }

  Future<void> removeFromPlaylist(String name, Track t) async {
    playlists[name]?.remove(t.path);
    await _savePlaylists();
  }

  List<Track> playlistTracks(String name) =>
      (playlists[name] ?? []).map(byPath).whereType<Track>().toList();

  Future<void> _savePlaylists() async {
    notifyListeners();
    await store.write('playlists', playlists);
  }

  // ---------- stats ----------
  Future<void> recordListen(Track t, Duration listened) async {
    if (listened < const Duration(seconds: 20)) return; // skips don't count
    history.add({'path': t.path, 'at': DateTime.now().millisecondsSinceEpoch, 'ms': listened.inMilliseconds});
    notifyListeners();
    await store.write('history', history);
  }

  // ---------- browse helpers ----------
  List<String> get artists => _distinct((t) => t.artist);
  List<String> get albums => _distinct((t) => t.album);
  List<String> get genres => _distinct((t) => t.genre);

  List<String> _distinct(String Function(Track) f) {
    final s = tracks.map(f).toSet().toList();
    s.sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    return s;
  }

  List<Track> search(String q, {String? artist, String? album, String? genre}) {
    final query = q.trim().toLowerCase();
    return tracks.where((t) {
      if (artist != null && t.artist != artist) return false;
      if (album != null && t.album != album) return false;
      if (genre != null && t.genre != genre) return false;
      if (query.isEmpty) return true;
      return t.title.toLowerCase().contains(query) ||
          t.artist.toLowerCase().contains(query) ||
          t.album.toLowerCase().contains(query);
    }).toList();
  }
}

/// "Lucio y Tomas Pacheco" and "Lucio y Tomás Pacheco" are the same artist:
/// use the most common spelling (preferring the one with accents on a tie).
List<Track> _unifyArtists(List<Track> tracks) {
  final spellings = <String, Map<String, int>>{};
  for (final t in tracks) {
    final m = spellings.putIfAbsent(normalizeName(t.artist), () => {});
    m[t.artist] = (m[t.artist] ?? 0) + 1;
  }
  int accents(String s) => s.runes.where((r) => r > 127).length;
  final best = {
    for (final e in spellings.entries)
      e.key: (e.value.entries.toList()
            ..sort((a, b) => b.value != a.value ? b.value.compareTo(a.value) : accents(b.key).compareTo(accents(a.key))))
          .first
          .key,
  };
  return [
    for (final t in tracks)
      best[normalizeName(t.artist)] == t.artist ? t : t.copyWith(artist: best[normalizeName(t.artist)]),
  ];
}

/// Runs inside a background isolate. [known] = artists seen in several file names.
Track _readTrack(String path, String coversDir, List<String> known) {
  final fileName = p.basenameWithoutExtension(path);
  final (guessArtist, guessTitle) = guessArtistTitle(fileName, known);
  final name = guessTitle;
  try {
    final m = readMetadata(File(path), getImage: true);
    final tagArtist = m.artist?.trim() ?? '';
    final tagTitle = m.title?.trim() ?? '';
    String artist;
    String title;
    if (tagArtist.isNotEmpty) {
      artist = tagArtist;
      // Converters often leave "(Official Video)" etc. in the title tag too.
      title = tagTitle.isNotEmpty ? cleanParts(tagTitle).join(' - ') : name;
    } else if (tagTitle.isNotEmpty) {
      // Title tag but no artist: it's usually "Artist - Title (Letra)" copied from the video.
      final (a, t) = guessArtistTitle(tagTitle, known);
      artist = a ?? guessArtist ?? 'Artista desconocido';
      title = a != null ? t : (guessArtist != null ? name : t);
    } else {
      artist = guessArtist ?? 'Artista desconocido';
      title = name;
    }
    final album = (m.album?.trim().isNotEmpty ?? false) ? m.album!.trim() : 'Álbum desconocido';
    String? cover;
    if (m.pictures.isNotEmpty) {
      final pic = m.pictures.firstWhere(
        (x) => x.pictureType == PictureType.coverFront,
        orElse: () => m.pictures.first,
      );
      final ext = pic.mimetype.contains('png') ? 'png' : 'jpg';
      final key = (album == 'Álbum desconocido' ? path : '$artist|$album').hashCode.toUnsigned(32);
      final file = File(p.join(coversDir, '$key.$ext'));
      if (!file.existsSync()) file.writeAsBytesSync(pic.bytes);
      cover = file.path;
    }
    return Track(
      path: path,
      title: title,
      artist: artist,
      album: album,
      genre: m.genres.isNotEmpty && m.genres.first.trim().isNotEmpty ? m.genres.first.trim() : 'Sin género',
      year: m.year?.year,
      trackNumber: m.trackNumber,
      duration: m.duration ?? Duration.zero,
      sampleRate: m.sampleRate,
      bitrate: m.bitrate,
      coverPath: cover,
    );
  } catch (_) {
    return Track(
      path: path,
      title: name,
      artist: guessArtist ?? 'Artista desconocido',
      album: 'Álbum desconocido',
      genre: 'Sin género',
      duration: Duration.zero,
    );
  }
}
