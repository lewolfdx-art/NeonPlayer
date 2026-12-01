import 'dart:async';

import 'package:flutter/material.dart';

import '../models/track.dart';
import 'device_media.dart';
import 'json_store.dart';
import 'library_service.dart';
import 'player_service.dart';

/// Musical alarm clock: wakes you with your favourites, a playlist or random
/// songs, the volume rising slowly over a minute.
class AlarmService extends ChangeNotifier {
  AlarmService(this.store, this.player);
  final JsonStore store;
  final PlayerService player;

  bool enabled = false;
  TimeOfDay time = const TimeOfDay(hour: 7, minute: 0);
  bool daily = true;

  /// 'favorites', 'all' or 'pl:' followed by a playlist name.
  String source = 'favorites';
  bool gradual = true;

  /// Set from main: shows the "stop / snooze" dialog over the app.
  GlobalKey<NavigatorState>? navigator;

  Timer? _ramp;

  LibraryService get _lib => player.library;

  Future<void> load() async {
    final j = await store.read('alarm');
    if (j is Map) {
      enabled = j['on'] as bool? ?? false;
      time = TimeOfDay(hour: j['h'] as int? ?? 7, minute: j['m'] as int? ?? 0);
      daily = j['daily'] as bool? ?? true;
      source = j['src'] as String? ?? source;
      gradual = j['gradual'] as bool? ?? true;
    }
    DeviceMedia.onAlarm(ring);
    if (await DeviceMedia.takeAlarm()) ring();
  }

  Future<void> _save() => store.write('alarm', {'on': enabled, 'h': time.hour, 'm': time.minute, 'daily': daily, 'src': source, 'gradual': gradual});

  DateTime get nextRing {
    final now = DateTime.now();
    var at = DateTime(now.year, now.month, now.day, time.hour, time.minute);
    if (!at.isAfter(now)) at = at.add(const Duration(days: 1));
    return at;
  }

  /// Applies the settings. Returns 'needs_permission' when Android must allow
  /// "Alarms & reminders" first (the settings page opens by itself).
  Future<String> update({bool? on, TimeOfDay? at, bool? everyDay, String? from, bool? slowly}) async {
    enabled = on ?? enabled;
    time = at ?? time;
    daily = everyDay ?? daily;
    source = from ?? source;
    gradual = slowly ?? gradual;
    var r = 'ok';
    if (enabled) {
      r = await DeviceMedia.scheduleAlarm(nextRing, daily: daily);
      if (r != 'ok') enabled = false;
    } else {
      await DeviceMedia.cancelAlarm();
    }
    notifyListeners();
    await _save();
    return r;
  }

  List<Track> get _songs {
    final list = source == 'all'
        ? _lib.tracks
        : source.startsWith('pl:')
            ? _lib.playlistTracks(source.substring(3))
            : _lib.favoriteTracks;
    return (list.isEmpty ? _lib.tracks : list).toList()..shuffle();
  }

  /// The alarm went off: music on, gently louder, and a dialog to stop it.
  Future<void> ring() async {
    final songs = _songs;
    var snoozed = false;
    if (songs.isEmpty) return;
    final target = player.volume < 0.3 ? 0.8 : player.volume;
    await player.playList(songs);
    if (gradual) {
      player.setVolume(0.05);
      var step = 0;
      _ramp?.cancel();
      _ramp = Timer.periodic(const Duration(seconds: 2), (t) {
        step++;
        player.setVolume(0.05 + (target - 0.05) * (step / 30)); // ~60 s to full
        if (step >= 30) t.cancel();
      });
    }
    if (!daily) {
      enabled = false;
      await _save();
      notifyListeners();
    }
    final ctx = navigator?.currentContext;
    if (ctx == null || !ctx.mounted) return;
    await showDialog<void>(
      context: ctx,
      barrierDismissible: false,
      builder: (d) => AlertDialog(
        icon: const Icon(Icons.alarm_rounded, size: 40),
        title: Text('¡Buenos días! ${time.format(d)}'),
        content: const Text('Tu despertador musical está sonando.'),
        actions: [
          TextButton(
            onPressed: () async {
              snoozed = true;
              Navigator.pop(d);
              _ramp?.cancel();
              await player.pause();
              await DeviceMedia.scheduleAlarm(DateTime.now().add(const Duration(minutes: 10)), daily: false);
              // A daily alarm is put back for tomorrow after the snooze rings.
            },
            child: const Text('Posponer 10 min'),
          ),
          FilledButton(
            onPressed: () {
              Navigator.pop(d);
              _ramp?.cancel();
              player.setVolume(target);
            },
            child: const Text('Ya desperté'),
          ),
        ],
      ),
    );
    // Awake for good: put tomorrow's daily alarm back (a snooze used its slot).
    if (!snoozed && enabled && daily) await DeviceMedia.scheduleAlarm(nextRing, daily: true);
  }
}
