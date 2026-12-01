import 'dart:io';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/track.dart';
import '../services/library_service.dart';
import '../services/player_service.dart';
import '../widgets/common.dart';
import 'folders.dart';

enum _Browse { songs, artists, albums, genres }

/// What the library shows before it has songs. On the phone the music is found
/// on its own, so the user is never asked to look for a folder.
class _EmptyLibrary extends StatelessWidget {
  const _EmptyLibrary({required this.lib});
  final LibraryService lib;

  @override
  Widget build(BuildContext context) {
    final phone = Platform.isAndroid;
    final searching = lib.scanning || (phone && lib.autoScan && !lib.scannedOnce && !lib.permissionDenied);

    final (IconData icon, String title, String text) = searching
        ? (
            Icons.travel_explore_rounded,
            phone ? 'Buscando tu música…' : 'Buscando tu música en el PC…',
            lib.scanTotal > 0 ? 'Leyendo ${lib.scanDone} de ${lib.scanTotal} canciones' : 'Un momento, reviso todo el dispositivo.',
          )
        : lib.permissionDenied
            ? (
                Icons.lock_open_rounded,
                'Falta un permiso',
                'Permite que NeonPlayer vea la música de tu teléfono\ny tus canciones aparecerán solas.',
              )
            : (
                Icons.library_music_rounded,
                'Aún no hay canciones',
                phone
                    ? 'No encontré música en tu teléfono.\nCuando descargues canciones aparecerán aquí solas.'
                    : 'No encontré música en tu carpeta Música.',
              );

    return Center(
      child: Glass(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 64),
            const SizedBox(height: 12),
            Text(title, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            Text(text, textAlign: TextAlign.center),
            const SizedBox(height: 18),
            if (searching)
              const CircularProgressIndicator()
            else
              Wrap(
                spacing: 10,
                runSpacing: 10,
                alignment: WrapAlignment.center,
                children: [
                  FilledButton.icon(
                    onPressed: () => scanDevice(context),
                    icon: Icon(lib.permissionDenied ? Icons.check_rounded : Icons.refresh_rounded),
                    label: Text(lib.permissionDenied ? 'Dar permiso' : 'Buscar de nuevo'),
                  ),
                  // A specific folder only makes sense on the PC (other disks, USB drives).
                  if (!phone)
                    OutlinedButton.icon(
                      onPressed: () => pickMusicFolder(context),
                      icon: const Icon(Icons.create_new_folder_outlined),
                      label: const Text('Añadir carpeta'),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

class LibraryScreen extends StatefulWidget {
  const LibraryScreen({super.key});

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  String _query = '';
  final _search = TextEditingController();
  _Browse _browse = _Browse.songs;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }
  String? _artist, _album, _genre;

  @override
  Widget build(BuildContext context) {
    final lib = context.watch<LibraryService>();
    final player = context.read<PlayerService>();

    if (lib.tracks.isEmpty) return _EmptyLibrary(lib: lib);

    final filtered = lib.search(_query, artist: _artist, album: _album, genre: _genre);
    final filterLabel = _artist ?? _album ?? _genre;

    Widget body;
    if (_browse == _Browse.songs || filterLabel != null) {
      body = ListView.builder(
        padding: const EdgeInsets.only(bottom: 16),
        itemCount: filtered.length,
        itemExtent: 64,
        itemBuilder: (_, i) => TrackTile(track: filtered[i], onTap: () => player.playList(filtered, start: i)),
      );
    } else {
      final (items, pick) = switch (_browse) {
        _Browse.artists => (lib.artists, (String v) => _artist = v),
        _Browse.albums => (lib.albums, (String v) => _album = v),
        _ => (lib.genres, (String v) => _genre = v),
      };
      final q = _query.toLowerCase();
      final shown = items.where((e) => e.toLowerCase().contains(q)).toList();
      body = GridView.builder(
        padding: const EdgeInsets.all(16),
        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
            maxCrossAxisExtent: 190, mainAxisExtent: 230, crossAxisSpacing: 14, mainAxisSpacing: 14),
        itemCount: shown.length,
        itemBuilder: (_, i) {
          final name = shown[i];
          final sample = _firstOf(lib, name);
          final count = lib.search('', artist: _browse == _Browse.artists ? name : null, album: _browse == _Browse.albums ? name : null, genre: _browse == _Browse.genres ? name : null).length;
          return InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: () => setState(() => pick(name)),
            child: Glass(
              blur: false,
              padding: const EdgeInsets.all(10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Cover(track: sample, size: 168, radius: 12),
                  const SizedBox(height: 8),
                  Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
                  Text(count == 1 ? '1 canción' : '$count canciones', style: Theme.of(context).textTheme.bodySmall),
                ],
              ),
            ),
          );
        },
      );
    }

    return Column(
      children: [
        SectionTitle(
          filterLabel ?? 'Biblioteca',
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            if (lib.scanning)
              Padding(
                padding: const EdgeInsets.only(right: 12),
                child: Text('Escaneando ${lib.scanDone}/${lib.scanTotal}…'),
              ),
            if (filterLabel != null)
              TextButton.icon(
                onPressed: () => setState(() => _artist = _album = _genre = null),
                icon: const Icon(Icons.arrow_back),
                label: const Text('Volver'),
              ),
            if (filtered.isNotEmpty)
              FilledButton.tonalIcon(
                onPressed: () {
                  final list = List<Track>.of(filtered)..shuffle();
                  player.playList(list);
                },
                icon: const Icon(Icons.shuffle_rounded),
                label: const Text('Aleatorio'),
              ),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _search,
                  onChanged: (v) => setState(() => _query = v),
                  decoration: InputDecoration(
                    hintText: 'Buscar canción, artista o álbum…',
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: _query.isEmpty
                        ? null
                        : IconButton(
                            tooltip: 'Borrar búsqueda',
                            icon: const Icon(Icons.close_rounded),
                            onPressed: () {
                              _search.clear();
                              FocusScope.of(context).unfocus();
                              setState(() => _query = '');
                            },
                          ),
                    filled: true,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(30), borderSide: BorderSide.none),
                    isDense: true,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Row(
            children: [
              for (final (b, label) in [
                (_Browse.songs, 'Canciones (${lib.tracks.length})'),
                (_Browse.artists, 'Artistas'),
                (_Browse.albums, 'Álbumes'),
                (_Browse.genres, 'Géneros'),
              ])
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(label),
                    selected: _browse == b,
                    onSelected: (_) => setState(() {
                      _browse = b;
                      _artist = _album = _genre = null;
                    }),
                  ),
                ),
            ],
          ),
        ),
        Expanded(child: body),
      ],
    );
  }

  /// A song to draw the card from: one with a real cover if possible, otherwise
  /// any match (its generated neon cover then carries the artist's initial).
  Track? _firstOf(LibraryService lib, String name) {
    Track? any;
    for (final t in lib.tracks) {
      final match = switch (_browse) {
        _Browse.artists => t.artist == name,
        _Browse.albums => t.album == name,
        _ => t.genre == name,
      };
      if (!match) continue;
      if (t.coverPath != null) return t;
      any ??= t;
    }
    return any;
  }
}
