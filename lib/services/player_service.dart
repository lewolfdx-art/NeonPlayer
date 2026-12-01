import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_soloud/flutter_soloud.dart';

import '../models/track.dart';
import 'library_service.dart';
import 'beat_analyzer.dart';
import 'lyrics.dart';
import 'transcoder.dart';

enum LoopMode { off, all, one }

class PlayerService extends ChangeNotifier {
  PlayerService(this.library) {
    library.addListener(_refreshFromLibrary);
  }
  final LibraryService library;

  /// A song edited in the editor shows its new name in the queue and player too.
  void _refreshFromLibrary() {
    var changed = false;
    for (var i = 0; i < _queue.length; i++) {
      final fresh = library.byPath(_queue[i].path);
      if (fresh != null && !identical(fresh, _queue[i])) {
        _queue[i] = fresh;
        changed = true;
      }
    }
    if (changed) notifyListeners();
  }
  final _soloud = SoLoud.instance;

  AudioSource? _source;
  SoundHandle? _handle;
  StreamSubscription<void>? _endSub;
  Timer? _ticker;
  int _loadToken = 0;
  int _ticks = 0;

  /// The queue as the user built it, and the order it is actually played in.
  List<Track> _queue = [];
  List<int> _order = [];
  int _pos = -1;

  bool shuffle = false;
  LoopMode repeat = LoopMode.off;
  bool playing = false;
  double volume = 0.8;
  Duration position = Duration.zero;
  Duration duration = Duration.zero;
  Lyrics? lyrics;
  String? error;

  /// True while an M4A/AAC/OPUS song is being converted before it can play.
  bool preparing = false;

  Duration _listened = Duration.zero;
  bool _ducked = false;

  /// Overlap between songs (0 = off). Set by AudioFxService.
  Duration crossfade = Duration.zero;
  bool _crossfading = false;

  // ---------------- DJ mode ----------------
  /// Finds BPM / beats / real start-end of songs. Set from main.
  BeatAnalyzer? analyzer;

  /// Mix songs like a DJ: on the beat, tempo-matched, with a bass swap.
  bool djMode = false;

  /// Length of each DJ transition, in beats of the outgoing song.
  int djBeats = 16;

  /// Nudge the incoming song's speed (±8 % max) so both tempos match.
  bool djTempoMatch = true;

  /// Free version: daily allowance of automatic mixes (set from main).
  bool Function()? canDjMix;
  VoidCallback? onDjMix;

  /// True while two songs are being mixed (for the UI).
  bool mixing = false;

  /// The DJ mixer screen is producing the sound (the visualizer keeps reading it).
  bool externalAudio = false;

  double _speed = 1.0;

  /// Playback speed of the current song (≠ 1 only while tempo-matching).
  double get speed => _speed;

  // ---------------- sound effects (set by AudioFxService) ----------------
  /// Speed chosen by the user (Slowed ≈ 0.82, Nightcore ≈ 1.25). Like a record
  /// played slower or faster, it changes the pitch too.
  double effectSpeed = 1.0;

  /// "8D audio": the sound slowly travels left ↔ right around the head.
  bool pan8d = false;

  /// Applies [effectSpeed] and [pan8d] to the song that is playing now.
  void applyEffects() {
    final h = _handle;
    if (h == null || !_soloud.getIsValidVoiceHandle(h)) return;
    _soloud.setRelativePlaySpeed(h, _speed * effectSpeed);
    _applyPan(h);
  }

  void _applyPan(SoundHandle h) {
    try {
      if (pan8d) {
        _soloud.oscillatePan(h, -0.9, 0.9, const Duration(seconds: 8));
      } else {
        // A new fade replaces the oscillation on the same pan fader: back to the centre.
        _soloud.fadePan(h, 0, const Duration(milliseconds: 400));
      }
    } catch (_) {}
  }

  /// Tempo analysis of the song that's playing, once ready.
  TrackAnalysis? get currentAnalysis {
    final t = current;
    return t == null ? null : analyzer?.cached(t.path);
  }

  /// Bumped on every user seek so the system media controls can resync.
  int seekGeneration = 0;

