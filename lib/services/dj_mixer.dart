import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_soloud/flutter_soloud.dart';

import '../models/track.dart';
import 'beat_analyzer.dart';
import 'transcoder.dart';

/// One turntable: its own song, volume, tempo, EQ and effects.
class Deck {
  Deck(this.name, this._soloud, this._analyzer, this._changed);
  final String name;
  final SoLoud _soloud;
  final BeatAnalyzer? _analyzer;
  final VoidCallback _changed;

  Track? track;
  TrackAnalysis? analysis;
  AudioSource? _src;
  SoundHandle? _h;
  bool loading = false;
  bool playing = false;
  String? error;
  Duration position = Duration.zero;
  Duration duration = Duration.zero;

  double volume = 0.85;
  double _xfadeGain = 1;

  /// EQ knobs: -1 = band removed, 0 = flat, +1 = boosted.
  double low = 0, mid = 0, high = 0;

  /// Sweep filter: below 0 cuts the highs, above 0 cuts the bass, 0 = off.
  double filter = 0;

  /// Tempo offset (-0.16..+0.16) and the temporary push from the jog wheel.
  double pitch = 0;
  double _bend = 0;
  bool echo = false, reverb = false;

  double cue = 0; // seconds
  bool loopOn = false;
  double _loopStart = 0, _loopEnd = 0;

  bool get loaded => _src != null;
  double get speed => 1 + pitch + _bend;
  double get posSec => position.inMilliseconds / 1000;
  double get durSec => duration.inMilliseconds / 1000;

  /// Tempo right now, including the pitch fader.
  double? get bpm => analysis == null || !analysis!.reliable ? null : analysis!.bpm * (1 + pitch);

  /// Which of the 16 ring lights is on (the beat being played).
  int get beatIndex {
    final a = analysis;
    if (a == null) return -1;
    return ((posSec - a.beat0) / a.period).floor() % 16;
  }

  bool get _valid => _h != null && _soloud.getIsValidVoiceHandle(_h!);

  // ---------------- loading ----------------

  Future<void> load(Track t) async {
    await unload();
    track = t;
    loading = true;
    error = null;
    pitch = 0;
    position = Duration.zero;
    duration = t.duration;
    low = mid = high = filter = 0;
    echo = reverb = loopOn = false;
    _changed();
    try {
      final path = await Transcoder.playablePath(t.path);
      if (path == null) throw 'formato no compatible';
      final src = await Transcoder.openSource(path);
      _src = src;
      final len = _soloud.getLength(src);
      if (len > Duration.zero) duration = len;
      // Single-sound filters must exist before the sound starts.
      src.filters.parametricEqFilter.activate();
      src.filters.biquadFilter.activate();
      src.filters.echoFilter.activate();
      src.filters.freeverbFilter.activate();
      _analyzer?.analyze(t.path).then((a) {
        if (track?.path != t.path || a == null) return;
        analysis = a;
        // Start ready on the first real beat.
        cue = a.reliable ? a.beatAtOrAfter(a.start) : a.start;
        if (!playing && position == Duration.zero) seek(cue);
        _applyEcho();
        _changed();
      });
    } catch (e) {
      error = 'No se pudo cargar: $e';
      track = null;
    }
    loading = false;
    _changed();
  }

  Future<void> unload() async {
    final h = _h;
    final s = _src;
    _h = null;
    _src = null;
    playing = false;
    analysis = null;
    if (h != null && _soloud.getIsValidVoiceHandle(h)) await _soloud.stop(h);
    if (s != null) await _soloud.disposeSource(s);
  }

  // ---------------- transport ----------------

