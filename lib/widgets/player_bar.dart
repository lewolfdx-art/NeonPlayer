import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../services/library_service.dart';
import '../services/player_service.dart';
import '../services/settings_service.dart';
import 'common.dart';

class PlayerBar extends StatelessWidget {
  const PlayerBar({super.key, required this.onOpenNowPlaying});
  final VoidCallback onOpenNowPlaying;

  @override
  Widget build(BuildContext context) {
    final p = context.watch<PlayerService>();
    final s = context.watch<SettingsService>();
    final lib = context.read<LibraryService>();
    final t = p.current;
    final narrow = MediaQuery.sizeOf(context).width < 760;

    final info = InkWell(
      onTap: onOpenNowPlaying,
      borderRadius: BorderRadius.circular(10),
      child: Row(
        children: [
          Hero(tag: 'cover', child: Cover(track: t, size: 52)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(t?.title ?? 'Nada sonando',
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
                Text(
                    p.preparing
                        ? 'Preparando canción…'
                        : p.mixing
                            ? '🎧 Mezclando…'
                            : (t?.artist ?? 'Elige una canción'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: p.preparing || p.mixing
                        ? TextStyle(fontSize: 12, color: s.primary, fontWeight: FontWeight.w600)
                        : Theme.of(context).textTheme.bodySmall),
              ],
            ),
          ),
          if (t != null)
            IconButton(
              icon: Icon(lib.isFavorite(t) ? Icons.favorite : Icons.favorite_border,
                  color: lib.isFavorite(t) ? s.secondary : null),
              onPressed: () => lib.toggleFavorite(t),
            ),
        ],
      ),
    );

    final controls = TransportControls(compact: narrow);
    final progress = const SeekBar();

    return Glass(
      radius: 20,
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
      child: narrow
          ? Column(mainAxisSize: MainAxisSize.min, children: [info, progress, controls])
          : Row(
              children: [
                Expanded(flex: 3, child: info),
                Expanded(flex: 5, child: Column(mainAxisSize: MainAxisSize.min, children: [controls, progress])),
                const Expanded(flex: 2, child: _VolumeSlider()),
              ],
            ),
    );
  }
}

class TransportControls extends StatelessWidget {
  const TransportControls({super.key, this.compact = false, this.big = false});
  final bool compact;
  final bool big;

  @override
  Widget build(BuildContext context) {
    final p = context.watch<PlayerService>();
    final s = context.watch<SettingsService>();
    final iconSize = big ? 34.0 : 24.0;
    Color? active(bool on) => on ? s.primary : null;

    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        IconButton(
          tooltip: 'Aleatorio',
          iconSize: iconSize * 0.8,
          color: active(p.shuffle),
          icon: const Icon(Icons.shuffle_rounded),
          onPressed: p.toggleShuffle,
        ),
        IconButton(
            tooltip: 'Anterior', iconSize: iconSize, icon: const Icon(Icons.skip_previous_rounded), onPressed: p.previous),
        const SizedBox(width: 6),
        _PlayButton(size: big ? 72 : 48),
        const SizedBox(width: 6),
        IconButton(
            tooltip: 'Siguiente', iconSize: iconSize, icon: const Icon(Icons.skip_next_rounded), onPressed: p.next),
        IconButton(
          tooltip: switch (p.repeat) {
            LoopMode.off => 'Repetir: no',
            LoopMode.all => 'Repetir: todo',
            LoopMode.one => 'Repetir: una',
          },
          iconSize: iconSize * 0.8,
          color: active(p.repeat != LoopMode.off),
          icon: Icon(p.repeat == LoopMode.one ? Icons.repeat_one_rounded : Icons.repeat_rounded),
          onPressed: p.cycleRepeat,
        ),
      ],
    );
  }
}

class _PlayButton extends StatelessWidget {
  const _PlayButton({required this.size});
  final double size;

  @override
  Widget build(BuildContext context) {
    final p = context.watch<PlayerService>();
    final s = context.watch<SettingsService>();
    return GestureDetector(
      onTap: p.togglePlay,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 250),
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: LinearGradient(colors: [s.primary, s.secondary]),
          boxShadow: [BoxShadow(color: s.primary.withValues(alpha: p.playing ? 0.7 : 0.3), blurRadius: p.playing ? 24 : 10)],
        ),
        child: Icon(p.playing ? Icons.pause_rounded : Icons.play_arrow_rounded, color: Colors.black, size: size * 0.55),
      ),
    );
  }
}

class SeekBar extends StatefulWidget {
  const SeekBar({super.key});

  @override
  State<SeekBar> createState() => _SeekBarState();
}

class _SeekBarState extends State<SeekBar> {
  double? _drag;

  @override
  Widget build(BuildContext context) {
    final p = context.watch<PlayerService>();
    final total = p.duration.inMilliseconds.toDouble();
    final value = (_drag ?? p.position.inMilliseconds.toDouble()).clamp(0.0, total <= 0 ? 1.0 : total);
    final small = Theme.of(context).textTheme.bodySmall;
    return Row(
      children: [
        SizedBox(width: 44, child: Text(fmt(Duration(milliseconds: value.round())), style: small)),
        Expanded(
          child: Slider(
            value: value,
            max: total <= 0 ? 1 : total,
            onChanged: total <= 0 ? null : (v) => setState(() => _drag = v),
            onChangeEnd: (v) {
              p.seek(Duration(milliseconds: v.round()));
              setState(() => _drag = null);
            },
          ),
        ),
        SizedBox(width: 44, child: Text(fmt(p.duration), style: small, textAlign: TextAlign.right)),
      ],
    );
  }
}

class _VolumeSlider extends StatelessWidget {
  const _VolumeSlider();

  @override
  Widget build(BuildContext context) {
    final p = context.watch<PlayerService>();
    return Row(
      children: [
        Icon(p.volume == 0 ? Icons.volume_off_rounded : Icons.volume_up_rounded, size: 20),
        Expanded(child: Slider(value: p.volume, onChanged: p.setVolume)),
      ],
    );
  }
}