  // Sleep timer
  DateTime? _sleepAt;
  bool sleepAfterTrack = false;
  bool _fadingForSleep = false;

  /// 256 FFT bins + 256 wave samples, refreshed by the visualizer each frame.
  late final AudioData audioData = AudioData(GetSamplesKind.linear);

  Track? get current => (_pos >= 0 && _pos < _order.length) ? _queue[_order[_pos]] : null;

  /// Upcoming tracks, in play order.
  List<Track> get upNext =>
      _pos < 0 ? [] : [for (var i = _pos + 1; i < _order.length; i++) _queue[_order[i]]];

  /// Songs in the order they play (for the cover carousel).
  List<Track> get playOrder => [for (final i in _order) _queue[i]];

  /// Position of the current song in [playOrder].
  int get index => _pos;

  /// Jumps to a song of [playOrder] (e.g. swiping the carousel).
  Future<void> jumpTo(int i) async {
    if (i < 0 || i >= _order.length || i == _pos) return;
    _pos = i;
    await _loadCurrent();
  }

  /// True while "Buscar letra" is looking online.
  bool searchingLyrics = false;

  /// Looks the current song's lyrics up online (LRCLIB). Only when the user asks.
  Future<bool> searchLyricsOnline() async {
    final t = current;
    if (t == null || searchingLyrics) return false;
    searchingLyrics = true;
    notifyListeners();
    final found = await Lyrics.fetchOnline(
      audioPath: t.path,
      title: t.title,
      artist: t.artist,
      duration: duration,
      cacheDir: library.store.dir,
    );
    searchingLyrics = false;
    if (found != null && current?.path == t.path) lyrics = found;
    notifyListeners();
    return found != null;
  }

  /// "Letra equivocada": drops downloaded/pasted lyrics for the current song.
  Future<void> forgetLyrics() async {
    final t = current;
    if (t == null) return;
    await Lyrics.forget(t.path, library.store.dir);
    lyrics = await Lyrics.forTrack(t.path, cacheDir: library.store.dir);
    notifyListeners();
  }

  /// "Pegar letra": the user's own lyrics for the current song.
  Future<void> pasteLyrics(String text) async {
    final t = current;
    if (t == null || text.trim().isEmpty) return;
    lyrics = await Lyrics.savePasted(t.path, library.store.dir, text.trim());
    notifyListeners();
  }

  bool get hasPrevious => _pos > 0;
  bool get hasNext => _pos + 1 < _order.length || repeat == LoopMode.all;

  static Future<void> initEngine() async {
    // Music, not a game: low-latency mode with a tiny buffer made phones run
    // out of audio when the UI was busy ("underrun" = audible stutter).
    // A larger buffer at 44.1 kHz (the rate of nearly all music, so no
    // resampling work) keeps playback smooth; the extra ~90 ms of latency
    // doesn't matter for a player.
    // Other apps (typing, scrolling) can keep the phone busy for a moment; the
    // sound already handed to Android must last longer than that. Android only
    // got ~40 ms with 4096, and stuttered while the user typed in another app.
    await SoLoud.instance.init(
      sampleRate: Platform.isAndroid ? 44100 : 48000,
      bufferSize: Platform.isAndroid ? const int.fromEnvironment('NEON_AUDIO_BUFFER', defaultValue: 8192) : 2048,
      lowLatency: false,
    );
    SoLoud.instance.setVisualizationEnabled(true);
    SoLoud.instance.setFftSmoothing(0.75);
  }

  /// The visualizer data is computed on the audio thread for every block of
  /// sound; nobody sees it with the app hidden or the screen off, so it's
  /// switched off there to leave the audio thread only the music.
  void setVisible(bool visible) {
    try {
      _soloud.setVisualizationEnabled(visible);
    } catch (_) {}
  }

  /// Reads the latest audio samples. Returns (fft, wave), each 256 values in 0..1 / -1..1.
  (Float32List, Float32List) readSamples() {
    if (!playing && !externalAudio) return (Float32List(256), Float32List(256));
    try {
      audioData.updateSamples();
      final s = audioData.getAudioData();
      return (Float32List.sublistView(s, 0, 256), Float32List.sublistView(s, 256, 512));
    } catch (_) {
      return (Float32List(256), Float32List(256));
    }
  }

