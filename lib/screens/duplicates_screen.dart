import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';

import '../models/track.dart';
import '../services/device_media.dart';
import '../services/library_service.dart';
import '../widgets/background.dart';
import '../widgets/common.dart';

/// Songs that are in the library more than once. The user picks which copy to
/// keep in each group; the others can be hidden or deleted from the phone.
class DuplicatesScreen extends StatefulWidget {
  const DuplicatesScreen({super.key});

  static Future<void> open(BuildContext context) =>
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => const DuplicatesScreen()));

  @override
  State<DuplicatesScreen> createState() => _DuplicatesScreenState();
}

class _DuplicatesScreenState extends State<DuplicatesScreen> {
  late List<List<Track>> _groups = context.read<LibraryService>().findDuplicates();

  /// Group index -> path of the copy to keep (the best quality by default).
  late final Map<int, String> _keep = {for (var i = 0; i < _groups.length; i++) i: _groups[i].first.path};
  bool _busy = false;

  List<String> get _extras => [
        for (var i = 0; i < _groups.length; i++)
          for (final t in _groups[i])
            if (t.path != _keep[i]) t.path,
      ];

  Future<void> _hide() async {
    final lib = context.read<LibraryService>();
    await lib.hide(_extras);
    _done('${_extras.length} copias ocultas de la biblioteca. Los archivos siguen en tu teléfono.');
  }

  Future<void> _delete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('¿Borrar ${_extras.length} copias del teléfono?'),
        content: const Text('Los archivos se borran para siempre y no se pueden recuperar. Se queda una copia de cada canción.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Borrar')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    final lib = context.read<LibraryService>();
    final extras = _extras;
    final deleted = Platform.isAndroid ? await DeviceMedia.deleteFiles(extras) : false;
    // Whatever was deleted (or not) leaves the library either way.
    await lib.hide(extras);
    _done(deleted ? '${extras.length} copias borradas.' : 'No se borraron los archivos; quedaron ocultos de la biblioteca.');
  }

  void _done(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
    setState(() {
      _busy = false;
      _groups = context.read<LibraryService>().findDuplicates();
      _keep
        ..clear()
        ..addAll({for (var i = 0; i < _groups.length; i++) i: _groups[i].first.path});
    });
  }

  @override
  Widget build(BuildContext context) {
    return Stack(children: [
      const AppBackground(),
      Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(backgroundColor: Colors.transparent, title: const Text('Canciones repetidas')),
        body: _groups.isEmpty
            ? const Center(child: Text('No hay canciones repetidas. ✨'))
            : ListView(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 120),
                children: [
                  const Text('Marca la copia que quieres conservar en cada grupo (la de mejor calidad ya está marcada).'),
                  const SizedBox(height: 12),
                  for (var i = 0; i < _groups.length; i++)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Glass(
                        blur: false,
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: RadioGroup<String>(
                          groupValue: _keep[i],
                          onChanged: (v) => setState(() => _keep[i] = v!),
                          child: Column(children: [
                            for (final t in _groups[i])
                              RadioListTile<String>(
                                value: t.path,
                                title: Text(t.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                                subtitle: Text('${t.qualityLabel} · ${p.basename(p.dirname(t.path))}/${p.basename(t.path)}',
                                    maxLines: 2, overflow: TextOverflow.ellipsis),
                              ),
                          ]),
                        ),
                      ),
                    ),
                ],
              ),
        bottomNavigationBar: _groups.isEmpty
            ? null
            : SafeArea(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: _busy
                      ? const LinearProgressIndicator()
                      : Row(children: [
                          Expanded(child: OutlinedButton(onPressed: _hide, child: Text('Ocultar ${_extras.length}'))),
                          const SizedBox(width: 10),
                          Expanded(child: FilledButton(onPressed: _delete, child: Text('Borrar ${_extras.length}'))),
                        ]),
                ),
              ),
      ),
    ]);
  }
}
