import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Tiny JSON-file persistence: one file per key in the app support folder.
class JsonStore {
  JsonStore._(this.dir);
  final Directory dir;

  static Future<JsonStore> open() async {
    final base = await getApplicationSupportDirectory();
    final dir = Directory(p.join(base.path, 'neon_player'));
    await dir.create(recursive: true);
    return JsonStore._(dir);
  }

  Directory get coversDir => Directory(p.join(dir.path, 'covers'))..createSync(recursive: true);
  Directory get backgroundsDir => Directory(p.join(dir.path, 'backgrounds'))..createSync(recursive: true);

  File _file(String key) => File(p.join(dir.path, '$key.json'));

  Future<dynamic> read(String key) async {
    final f = _file(key);
    if (!await f.exists()) return null;
    try {
      return jsonDecode(await f.readAsString());
    } catch (_) {
      return null;
    }
  }

  /// One write at a time per file: two saves racing on the same key used to
  /// delete each other's file ("Cannot delete file session.json").
  final _queues = <String, Future<void>>{};

  /// [durable] forces the data onto the storage chip right away (fsync). That
  /// briefly blocks every other read on the phone, including the song being
  /// played, so frequent saves (playback position, caches) pass false.
  Future<void> write(String key, Object? value, {bool durable = true}) {
    final data = jsonEncode(value); // snapshot now, write in order
    final prev = _queues[key] ?? Future.value();
    final next = prev.then((_) => _writeNow(key, data, durable)).catchError((Object e) {
      // A failed save must never crash the app; the next save will retry.
    });
    _queues[key] = next;
    return next;
  }

  Future<void> _writeNow(String key, String data, bool durable) async {
    final f = _file(key);
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsString(data, flush: durable);
    try {
      await tmp.rename(f.path); // atomic replace on Android
    } on FileSystemException {
      // Windows can't rename over an existing file.
      try {
        await f.delete();
      } on FileSystemException {
        // already gone
      }
      await tmp.rename(f.path);
    }
  }
}
