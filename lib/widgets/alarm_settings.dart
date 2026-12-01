import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../services/alarm_service.dart';
import '../services/library_service.dart';

/// Settings for the musical alarm clock.
class AlarmSettings extends StatelessWidget {
  const AlarmSettings({super.key});

  Future<void> _apply(BuildContext context, Future<String> Function(AlarmService a) change) async {
    final messenger = ScaffoldMessenger.of(context);
    final a = context.read<AlarmService>();
    final r = await change(a);
    if (r == 'needs_permission') {
      messenger.showSnackBar(const SnackBar(
        content: Text('Activa "Alarmas y recordatorios" para NeonPlayer y vuelve a encender el despertador.'),
        duration: Duration(seconds: 6),
      ));
    } else if (a.enabled) {
      final d = a.nextRing.difference(DateTime.now());
      messenger.showSnackBar(SnackBar(content: Text('Sonará en ${d.inHours} h ${d.inMinutes % 60} min.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final a = context.watch<AlarmService>();
    final lib = context.watch<LibraryService>();
    final sources = <String, String>{
      'favorites': 'Mis favoritos',
      'all': 'Toda mi música (aleatorio)',
      for (final name in lib.playlists.keys) 'pl:$name': 'Lista "$name"',
    };
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(a.time.format(context), style: const TextStyle(fontSize: 34, fontWeight: FontWeight.w300)),
        subtitle: Text(a.enabled ? (a.daily ? 'Todos los días' : 'Una sola vez') : 'Apagado'),
        value: a.enabled,
        onChanged: (v) => _apply(context, (s) => s.update(on: v)),
      ),
      Wrap(spacing: 8, runSpacing: 8, children: [
        OutlinedButton.icon(
          icon: const Icon(Icons.schedule_rounded),
          label: const Text('Cambiar hora'),
          onPressed: () async {
            final t = await showTimePicker(context: context, initialTime: a.time);
            if (t != null && context.mounted) await _apply(context, (s) => s.update(at: t, on: true));
          },
        ),
        ChoiceChip(
          label: const Text('Todos los días'),
          selected: a.daily,
          onSelected: (v) => _apply(context, (s) => s.update(everyDay: v)),
        ),
      ]),
      const SizedBox(height: 8),
      DropdownButtonFormField<String>(
        initialValue: sources.containsKey(a.source) ? a.source : 'favorites',
        decoration: const InputDecoration(labelText: 'Despertar con', isDense: true),
        items: [for (final e in sources.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
        onChanged: (v) => _apply(context, (s) => s.update(from: v)),
      ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Subir el volumen poco a poco'),
        subtitle: const Text('Empieza bajito y llega a tu volumen en un minuto.'),
        value: a.gradual,
        onChanged: (v) => _apply(context, (s) => s.update(slowly: v)),
      ),
    ]);
  }
}
