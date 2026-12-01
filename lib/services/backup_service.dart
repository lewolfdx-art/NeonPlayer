import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:path/path.dart' as p;

import 'audio_fx_service.dart';
import 'library_service.dart';
import 'settings_service.dart';

/// Copies playlists, favourites, listening stats, song edits and settings to
/// one file the user keeps (Drive, WhatsApp, a USB stick...), and brings them
/// back on a new phone. Premium status and codes are not included.
class BackupService {
  static const _keys = ['favorites', 'playlists', 'history', 'edits', 'hidden', 'settings', 'audio'];

  /// Saves the backup where the user chooses. Returns false if cancelled.
  static Future<bool> export(LibraryService lib) async {
    final data = <String, dynamic>{'app': 'NeonPlayer', 'version': 1, 'date': DateTime.now().toIso8601String()};
    for (final k in _keys) {
      final v = await lib.store.read(k);
      if (v != null) data[k] = v;
    }
    final d = DateTime.now();
    final name = 'NeonPlayer-copia-${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}.json';
    final uri = await FilePicker.saveFile(
      fileName: name,
      bytes: Uint8List.fromList(utf8.encode(jsonEncode(data))),
      mimeType: 'application/json',
      dialogTitle: 'Guardar copia de seguridad',
    );
    return uri != null;
  }

  /// Restores a backup. Songs are matched by path, or by file name when the
  /// new phone keeps the music in other folders. Returns how many favourites
  /// and playlist songs were found, or null if the file isn't a backup.
  static Future<int?> import(LibraryService lib, SettingsService settings, AudioFxService fx) async {
    // Android can't always filter .json files, so any file may be picked and checked here.
    final f = await FilePicker.pickFile(dialogTitle: 'Elige tu copia de NeonPlayer');
    final path = f?.path;
    if (path == null) return null;
    final Map<String, dynamic> data;
    try {
      data = jsonDecode(await File(path).readAsString()) as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
    if (data['app'] != 'NeonPlayer') return null;

    // Same file name, different folder -> the same song.
    final byName = {for (final t in lib.tracks) p.basename(t.path): t.path};
    var found = 0;
    String map(String path) {
      if (lib.byPath(path) != null) {
        found++;
        return path;
      }
      final other = byName[p.basename(path)];
      if (other != null) found++;
      return other ?? path;
    }

    if (data['favorites'] is List) data['favorites'] = [for (final x in data['favorites'] as List) map(x as String)];
    if (data['hidden'] is List) data['hidden'] = [for (final x in data['hidden'] as List) map(x as String)];
    if (data['playlists'] is Map) {
      data['playlists'] = (data['playlists'] as Map).map((k, v) => MapEntry(k, [for (final x in v as List) map(x as String)]));
    }
    if (data['edits'] is Map) data['edits'] = (data['edits'] as Map).map((k, v) => MapEntry(map(k as String), v));
    if (data['history'] is List) {
      data['history'] = [
        for (final h in (data['history'] as List).cast<Map>()) {...h, 'path': map(h['path'] as String)},
      ];
    }
    for (final k in _keys) {
      if (data.containsKey(k)) await lib.store.write(k, data[k]);
    }
    await Future.wait([lib.load(), settings.load(), fx.load()]);
    return found;
  }
}
