import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/track.dart';
import '../services/library_service.dart';
import '../services/player_service.dart';
import '../services/settings_service.dart';
import '../widgets/common.dart';

class FavoritesScreen extends StatelessWidget {
  const FavoritesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final lib = context.watch<LibraryService>();
    final tracks = lib.favoriteTracks;
    return _TrackListPage(
      title: 'Favoritos',
      tracks: tracks,
      empty: 'Toca el ♡ de una canción para guardarla aquí.',
    );
  }
}

class PlaylistsScreen extends StatefulWidget {
  const PlaylistsScreen({super.key});

  @override
  State<PlaylistsScreen> createState() => _PlaylistsScreenState();
}

class _PlaylistsScreenState extends State<PlaylistsScreen> {
  String? _open;

  @override
  Widget build(BuildContext context) {
    final lib = context.watch<LibraryService>();
    final s = context.watch<SettingsService>();
    if (_open != null && lib.playlists.containsKey(_open)) {
      return _TrackListPage(
        title: _open!,
        tracks: lib.playlistTracks(_open!),
        playlist: _open,
        empty: 'Lista vacía. Usa el menú ⋮ de una canción para añadirla.',
        leading: IconButton(icon: const Icon(Icons.arrow_back), onPressed: () => setState(() => _open = null)),
        extra: IconButton(
          tooltip: 'Borrar lista',
          icon: const Icon(Icons.delete_outline),
          onPressed: () async {
            final name = _open!;
            setState(() => _open = null);
            await lib.deletePlaylist(name);
          },
        ),
      );
    }
    final names = lib.playlists.keys.toList();
    return Column(
      children: [
        SectionTitle('Listas',
            trailing: FilledButton.icon(
              onPressed: () async {
                final name = await askText(context, 'Nueva lista', 'Nombre de la lista');
                if (name != null) await lib.createPlaylist(name);
              },
              icon: const Icon(Icons.add),
              label: const Text('Nueva lista'),
            )),
        Expanded(
          child: names.isEmpty
              ? const Center(child: Text('Aún no tienes listas.'))
              : GridView.builder(
                  padding: const EdgeInsets.all(16),
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                      maxCrossAxisExtent: 220, mainAxisExtent: 110, crossAxisSpacing: 14, mainAxisSpacing: 14),
                  itemCount: names.length,
                  itemBuilder: (_, i) => InkWell(
                    borderRadius: BorderRadius.circular(18),
                    onTap: () => setState(() => _open = names[i]),
                    child: Glass(
                      blur: false,
                      padding: const EdgeInsets.all(16),
                      child: Row(
                        children: [
                          Icon(Icons.queue_music_rounded, color: s.primary, size: 36),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(names[i], maxLines: 2, overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                                Text(lib.playlists[names[i]]!.length == 1 ? '1 canción' : '${lib.playlists[names[i]]!.length} canciones'),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
        ),
      ],
    );
  }
}

class _TrackListPage extends StatelessWidget {
  const _TrackListPage({required this.title, required this.tracks, required this.empty, this.playlist, this.leading, this.extra});
  final String title;
  final List<Track> tracks;
  final String empty;
  final String? playlist;
  final Widget? leading;
  final Widget? extra;

  @override
  Widget build(BuildContext context) {
    final player = context.read<PlayerService>();
    return Column(
      children: [
        Row(children: [
          if (leading != null) Padding(padding: const EdgeInsets.only(left: 12, top: 16), child: leading!),
          Expanded(
            child: SectionTitle(title,
                trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                  ?extra,
                  if (tracks.isNotEmpty)
                    FilledButton.icon(
                      onPressed: () => player.playList(tracks),
                      icon: const Icon(Icons.play_arrow_rounded),
                      label: const Text('Reproducir'),
                    ),
                ])),
          ),
        ]),
        Expanded(
          child: tracks.isEmpty
              ? Center(child: Text(empty))
              : ListView.builder(
                  itemExtent: 64,
                  itemCount: tracks.length,
                  itemBuilder: (_, i) =>
                      TrackTile(track: tracks[i], playlist: playlist, onTap: () => player.playList(tracks, start: i)),
                ),
        ),
      ],
    );
  }
}

class StatsScreen extends StatefulWidget {
  const StatsScreen({super.key});

  @override
  State<StatsScreen> createState() => _StatsScreenState();
}

class _StatsScreenState extends State<StatsScreen> {
  int _days = 30;

  @override
  Widget build(BuildContext context) {
    final lib = context.watch<LibraryService>();
    final s = context.watch<SettingsService>();
    final since = DateTime.now().subtract(Duration(days: _days)).millisecondsSinceEpoch;
    final recent = lib.history.where((h) => (h['at'] as int) >= since).toList();

    final plays = <String, int>{};
    final artistMs = <String, int>{};
    var totalMs = 0;
    for (final h in recent) {
      final path = h['path'] as String;
      final ms = h['ms'] as int;
      plays[path] = (plays[path] ?? 0) + 1;
      totalMs += ms;
      final t = lib.byPath(path);
      if (t != null) artistMs[t.artist] = (artistMs[t.artist] ?? 0) + ms;
    }
    final topSongs = plays.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    final topArtists = artistMs.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    final maxPlays = topSongs.isEmpty ? 1 : topSongs.first.value;

    Widget stat(String label, String value, IconData icon) => Expanded(
          child: Glass(
            blur: false,
            padding: const EdgeInsets.all(12),
            // Stacked layout so three tiles fit side by side even on a phone.
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(icon, color: s.primary, size: 26),
              const SizedBox(height: 8),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(value, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
              ),
              Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
            ]),
          ),
        );

    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        SectionTitle('Estadísticas',
            trailing: SegmentedButton<int>(
              segments: const [
                ButtonSegment(value: 7, label: Text('7 días')),
                ButtonSegment(value: 30, label: Text('Mes')),
                ButtonSegment(value: 365, label: Text('Año')),
              ],
              selected: {_days},
              onSelectionChanged: (v) => setState(() => _days = v.first),
            )),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Row(children: [
            stat('escuchas', '${recent.length}', Icons.play_circle_outline),
            const SizedBox(width: 12),
            stat('de música', fmt(Duration(milliseconds: totalMs)), Icons.timer_outlined),
            const SizedBox(width: 12),
            stat('artistas', '${artistMs.length}', Icons.mic_external_on_outlined),
          ]),
        ),
        if (recent.isEmpty)
          const Padding(
            padding: EdgeInsets.all(40),
            child: Center(child: Text('Escucha algo de música y aquí verás tus favoritas del periodo.')),
          ),
        if (topSongs.isNotEmpty) ...[
          const Padding(padding: EdgeInsets.fromLTRB(20, 24, 20, 8), child: Text('Canciones más escuchadas', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700))),
          for (final (i, e) in topSongs.take(10).indexed)
            if (lib.byPath(e.key) case final t?)
              ListTile(
                leading: SizedBox(
                  width: 80,
                  child: Row(children: [
                    SizedBox(width: 28, child: Text('${i + 1}', style: TextStyle(fontWeight: FontWeight.w800, color: s.primary, fontSize: 18))),
                    Cover(track: t, size: 44),
                  ]),
                ),
                title: Text(t.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(value: e.value / maxPlays, minHeight: 5, color: s.secondary),
                  ),
                ),
                trailing: Text('${e.value}×'),
                onTap: () => context.read<PlayerService>().playList([t]),
              ),
        ],
        if (topArtists.isNotEmpty) ...[
          const Padding(padding: EdgeInsets.fromLTRB(20, 24, 20, 8), child: Text('Artistas top', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700))),
          for (final e in topArtists.take(5))
            ListTile(
              leading: Icon(Icons.person_outline, color: s.primary),
              title: Text(e.key),
              trailing: Text(fmt(Duration(milliseconds: e.value))),
            ),
        ],
      ],
    );
  }
}
