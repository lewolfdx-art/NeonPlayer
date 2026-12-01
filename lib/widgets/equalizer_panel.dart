import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../services/audio_fx_service.dart';
import '../services/premium_service.dart';
import '../services/settings_service.dart';
import 'premium_sheet.dart';
import 'sound_effects_panel.dart';

/// 10-band equalizer with presets, normalization and crossfade.
class EqualizerPanel extends StatelessWidget {
  const EqualizerPanel({super.key, this.showExtras = true});
  final bool showExtras;

  @override
  Widget build(BuildContext context) {
    final fx = context.watch<AudioFxService>();
    final s = context.watch<SettingsService>();
    final premium = context.watch<PremiumService>();
    final pro = premium.isPremium;
    final muted = Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.6);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        const SoundEffectsPanel(),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Ecualizador', style: TextStyle(fontWeight: FontWeight.w700)),
          subtitle: Text(fx.eqEnabled ? 'Perfil: ${fx.eqPreset}' : 'Desactivado'),
          value: fx.eqEnabled,
          onChanged: fx.setEqEnabled,
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final name in eqPresets.keys)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(
                    label: Text(name),
                    selected: fx.eqEnabled && fx.eqPreset == name,
                    onSelected: (_) => fx.applyPreset(name),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        AnimatedOpacity(
          duration: const Duration(milliseconds: 250),
          opacity: fx.eqEnabled ? 1 : 0.35,
          child: IgnorePointer(
            ignoring: !fx.eqEnabled,
            child: SizedBox(
              height: 230,
              child: Stack(
                children: [
                  // Neon response curve behind the sliders.
                  Positioned.fill(
                    top: 16,
                    bottom: 40,
                    child: CustomPaint(painter: _CurvePainter(fx.gainsDb, s.primary, s.secondary)),
                  ),
                  Row(
                    children: [
                      for (var i = 0; i < AudioFxService.bands; i++)
                        Expanded(
                          child: Column(
                            children: [
                              SizedBox(
                                height: 16,
                                child: FittedBox(
                                  child: Text(
                                    '${fx.gainsDb[i] > 0 ? '+' : ''}${fx.gainsDb[i].toStringAsFixed(fx.gainsDb[i] % 1 == 0 ? 0 : 1)}',
                                    style: TextStyle(fontSize: 11, color: muted),
                                  ),
                                ),
                              ),
                              Expanded(
                                child: RotatedBox(
                                  quarterTurns: 3,
                                  child: SliderTheme(
                                    data: SliderTheme.of(context).copyWith(
                                      trackHeight: 2,
                                      activeTrackColor: Colors.transparent,
                                      inactiveTrackColor: muted.withValues(alpha: 0.25),
                                      thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
                                      thumbColor: Color.lerp(s.primary, s.secondary, i / 9),
                                    ),
                                    child: Slider(
                                      value: fx.gainsDb[i],
                                      min: -12,
                                      max: 12,
                                      onChanged: (v) => fx.setBand(i, (v * 2).round() / 2),
                                      onChangeEnd: (_) => fx.commit(),
                                    ),
                                  ),
                                ),
                              ),
                              SizedBox(
                                height: 24,
                                child: FittedBox(
                                  child: Text(AudioFxService.bandLabel(i), style: TextStyle(fontSize: 11, color: muted)),
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
        if (showExtras) ...[
          const Divider(height: 28),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Normalizar volumen'),
            subtitle: const Text('Todas las canciones suenan a un volumen parecido, sin sustos.'),
            value: fx.normalize,
            onChanged: fx.setNormalize,
          ),
          const Divider(height: 28),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            secondary: Icon(Icons.album_rounded, color: fx.djMode ? s.primary : null),
            title: const Text('Modo DJ', style: TextStyle(fontWeight: FontWeight.w700)),
            subtitle: Text('Mezcla las canciones como un DJ: entra a tiempo con el ritmo, iguala la velocidad e intercambia los bajos.'
                '${pro ? '' : ' Te quedan ${premium.djMixesLeft} de $freeDjMixesPerDay mezclas hoy.'}'),
            value: fx.djMode,
            onChanged: fx.setDjMode,
          ),
          if (fx.djMode) ...[
            const SizedBox(height: 6),
            const Text('Duración de la mezcla'),
            const SizedBox(height: 6),
            SegmentedButton<int>(
              segments: const [
                ButtonSegment(value: 8, label: Text('Corta')),
                ButtonSegment(value: 16, label: Text('Normal')),
                ButtonSegment(value: 32, label: Text('Larga')),
              ],
              selected: {fx.djBeats},
              onSelectionChanged: (v) => fx.setDjBeats(v.first),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text('${fx.djBeats} tiempos de la canción que termina',
                  style: Theme.of(context).textTheme.bodySmall),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Igualar velocidad (BPM)'),
              subtitle: const Text('Ajusta un poquito la canción que entra (máx. 8 %) para que los dos ritmos coincidan.'),
              value: fx.djTempoMatch,
              onChanged: fx.setDjTempoMatch,
            ),
          ],
          const SizedBox(height: 4),
          if (!fx.djMode && !pro)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.lock_rounded),
              title: const Text('Crossfade (fundido entre canciones)'),
              onTap: () => showPremiumSheet(context, feature: 'El crossfade'),
            ),
          if (!fx.djMode && pro)
          Row(
            children: [
              const Expanded(child: Text('Crossfade (fundido entre canciones)')),
              Text(fx.crossfadeSeconds == 0 ? 'Apagado' : '${fx.crossfadeSeconds.round()} s',
                  style: TextStyle(color: s.primary, fontWeight: FontWeight.w700)),
            ],
          ),
          if (!fx.djMode && pro)
          Slider(
            value: fx.crossfadeSeconds,
            max: 12,
            divisions: 12,
            label: fx.crossfadeSeconds == 0 ? 'Apagado' : '${fx.crossfadeSeconds.round()} s',
            onChanged: fx.setCrossfade,
          ),
        ],
      ],
    );
  }
}

class _CurvePainter extends CustomPainter {
  _CurvePainter(this.gains, this.c1, this.c2);
  final List<double> gains;
  final Color c1, c2;

  @override
  void paint(Canvas canvas, Size size) {
    final n = gains.length;
    final colW = size.width / n;
    Offset pt(int i) => Offset(colW * (i + 0.5), size.height / 2 - gains[i] / 12 * (size.height / 2 - 7));

    // 0 dB reference line
    canvas.drawLine(Offset(0, size.height / 2), Offset(size.width, size.height / 2),
        Paint()..color = c1.withValues(alpha: 0.15)..strokeWidth = 1);

    final path = Path()..moveTo(0, pt(0).dy);
    path.lineTo(pt(0).dx, pt(0).dy);
    for (var i = 0; i < n - 1; i++) {
      final a = pt(i), b = pt(i + 1);
      final mx = (a.dx + b.dx) / 2;
      path.cubicTo(mx, a.dy, mx, b.dy, b.dx, b.dy);
    }
    path.lineTo(size.width, pt(n - 1).dy);

    final shader = ui.Gradient.linear(Offset.zero, Offset(size.width, 0), [c1, c2]);
    final fill = Path.from(path)
      ..lineTo(size.width, size.height / 2)
      ..lineTo(0, size.height / 2)
      ..close();
    canvas.drawPath(fill, Paint()..shader = ui.Gradient.linear(Offset.zero, Offset(size.width, 0), [c1.withValues(alpha: 0.18), c2.withValues(alpha: 0.18)]));
    canvas.drawPath(path, Paint()
      ..shader = shader
      ..style = PaintingStyle.stroke
      ..strokeWidth = 6
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8));
    canvas.drawPath(path, Paint()
      ..shader = shader
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2);
  }

  @override
  bool shouldRepaint(covariant _CurvePainter old) => true;
}

/// Opens the equalizer from the "now playing" screen.
Future<void> showEqualizerSheet(BuildContext context) => showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => const SafeArea(
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: EqualizerPanel(),
        ),
      ),
    );