  // ---------------- queue ----------------

  Future<void> playList(List<Track> tracks, {int start = 0}) async {
    if (tracks.isEmpty) return;
    _queue = List.of(tracks);
    _rebuildOrder(keep: start);
    await _loadCurrent();
  }

  void addToQueue(Track t) {
    _queue.add(t);
    _order.add(_queue.length - 1);
    if (current == null) {
      _pos = 0;
      _loadCurrent();
    }
    notifyListeners();
    _saveSession();
  }

  void playNext(Track t) {
    _queue.add(t);
    _order.insert(_pos + 1, _queue.length - 1);
    notifyListeners();
    _saveSession();
  }

  void removeFromQueue(int upNextIndex) {
    final i = _pos + 1 + upNextIndex;
    if (i < _order.length) _order.removeAt(i);
    notifyListeners();
    _saveSession();
  }

  /// Drag-and-drop in the "up next" list ([to] as ReorderableListView gives it).
  void moveInQueue(int from, int to) {
    if (to > from) to--;
    final a = _pos + 1 + from, b = _pos + 1 + to;
    if (a >= _order.length || b >= _order.length || a == b) return;
    _order.insert(b, _order.removeAt(a));
    notifyListeners();
    _saveSession();
  }

  /// Empties "up next"; the current song keeps playing.
  void clearUpNext() {
    if (_pos < 0) return;
    _order.removeRange(_pos + 1, _order.length);
    notifyListeners();
    _saveSession();
  }

  void _rebuildOrder({required int keep}) {
    _order = List.generate(_queue.length, (i) => i);
    if (shuffle) {
      _order.remove(keep);
      _order.shuffle(Random());
      _order.insert(0, keep);
      _pos = 0;
    } else {
      _pos = keep;
    }
  }

  void toggleShuffle() {
    shuffle = !shuffle;
    if (current != null) {
      _rebuildOrder(keep: _order[_pos]);
    }
    notifyListeners();
    _saveSession();
  }

  void cycleRepeat() {
    repeat = LoopMode.values[(repeat.index + 1) % LoopMode.values.length];
    notifyListeners();
    _saveSession();
  }

  // ---------------- transport ----------------

  Future<void> play() async {
    final h = _handle;
    if (h == null || !_soloud.getIsValidVoiceHandle(h)) {
      if (current != null) await _loadCurrent(startAt: position);
      return;
    }
    if (playing) return;
    playing = true;
    _soloud.setPause(h, false);
    notifyListeners();
  }

  Future<void> pause() async {
    final h = _handle;
    if (!playing) return;
    playing = false;
    if (h != null) _soloud.setPause(h, true);
    notifyListeners();
    _saveSession();
  }

  Future<void> togglePlay() => playing ? pause() : play();

  Future<void> next({bool auto = false}) async {
    if (_order.isEmpty) return;
    if (auto && sleepAfterTrack) {
      // "Stop after this song": move on, but leave the next one paused.
      sleepAfterTrack = false;
      if (_pos + 1 < _order.length) _pos++;
      await _loadCurrent(autoplay: false);
      return;
    }
    if (auto && repeat == LoopMode.one) {
      await _loadCurrent();
      return;
    }
    if (_pos + 1 < _order.length) {
      _pos++;
    } else if (repeat == LoopMode.all || !auto) {
      _pos = 0;
    } else {
      await _stopEngine();
      playing = false;
      position = Duration.zero;
      notifyListeners();
      return;
    }
    await _loadCurrent();
  }

  Future<void> previous() async {
    if (position > const Duration(seconds: 3) || _pos <= 0) {
      seek(Duration.zero);
      return;
    }
    _pos--;
    await _loadCurrent();
  }

  Future<void> skipToQueueIndex(int upNextIndex) async {
    final i = _pos + 1 + upNextIndex;
    if (i >= _order.length) return;
    _pos = i;
    await _loadCurrent();
  }

