import 'dart:async';
import 'dart:io';

import 'package:ffmpeg_kit_flutter_new_min/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new_min/return_code.dart';
import 'package:flutter/material.dart';
import 'package:flutter_soloud/flutter_soloud.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';

import '../models/track.dart';
import '../services/device_media.dart';
import '../services/player_service.dart';
import '../services/transcoder.dart';

/// Pick your favourite part of a song and save it as the phone's ringtone,
/// alarm or notification sound.
Future<void> showRingtoneMaker(BuildContext context, Track track) => showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _RingtoneMaker(track: track),
    );

class _RingtoneMaker extends StatefulWidget {
  const _RingtoneMaker({required this.track});
  final Track track;

  @override
  State<_RingtoneMaker> createState() => _RingtoneMakerState();
}

class _RingtoneMakerState extends State<_RingtoneMaker> {
  static const _maxLen = 40.0;
  late double _total = widget.track.duration.inMilliseconds / 1000;
  late RangeValues _range = RangeValues(0, _total.clamp(1, 30).toDouble());
  String _kind = 'ringtone';
  bool _busy = false;

  AudioSource? _preview;
  SoundHandle? _handle;
  Timer? _stopTimer;

  @override
  void initState() {
    super.initState();
    if (_total <= 1) _total = 30;
  }

  @override
  void dispose() {
    _stopPreview();
    super.dispose();
  }

  void _stopPreview() {
    _stopTimer?.cancel();
    final h = _handle, s = _preview;
    _handle = null;
    _preview = null;
    if (h != null && SoLoud.instance.getIsValidVoiceHandle(h)) SoLoud.instance.stop(h);
    if (s != null) SoLoud.instance.disposeSource(s);
  }

  Future<void> _listen() async {
    _stopPreview();
    await context.read<PlayerService>().pause();
    final playable = await Transcoder.playablePath(widget.track.path);
    if (playable == null || !mounted) return;
    final src = await Transcoder.openSource(playable);
    final h = SoLoud.instance.play(src, paused: true);
    SoLoud.instance.seek(h, Duration(milliseconds: (_range.start * 1000).round()));
    SoLoud.instance.setPause(h, false);
    _preview = src;
    _handle = h;
    _stopTimer = Timer(Duration(milliseconds: ((_range.end - _range.start) * 1000).round()), _stopPreview);
    setState(() {});
  }

  /// Cuts the clip with the built-in FFmpeg, with a soft fade in and out.
  Future<String?> _cut() async {
    final dir = await getTemporaryDirectory();
    final out = p.join(dir.path, 'tono_${DateTime.now().millisecondsSinceEpoch}.m4a');
    final len = _range.end - _range.start;
    final session = await FFmpegKit.executeWithArguments([
      '-y', '-ss', _range.start.toStringAsFixed(2), '-t', len.toStringAsFixed(2), '-i', widget.track.path,
      '-vn', '-map', '0:a:0',
      '-af', 'afade=t=in:d=0.4,afade=t=out:st=${(len - 1.2).clamp(0, len).toStringAsFixed(2)}:d=1.2',
      '-c:a', 'aac', '-b:a', '160k',
      out,
    ]);
    return ReturnCode.isSuccess(await session.getReturnCode()) ? out : null;
  }

  Future<void> _save({required bool setDefault}) async {
    _stopPreview();
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    final clip = await _cut();
    if (clip == null) {
      setState(() => _busy = false);
      messenger.showSnackBar(const SnackBar(content: Text('No se pudo recortar esta canción.')));
      return;
    }
    final name = widget.track.title.replaceAll(RegExp(r'[\\/:*?"<>|]'), '').trim();
    final r = await DeviceMedia.saveRingtone(clip, name.isEmpty ? 'NeonPlayer' : name, _kind, setDefault: setDefault);
    unawaited(File(clip).delete().catchError((_) => File(clip)));
    if (!mounted) return;
    setState(() => _busy = false);
    final what = switch (_kind) { 'alarm' => 'alarma', 'notification' => 'notificación', _ => 'tono de llamada' };
    final msg = switch (r) {
      'default' => '¡Listo! Ahora es tu $what.',
      'saved' => 'Guardado. Lo encontrarás en Ajustes → Sonido del teléfono.',
      'needs_permission' => 'Guardado. Activa "Modificar ajustes del sistema" para NeonPlayer y vuelve a tocar "Usar ahora".',
      _ => 'No se pudo guardar el tono.',
    };
    messenger.showSnackBar(SnackBar(content: Text(msg), duration: const Duration(seconds: 5)));
    if (r == 'default' || r == 'saved') Navigator.pop(context);
  }

  String _fmt(double s) => '${s ~/ 60}:${(s % 60).floor().toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final len = _range.end - _range.start;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Text('Crear tono', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
          Text(widget.track.title, maxLines: 1, overflow: TextOverflow.ellipsis),
          const SizedBox(height: 12),
          RangeSlider(
            values: _range,
            min: 0,
            max: _total,
            onChanged: (v) {
              // Keep the clip between 3 and 40 seconds.
              var r = v;
              if (r.end - r.start > _maxLen) r = r.start != _range.start ? RangeValues(r.end - _maxLen, r.end) : RangeValues(r.start, r.start + _maxLen);
              if (r.end - r.start < 3) return;
              setState(() => _range = r);
            },
          ),
          Row(children: [
            Text(_fmt(_range.start)),
            const Spacer(),
            Text('${len.round()} s', style: const TextStyle(fontWeight: FontWeight.w700)),
            const Spacer(),
            Text(_fmt(_range.end)),
          ]),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: _busy ? null : (_handle != null ? () => setState(_stopPreview) : _listen),
            icon: Icon(_handle != null ? Icons.stop_rounded : Icons.play_arrow_rounded),
            label: Text(_handle != null ? 'Detener' : 'Escuchar el recorte'),
          ),
          const SizedBox(height: 12),
          SegmentedButton<String>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: 'ringtone', label: Text('Llamada')),
              ButtonSegment(value: 'alarm', label: Text('Alarma')),
              ButtonSegment(value: 'notification', label: Text('Aviso')),
            ],
            selected: {_kind},
            onSelectionChanged: (v) => setState(() => _kind = v.first),
          ),
          const SizedBox(height: 16),
          if (_busy)
            const Center(child: CircularProgressIndicator())
          else
            Row(children: [
              Expanded(child: OutlinedButton(onPressed: () => _save(setDefault: false), child: const Text('Solo guardar'))),
              const SizedBox(width: 10),
              Expanded(child: FilledButton(onPressed: () => _save(setDefault: true), child: const Text('Usar ahora'))),
            ]),
        ]),
      ),
    );
  }
}
