import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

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
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 6,
          children: [
            for (final cs in CoverStyle.values)
              ChoiceChip(
                visualDensity: VisualDensity.compact,
                avatar: Icon(
                  switch (cs) {
                    CoverStyle.carousel => Icons.view_carousel_rounded,
                    CoverStyle.vinyl => Icons.album_rounded,
                    CoverStyle.sleeve => Icons.library_music_rounded,
                  },
                  size: 16,
                ),
                label: lockedLabel(cs.label, !pro && !SettingsService.freeCoverStyles.contains(cs)),
                selected: s.coverStyle == cs,
                onSelected: (_) => pro || SettingsService.freeCoverStyles.contains(cs)
                    ? s.setCoverStyle(cs)
                    : showPremiumSheet(context, feature: 'El Vinilo portada'),
              ),
          ],
        ),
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
  static const _lineH = 44.0;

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
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'Sin letra.\nPon un archivo .lrc con el mismo nombre que la canción para ver la letra sincronizada.',
            textAlign: TextAlign.center,
          ),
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
              fontSize: on ? 22 : 17,
              fontWeight: on ? FontWeight.w800 : FontWeight.w500,
              color: on ? s.primary : Theme.of(context).colorScheme.onSurface.withValues(alpha: ly.synced ? 0.5 : 0.85),
              shadows: on ? [Shadow(color: s.primary, blurRadius: 16)] : null,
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
    if (next.isEmpty) return const Center(child: Text('La cola está vacía'));
    return ListView.builder(
      padding: const EdgeInsets.symmetric(vertical: 8),
      itemCount: next.length,
      itemBuilder: (_, i) => ListTile(
        onTap: () => p.skipToQueueIndex(i),
        leading: Cover(track: next[i], size: 40),
        title: Text(next[i].title, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Text(next[i].artist, maxLines: 1),
        trailing: IconButton(icon: const Icon(Icons.close, size: 18), onPressed: () => p.removeFromQueue(i)),
      ),
    );
  }
}
