import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:provider/provider.dart';

import '../services/library_service.dart';

/// Android: asks to read the music on the phone. Always true on Windows.
Future<bool> ensureMusicPermission({BuildContext? context, LibraryService? library}) async {
  if (!Platform.isAndroid) return true;
  final lib = library ?? (context != null && context.mounted ? context.read<LibraryService>() : null);
  if (await Permission.audio.request().isGranted || // Android 13+
      await Permission.storage.request().isGranted) { // Android 12 and older
    lib?.setPermissionDenied(false);
    return true;
  }
  lib?.setPermissionDenied(true);
  if (context != null && context.mounted) {
    final permanentlyDenied =
        await Permission.audio.isPermanentlyDenied || await Permission.storage.isPermanentlyDenied;
    if (!context.mounted) return false;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: const Text('Necesito permiso para encontrar tu música.'),
      action: permanentlyDenied ? SnackBarAction(label: 'Abrir ajustes', onPressed: openAppSettings) : null,
    ));
  }
  return false;
}

/// Looks for every song on the device (internal storage, SD card...).
Future<void> scanDevice(BuildContext context) async {
  final lib = context.read<LibraryService>();
  if (!await ensureMusicPermission(context: context)) return;
  if (!lib.autoScan) {
    await lib.setAutoScan(true); // also rescans
  } else {
    await lib.rescan();
  }
}

/// Lets the user add a specific folder (e.g. a USB drive or another disk).
Future<void> pickMusicFolder(BuildContext context) async {
  if (!await ensureMusicPermission(context: context)) return;
  final path = await FilePicker.getDirectoryPath(dialogTitle: 'Elige tu carpeta de música');
  if (path == null || !context.mounted) return;
  await context.read<LibraryService>().addFolder(path);
}
