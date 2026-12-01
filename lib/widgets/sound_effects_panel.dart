import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../services/audio_fx_service.dart';
import '../services/premium_service.dart';
import 'premium_sheet.dart';

/// Moods (Slowed + Reverb, Nightcore, 8D) plus fine speed, pitch and reverb.
class SoundEffectsPanel extends StatelessWidget {
  const SoundEffectsPanel({super.key});

  @override
  Widget build(BuildContext context) {
    final fx = context.watch<AudioFxService>();
    final pro = context.watch<PremiumService>().isPremium;
    final changed = fx.mood != SoundMood.normal || fx.speed != 1 || fx.semitones != 0 || fx.reverb > 0.01;

    Widget slider(String label, String value, double v, double min, double max, int? divisions, ValueChanged<double> on) => Row(
          children: [
            SizedBox(width: 92, child: Text(label)),
            Expanded(
              child: Slider(value: v.clamp(min, max), min: min, max: max, divisions: divisions, onChanged: on, onChangeEnd: (_) => fx.commit()),
            ),
            SizedBox(width: 52, child: Text(value, textAlign: TextAlign.end)),
          ],
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(children: [
          const Expanded(child: Text('Efectos', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16))),
          if (changed) TextButton.icon(onPressed: fx.resetSound, icon: const Icon(Icons.restart_alt_rounded, size: 18), label: const Text('Original')),
        ]),
        const SizedBox(height: 4),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final m in SoundMood.values)
            ChoiceChip(
              label: lockedLabel(m.label, m.premium && !pro),
              selected: fx.mood == m,
              onSelected: (_) => m.premium && !pro ? showPremiumSheet(context, feature: m.label) : fx.setMood(m),
            ),
        ]),
        const SizedBox(height: 6),
        slider('Velocidad', '${fx.speed.toStringAsFixed(2)}×', fx.speed, 0.5, 1.5, 100, fx.setSpeed),
        slider('Tono', '${fx.semitones > 0 ? '+' : ''}${fx.semitones.round()}', fx.semitones, -12, 12, 24, fx.setSemitones),
        slider('Reverb', '${(fx.reverb * 100).round()} %', fx.reverb, 0, 1, 20, fx.setReverb),
        Text(
          fx.mood == SoundMood.eightD
              ? 'Ponte audífonos: el sonido gira alrededor de tu cabeza.'
              : 'Velocidad cambia también lo grave/agudo, como un disco. Tono lo cambia sin acelerar.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const Divider(height: 28),
      ],
    );
  }
}
