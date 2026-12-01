import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:permission_handler/permission_handler.dart';

import '../services/device_media.dart';

/// Shows the phone's own pictures in a grid, newest first, so the user picks a
/// background without browsing folders. Returns the chosen path, the string
/// [otherFiles] when they ask for the system file picker instead, or null.
const otherFiles = '__other__';

Future<String?> pickFromGallery(BuildContext context, {required Set<String> extensions}) async {
  if (Platform.isAndroid &&
      !(await Permission.photos.request().isGranted || // Android 13+
          await Permission.storage.request().isGranted)) { // Android 12 and older
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Necesito permiso para mostrarte tus fotos.'),
        action: SnackBarAction(label: 'Abrir ajustes', onPressed: openAppSettings),
      ));
    }
    return null;
  }
  final all = await DeviceMedia.images();
  final images = all.where((f) => extensions.contains(p.extension(f).toLowerCase().replaceFirst('.', ''))).toList();
  if (!context.mounted) return null;
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) => SizedBox(
      height: MediaQuery.of(ctx).size.height * 0.8,
      child: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 8, 8),
          child: Row(children: [
            const Expanded(child: Text('Elige una foto', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700))),
            TextButton.icon(
              onPressed: () => Navigator.pop(ctx, otherFiles),
              icon: const Icon(Icons.folder_open_outlined),
              label: const Text('Otros archivos'),
            ),
          ]),
        ),
        Expanded(
          child: images.isEmpty
              ? const Center(child: Text('No encontré fotos en tu teléfono.'))
              : GridView.builder(
                  padding: const EdgeInsets.all(4),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 3,
                    mainAxisSpacing: 4,
                    crossAxisSpacing: 4,
                    childAspectRatio: 0.6,
                  ),
                  itemCount: images.length,
                  itemBuilder: (_, i) => GestureDetector(
                    onTap: () => Navigator.pop(ctx, images[i]),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: Image.file(File(images[i]), fit: BoxFit.cover, cacheWidth: 240,
                          errorBuilder: (_, _, _) => const ColoredBox(color: Colors.black26)),
                    ),
                  ),
                ),
        ),
      ]),
    ),
  );
}