  void seek(Duration to) {
    final h = _handle;
    position = to;
    seekGeneration++;
    if (h != null && _soloud.getIsValidVoiceHandle(h)) _soloud.seek(h, to);
    notifyListeners();
  }

  void setVolume(double v) {
    volume = v.clamp(0, 1);
    final h = _handle;
    if (h != null && !_ducked && !_fadingForSleep) _soloud.setVolume(h, volume);
    notifyListeners();
  }

  /// Lowers the volume while another app talks (navigation, notifications).
  void duck(bool on) {
    _ducked = on;
    final h = _handle;
    if (h != null && _soloud.getIsValidVoiceHandle(h)) {
      _soloud.fadeVolume(h, on ? volume * 0.25 : volume, const Duration(milliseconds: 300));
    }
  }

  // ---------------- sleep timer ----------------

  Duration? get sleepRemaining {
    final at = _sleepAt;
    if (at == null) return null;
    final r = at.difference(DateTime.now());
    return r.isNegative ? Duration.zero : r;
  }

  bool get sleepActive => _sleepAt != null || sleepAfterTrack;

  void setSleepTimer(Duration d) {
    _cancelSleepFade();
    _sleepAt = DateTime.now().add(d);
    sleepAfterTrack = false;
    notifyListeners();
  }

  void setSleepAfterTrack() {
    _cancelSleepFade();
    _sleepAt = null;
    sleepAfterTrack = true;
    notifyListeners();
  }

  void cancelSleep() {
    _cancelSleepFade();
    _sleepAt = null;
    sleepAfterTrack = false;
    notifyListeners();
  }

  void _cancelSleepFade() {
    if (!_fadingForSleep) return;
    _fadingForSleep = false;
    final h = _handle;
    if (h != null && _soloud.getIsValidVoiceHandle(h)) _soloud.setVolume(h, volume);
  }

  void _checkSleep() {
    final remaining = sleepRemaining;
    if (remaining == null) return;
    final h = _handle;
    const fade = Duration(seconds: 20);
    if (!_fadingForSleep && remaining <= fade && playing && h != null) {
      _fadingForSleep = true;
      _soloud.fadeVolume(h, 0, remaining);
    }
    if (remaining == Duration.zero) {
      _sleepAt = null;
      pause().then((_) => _cancelSleepFade());
    }
  }

  // ---------------- session (remember where we left off) ----------------

  Future<void> _saveSession({bool durable = true}) async {
    if (_pos < 0) return;
    await library.store.write(durable: durable, 'session', {
      // Saved in play order, so a shuffled queue comes back exactly the same.
      'queue': [for (final i in _order) _queue[i].path],
      'pos': _pos,
      'ms': position.inMilliseconds,
      'shuffle': shuffle,
      'repeat': repeat.name,
      'volume': volume,
    });
  }

  /// Saves right away (used when the app goes to the background).
  Future<void> saveNow() => _saveSession();

  Future<void> restoreSession() async {
    final j = await library.store.read('session');
    if (j is! Map) return;
    shuffle = j['shuffle'] as bool? ?? false;
    repeat = LoopMode.values.asNameMap()[j['repeat']] ?? LoopMode.off;
    volume = (j['volume'] as num?)?.toDouble() ?? volume;
    final paths = (j['queue'] as List?)?.cast<String>() ?? [];
    final savedPos = j['pos'] as int? ?? 0;
    final tracks = <Track>[];
    var pos = 0;
    for (var i = 0; i < paths.length; i++) {
      final t = library.byPath(paths[i]);
      if (t == null) continue;
      if (i <= savedPos) pos = tracks.length;
      tracks.add(t);
    }
    if (tracks.isEmpty) return;
    _queue = tracks;
    _order = List.generate(tracks.length, (i) => i);
    _pos = pos.clamp(0, tracks.length - 1);
    final at = paths[savedPos.clamp(0, paths.length - 1)] == current?.path
        ? Duration(milliseconds: j['ms'] as int? ?? 0)
        : Duration.zero;
    await _loadCurrent(autoplay: false, startAt: at);
  }

  // ---------------- engine ----------------

