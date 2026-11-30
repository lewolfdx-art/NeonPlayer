import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../services/library_service.dart';
import '../services/premium_service.dart';
import '../services/settings_service.dart';
import '../widgets/common.dart';
import '../widgets/equalizer_panel.dart';
import '../widgets/palette_picker.dart';
import '../widgets/premium_sheet.dart';
import 'folders.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<SettingsService>();
    final lib = context.watch<LibraryService>();
    final pro = context.watch<PremiumService>().isPremium;

    Widget card(String title, List<Widget> children) => Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
          child: Glass(
            blur: false,
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: s.primary)),
              const SizedBox(height: 8),
              ...children,
            ]),
          ),
        );

    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        const SectionTitle('Ajustes'),
        card('NeonPlayer Premium', [
          if (pro)
            const ListTile(contentPadding: EdgeInsets.zero, leading: Icon(Icons.verified_rounded), title: Text('Premium activado. ¡Gracias!'))
          else ...[
            const Text('Mezclador DJ, 14 temas, fondos de video y más.'),
            const SizedBox(height: 8),
            FilledButton.icon(
              onPressed: () => showPremiumSheet(context),
              icon: const Icon(Icons.star_rounded),
              label: const Text('Ver Premium o activar código'),
            ),
          ],
        ]),
        card('Sonido', const [EqualizerPanel()]),
        card('Tema', [
          _slider('Opacidad del Álbum', s.coverOpacity, 0.25, 1, s.setCoverOpacity),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Colores según la portada'),
            subtitle: const Text('Los neones cambian con cada canción, tomando los colores de su carátula.'),
            value: s.coverColors,
            onChanged: s.setCoverColors,
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (final t in themePresets)
                InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () => pro || SettingsService.freeThemes.contains(t.id)
                      ? s.setPreset(t.id)
                      : showPremiumSheet(context, feature: 'El tema ${t.name}'),
                  child: Container(
                    width: 120,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: t.base,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: s.presetId == t.id ? t.primary : Colors.white12, width: 2),
                      boxShadow: s.presetId == t.id ? [BoxShadow(color: t.primary.withValues(alpha: 0.5), blurRadius: 14)] : null,
                    ),
                    child: Column(children: [
                      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                        CircleAvatar(radius: 9, backgroundColor: t.primary),
                        const SizedBox(width: 6),
                        CircleAvatar(radius: 9, backgroundColor: t.secondary),
                      ]),
                      const SizedBox(height: 6),
                      if (!pro && !SettingsService.freeThemes.contains(t.id))
                        Icon(Icons.lock_rounded, size: 13, color: t.brightness == Brightness.dark ? Colors.white70 : Colors.black54),
                      Text(t.name,
                          style: TextStyle(
                              color: t.brightness == Brightness.dark ? Colors.white : Colors.black87, fontWeight: FontWeight.w600)),
                    ]),
                  ),
                ),
            ],
          ),
        ]),
        card('Fondo', [
          Row(children: [
            const Text('Mis fondos', style: TextStyle(fontWeight: FontWeight.w700)),
            const Spacer(),
            Text('${s.myBackgrounds.length}', style: Theme.of(context).textTheme.bodySmall),
          ]),
          const SizedBox(height: 2),
          Text('Tus fotos, GIF y videos. Se guardan solo en este dispositivo. Mantén presionado para borrar.',
              style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 8),
          SizedBox(
            height: 178,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: s.myBackgrounds.length + 1,
              separatorBuilder: (_, _) => const SizedBox(width: 10),
              itemBuilder: (context, i) {
                if (i == 0) {
                  return GestureDetector(
                    onTap: () => _addMine(context, s),
                    child: SizedBox(
                      width: 86,
                      child: Column(children: [
                        Container(
                          width: 82,
                          height: 142,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: s.primary.withValues(alpha: 0.6), width: 2),
                            color: s.primary.withValues(alpha: 0.08),
                          ),
                          child: Icon(Icons.add_photo_alternate_outlined, color: s.primary, size: 32),
                        ),
                        const SizedBox(height: 4),
                        const Text('Añadir', style: TextStyle(fontSize: 11)),
                      ]),
                    ),
                  );
                }
                final path = s.myBackgrounds[i - 1];
                final on = s.backgroundPath == path && s.backgroundKind != BackgroundKind.none;
                return GestureDetector(
                  onTap: () => s.useMyBackground(path),
                  onLongPress: s.isImported(path) ? () => _confirmRemove(context, s, path) : null,
                  child: SizedBox(
                    width: 86,
                    child: Column(children: [
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 200),
                        padding: const EdgeInsets.all(2),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: on ? s.primary : Colors.white12, width: 2),
                          boxShadow: on ? [BoxShadow(color: s.primary.withValues(alpha: 0.5), blurRadius: 12)] : null,
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(9),
                          child: Image.file(File(path), width: 78, height: 138, fit: BoxFit.cover, cacheWidth: 160,
                              errorBuilder: (_, _, _) => const SizedBox(width: 78, height: 138)),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(path.toLowerCase().endsWith('.gif') ? 'Animado' : 'Imagen', style: const TextStyle(fontSize: 11)),
                    ]),
                  ),
                );
              },
            ),
          ),
          if (SettingsService.sharedFolder != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                'Truco: lo que pongas en la carpeta "${Platform.isAndroid ? 'NeonPlayer/Fondos' : r'Imágenes\NeonPlayer Fondos'}" aparece aquí solo.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          const SizedBox(height: 10),
          Wrap(spacing: 10, runSpacing: 10, children: [
            FilledButton.tonalIcon(
              icon: const Icon(Icons.movie_outlined),
              label: const Text('Video → animación'),
              onPressed: () => requirePremium(context, () => _pickVideo(context, s), feature: 'El fondo de video'),
            ),
            if (s.backgroundKind != BackgroundKind.none)
              OutlinedButton.icon(
                icon: const Icon(Icons.close),
                label: const Text('Quitar fondo'),
                onPressed: s.clearBackground,
              ),
          ]),
          const SizedBox(height: 8),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Colores automáticos desde el fondo'),
            subtitle: const Text('Los botones y animaciones toman los colores de tu imagen. Desactívalo para usar los del tema.'),
            value: s.dynamicColors,
            onChanged: s.setDynamicColors,
          ),
          const PalettePicker(),
          _slider('Oscurecer fondo', s.backgroundDim, 0, 0.9, s.setDim),
          _slider('Desenfoque', s.backgroundBlur, 0, 20, s.setBlur),
        ]),
        card('Animación del sonido', [
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Mostrar animación'),
            value: s.visualizerOn,
            onChanged: s.setVisualizer,
          ),
          Wrap(spacing: 8, children: [
            for (final st in VisualizerStyle.values)
              ChoiceChip(
                label: lockedLabel(st.label, !pro && !SettingsService.freeVisualizers.contains(st)),
                selected: s.visualizerStyle == st,
                onSelected: (_) => pro || SettingsService.freeVisualizers.contains(st)
                    ? s.setVisualizerStyle(st)
                    : showPremiumSheet(context, feature: 'Esa animación'),
              ),
          ]),
          _slider('Sensibilidad', s.sensitivity, 0.3, 2.5, s.setSensitivity),
        ]),
        card('Acerca de', [
          const Text('NeonPlayer 1.0.0'),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: () => showLicensePage(context: context, applicationName: 'NeonPlayer', applicationVersion: '1.0.0'),
            icon: const Icon(Icons.description_outlined),
            label: const Text('Licencias de código abierto'),
          ),
        ]),
        card('Carpetas de música', [
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(Platform.isAndroid ? 'Detectar toda la música del teléfono' : 'Detectar la carpeta Música del PC'),
            subtitle: const Text('Encuentra tus canciones solas, sin elegir carpetas. Ignora tonos, alarmas y notas de voz.'),
            value: lib.autoScan,
            onChanged: (v) async {
              if (v && !await ensureMusicPermission(context: context)) return;
              await lib.setAutoScan(v);
            },
          ),
          if (lib.folders.isNotEmpty) const Padding(padding: EdgeInsets.only(top: 4), child: Text('Carpetas extra:')),
          for (final f in lib.folders)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.folder_outlined),
              title: Text(f),
              trailing: IconButton(icon: const Icon(Icons.remove_circle_outline), onPressed: () => lib.removeFolder(f)),
            ),
          Wrap(spacing: 10, runSpacing: 10, children: [
            FilledButton.icon(
              onPressed: () => pickMusicFolder(context),
              icon: const Icon(Icons.create_new_folder_outlined),
              label: const Text('Añadir carpeta'),
            ),
            OutlinedButton.icon(
              onPressed: lib.scanning ? null : lib.rescan,
              icon: const Icon(Icons.refresh),
              label: Text(lib.scanning ? 'Escaneando ${lib.scanDone}/${lib.scanTotal}' : 'Volver a escanear'),
            ),
          ]),
        ]),
      ],
    );
  }

  Widget _slider(String label, double v, double min, double max, ValueChanged<double> onChanged) => Row(children: [
        SizedBox(width: 140, child: Text(label)),
        Expanded(child: Slider(value: v.clamp(min, max), min: min, max: max, onChanged: onChanged)),
      ]);

  Future<void> _addMine(BuildContext context, SettingsService s) async {
    final pro = context.read<PremiumService>().isPremium;
    if (!pro && s.myBackgrounds.isNotEmpty) {
      showPremiumSheet(context, feature: 'Tener más de un fondo');
      return;
    }
    final files = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: pro
          ? ['jpg', 'jpeg', 'png', 'gif', 'webp', 'bmp', 'mp4', 'mov', 'webm', 'mkv', '3gp']
          : ['jpg', 'jpeg', 'png', 'bmp'], // free version: one still image
    );
    var paths = files.map((f) => f.path).whereType<String>().toList();
    if (!pro) paths = paths.take(1).toList();
    if (paths.isEmpty || !context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final hasVideo = paths.any((x) => RegExp(r'\.(mp4|mov|webm|mkv|3gp)$', caseSensitive: false).hasMatch(x));
    if (hasVideo) {
      messenger.showSnackBar(const SnackBar(content: Text('Convirtiendo videos en animaciones…'), duration: Duration(seconds: 30)));
    }
    final n = await s.addMyBackgrounds(paths);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(n == 1 ? '1 fondo añadido a Mis fondos' : '$n fondos añadidos a Mis fondos')));
  }

  Future<void> _confirmRemove(BuildContext context, SettingsService s, String path) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('¿Borrar este fondo?'),
        content: const Text('Se quita de Mis fondos. El archivo original de tu galería no se toca.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Borrar')),
        ],
      ),
    );
    if (ok == true) await s.removeMyBackground(path);
  }

  Future<void> _pickVideo(BuildContext context, SettingsService s) async {
    final files = await FilePicker.pickFiles(type: FileType.video);
    final path = files.isEmpty ? null : files.first.path;
    if (path == null || !context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.showSnackBar(const SnackBar(content: Text('Convirtiendo video en animación ligera…'), duration: Duration(seconds: 30)));
    final err = await s.setBackgroundVideo(path);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(err ?? '¡Fondo animado listo!')));
  }
}
