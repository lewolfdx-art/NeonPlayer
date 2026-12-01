/// A single audio file in the library.
class Track {
  final String path;
  final String title;
  final String artist;
  final String album;
  final String genre;
  final int? year;
  final int? trackNumber;
  final Duration duration;
  final int? sampleRate;
  final int? bitrate;

  /// Path to the cached cover image (extracted from the file tags), if any.
  final String? coverPath;

  const Track({
    required this.path,
    required this.title,
    required this.artist,
    required this.album,
    required this.genre,
    required this.duration,
    this.year,
    this.trackNumber,
    this.sampleRate,
    this.bitrate,
    this.coverPath,
  });

  Track copyWith({String? artist, String? title, String? album, String? genre, String? coverPath}) => Track(
        path: path,
        title: title ?? this.title,
        artist: artist ?? this.artist,
        album: album ?? this.album,
        genre: genre ?? this.genre,
        duration: duration,
        year: year,
        trackNumber: trackNumber,
        sampleRate: sampleRate,
        bitrate: bitrate,
        coverPath: coverPath ?? this.coverPath,
      );

  String get extension {
    final dot = path.lastIndexOf('.');
    return dot < 0 ? '' : path.substring(dot + 1).toUpperCase();
  }

  bool get isLossless => const {'FLAC', 'WAV', 'AIFF', 'AIF'}.contains(extension);

  /// "FLAC · 96 kHz" style quality label.
  String get qualityLabel {
    final parts = <String>[extension];
    if (sampleRate != null && sampleRate! > 0) {
      final khz = sampleRate! / 1000;
      parts.add('${khz == khz.roundToDouble() ? khz.toInt() : khz.toStringAsFixed(1)} kHz');
    }
    if (!isLossless && bitrate != null && bitrate! > 0) {
      parts.add('${(bitrate! / 1000).round()} kbps');
    }
    return parts.join(' · ');
  }

  bool get isHiRes => isLossless && (sampleRate ?? 0) > 48000;

  Map<String, dynamic> toJson() => {
        'path': path,
        'title': title,
        'artist': artist,
        'album': album,
        'genre': genre,
        'year': year,
        'track': trackNumber,
        'ms': duration.inMilliseconds,
        'sr': sampleRate,
        'br': bitrate,
        'cover': coverPath,
      };

  factory Track.fromJson(Map<String, dynamic> j) => Track(
        path: j['path'] as String,
        title: j['title'] as String,
        artist: j['artist'] as String,
        album: j['album'] as String,
        genre: j['genre'] as String,
        year: j['year'] as int?,
        trackNumber: j['track'] as int?,
        duration: Duration(milliseconds: (j['ms'] as int?) ?? 0),
        sampleRate: j['sr'] as int?,
        bitrate: j['br'] as int?,
        coverPath: j['cover'] as String?,
      );
}
