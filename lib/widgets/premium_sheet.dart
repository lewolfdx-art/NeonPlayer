import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../services/premium_service.dart';
import '../services/settings_service.dart';

/// A chip/tile label with a small padlock when the option is locked.
Widget lockedLabel(String text, bool locked) => Row(mainAxisSize: MainAxisSize.min, children: [
      Text(text),
      if (locked) ...[const SizedBox(width: 4), const Icon(Icons.lock_rounded, size: 13)],
    ]);

/// Runs [action] if the user has Premium; otherwise offers it.
void requirePremium(BuildContext context, VoidCallback action, {String? feature}) {
  if (context.read<PremiumService>().isPremium) {
    action();
  } else {
    showPremiumSheet(context, feature: feature);
  }
}

Future<void> showPremiumSheet(BuildContext context, {String? feature}) => showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _PremiumSheet(feature: feature),
    );

class _PremiumSheet extends StatefulWidget {
  const _PremiumSheet({this.feature});
  final String? feature;

  @override
  State<_PremiumSheet> createState() => _PremiumSheetState();
}

class _PremiumSheetState extends State<_PremiumSheet> {
  final _code = TextEditingController();
  String? _error;
  bool _busy = false;

  static const _perks = [
    (Icons.album_rounded, 'Mezclador DJ y Modo DJ sin límite'),
    (Icons.palette_rounded, 'Los 14 temas y paleta de 12 colores'),
    (Icons.movie_filter_rounded, 'Fondos ilimitados, GIF y video animado'),
    (Icons.auto_awesome_rounded, 'Portadas Órbita y Eclipse'),
    (Icons.swap_horiz_rounded, 'Crossfade entre canciones'),
  ];

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _activate() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final result = await context.read<PremiumService>().activateCode(_code.text);
    if (!mounted) return;
    setState(() => _busy = false);
    if (result == CodeResult.ok) {
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('¡Premium activado! Disfrútalo ⭐')));
      return;
    }
    setState(() => _error = switch (result) {
          CodeResult.used => 'Este código ya fue usado en otro dispositivo.',
          CodeResult.network => 'Necesitas internet para activar el código. Revisa tu conexión.',
          CodeResult.notConfigured => 'La activación con código aún no está disponible.',
          _ => 'Ese código no es válido. Revisa que esté bien escrito.',
        });
  }

  @override
  Widget build(BuildContext context) {
    final p = context.watch<PremiumService>();
    final s = context.watch<SettingsService>();
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('NeonPlayer Premium', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: s.primary)),
            if (widget.feature != null) ...[
              const SizedBox(height: 2),
              Text('${widget.feature} es parte de Premium.'),
            ],
            const SizedBox(height: 12),
            for (final (icon, text) in _perks)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(children: [
                  Icon(icon, size: 20, color: s.primary),
                  const SizedBox(width: 10),
                  Expanded(child: Text(text)),
                ]),
              ),
            const SizedBox(height: 14),
            if (!p.trialUsed) ...[
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: () async {
                    final messenger = ScaffoldMessenger.of(context);
                    await p.startTrial();
                    if (!context.mounted) return;
                    Navigator.pop(context);
                    messenger.showSnackBar(const SnackBar(content: Text('¡Prueba Premium activada por 2 días! ⭐')));
                  },
                  icon: const Icon(Icons.card_giftcard_rounded),
                  label: const Text('Probar gratis 2 días'),
                ),
              ),
              const Padding(
                padding: EdgeInsets.only(top: 4),
                child: Text('Sin pagar nada. Al terminar vuelves a la versión gratis.', style: TextStyle(fontSize: 12)),
              ),
              const Divider(height: 24),
            ],
            if (p.storeAvailable && p.product != null) ...[
              SizedBox(
                width: double.infinity,
                child: FilledButton(onPressed: p.buy, child: Text('Comprar por ${p.storePrice} · pago único')),
              ),
              TextButton(onPressed: p.restore, child: const Text('Ya lo compré: restaurar')),
              const Divider(height: 24),
            ],
            const Text('¿Tienes un código?', style: TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            TextField(
              controller: _code,
              textCapitalization: TextCapitalization.characters,
              autocorrect: false,
              decoration: InputDecoration(hintText: 'NEON-XXXX-XXXX-XXXX-XXXX', errorText: _error, isDense: true),
              onSubmitted: (_) => _activate(),
            ),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: FilledButton.tonal(onPressed: _busy ? null : _activate, child: const Text('Activar código')),
            ),
          ],
        ),
      ),
    );
  }
}