  Future<void> _stopEngine() async {
    _ticker?.cancel();
    await _endSub?.cancel();
    _endSub = null;
    final prev = current;
    if (prev != null) unawaited(library.recordListen(prev, _listened));
    _listened = Duration.zero;
    final h = _handle;
    final s = _source;
    _handle = null;
    _source = null;
    if (h != null && _soloud.getIsValidVoiceHandle(h)) await _soloud.stop(h);
    if (s != null) await _soloud.disposeSource(s);
  }

  /// Index the queue would move to when the current song ends on its own,
  /// or null if playback would stop there.
  int? _autoNextPos() {
    if (repeat == LoopMode.one || sleepAfterTrack) return null;
    if (_pos + 1 < _order.length) return _pos + 1;
    if (repeat == LoopMode.all && _order.isNotEmpty) return 0;
    return null;
  }

  /// Starts the next song while the current one fades out.
  Future<void> _startCrossfade() async {
    final nextPos = _autoNextPos();
    if (nextPos == null) return;
    _crossfading = true;

    final oldHandle = _handle;
    final oldSource = _source;
    final oldTrack = current;
    _ticker?.cancel();
    await _endSub?.cancel(); // the old song must not trigger "next" when it ends
    _endSub = null;
    _handle = null;
    _source = null;
    if (oldTrack != null) unawaited(library.recordListen(oldTrack, _listened));
    _listened = Duration.zero;

    final remaining = duration - position;
    final fade = remaining < crossfade ? remaining : crossfade;
    if (oldHandle != null && _soloud.getIsValidVoiceHandle(oldHandle)) {
      _soloud.fadeVolume(oldHandle, 0, fade);
    }
    Timer(fade + const Duration(milliseconds: 150), () async {
      if (oldHandle != null && _soloud.getIsValidVoiceHandle(oldHandle)) await _soloud.stop(oldHandle);
      if (oldSource != null) await _soloud.disposeSource(oldSource);
    });

    _pos = nextPos;
    await _loadCurrent(fadeIn: fade);
  }

  // ---------------- DJ mixing ----------------

  Timer? _backgroundTimer;

  /// Heavy jobs (FFmpeg beat analysis, converting upcoming M4A songs) used to
  /// start together with every song, right when it was just beginning to
  /// stream: that's when playback stuttered. Now a saved result shows at
  /// once, and new work waits until the song plays steadily, one job at a time.
  void _scheduleBackgroundWork(int token) {
    final t = current;
    final a = analyzer;
    if (t != null && a != null) {
      unawaited(a.lookup(t.path).then((hit) {
        if (hit != null && token == _loadToken) notifyListeners();
      }));
    }
    _backgroundTimer?.cancel();
    _backgroundTimer = Timer(const Duration(seconds: 6), () async {
      if (token != _loadToken) return;
      if (t != null && a != null) {
        // Always: the waveform bar needs the current song's outline.
        if (await a.analyze(t.path) != null && token == _loadToken) notifyListeners();
        if (token != _loadToken) return;
        // DJ mode also needs the tempo of the song that comes next.
        final n = _autoNextPos();
        if (djMode && n != null) await a.analyze(_queue[_order[n]].path);
        if (token != _loadToken) return;
      }
      // Get the next M4A songs ready so they start instantly.
      await Transcoder.prefetch(upNext.map((t) => t.path));
    });
  }

  Future<AudioSource> _openSource(String path) => Transcoder.openSource(path);

  /// How long a DJ transition lasts for the outgoing song.
  double _mixSeconds(TrackAnalysis? a) {
    if (a == null || !a.reliable) return 8;
    return (djBeats * a.period / _speed).clamp(4.0, 24.0);
  }

  void _checkDjMix() {
    if (canDjMix?.call() == false) return; // free version: daily mixes used up
    final nextPos = _autoNextPos();
    if (nextPos == null) return;
    final a = currentAnalysis;
    final mix = _mixSeconds(a);
    final durSec = duration.inMilliseconds / 1000;
    if (durSec < mix * 2.5) return;
    // Mix out where the music ends, not where the file ends (skips silent tails).
    final endSec = min(a?.end ?? durSec, durSec);
    final posSec = position.inMilliseconds / 1000;
    if (posSec >= endSec - mix * _speed - 0.25) {
      _crossfading = true;
      _startDjMix(nextPos, a, mix);
    }
  }

