import 'dart:async';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:flutter/painting.dart' show Color;

import '../widgets/common.dart' show renderGeneratedCover;
import 'player_service.dart';

/// Connects the player to the phone: notification, lock screen, Bluetooth / headset
/// buttons, audio focus (calls, other apps) and "headphones unplugged".
///
/// Only used on Android; on Windows the app plays normally without it.
class MediaSession {
  static Future<void> init(PlayerService player) async {
    if (!Platform.isAndroid) return;

    await AudioService.init(
      builder: () => _Handler(player),
      config: const AudioServiceConfig(
        androidNotificationChannelId: 'com.neonplayer.audio',
        androidNotificationChannelName: 'Reproducción de música',
        androidNotificationIcon: 'drawable/ic_stat_music',
        notificationColor: Color(0xFF00E5FF),
        // Keeps the service alive (and the music playing) while paused too,
        // so Android doesn't kill the app during a short pause.
        androidStopForegroundOnPause: false,
        androidNotificationOngoing: false,
      ),
    );

    final session = await AudioSession.instance;
    await session.configure(const AudioSessionConfiguration.music());

    // Unplugging wired headphones or disconnecting Bluetooth -> pause.
    session.becomingNoisyEventStream.listen((_) => player.pause());

    // Calls, alarms, other music apps, navigation voice...
    var pausedByInterruption = false;
    session.interruptionEventStream.listen((e) {
      if (e.begin) {
        switch (e.type) {
          case AudioInterruptionType.duck:
            player.duck(true);
          case AudioInterruptionType.pause:
          case AudioInterruptionType.unknown:
            if (player.playing) {
              pausedByInterruption = true;
              player.pause();
            }
        }
      } else {
        switch (e.type) {
          case AudioInterruptionType.duck:
            player.duck(false);
          case AudioInterruptionType.pause:
            // A call ended: resume only if the call is what paused us.
            if (pausedByInterruption) player.play();
            pausedByInterruption = false;
          case AudioInterruptionType.unknown:
            // Another app took the audio for good: stay paused.
            pausedByInterruption = false;
        }
      }
    });

    // Ask for audio focus whenever playback starts.
    var wasPlaying = false;
    player.addListener(() {
      if (player.playing && !wasPlaying) session.setActive(true);
      wasPlaying = player.playing;
    });
  }
}

class _Handler extends BaseAudioHandler with SeekHandler {
  _Handler(this.p) {
    p.addListener(_sync);
    p.library.addListener(_sync); // favorites change from inside the app too
    _sync();
  }

  final PlayerService p;
  String? _lastPath;
  Duration? _lastDuration;
  String? _lastArt;
  int _artToken = 0;
  bool? _lastPlaying, _lastHasPrev, _lastHasNext, _lastFav, _lastShuffle;
  int _lastSeekGen = -1;

  static const _favOn = MediaControl(androidIcon: 'drawable/ic_fav_on', label: 'Quitar de favoritos', action: MediaAction.custom, customAction: CustomMediaAction(name: 'favorite'));
  static const _favOff = MediaControl(androidIcon: 'drawable/ic_fav_off', label: 'Añadir a favoritos', action: MediaAction.custom, customAction: CustomMediaAction(name: 'favorite'));
  static const _shuffleOn = MediaControl(androidIcon: 'drawable/ic_shuffle_on', label: 'Aleatorio: sí', action: MediaAction.custom, customAction: CustomMediaAction(name: 'shuffle'));
  static const _shuffleOff = MediaControl(androidIcon: 'drawable/ic_shuffle_off', label: 'Aleatorio: no', action: MediaAction.custom, customAction: CustomMediaAction(name: 'shuffle'));

  void _publishItem(String? artPath) {
    final t = p.current;
    _lastArt = artPath;
    mediaItem.add(t == null
        ? null
        : MediaItem(
            id: t.path,
            title: t.title,
            artist: t.artist,
            album: t.album == 'Álbum desconocido' ? 'NeonPlayer' : t.album,
            genre: t.genre,
            duration: p.duration,
            artUri: artPath != null ? Uri.file(artPath) : null,
          ));
  }