  /// Creates the playing voice (paused) and applies every setting to it.
  void _ensureVoice() {
    final s = _src;
    if (s == null || _valid) return;
    final h = _soloud.play(s, volume: volume * _xfadeGain, paused: true);
    _h = h;
    try {
      final eq = s.filters.parametricEqFilter;
      eq.numBands(soundHandle: h).value = 3;
      final b = s.filters.biquadFilter;
      b.resonance(soundHandle: h).value = 1.2;
      s.filters.freeverbFilter.roomSize(soundHandle: h).value = 0.75;
      s.filters.freeverbFilter.damp(soundHandle: h).value = 0.4;
      s.filters.echoFilter.decay(soundHandle: h).value = 0.5;
    } catch (_) {}
    _applyEq();
    _applyFilter();
    _applyEcho();
    _applyReverb();
    _soloud.setRelativePlaySpeed(h, speed);
    if (position > Duration.zero) _soloud.seek(h, position);
  }

  void togglePlay() => playing ? pause() : play();

  void play() {
    if (!loaded) return;
    _ensureVoice();
    final h = _h;
    if (h == null) return;
    _soloud.setPause(h, false);
    playing = true;
    _changed();
  }

  void pause() {
    final h = _h;
    if (h != null && _valid) _soloud.setPause(h, true);
    playing = false;
    _changed();
  }

  void seek(double seconds) {
    final t = Duration(milliseconds: (seconds.clamp(0.0, max(0.0, durSec - 0.05)) * 1000).round());
    position = t;
    if (_valid) _soloud.seek(_h!, t);
    _changed();
  }

  /// Classic CUE: while playing, go back to the cue point and stop. While
  /// stopped, the current position becomes the new cue point.
  void pressCue() {
    if (!loaded) return;
    if (playing) {
      pause();
      seek(cue);
    } else if ((posSec - cue).abs() > 0.02) {
      cue = posSec;
      _changed();
    }
  }

  /// Jog wheel: nudges the tempo while playing, scrubs the song while stopped.
  void jog(double seconds) {
    if (playing) {
      _bend = (seconds * 6).clamp(-0.3, 0.3);
      _applySpeed();
    } else {
      seek(posSec + seconds);
    }
  }

  void jogEnd() {
    _bend = 0;
    _applySpeed();
  }

  /// Loops the next 4 beats (or 2 s when the song has no clear beat).
  void toggleLoop() {
    if (!loaded) return;
    if (loopOn) {
      loopOn = false;
    } else {
      final a = analysis;
      _loopStart = a != null && a.reliable ? a.beatAtOrAfter(posSec) - a.period : posSec;
      _loopStart = max(0, _loopStart);
      _loopEnd = _loopStart + (a != null && a.reliable ? a.period * 4 : 2);
      loopOn = true;
    }
    _changed();
  }

  // ---------------- settings ----------------

  void setXfade(double g) {
    _xfadeGain = g;
    _applyVolume();
  }

  void setVolume(double v) {
    volume = v.clamp(0, 1);
    _applyVolume();
    _changed();
  }

  void _applyVolume() {
    if (_valid) _soloud.setVolume(_h!, volume * _xfadeGain);
  }

  void setPitch(double p) {
    pitch = p.clamp(-0.16, 0.16);
    _applySpeed();
    _changed();
  }

  void _applySpeed() {
    if (_valid) _soloud.setRelativePlaySpeed(_h!, speed);
  }

  void setEq({double? low, double? mid, double? high}) {
    this.low = low ?? this.low;
    this.mid = mid ?? this.mid;
    this.high = high ?? this.high;
    _applyEq();
    _changed();
  }

  void _applyEq() {
    if (!_valid || _src == null) return;
    try {
      final eq = _src!.filters.parametricEqFilter;
      // -1 kills the band, +1 doubles it (+6 dB).
      for (final (band, v) in [(0, low), (1, mid), (2, high)]) {
        eq.bandGain(band, soundHandle: _h).value = (1 + v).clamp(0.0, 2.0);
      }
    } catch (_) {}
  }

  void setFilter(double v) {
    filter = v.clamp(-1, 1);
    _applyFilter();
    _changed();
  }

