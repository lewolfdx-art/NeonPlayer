import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../services/device_media.dart';
import '../services/lyrics.dart';
import '../services/player_service.dart';
import '../services/premium_service.dart';
import '../services/settings_service.dart';
import '../widgets/common.dart';
import '../widgets/cover_art.dart';
import '../widgets/player_bar.dart';
import '../widgets/premium_sheet.dart';
import '../widgets/wave_seek_bar.dart';
import 'dj_mixer_screen.dart';
import '../widgets/equalizer_panel.dart';
import '../widgets/sleep_timer.dart';
import '../widgets/visualizer.dart';

/// Big "now playing" view: cover, animation, lyrics and queue.
class NowPlayingScreen extends StatefulWidget {
  const NowPlayingScreen({super.key});

  @override
  State<NowPlayingScreen> createState() => _NowPlayingScreenState();
}

class _NowPlayingScreenState extends State<NowPlayingScreen> {
  bool _showQueue = false;

  @override
  Widget build(BuildContext context) {
    final p = context.watch<PlayerService>();
    final s = context.watch<SettingsService>();
    final pro = context.watch<PremiumService>().isPremium;
    final t = p.current;
    final wide = MediaQuery.sizeOf(context).width >= 900;

    final header = Column(
      children: [
        NowPlayingCover(size: wide ? 260 : 210),
        const SizedBox(height: 4),
        _CoverStyleSwitch(s: s, pro: pro),
        const SizedBox(height: 14),
        Text(t?.title ?? 'Nada sonando',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, shadows: [
              Shadow(color: s.primary.withValues(alpha: 0.8), blurRadius: 20),
            ])),
        const SizedBox(height: 4),
        Text(t == null ? '' : '${t.artist} — ${t.album}', textAlign: TextAlign.center),
        if (t != null) ...[
          const SizedBox(height: 8),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 8,
            runSpacing: 6,
            children: [
              QualityBadge(t),
              if (p.djMode && p.currentAnalysis != null && p.currentAnalysis!.reliable)
                _Chip('${p.currentAnalysis!.bpm.round()} BPM', s.secondary),
              if (p.mixing) _Chip('🎧 Mezclando', s.primary),
            ],
          ),
        ],
        if (p.error != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(p.error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ),
      ],
    );

    final viz = SizedBox(
      height: wide ? 200 : 150,
      child: s.visualizerOn
          ? Visualizer(player: p, settings: s)
          : const Center(child: Text('Animación desactivada')),
    );

    final controls = const Column(children: [WaveSeekBar(), TransportControls(big: true)]);

    final side = _showQueue ? const _QueueView() : const _LyricsView();

