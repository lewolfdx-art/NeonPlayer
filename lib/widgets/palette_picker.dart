import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../services/premium_service.dart';
import '../services/settings_service.dart';
import 'premium_sheet.dart';

/// The 12 real colors of the background picture. Choose what they're used for,
/// then tap a color.
class PalettePicker extends StatefulWidget {
  const PalettePicker({super.key});

  @override
  State<PalettePicker> createState() => _PalettePickerState();
}

class _PalettePickerState extends State<PalettePicker> {
  bool _forButtons = true;

  @override
  Widget build(BuildContext context) {
    final s = context.watch<SettingsService>();
    final palette = s.imagePalette;
    if (palette.isEmpty || !s.dynamicColors) return const SizedBox.shrink();
    if (!context.watch<PremiumService>().isPremium) {
      return ListTile(
        contentPadding: EdgeInsets.zero,
        leading: const Icon(Icons.lock_rounded),
        title: const Text('Elegir entre 12 colores de tu imagen'),
        onTap: () => showPremiumSheet(context, feature: 'La paleta de 12 colores'),
      );
    }
    final current = _forButtons ? s.pickedPrimary : s.pickedSecondary;
    final auto = s.pickedPrimary == null && s.pickedSecondary == null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(children: [
          const Expanded(child: Text('Colores de tu imagen', style: TextStyle(fontWeight: FontWeight.w700))),
          if (!auto) TextButton(onPressed: s.resetPaletteColors, child: const Text('Automático')),
        ]),
        const SizedBox(height: 4),
        SegmentedButton<bool>(
          segments: const [
            ButtonSegment(value: true, label: Text('Botones')),
            ButtonSegment(value: false, label: Text('Animaciones')),
          ],
          selected: {_forButtons},
          onSelectionChanged: (v) => setState(() => _forButtons = v.first),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            for (final c in palette)
              GestureDetector(
                onTap: () => s.pickPaletteColor(c, forButtons: _forButtons),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: c,
                    shape: BoxShape.circle,
                    border: Border.all(color: c == current ? Colors.white : Colors.white24, width: c == current ? 3 : 1),
                    boxShadow: c == current ? [BoxShadow(color: c.withValues(alpha: 0.8), blurRadius: 12)] : null,
                  ),
                  child: c == current
                      ? Icon(Icons.check_rounded, size: 20, color: c.computeLuminance() > 0.5 ? Colors.black : Colors.white)
                      : null,
                ),
              ),
          ],
        ),
        const SizedBox(height: 12),
      ],
    );
  }
}