  void _sync() {
    final t = p.current;

    if (t?.path != _lastPath || p.duration != _lastDuration) {
      final changedTrack = t?.path != _lastPath;
      _lastPath = t?.path;
      _lastDuration = p.duration;
      if (t != null && t.coverPath == null && changedTrack) {
        // No embedded cover: show the generated neon artwork instead (rendered once, cached).
        final token = ++_artToken;
        _publishItem(null);
        renderGeneratedCover(t, p.library.store.coversDir).then((art) {
          if (token == _artToken && art != null) _publishItem(art);
        });
      } else {
        _publishItem(t?.coverPath ?? (changedTrack ? null : _lastArt));
      }
    }

    // The system extrapolates the position itself, so only push on real changes.
    final fav = t != null && p.library.isFavorite(t);
    if (p.playing == _lastPlaying &&
        p.seekGeneration == _lastSeekGen &&
        p.hasPrevious == _lastHasPrev &&
        p.hasNext == _lastHasNext &&
        fav == _lastFav &&
        p.shuffle == _lastShuffle) {
      return;
    }
    _lastPlaying = p.playing;
    _lastSeekGen = p.seekGeneration;
    _lastHasPrev = p.hasPrevious;
    _lastHasNext = p.hasNext;
    _lastFav = fav;
    _lastShuffle = p.shuffle;

    playbackState.add(PlaybackState(
      // Classic notification (Android 12 and older) only shows *native* media
      // buttons, so ♡ and 🔀 ride on the fast-forward / rewind slots there.
      // Android 13+ ignores those slots and shows the custom ♡ / 🔀 instead.
      // Row on old phones: ♡  ⏮  ⏯  ⏭  🔀
      controls: [
        MediaControl(androidIcon: fav ? 'drawable/ic_fav_on' : 'drawable/ic_fav_off', label: fav ? 'Quitar de favoritos' : 'Añadir a favoritos', action: MediaAction.fastForward),
        MediaControl.skipToPrevious,
        p.playing ? MediaControl.pause : MediaControl.play,
        MediaControl.skipToNext,
        MediaControl(androidIcon: p.shuffle ? 'drawable/ic_shuffle_on' : 'drawable/ic_shuffle_off', label: p.shuffle ? 'Aleatorio: sí' : 'Aleatorio: no', action: MediaAction.rewind),
        fav ? _favOn : _favOff,
        p.shuffle ? _shuffleOn : _shuffleOff,
      ],
      systemActions: const {MediaAction.seek},
      // Indices refer to the 5 native buttons above; collapsed shows ⏮ ⏯ ⏭.
      androidCompactActionIndices: const [1, 2, 3],
      processingState: t == null ? AudioProcessingState.idle : AudioProcessingState.ready,
      playing: p.playing,
      updatePosition: p.position,
      speed: 1.0,
    ));
  }

  @override
  Future<void> play() => p.play();

  @override
  Future<void> pause() => p.pause();

  @override
  Future<void> skipToNext() => p.next();

  @override
  Future<void> skipToPrevious() => p.previous();

  @override
  Future<void> seek(Duration position) async => p.seek(position);

  // Notification slots reused as ♡ / 🔀 on Android 12 and older.
  @override
  Future<void> fastForward() => customAction('favorite');

  @override
  Future<void> rewind() => customAction('shuffle');

  @override
  Future<dynamic> customAction(String name, [Map<String, dynamic>? extras]) async {
    switch (name) {
      case 'favorite':
        final t = p.current;
        if (t != null) await p.library.toggleFavorite(t);
      case 'shuffle':
        p.toggleShuffle();
    }
  }

  @override
  Future<void> stop() async {
    await p.pause();
    await super.stop();
  }

  @override
  Future<void> onTaskRemoved() async {
    // Swiping the app away from "recent apps" while paused closes everything.
    if (!p.playing) await stop();
  }
}
