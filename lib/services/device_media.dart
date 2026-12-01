import 'dart:io';

import 'package:flutter/services.dart';

/// Asks Android's media database which songs and pictures the phone has
/// (MainActivity.kt). Returns an empty list on Windows or without permission.
class DeviceMedia {
  static const _channel = MethodChannel('neonplayer/media');

  static Future<List<String>> _list(String what) async {
    if (!Platform.isAndroid) return const [];
    try {
      return (await _channel.invokeListMethod<String>(what)) ?? const [];
    } catch (_) {
      return const [];
    }
  }

  /// Every audio file Android knows about.
  static Future<List<String>> audio() => _list('audio');

  /// Every picture on the phone, newest first.
  static Future<List<String>> images() => _list('images');

  /// Saves an audio clip as a ringtone, alarm or notification sound.
  /// Returns 'saved', 'default', 'needs_permission' or 'error:…'.
  static Future<String> saveRingtone(String path, String title, String kind, {bool setDefault = false}) async {
    try {
      return await _channel.invokeMethod<String>('saveRingtone', {
            'path': path,
            'title': title,
            'kind': kind,
            'setDefault': setDefault,
          }) ??
          'error:';
    } catch (e) {
      return 'error:$e';
    }
  }

  /// Opens a web page in the user's browser.
  static Future<void> openUrl(Uri url) async {
    try {
      await _channel.invokeMethod('openUrl', {'url': url.toString()});
    } catch (_) {}
  }

  /// Refreshes the home-screen widget.
  static Future<void> updateWidget({required String title, required String artist, required bool playing, String? cover}) async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod('updateWidget', {'title': title, 'artist': artist, 'playing': playing, 'cover': cover});
    } catch (_) {}
  }

  /// Sets the musical alarm. Returns 'ok' or 'needs_permission'.
  static Future<String> scheduleAlarm(DateTime at, {required bool daily}) async {
    try {
      return await _channel.invokeMethod<String>('scheduleAlarm', {'at': at.millisecondsSinceEpoch, 'daily': daily}) ?? 'ok';
    } catch (_) {
      return 'error';
    }
  }

  static Future<void> cancelAlarm() async {
    try {
      await _channel.invokeMethod('cancelAlarm');
    } catch (_) {}
  }

  /// True once if the app was opened by the alarm.
  static Future<bool> takeAlarm() async {
    if (!Platform.isAndroid) return false;
    try {
      return await _channel.invokeMethod<bool>('takeAlarm') ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Called when the alarm rings while the app is already open.
  static void onAlarm(void Function() ring) {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'alarm') ring();
    });
  }

  /// Deletes music files for good (Android asks the user to confirm).
  static Future<bool> deleteFiles(List<String> paths) async {
    try {
      return await _channel.invokeMethod<bool>('deleteFiles', {'paths': paths}) ?? false;
    } catch (_) {
      return false;
    }
  }
}
