import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../services/player_service.dart';
import '../services/settings_service.dart';
import 'common.dart';

/// Moon button: shows the time left when a sleep timer is running.
class SleepTimerButton extends StatelessWidget {
  const SleepTimerButton({super.key});

  @override
  Widget build(BuildContext context) {
    final p = context.watch<PlayerService>();
    final s = context.watch<SettingsService>();
    final remaining = p.sleepRemaining;
    final label = remaining != null ? fmt(remaining) : (p.sleepAfterTrack ? 'Fin canción' : null);

    final icon = Icon(p.sleepActive ? Icons.bedtime_rounded : Icons.bedtime_outlined, color: p.sleepActive ? s.primary : null);
    if (label == null) {
      return IconButton(tooltip: 'Temporizador para dormir', icon: icon, onPressed: () => showSleepSheet(context));
    }
    return TextButton.icon(
      onPressed: () => showSleepSheet(context),
      icon: icon,
      label: Text(label, style: TextStyle(color: s.primary, fontFeatures: const [FontFeature.tabularFigures()])),
    );
  }
}

Future<void> showSleepSheet(BuildContext context) {
  final p = context.read<PlayerService>();
  return showModalBottomSheet(
    context: context,
    showDragHandle: true,
    builder: (ctx) {
      void pick(VoidCallback f) {
        f();
        Navigator.pop(ctx);
      }

      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Temporizador para dormir', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
              const SizedBox(height: 4),
              const Text('La música baja suavemente los últimos 20 segundos y se pausa.'),
              const SizedBox(height: 16),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  for (final m in [5, 15, 30, 45, 60, 90])
                    ActionChip(label: Text('$m min'), onPressed: () => pick(() => p.setSleepTimer(Duration(minutes: m)))),
                  ActionChip(
                    avatar: const Icon(Icons.music_off_outlined, size: 18),
                    label: const Text('Al terminar esta canción'),
                    onPressed: () => pick(p.setSleepAfterTrack),
                  ),
                ],
              ),
              if (p.sleepActive) ...[
                const SizedBox(height: 16),
                OutlinedButton.icon(
                  onPressed: () => pick(p.cancelSleep),
                  icon: const Icon(Icons.close),
                  label: const Text('Cancelar temporizador'),
                ),
              ],
            ],
          ),
        ),
      );
    },
  );
}