  void _applyFilter() {
    if (!_valid || _src == null) return;
    try {
      final b = _src!.filters.biquadFilter;
      final h = _h;
      if (filter.abs() < 0.03) {
        b.wet(soundHandle: h).value = 0;
        return;
      }
      b.wet(soundHandle: h).value = 1;
      if (filter < 0) {
        b.type(soundHandle: h).value = 0; // low-pass: closes from 16 kHz to 200 Hz
        b.frequency(soundHandle: h).value = 16000 * pow(200 / 16000, -filter).toDouble();
      } else {
        b.type(soundHandle: h).value = 1; // high-pass: opens from 30 Hz to 5 kHz
        b.frequency(soundHandle: h).value = 30 * pow(5000 / 30, filter).toDouble();
      }
    } catch (_) {}
  }

  void toggleEcho() {
    echo = !echo;
    _applyEcho();
    _changed();
  }

  void _applyEcho() {
    if (!_valid || _src == null) return;
    try {
      final e = _src!.filters.echoFilter;
      e.wet(soundHandle: _h).value = echo ? 0.5 : 0;
      // On the beat: three quarters of a beat, a classic DJ delay.
      e.delay(soundHandle: _h).value = (analysis?.reliable ?? false) ? analysis!.period * 0.75 : 0.35;
    } catch (_) {}
  }

  void toggleReverb() {
    reverb = !reverb;
    _applyReverb();
    _changed();
  }

  void _applyReverb() {
    if (!_valid || _src == null) return;
    try {
      _src!.filters.freeverbFilter.wet(soundHandle: _h).value = reverb ? 0.45 : 0;
    } catch (_) {}
  }

  // ---------------- clock ----------------

  void tick() {
    final h = _h;
    if (h == null) return;
    if (!_valid) {
      // The song reached its end.
      _h = null;
      playing = false;
      position = Duration.zero;
      return;
    }
    position = _soloud.getPosition(h);
    if (loopOn && posSec >= _loopEnd) seek(_loopStart);
  }

  /// Matches this deck to [master]: same tempo, beats lined up.
  void syncTo(Deck master) {
    final a = analysis, m = master.analysis;
    if (a == null || m == null || !a.reliable || !m.reliable) return;
    var ratio = m.bpm * (1 + master.pitch) / a.bpm;
    if (ratio > 1.5) ratio /= 2; // half/double time
    if (ratio < 0.67) ratio *= 2;
    setPitch(ratio - 1);
    // Beat phases, as a fraction of a beat.
    double frac(Deck d) {
      final v = (d.posSec - d.analysis!.beat0) / d.analysis!.period;
      return v - v.floorToDouble();
    }

    var diff = frac(master) - frac(this);
    if (diff > 0.5) diff -= 1;
    if (diff < -0.5) diff += 1;
    seek(posSec + diff * a.period);
  }
}

/// Two decks and a crossfader. Independent from the normal player.
class DjMixer extends ChangeNotifier {
  DjMixer(BeatAnalyzer? analyzer) {
    a = Deck('A', _soloud, analyzer, notifyListeners);
    b = Deck('B', _soloud, analyzer, notifyListeners);
    _applyXfade();
    _timer = Timer.periodic(const Duration(milliseconds: 40), (_) {
      a.tick();
      b.tick();
      if (a.playing || b.playing) notifyListeners();
    });
  }

  final _soloud = SoLoud.instance;
  late final Deck a, b;
  late final Timer _timer;

  /// -1 = only deck A, 0 = both, +1 = only deck B.
  double crossfader = 0;

  void setCrossfader(double v) {
    crossfader = v.clamp(-1, 1);
    _applyXfade();
    notifyListeners();
  }

  /// Equal-power curve: the total loudness stays even across the fade.
  void _applyXfade() {
    final t = (crossfader + 1) / 2 * pi / 2;
    a.setXfade(cos(t));
    b.setXfade(sin(t));
  }

  Future<void> shutdown() async {
    _timer.cancel();
    await a.unload();
    await b.unload();
  }
}