  void _highpass(AudioSource? src, SoundHandle? h, double hz, {Duration? fade}) {
    if (src == null || h == null || !_soloud.getIsValidVoiceHandle(h)) return;
    try {
      final f = src.filters.biquadFilter;
      if (!f.isActive) return;
      final param = f.frequency(soundHandle: h);
      if (fade == null) {
        param.value = hz;
      } else {
        param.fadeFilterParameter(to: hz, time: fade);
      }
    } catch (_) {}
  }

  /// DJ-style transition: waits for the outgoing beat, starts the next song on
  /// its own first beat at a matched tempo with its bass cut, swaps the bass
  /// halfway, then fades the old song out.
  Future<void> _startDjMix(int nextPos, TrackAnalysis? a, double mixSec) async {
    onDjMix?.call();
    final token = _loadToken;
    final nextTrack = _queue[_order[nextPos]];
    final b = analyzer?.cached(nextTrack.path);

    // 1) Land on the next beat of the song that's playing.
    if (a != null && a.reliable) {
      final posSec = position.inMilliseconds / 1000;
      final waitSec = (a.beatAtOrAfter(posSec) - posSec) / _speed;
      if (waitSec > 0.01) await Future.delayed(Duration(milliseconds: (waitSec * 1000).round()));
      if (token != _loadToken) return; // the user skipped meanwhile
    }

    // 2) Tempo match: nudge the incoming song by up to ±8 %.
    var speed = 1.0;
    if (djTempoMatch && a != null && b != null && a.reliable && b.reliable) {
      var r = a.bpm * _speed / b.bpm;
      if (r > 1.6) r /= 2; // half/double time
      if (r < 0.625) r *= 2;
      if ((r - 1).abs() <= 0.08) speed = r;
    }

    // 3) Hand over: the old song keeps playing on its own handle.
    final oldHandle = _handle;
    final oldSource = _source;
    final oldTrack = current;
    _ticker?.cancel();
    await _endSub?.cancel();
    _endSub = null;
    _handle = null;
    _source = null;
    if (oldTrack != null) unawaited(library.recordListen(oldTrack, _listened));
    _listened = Duration.zero;

    final mix = Duration(milliseconds: (mixSec * 1000).round());
    final half = Duration(milliseconds: mix.inMilliseconds ~/ 2);
    final beat = Duration(milliseconds: ((a?.period ?? 0.5) * 1000 / _speed).round());

    // Start the new song right on its first beat after its intro silence.
    final startSec = b == null ? 0.0 : (b.reliable ? b.beatAtOrAfter(b.start) : b.start);
    _pos = nextPos;
    mixing = true;
    await _loadCurrent(
      fadeIn: half,
      startAt: Duration(milliseconds: (startSec * 1000).round()),
      speed: speed,
      bassCut: true,
    );
    final newHandle = _handle;
    final newSource = _source;

    // 4) Halfway: bass swap (new bass in, old bass out) and the old song fades.
    Timer(half, () {
      _highpass(newSource, newHandle, 10, fade: beat);
      _highpass(oldSource, oldHandle, 400, fade: beat);
      if (oldHandle != null && _soloud.getIsValidVoiceHandle(oldHandle)) {
        _soloud.fadeVolume(oldHandle, 0, half);
      }
    });

    // 5) Done: drop the old song and glide the new one back to its real tempo.
    Timer(mix + const Duration(milliseconds: 150), () async {
      if (oldHandle != null && _soloud.getIsValidVoiceHandle(oldHandle)) await _soloud.stop(oldHandle);
      if (oldSource != null) await _soloud.disposeSource(oldSource);
      mixing = false;
      if (newHandle != null && _handle == newHandle && _soloud.getIsValidVoiceHandle(newHandle) && _speed != 1.0) {
        _soloud.fadeRelativePlaySpeed(newHandle, effectSpeed, const Duration(seconds: 8));
        _speed = 1.0;
      }
      notifyListeners();
    });
  }

