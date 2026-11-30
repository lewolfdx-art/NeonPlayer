import 'dart:io';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/track.dart';
import '../services/library_service.dart';
import '../services/player_service.dart';
import '../widgets/common.dart';
import 'folders.dart';

enum _Browse { songs, artists, albums, genres }

class LibraryScreen extends StatefulWidget {
  const LibraryScreen({super.key});

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  String _query = '';
  _Browse _browse = _Browse.songs;
  String? _artist, _album, _genre;

  @override
  Widget build(BuildContext context) {
    final lib = context.watch<LibraryService>();
    final player = context.read<PlayerService>();

    if (lib.tracks.isEmpty && !lib.scanning) {
      return Center(
        child: Glass(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.library_music_rounded, size: 64),
              const SizedBox(height: 12),
              const Text('Tu biblioteca está vacía', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
              const SizedBox(height: 6),
              const Text('Busco tus canciones MP3, FLAC, WAV y OGG en todo el dispositivo,\no elige una carpeta concreta.',
                  textAlign: TextAlign.center),
              const SizedBox(height: 18),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                alignment: WrapAlignment.center,
                children: [
                  FilledButton.icon(
                    onPressed: () => scanDevice(context),
                    icon: const Icon(Icons.travel_explore_rounded),
                    label: Text(Platform.isAndroid ? 'Buscar música en el teléfono' : 'Buscar música en el PC'),
                  ),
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
                  onChanged: (v) => setState(() => _query = v),
                  decoration: InputDecoration(
                    hintText: 'Buscar canción, artista o álbum…',
                    prefixIcon: const Icon(Icons.search),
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