    final vizToggle = Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        IconButton(
          tooltip: s.visualizerOn ? 'Ocultar animación' : 'Mostrar animación',
          icon: Icon(s.visualizerOn ? Icons.graphic_eq_rounded : Icons.visibility_off_outlined,
              color: s.visualizerOn ? s.primary : null),
          onPressed: () => s.setVisualizer(!s.visualizerOn),
        ),
        for (final st in VisualizerStyle.values)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 3),
            child: ChoiceChip(
              label: lockedLabel(st.label, !pro && !SettingsService.freeVisualizers.contains(st)),
              selected: s.visualizerStyle == st,
              onSelected: (_) {
                if (!pro && !SettingsService.freeVisualizers.contains(st)) {
                  showPremiumSheet(context, feature: 'Esa animación');
                  return;
                }
                s.setVisualizerStyle(st);
                if (!s.visualizerOn) s.setVisualizer(true);
              },
            ),
          ),
      ],
    );

    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        leading: IconButton(icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 32), onPressed: () => Navigator.pop(context)),
        title: const Text('Reproduciendo'),
        actions: [
          IconButton(
            tooltip: 'Mezclador DJ',
            icon: const Icon(Icons.album_outlined),
            onPressed: () => requirePremium(context, () => DjMixerScreen.open(context), feature: 'El Mezclador DJ'),
          ),
          IconButton(
            tooltip: 'Ecualizador y sonido',
            icon: const Icon(Icons.equalizer_rounded),
            onPressed: () => showEqualizerSheet(context),
          ),
          const SleepTimerButton(),
          IconButton(
            tooltip: _showQueue ? 'Ver letra' : 'Ver cola',
            icon: Icon(_showQueue ? Icons.lyrics_outlined : Icons.queue_music_rounded),
            onPressed: () => setState(() => _showQueue = !_showQueue),
          ),
        ],
      ),
      body: SafeArea(
        child: wide
            ? Row(
                children: [
                  Expanded(
                    flex: 5,
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(24),
                      child: Column(children: [header, const SizedBox(height: 20), viz, SingleChildScrollView(scrollDirection: Axis.horizontal, child: vizToggle), controls]),
                    ),
                  ),
                  Expanded(flex: 4, child: Padding(padding: const EdgeInsets.all(24), child: Glass(child: side))),
                ],
              )
            : ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  header,
                  const SizedBox(height: 12),
                  viz,
                  SingleChildScrollView(scrollDirection: Axis.horizontal, child: vizToggle),
                  controls,
                  const SizedBox(height: 12),
                  SizedBox(height: 360, child: Glass(child: side)),
                ],
              ),
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip(this.text, this.color);
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(6),
          color: color.withValues(alpha: 0.15),
          border: Border.all(color: color),
        ),
        child: Text(text, style: TextStyle(fontSize: 10, color: color, fontWeight: FontWeight.w700, letterSpacing: 0.5)),
      );
}

class _LyricsView extends StatefulWidget {
  const _LyricsView();

  @override
  State<_LyricsView> createState() => _LyricsViewState();
}