  Future<void> _loadCurrent({
    bool autoplay = true,
    Duration startAt = Duration.zero,
    Duration fadeIn = Duration.zero,
    double speed = 1.0,
    bool bassCut = false,
  }) async {
    final track = current;
    if (track == null) return;
    final token = ++_loadToken;
    await _stopEngine();
    if (token != _loadToken) return;

    error = null;
    position = startAt;
    duration = track.duration;
    _fadingForSleep = false;
    _crossfading = false;
    lyrics = await Lyrics.forTrack(track.path, cacheDir: library.store.dir);
    notifyListeners();

    try {
      if (!await File(track.path).exists()) throw 'El archivo ya no existe';
      // M4A/AAC/OPUS: convert once with the built-in FFmpeg (cached afterwards).
      var playPath = track.path;
      if (Transcoder.needsConversion(track.path)) {
        preparing = true;
        notifyListeners();
        final converted = await Transcoder.playablePath(track.path);
        preparing = false;
        if (token != _loadToken) return;
        if (converted == null) throw 'no se pudo leer este formato';
        playPath = converted;
      }
      final src = await _openSource(playPath);
      if (token != _loadToken) {
        await _soloud.disposeSource(src);
        return;
      }
      _source = src;
      final len = _soloud.getLength(src);
      if (len > Duration.zero) duration = len;
      // DJ mode: a high-pass filter on every song lets transitions swap the bass.
      if (djMode) {
        try {
          src.filters.biquadFilter.activate();
        } catch (_) {}
      }
      final target = _ducked ? volume * 0.25 : volume;
      final fading = fadeIn > Duration.zero;
      final h = _soloud.play(src, volume: fading ? 0 : target, paused: true);
      _handle = h;
      if (djMode) {
        try {
          final f = src.filters.biquadFilter;
          f.type(soundHandle: h).value = 1; // high-pass
          f.resonance(soundHandle: h).value = 0.7;
          f.frequency(soundHandle: h).value = bassCut ? 350 : 10; // 10 Hz = no change
        } catch (_) {}
      }
      _speed = speed;
      if (speed * effectSpeed != 1.0) _soloud.setRelativePlaySpeed(h, speed * effectSpeed);
      if (pan8d) _applyPan(h);
      if (startAt > Duration.zero && startAt < duration) _soloud.seek(h, startAt);
      if (autoplay) _soloud.setPause(h, false);
      if (fading) _soloud.fadeVolume(h, target, fadeIn);
      playing = autoplay;
      seekGeneration++;
      _endSub = src.allInstancesFinished.listen((_) {
        if (token == _loadToken) next(auto: true);
      });
      _ticker = Timer.periodic(const Duration(milliseconds: 200), (_) => _tick());
      _scheduleBackgroundWork(token);
    } catch (e) {
      error = 'No se pudo reproducir "${track.title}": $e';
      playing = false;
      preparing = false;
    }
    notifyListeners();
    _saveSession();
  }

  void _tick() {
    final h = _handle;
    if (h == null || !_soloud.getIsValidVoiceHandle(h)) return;
    if (playing) _listened += const Duration(milliseconds: 200);
    position = _soloud.getPosition(h);
    _checkSleep();
    if (playing && !_crossfading && djMode) {
      _checkDjMix();
    } else if (playing &&
        !_crossfading &&
        crossfade > Duration.zero &&
        duration > crossfade * 2 &&
        duration - position <= crossfade) {
      _startCrossfade();
    }
    // Save the position every ~30 s so a crash or kill doesn't lose much. It
    // used to be every 5 s with a forced flush, which stalled the storage the
    // song streams from: a short stumble at a steady rhythm. Pausing, changing
    // song or leaving the app still save right away.
    if (playing && ++_ticks % 150 == 0) _saveSession(durable: false);
    notifyListeners();
  }

  @override
  void dispose() {
    _backgroundTimer?.cancel();
    _stopEngine();
    super.dispose();
  }
}
