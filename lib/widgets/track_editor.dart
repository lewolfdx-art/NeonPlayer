import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';

import '../models/track.dart';
import '../services/cover_finder.dart';
import '../services/library_service.dart';
import '../services/premium_service.dart';
import 'common.dart';
import 'gallery_picker.dart';
import 'premium_sheet.dart';

/// Lets the user fix a song's title, artist, album, genre and cover.
/// Changes live inside NeonPlayer; the music file is never modified.
Future<void> showTrackEditor(BuildContext context, Track track) => showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _TrackEditor(track: track),
    );

class _TrackEditor extends StatefulWidget {
  const _TrackEditor({required this.track});
  final Track track;

  @override
  State<_TrackEditor> createState() => _TrackEditorState();
}

class _TrackEditorState extends State<_TrackEditor> {
  late final _title = TextEditingController(text: widget.track.title);
  late final _artist = TextEditingController(text: widget.track.artist == 'Artista desconocido' ? '' : widget.track.artist);
  late final _album = TextEditingController(text: widget.track.album == 'Álbum desconocido' ? '' : widget.track.album);
  late final _genre = TextEditingController(text: widget.track.genre == 'Sin género' ? '' : widget.track.genre);
  String? _cover;
  bool _searching = false;

  @override
  void dispose() {
    for (final c in [_title, _artist, _album, _genre]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _fromGallery() async {
    final picked = await pickFromGallery(context, extensions: const {'jpg', 'jpeg', 'png', 'webp'});
    if (picked == null || picked == otherFiles || !mounted) return;
    final dir = context.read<LibraryService>().store.coversDir;
    final copy = File(p.join(dir.path, 'edit_${widget.track.path.hashCode.toUnsigned(32)}${p.extension(picked)}'));
    await File(picked).copy(copy.path);
    imageCache.clear(); // same file name, new picture
    setState(() => _cover = copy.path);
  }

  Future<void> _fromInternet() async {
    setState(() => _searching = true);
    final dir = context.read<LibraryService>().store.coversDir;
    final found = await CoverFinder.find(title: _title.text, artist: _artist.text, dir: dir);
    if (!mounted) return;
    setState(() {
      _searching = false;
      if (found != null) _cover = found;
    });
    if (found == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('No encontré la carátula. Revisa el título y el artista, o elige una de tu galería.')));
    }
  }

  Future<void> _save() async {
    await context.read<LibraryService>().editTrack(
          widget.track,
          title: _title.text,
          artist: _artist.text,
          album: _album.text,
          genre: _genre.text,
          cover: _cover,
        );
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final lib = context.read<LibraryService>();
    final pro = context.watch<PremiumService>().isPremium;
    final preview = _cover != null ? widget.track.copyWith(coverPath: _cover) : widget.track;
    Widget field(TextEditingController c, String label) => Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: TextField(controller: c, decoration: InputDecoration(labelText: label, isDense: true, border: const OutlineInputBorder())),
        );

    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Text('Editar canción', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          Text(p.basename(widget.track.path), style: Theme.of(context).textTheme.bodySmall, maxLines: 1, overflow: TextOverflow.ellipsis),
          const SizedBox(height: 14),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Cover(key: ValueKey(_cover), track: preview, size: 96, radius: 12),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                OutlinedButton.icon(onPressed: _fromGallery, icon: const Icon(Icons.photo_library_outlined), label: const Text('De mi galería')),
                const SizedBox(height: 6),
                FilledButton.tonalIcon(
                  onPressed: _searching
                      ? null
                      : () => pro ? _fromInternet() : showPremiumSheet(context, feature: 'Buscar carátulas en internet'),
                  icon: _searching
                      ? const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.travel_explore_rounded),
                  label: lockedLabel(_searching ? 'Buscando…' : 'Buscar en internet', !pro),
                ),
              ]),
            ),
          ]),
          const SizedBox(height: 16),
          field(_title, 'Título'),
          field(_artist, 'Artista'),
          field(_album, 'Álbum'),
          field(_genre, 'Género'),
          Text('Los cambios se guardan en NeonPlayer; tu archivo de música no se modifica.', style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 12),
          Row(children: [
            if (lib.isEdited(widget.track))
              TextButton(
                onPressed: () async {
                  await lib.resetEdits(widget.track);
                  if (context.mounted) Navigator.pop(context);
                },
                child: const Text('Volver al original'),
              ),
            const Spacer(),
            FilledButton.icon(onPressed: _save, icon: const Icon(Icons.check_rounded), label: const Text('Guardar')),
          ]),
        ]),
      ),
    );
  }
}