class _LyricsViewState extends State<_LyricsView> {
  final _scroll = ScrollController();
  int _lastIdx = -1;
  // Room for a line that wraps onto two rows at the larger (current-line) size.
  static const _lineH = 52.0;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.watch<PlayerService>();
    final s = context.watch<SettingsService>();
    final ly = p.lyrics;
    if (ly == null || ly.lines.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.lyrics_outlined, size: 40),
            const SizedBox(height: 8),
            const Text('Esta canción no trae la letra.', textAlign: TextAlign.center),
            const SizedBox(height: 14),
            if (p.searchingLyrics)
              const CircularProgressIndicator()
            else
              FilledButton.icon(
                onPressed: p.current == null
                    ? null
                    : () async {
                        final messenger = ScaffoldMessenger.of(context);
                        final ok = await p.searchLyricsOnline();
                        if (!ok) {
                          messenger.showSnackBar(const SnackBar(
                            content: Text('No encontré la letra de este artista. Revisa el título o el artista con "Editar canción", o pégala tú.'),
                          ));
                        }
                      },
                icon: const Icon(Icons.travel_explore_rounded),
                label: const Text('Buscar letra'),
              ),
            Wrap(alignment: WrapAlignment.center, children: [
              TextButton.icon(
                onPressed: p.current == null ? null : () => _openGenius(p),
                icon: const Icon(Icons.open_in_new_rounded, size: 18),
                label: const Text('Buscar en Genius'),
              ),
              TextButton.icon(
                onPressed: p.current == null ? null : () => _paste(context, p),
                icon: const Icon(Icons.content_paste_rounded, size: 18),
                label: const Text('Pegar letra'),
              ),
            ]),
            Text('Se busca en LRCLIB y lyrics.ovh, y se guarda para escucharla sin internet. '
                'Si no aparece, búscala en Genius, cópiala y pégala aquí.',
                textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodySmall),
          ]),
        ),
      );
    }
    final idx = ly.indexAt(p.position);
    if (idx != _lastIdx && ly.synced && _scroll.hasClients) {
      _lastIdx = idx;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!_scroll.hasClients) return;
        final target = (idx * _lineH - _scroll.position.viewportDimension / 2 + _lineH).clamp(0.0, _scroll.position.maxScrollExtent);
        _scroll.animateTo(target, duration: const Duration(milliseconds: 400), curve: Curves.easeOutCubic);
      });
    }
    final credit = switch (ly.source) {
      LyricsSource.lrclib => 'Letra: LRCLIB',
      LyricsSource.lyricsOvh => 'Letra: lyrics.ovh',
      LyricsSource.embedded => 'Letra guardada en la canción',
      LyricsSource.pasted => 'Letra pegada por ti',
      LyricsSource.file => null,
    };
    // Downloaded or pasted lyrics can be wrong: let the user drop or replace them.
    final changeable = ly.source == LyricsSource.lrclib || ly.source == LyricsSource.lyricsOvh || ly.source == LyricsSource.pasted;
    return Stack(children: [
      _lines(ly, idx, s, p),
      Positioned(
        right: 4,
        top: 0,
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (credit != null) Text(credit, style: Theme.of(context).textTheme.bodySmall?.copyWith(fontSize: 10)),
          if (changeable)
            PopupMenuButton<String>(
              icon: const Icon(Icons.more_vert, size: 18),
              tooltip: 'Opciones de la letra',
              onSelected: (v) => switch (v) {
                'wrong' => p.forgetLyrics(),
                'genius' => _openGenius(p),
                _ => _paste(context, p),
              },
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'wrong', child: Text('Letra equivocada (quitar)')),
                PopupMenuItem(value: 'genius', child: Text('Buscar en Genius')),
                PopupMenuItem(value: 'paste', child: Text('Pegar otra letra…')),
              ],
            ),
        ]),
      ),
    ]);
  }

  /// Opens Genius in the browser for songs no free source has (e.g. leaks):
  /// the user copies the lyrics there and pastes them back.
  void _openGenius(PlayerService p) {
    final t = p.current;
    if (t == null) return;
    final who = t.artist == 'Artista desconocido' ? '' : ' ${t.artist}';
    DeviceMedia.openUrl(Uri.https('genius.com', '/search', {'q': '${t.title}$who'}));
  }

  /// Paste lyrics copied from anywhere (plain text or .lrc with timings).
  Future<void> _paste(BuildContext context, PlayerService p) async {
    final c = TextEditingController();
    final text = await showDialog<String>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('Pegar letra'),
        content: TextField(
          controller: c,
          autofocus: true,
          minLines: 6,
          maxLines: 12,
          decoration: const InputDecoration(hintText: 'Pega aquí la letra de la canción', border: OutlineInputBorder()),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(d, c.text), child: const Text('Guardar')),
        ],
      ),
    );
    c.dispose();
    if (text != null && text.trim().isNotEmpty) await p.pasteLyrics(text);
  }

  Widget _lines(Lyrics ly, int idx, SettingsService s, PlayerService p) {
    return ListView.builder(
      controller: _scroll,
      padding: const EdgeInsets.symmetric(vertical: 120, horizontal: 20),
      itemExtent: ly.synced ? _lineH : null,
      itemCount: ly.lines.length,
      itemBuilder: (_, i) {
        final line = ly.lines[i];
        final on = i == idx;
        return GestureDetector(
          onTap: ly.synced ? () => p.seek(line.time) : null,
          child: AnimatedDefaultTextStyle(
            duration: const Duration(milliseconds: 250),
            style: TextStyle(
              fontSize: on ? 15.5 : 14,
              height: 1.25,
              fontWeight: on ? FontWeight.w700 : FontWeight.w500,
              color: on ? s.primary : Theme.of(context).colorScheme.onSurface.withValues(alpha: ly.synced ? 0.5 : 0.85),
              shadows: on ? [Shadow(color: s.primary.withValues(alpha: 0.6), blurRadius: 6)] : null,
            ),
            child: Text(line.text, textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis),
          ),
        );
      },
    );
  }
}

class _QueueView extends StatelessWidget {
  const _QueueView();

