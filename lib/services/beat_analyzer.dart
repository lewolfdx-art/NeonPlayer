import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:ffmpeg_kit_flutter_new_min/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new_min/return_code.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'json_store.dart';

/// What the DJ needs to know about a song.
class TrackAnalysis {
  const TrackAnalysis({
    required this.bpm,
    required this.beat0,
    required this.confidence,
    required this.start,
    required this.end,
    this.peaks = const [],
  });

  /// Loudness outline of the whole song (0..1, ~160 points) for the waveform bar.
  final List<double> peaks;

  /// Tempo in beats per minute.
  final double bpm;

  /// Time of a beat (seconds); every beat is beat0 + k * 60 / bpm.
  final double beat0;

  /// 0..1, how clear the beat is. Low on ballads or live recordings.
  final double confidence;

  /// Where the music really starts / ends (seconds), ignoring silence.
  final double start;
  final double end;

  double get period => 60 / bpm;
  bool get reliable => confidence >= 0.3;

  /// First beat at or after [t].
  double beatAtOrAfter(double t) {
    final k = ((t - beat0) / period).ceilToDouble();
    return max(0, beat0 + k * period);
  }

  Map<String, dynamic> toJson() => {
        'bpm': bpm,
        'b0': beat0,
        'c': confidence,
        's': start,
        'e': end,
        'pk': [for (final v in peaks) (v * 100).round()],
      };

  factory TrackAnalysis.fromJson(Map<String, dynamic> j) => TrackAnalysis(
        bpm: (j['bpm'] as num).toDouble(),
        beat0: (j['b0'] as num).toDouble(),
        confidence: (j['c'] as num).toDouble(),
        start: (j['s'] as num).toDouble(),
        end: (j['e'] as num).toDouble(),
        peaks: [for (final v in (j['pk'] as List? ?? const [])) (v as num) / 100],
      );
}

/// Finds tempo, beat grid and the real start/end of songs. Decodes with the
/// built-in FFmpeg to low-rate mono PCM and analyses it in a background isolate.
class BeatAnalyzer {
  BeatAnalyzer(this.store);
  final JsonStore store;

  static const _rate = 11025;
  static const _hop = 256; // ~23 ms per analysis frame

  final Map<String, TrackAnalysis> _cache = {};
  final Map<String, Future<TrackAnalysis?>> _inFlight = {};
  bool _loaded = false;

  TrackAnalysis? cached(String path) => _cache[path];

  Future<void> _load() async {
    if (_loaded) return;
    _loaded = true;
    final j = await store.read('analysis');
    if (j is Map) {
      j.forEach((k, v) {
        try {
          _cache[k as String] = TrackAnalysis.fromJson(Map<String, dynamic>.from(v as Map));
        } catch (_) {}
      });
    }
  }

  /// A result saved earlier, without analysing anything new (cheap).
  Future<TrackAnalysis?> lookup(String path) async {
    await _load();
    final hit = _cache[path];
    return hit != null && hit.peaks.isNotEmpty ? hit : null;
  }

  Timer? _saveTimer;

  /// The cache holds every analysed song; rewriting it after each one made the
  /// storage busy right while music was streaming. Save once things are quiet.
  void _saveSoon() {
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(seconds: 30), () {
      store.write('analysis', _cache.map((k, v) => MapEntry(k, v.toJson())), durable: false);
    });
  }

  Future<TrackAnalysis?> analyze(String path) async {
    await _load();
    final hit = _cache[path];
    if (hit != null && hit.peaks.isNotEmpty) return hit; // older results lack the waveform
    return _inFlight.putIfAbsent(path, () async {
      try {
        final tmp = await getTemporaryDirectory();
        final raw = p.join(tmp.path, 'beat_${path.hashCode.toUnsigned(32)}.pcm');
        final session = await FFmpegKit.executeWithArguments([
          '-y', '-i', path, '-vn', '-ac', '1', '-ar', '$_rate',
          '-f', 's16le', '-acodec', 'pcm_s16le', raw,
        ]);
        if (!ReturnCode.isSuccess(await session.getReturnCode())) return null;
        final bytes = await File(raw).readAsBytes();
        await File(raw).delete();
        final result = await _runAnalysis(bytes);
        if (result != null) {
          _cache[path] = result;
          _saveSoon();
        }
        return result;
      } catch (_) {
        return null;
      } finally {
        _inFlight.remove(path);
      }
    });
  }
}

/// Top-level on purpose: a closure created inside a method would also capture
/// `this` (with its futures), which can't be sent to another isolate.
Future<TrackAnalysis?> _runAnalysis(Uint8List bytes) =>
    Isolate.run(() => analyzePcm(bytes, BeatAnalyzer._rate, BeatAnalyzer._hop));

