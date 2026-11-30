import 'dart:io';

import 'package:ffmpeg_kit_flutter_new_min/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new_min/return_code.dart';
import 'package:flutter_soloud/flutter_soloud.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Makes songs in formats the audio engine can't decode (M4A/AAC from
/// Snaptube or WhatsApp, OPUS, WEBM) playable, by converting them once with
/// the FFmpeg built into the app to lossless FLAC in a cache folder.
class Transcoder {
  Transcoder._();

  /// Formats the engine (SoLoud) plays natively.
  static const native = {'.mp3', '.flac', '.wav', '.ogg'};

  /// Cache size limit; the least recently used conversions are removed first.
  static const _maxCacheBytes = 600 * 1024 * 1024;

  static Directory? _dir;
  static final _inFlight = <String, Future<String?>>{};

  static bool needsConversion(String path) => !native.contains(p.extension(path).toLowerCase());

  static Future<Directory> _cacheDir() async {
    if (_dir != null) return _dir!;
    final base = await getApplicationCacheDirectory();
    _dir = Directory(p.join(base.path, 'converted'))..createSync(recursive: true);
    return _dir!;
  }

  /// Returns a path the engine can play: the original file, or its cached
  /// FLAC conversion. Null if the conversion failed.
  static Future<String?> playablePath(String path) async {
    if (!needsConversion(path)) return path;
    final src = File(path);
    final stat = await src.stat();
    // Key on path + size + date, so an edited/replaced file is converted again.
    final key = '$path|${stat.size}|${stat.modified.millisecondsSinceEpoch}'.hashCode.toUnsigned(32);
    final dest = File(p.join((await _cacheDir()).path, '$key.flac'));
    if (await dest.exists() && await dest.length() > 0) {
      dest.setLastModifiedSync(DateTime.now()); // mark as recently used
      return dest.path;
    }
    // Don't convert the same song twice at the same time (e.g. play + next tap).
    return _inFlight.putIfAbsent(dest.path, () async {
      try {
        final tmp = '${dest.path}.part.flac';
        final session = await FFmpegKit.executeWithArguments([
          '-y', '-i', path,
          '-vn', '-map', '0:a:0',
          // Lossless: same sound as the original, just a format the engine reads.
          '-c:a', 'flac', '-compression_level', '0',
          tmp,
        ]);
        if (!ReturnCode.isSuccess(await session.getReturnCode())) return null;
        await File(tmp).rename(dest.path);
        _trimCache();
        return dest.path;
      } catch (_) {
        return null;
      } finally {
        _inFlight.remove(dest.path);
      }
    });
  }

  /// Songs up to this size are read into RAM before playing.
  static const _maxInRam = 80 * 1024 * 1024;

  /// Opens a playable file in the audio engine. The engine decodes while it
  /// plays; reading the file from storage at that moment made the sound stop
  /// for an instant whenever the storage was busy (saving, other apps). So the
  /// compressed file is read into RAM first and decoded from there. Huge
  /// files (long hi-res FLACs) still stream from storage.
  static Future<AudioSource> openSource(String path) async {
    final file = File(path);
    if (await file.length() <= _maxInRam) {
      try {
        final bytes = await file.readAsBytes();
        return await SoLoud.instance.loadMem(path, bytes, mode: LoadMode.disk);
      } catch (_) {
        // fall back to streaming from storage
      }
    }
    return SoLoud.instance.loadFile(path, mode: LoadMode.disk);
  }

  /// Converts the next songs ahead of time so they start instantly. One at a
  /// time: two conversions at once kept the storage too busy for the music.
  static Future<void> prefetch(Iterable<String> paths) async {
    for (final path in paths.take(2).toList()) {
      if (needsConversion(path)) await playablePath(path);
    }
  }

  static Future<void> _trimCache() async {
    try {
      final files = (await _cacheDir()).listSync().whereType<File>().where((f) => f.path.endsWith('.flac')).toList()
        ..sort((a, b) => a.lastModifiedSync().compareTo(b.lastModifiedSync()));
      var total = files.fold<int>(0, (s, f) => s + f.lengthSync());
      for (final f in files) {
        if (total <= _maxCacheBytes) break;
        total -= f.lengthSync();
        f.deleteSync();
      }
    } catch (_) {}
  }
}