  @override
  Widget build(BuildContext context) {
    final p = context.watch<PlayerService>();
    final next = p.upNext;
    if (next.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text('No hay nada a continuación.\nUsa ⋮ → "Reproducir a continuación" en cualquier canción.', textAlign: TextAlign.center),
        ),
      );
    }
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 4, 0),
        child: Row(children: [
          Expanded(child: Text('A continuación · ${next.length}', style: const TextStyle(fontWeight: FontWeight.w700))),
          TextButton.icon(onPressed: p.clearUpNext, icon: const Icon(Icons.clear_all_rounded, size: 18), label: const Text('Vaciar')),
        ]),
      ),
      Expanded(
        // Hold the handle (≡) and drag to change the order.
        child: ReorderableListView.builder(
          buildDefaultDragHandles: false,
          padding: const EdgeInsets.only(bottom: 8),
          itemCount: next.length,
          onReorder: p.moveInQueue,
          itemBuilder: (_, i) => ListTile(
            key: ValueKey('${next[i].path}#$i'),
            onTap: () => p.skipToQueueIndex(i),
            leading: Cover(track: next[i], size: 40),
            title: Text(next[i].title, maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: Text(next[i].artist, maxLines: 1),
            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
              IconButton(tooltip: 'Quitar', icon: const Icon(Icons.close, size: 18), onPressed: () => p.removeFromQueue(i)),
              ReorderableDragStartListener(index: i, child: const Padding(padding: EdgeInsets.all(8), child: Icon(Icons.drag_handle_rounded))),
            ]),
          ),
        ),
      ),
    ]);
  }
}

/// One small pill under the cover: the arrows (or a tap on the name) switch
/// to the next cover style. Premium styles are skipped on the free version,
/// with a hint that they exist.
class _CoverStyleSwitch extends StatelessWidget {
  const _CoverStyleSwitch({required this.s, required this.pro});
  final SettingsService s;
  final bool pro;

  static IconData _icon(CoverStyle cs) => switch (cs) {
        CoverStyle.carousel => Icons.view_carousel_rounded,
        CoverStyle.glass => Icons.crop_portrait_rounded,
        CoverStyle.tunnel => Icons.filter_center_focus_rounded,
        CoverStyle.orbit => Icons.auto_awesome_rounded,
        CoverStyle.eclipse => Icons.brightness_3_rounded,
      };

  void _step(BuildContext context, int dir) {
    const all = CoverStyle.values;
    var i = all.indexOf(s.coverStyle);
    var skipped = false;
    for (var n = 0; n < all.length; n++) {
      i = (i + dir) % all.length;
      if (pro || SettingsService.freeCoverStyles.contains(all[i])) break;
      skipped = true;
    }
    s.setCoverStyle(all[i]);
    if (skipped) {
      final locked = all.where((c) => !SettingsService.freeCoverStyles.contains(c)).map((c) => c.label).join(' y ');
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
          content: Text('$locked son portadas Premium'),
          action: SnackBarAction(label: 'Ver', onPressed: () => showPremiumSheet(context)),
        ));
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = s.coverStyle;
    return Container(
      height: 36,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: s.primary.withValues(alpha: 0.5)),
        color: s.primary.withValues(alpha: 0.08),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        IconButton(
          visualDensity: VisualDensity.compact,
          iconSize: 20,
          tooltip: 'Portada anterior',
          onPressed: () => _step(context, -1),
          icon: const Icon(Icons.chevron_left_rounded),
        ),
        InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => _step(context, 1),
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 200),
            child: Row(key: ValueKey(cs), mainAxisSize: MainAxisSize.min, children: [
              Icon(_icon(cs), size: 16, color: s.primary),
              const SizedBox(width: 6),
              Text(cs.label, style: const TextStyle(fontWeight: FontWeight.w600)),
            ]),
          ),
        ),
        IconButton(
          visualDensity: VisualDensity.compact,
          iconSize: 20,
          tooltip: 'Siguiente portada',
          onPressed: () => _step(context, 1),
          icon: const Icon(Icons.chevron_right_rounded),
        ),
      ]),
    );
  }
}
