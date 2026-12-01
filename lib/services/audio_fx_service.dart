import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_soloud/flutter_soloud.dart';

import 'json_store.dart';
import 'player_service.dart';

/// 10-band EQ presets, in dB (-12..+12), from 30 Hz to 16 kHz.
const eqPresets = <String, List<double>>{
  'Plano': [0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
  'Graves': [7, 6, 4.5, 2.5, 0.5, 0, 0, 0, 0, 0],
  'Graves extremos': [10, 9, 6.5, 3, 0, -1, -1, 0, 0, 0],
  'Vocal': [-2, -2, -1, 1, 3.5, 4.5, 3.5, 1.5, 0, -1],
  'Rock': [5, 4, 2.5, 0, -1.5, -1, 1, 3, 4, 4.5],
  'Pop': [-1, 0, 1.5, 3, 4, 3, 1.5, 0, -0.5, -1],
  'Electrónica': [6, 5, 3, 0, -1.5, 0.5, 1, 2.5, 4.5, 5],
  'Acústico': [3, 3, 2, 0.5, 1, 1.5, 2.5, 3, 2.5, 1.5],
  'Clásica': [3.5, 2.5, 1.5, 0.5, -0.5, -0.5, 0, 1.5, 2.5, 3.5],
  'Hip-hop': [6.5, 5.5, 2.5, 3, -0.5, -0.5, 1, -0.5, 1.5, 2.5],
  'Audífonos': [3, 2.5, 1, 0, -0.5, 0, 1, 2, 3, 2],
  'Agudos': [0, 0, 0, 0, 0, 1, 2.5, 4.5, 6, 7],
  'Noche (suave)': [-1, -1, 0, 0.5, 1, 1, 0.5, -1.5, -3, -4],
};

/// Ready-made sound moods. Slowed, Nightcore and 8D are Premium.
enum SoundMood { normal, slowed, nightcore, eightD }

extension SoundMoodName on SoundMood {
  String get label => switch (this) {
        SoundMood.normal => 'Normal',
        SoundMood.slowed => 'Slowed + Reverb',
        SoundMood.nightcore => 'Nightcore',
        SoundMood.eightD => 'Audio 8D',
      };

  bool get premium => this != SoundMood.normal;
}

/// Equalizer, volume levelling and crossfade. Applied to the whole output,
/// so it affects every song (and the visualizer reacts to the result).
class AudioFxService extends ChangeNotifier {
  AudioFxService(this.store, this.player);
  final JsonStore store;
  final PlayerService player;
  final _filters = SoLoud.instance.filters;

  static const bands = 10;

  bool eqEnabled = false;
  String eqPreset = 'Plano';
  List<double> gainsDb = List.filled(bands, 0.0);
  bool normalize = false;
  double crossfadeSeconds = 0;

  // Speed, pitch, reverb and moods.
  SoundMood mood = SoundMood.normal;

  /// 0.5..1.5; changes the pitch along with the speed, like a turntable.
  double speed = 1.0;

  /// -12..+12 semitones, without changing the speed.
  double semitones = 0;

  /// 0..1 amount of echo / room.
  double reverb = 0;

  /// DJ mode: beat-matched automatic mixing (replaces the plain crossfade).
  bool djMode = false;
  int djBeats = 16;
  bool djTempoMatch = true;

  /// Center frequency of each band (log-spaced like the native filter).
  static double bandFrequency(int i) => 30 * pow(16000 / 30, i / (bands - 1)).toDouble();

  static String bandLabel(int i) {
    final f = bandFrequency(i);
    if (f >= 1000) {
      final k = f / 1000;
      return '${k >= 10 ? k.round() : k.toStringAsFixed(1).replaceAll('.0', '')}k';
    }
    return '${f.round()}';
  }

  Future<void> load() async {
    final j = await store.read('audio');
    if (j is Map) {
      eqEnabled = j['eq'] as bool? ?? eqEnabled;
      eqPreset = j['preset'] as String? ?? eqPreset;
      final g = (j['gains'] as List?)?.map((e) => (e as num).toDouble()).toList();
      if (g != null && g.length == bands) gainsDb = g;
      normalize = j['norm'] as bool? ?? normalize;
      crossfadeSeconds = (j['xfade'] as num?)?.toDouble() ?? crossfadeSeconds;
      djMode = j['dj'] as bool? ?? djMode;
      djBeats = (j['djBeats'] as num?)?.toInt() ?? djBeats;
      djTempoMatch = j['djTempo'] as bool? ?? djTempoMatch;
      mood = SoundMood.values.asNameMap()[j['mood']] ?? mood;
      speed = (j['speed'] as num?)?.toDouble() ?? speed;
      semitones = (j['semi'] as num?)?.toDouble() ?? semitones;
      reverb = (j['reverb'] as num?)?.toDouble() ?? reverb;
    }
    _applyPlayerFx();
    player.crossfade = Duration(milliseconds: (crossfadeSeconds * 1000).round());
    _applyDj();
    _applyChain();
    notifyListeners();
  }

  Future<void> _save() => store.write('audio', {
        'eq': eqEnabled,
        'preset': eqPreset,
        'gains': gainsDb,
        'norm': normalize,
        'xfade': crossfadeSeconds,
        'dj': djMode,
        'djBeats': djBeats,
        'djTempo': djTempoMatch,
        'mood': mood.name,
        'speed': speed,
        'semi': semitones,
        'reverb': reverb,
      });

  // ---------------- speed, pitch, reverb, moods ----------------

  /// One tap: sets speed, pitch, reverb and 8D for the mood.
  void setMood(SoundMood m) {
    mood = m;
    final (sp, semi, verb) = switch (m) {
      SoundMood.normal => (1.0, 0.0, 0.0),
      SoundMood.slowed => (0.82, 0.0, 0.4),
      SoundMood.nightcore => (1.25, 0.0, 0.0),
      SoundMood.eightD => (1.0, 0.0, 0.18),
    };
    speed = sp;
    semitones = semi;
    reverb = verb;
    _applyPlayerFx();
    _applyChain();
    _changed();
  }

  void setSpeed(double v) {
    speed = (v * 100).round() / 100;
    _applyPlayerFx();
    notifyListeners();
  }

  void setSemitones(double v) {
    semitones = v.roundToDouble();
    _applyChain();
    notifyListeners();
  }

  void setReverb(double v) {
    reverb = v;
    _applyChain();
    notifyListeners();
  }

  /// Back to how the song really sounds (keeps the EQ).
  void resetSound() => setMood(SoundMood.normal);

  void _applyPlayerFx() {
    player.effectSpeed = speed;
    player.pan8d = mood == SoundMood.eightD;
    player.applyEffects();
  }

  /// Free version: Premium moods fall back to normal.
  void applyFreeMoodLimits() {
    if (mood.premium) setMood(SoundMood.normal);
  }

  // ---------------- DJ mode ----------------

  void _applyDj() {
    player.djMode = djMode;
    player.djBeats = djBeats;
    player.djTempoMatch = djTempoMatch;
  }

  void setDjMode(bool v) {
    djMode = v;
    _applyDj();
    _changed();
  }

  void setDjBeats(int beats) {
    djBeats = beats;
    _applyDj();
    _changed();
  }

  void setDjTempoMatch(bool v) {
    djTempoMatch = v;
    _applyDj();
    _changed();
  }

  void _changed() {
    notifyListeners();
    _save();
  }

  // ---------------- equalizer ----------------

  void setEqEnabled(bool v) {
    eqEnabled = v;
    _applyChain();
    _changed();
  }

  void applyPreset(String name) {
    final p = eqPresets[name];
    if (p == null) return;
    eqPreset = name;
    gainsDb = List.of(p);
    if (!eqEnabled) {
      eqEnabled = true;
      _applyChain();
    } else {
      _applyGains();
    }
    _changed();
  }

  void setBand(int i, double db) {
    gainsDb[i] = db.clamp(-12, 12);
    eqPreset = 'Personalizado';
    _applyGains();
    notifyListeners();
  }

  /// Called when the user lets go of a slider (avoids writing the file 60x/s).
  void commit() => _save();

  void _applyGains() {
    if (!eqEnabled) return;
    try {
      final eq = _filters.parametricEqFilter;
      for (var i = 0; i < bands; i++) {
        // dB -> linear gain (1.0 = unchanged; the filter accepts 0..4 = up to +12 dB).
        eq.bandGain(i).value = pow(10, gainsDb[i] / 20).toDouble().clamp(0.0, 4.0);
      }
    } catch (e) {
      debugPrint('EQ: $e');
    }
  }

  // ---------------- normalization ----------------

  void setNormalize(bool v) {
    normalize = v;
    _applyChain();
    _changed();
  }

  // ---------------- crossfade ----------------

  /// Crossfade and the moods are Premium: without it, saved values switch off.
  void applyFreeLimits() {
    if (crossfadeSeconds != 0) setCrossfade(0);
    applyFreeMoodLimits();
  }

  void setCrossfade(double seconds) {
    crossfadeSeconds = seconds;
    player.crossfade = Duration(milliseconds: (seconds * 1000).round());
    _changed();
  }

  /// Rebuilds the filter chain in a fixed order:
  /// EQ -> pitch -> reverb -> compressor -> limiter. Effects that are off are
  /// left out entirely, so they cost nothing.
  void _applyChain() {
    try {
      final eq = _filters.parametricEqFilter;
      final pitch = _filters.pitchShiftFilter;
      final verb = _filters.freeverbFilter;
      final comp = _filters.compressorFilter;
      final lim = _filters.limiterFilter;
      if (lim.isActive) lim.deactivate();
      if (comp.isActive) comp.deactivate();
      if (verb.isActive) verb.deactivate();
      if (pitch.isActive) pitch.deactivate();
      if (eq.isActive) eq.deactivate();
      if (eqEnabled) {
        eq.activate();
        eq.stftWindowSize.value = 1024;
        eq.numBands.value = bands.toDouble();
        _applyGains();
      }
      if (semitones != 0) {
        pitch.activate();
        pitch.wet.value = 1;
        pitch.semitones.value = semitones;
      }
      if (reverb > 0.01) {
        verb.activate();
        verb.wet.value = reverb.clamp(0.0, 1.0);
        verb.roomSize.value = 0.55 + reverb * 0.4; // more reverb = bigger hall
        verb.damp.value = 0.5;
        verb.width.value = 1;
      }
      if (normalize) {
        // Gentle leveller: quiet songs come up, loud ones come down.
        comp.activate();
        comp.threshold.value = -22;
        comp.ratio.value = 3;
        comp.kneeWidth.value = 8;
        comp.attackTime.value = 15;
        comp.releaseTime.value = 350;
        comp.makeupGain.value = 7;
      }
      if (eqEnabled || normalize) {
        // Never let EQ boosts or the leveller clip (distort) on good headphones.
        lim.activate();
        lim.threshold.value = -1.5;
        lim.outputCeiling.value = -0.3;
        lim.kneeWidth.value = 2;
        lim.releaseTime.value = 120;
        lim.attackTime.value = 1;
      }
    } catch (e) {
      debugPrint('Audio FX: $e');
    }
  }
}