/// Pure analysis of 16-bit mono PCM. Public so it can be tested on its own.
TrackAnalysis? analyzePcm(Uint8List bytes, int rate, int hop) {
  final samples = bytes.buffer.asInt16List(bytes.offsetInBytes, bytes.lengthInBytes ~/ 2);
  final frames = samples.length ~/ hop;
  if (frames < 200) return null; // under ~5 s
  final fps = rate / hop;

  // Per frame: overall loudness, low-band energy (kick/bass) and high-band
  // energy (hats/snare), using a one-pole low-pass to split the bands.
  final rms = Float64List(frames);
  final low = Float64List(frames);
  final high = Float64List(frames);
  var lp = 0.0;
  const a = 0.06; // ~110 Hz cutoff at 11 kHz
  for (var f = 0; f < frames; f++) {
    var sAll = 0.0, sLow = 0.0, sHigh = 0.0;
    for (var i = f * hop; i < (f + 1) * hop; i++) {
      final x = samples[i] / 32768.0;
      lp += a * (x - lp);
      final h = x - lp;
      sAll += x * x;
      sLow += lp * lp;
      sHigh += h * h;
    }
    rms[f] = sqrt(sAll / hop);
    low[f] = sLow / hop;
    high[f] = sHigh / hop;
  }

  // Real start / end of the music (ignores silent intros and tails).
  final maxRms = rms.reduce(max);
  if (maxRms < 1e-4) return null;
  final thr = maxRms * 0.08;
  var first = 0;
  while (first < frames - 1 && rms[first] < thr) {
    first++;
  }
  var last = frames - 1;
  while (last > first && rms[last] < thr) {
    last--;
  }

  // Onset strength: rises in log energy (bass weighted double).
  final onset = Float64List(frames);
  for (var f = 1; f < frames; f++) {
    final dl = log(low[f] + 1e-9) - log(low[f - 1] + 1e-9);
    final dh = log(high[f] + 1e-9) - log(high[f - 1] + 1e-9);
    onset[f] = 2 * max(0.0, dl) + max(0.0, dh);
  }
  var mean = 0.0;
  for (final v in onset) {
    mean += v;
  }
  mean /= frames;
  for (var f = 0; f < frames; f++) {
    onset[f] = max(0.0, onset[f] - mean);
  }

  // Tempo: autocorrelation over 70..180 BPM, gently preferring ~120 BPM so
  // half/double tempo mistakes are less likely.
  double ac(double lag) {
    final l0 = lag.floor();
    final fr = lag - l0;
    var s = 0.0;
    for (var f = first; f < last - l0 - 1; f++) {
      s += onset[f] * (onset[f + l0] * (1 - fr) + onset[f + l0 + 1] * fr);
    }
    return s;
  }

  var energy = 0.0;
  for (var f = first; f < last; f++) {
    energy += onset[f] * onset[f];
  }
  if (energy <= 0) return null;

  var bestBpm = 120.0, bestScore = -1.0;
  final scores = <double>[];
  for (var bpm = 70.0; bpm <= 180.0; bpm += 0.5) {
    final lag = 60 * fps / bpm;
    // Sum the first beats of the comb: the true tempo lines up on all of them.
    final raw = ac(lag) + 0.5 * ac(lag * 2) + 0.25 * ac(lag * 4);
    final prior = exp(-pow(log2(bpm / 120), 2) / (2 * 0.5 * 0.5));
    final score = raw * (0.6 + 0.4 * prior);
    scores.add(score);
    if (score > bestScore) {
      bestScore = score;
      bestBpm = bpm;
    }
  }
  // Refine to 0.02 BPM around the winner using far-apart beats (8, 16, 32
  // beats later): a tiny tempo error adds up over those distances, so they
  // pin the tempo down far more precisely than neighbouring beats.
  final coarse = bestBpm;
  var fineBpm = coarse, fineScore = -1.0;
  for (var bpm = coarse - 1.5; bpm <= coarse + 1.5; bpm += 0.02) {
    final lag = 60 * fps / bpm;
    final s = ac(lag * 8) + ac(lag * 16) + ac(lag * 32);
    if (s > fineScore) {
      fineScore = s;
      fineBpm = bpm;
    }
  }
  bestBpm = fineBpm;
  final avg = scores.reduce((x, y) => x + y) / scores.length;
  final confidence = ((bestScore / (avg + 1e-12) - 1) / 1.5).clamp(0.0, 1.0);

  // Beat phase: the offset whose comb of beats lands on the most onsets.
  final period = 60 * fps / bestBpm;
  var bestPhase = 0.0, bestPhaseScore = -1.0;
  for (var ph = 0.0; ph < period; ph += 0.25) {
    var s = 0.0;
    for (var t = first + ph; t < last; t += period) {
      final i = t.round();
      // Small window absorbs timing jitter of live playing.
      s += onset[i] + 0.5 * (i > 0 ? onset[i - 1] : 0) + 0.5 * (i + 1 < frames ? onset[i + 1] : 0);
    }
    if (s > bestPhaseScore) {
      bestPhaseScore = s;
      bestPhase = ph;
    }
  }

  // Waveform outline: loudest frame in each of 160 slices, gently compressed
  // so quiet passages still show.
  const slices = 160;
  final peaks = <double>[];
  for (var k = 0; k < slices; k++) {
    final a0 = (k * frames / slices).floor();
    final a1 = max(a0 + 1, ((k + 1) * frames / slices).floor());
    var m = 0.0;
    for (var f = a0; f < a1 && f < frames; f++) {
      m = max(m, rms[f]);
    }
    peaks.add(pow(m / maxRms, 0.7).toDouble().clamp(0.0, 1.0));
  }

  return TrackAnalysis(
    bpm: double.parse(bestBpm.toStringAsFixed(2)),
    beat0: (first + bestPhase) / fps,
    confidence: double.parse(confidence.toStringAsFixed(3)),
    start: first / fps,
    end: (last + 1) / fps,
    peaks: peaks,
  );
}

double log2(double x) => log(x) / ln2;
