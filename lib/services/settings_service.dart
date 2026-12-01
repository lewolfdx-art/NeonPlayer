import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:ffmpeg_kit_flutter_new_min/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new_min/return_code.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import 'json_store.dart';
import 'palette.dart';

class ThemePreset {
  final String id;
  final String name;
  final Brightness brightness;
  final Color base; // window background
  final Color primary; // main neon
  final Color secondary; // accent neon
  const ThemePreset(this.id, this.name, this.brightness, this.base, this.primary, this.secondary);
}

const themePresets = <ThemePreset>[
  ThemePreset('neon', 'Neón Cian', Brightness.dark, Color(0xFF07070F), Color(0xFF00E5FF), Color(0xFFFF2BD6)),
  ThemePreset('synth', 'Synthwave', Brightness.dark, Color(0xFF120526), Color(0xFFFF6EC7), Color(0xFFFFB347)),
  ThemePreset('matrix', 'Matrix', Brightness.dark, Color(0xFF020A04), Color(0xFF39FF14), Color(0xFF00FFA3)),
  ThemePreset('ember', 'Brasa', Brightness.dark, Color(0xFF0E0604), Color(0xFFFF5A1F), Color(0xFFFFD23F)),
  ThemePreset('ice', 'Hielo', Brightness.dark, Color(0xFF050B14), Color(0xFF7DF9FF), Color(0xFFB388FF)),
  ThemePreset('inca', 'Oro Inca', Brightness.dark, Color(0xFF0D0903), Color(0xFFFFC42E), Color(0xFFE5532D)),
  ThemePreset('bubble', 'Rosa Chicle', Brightness.dark, Color(0xFF14040F), Color(0xFFFF5FA8), Color(0xFF7CE8FF)),
  ThemePreset('ocean', 'Océano', Brightness.dark, Color(0xFF03101A), Color(0xFF1FB6FF), Color(0xFF2CF5C4)),
  ThemePreset('lava', 'Lava', Brightness.dark, Color(0xFF100303), Color(0xFFFF2E2E), Color(0xFFFF9A1F)),
  ThemePreset('mint', 'Menta', Brightness.dark, Color(0xFF03110D), Color(0xFF4DFFC3), Color(0xFFC6FF4D)),
  ThemePreset('grape', 'Uva', Brightness.dark, Color(0xFF0D0518), Color(0xFFA855F7), Color(0xFFF472B6)),
  ThemePreset('cherry', 'Cereza', Brightness.dark, Color(0xFF12030A), Color(0xFFE11D62), Color(0xFFFFD1DC)),
  ThemePreset('light', 'Claro', Brightness.light, Color(0xFFF4F5FA), Color(0xFF5B3BFF), Color(0xFFE6007A)),
  ThemePreset('paper', 'Papel', Brightness.light, Color(0xFFFBF7EF), Color(0xFF0F7B6C), Color(0xFFD9480F)),
];

/// The colors of the "Jardín" style. They never change: not with the theme,
/// the background picture or the song's cover.
const gardenPreset = ThemePreset('garden', 'Jardín', Brightness.dark, Color(0xFF070C08), Color(0xFFE8C46A), Color(0xFFF28AB2));

enum VisualizerStyle { wave, bars, dots, pulse, spikes }

extension VisualizerStyleName on VisualizerStyle {
  String get label => switch (this) {
        VisualizerStyle.wave => 'Onda',
        VisualizerStyle.bars => 'Galaxia',
        VisualizerStyle.dots => 'Puntos',
        VisualizerStyle.pulse => 'Latido musical',
        VisualizerStyle.spikes => 'Anillo',
      };
}

enum BackgroundKind { none, image, animated }

/// How the cover is shown on the "now playing" screen.
enum CoverStyle { carousel, glass, tunnel, orbit, eclipse }

extension CoverStyleName on CoverStyle {
  String get label => switch (this) {
        CoverStyle.carousel => 'Álbum',
        CoverStyle.glass => 'Cristal',
        CoverStyle.tunnel => 'Túnel',
        CoverStyle.orbit => 'Órbita',
        CoverStyle.eclipse => 'Eclipse',
      };
}

/// Look of the app: the original frosted glass, clear holographic glass with
/// glowing edges, or "Jardín": glass with gold frames and flowering vines in a
/// night forest.
enum UiStyle { classic, crystal, garden }

class SettingsService extends ChangeNotifier {
  SettingsService(this.store);
  final JsonStore store;

  // ---------------- free vs Premium ----------------
  static const freeThemes = {'neon', 'synth', 'matrix', 'light'};
  /// Every sound animation is free.
  static final freeVisualizers = VisualizerStyle.values.toSet();
  static const freeCoverStyles = {CoverStyle.carousel, CoverStyle.glass, CoverStyle.tunnel};

  /// Set from main before [load], and whenever Premium is activated.
  bool premium = true;

  /// Premium changed: unlock (or re-limit) "Mis fondos" and the options.
  Future<void> onPremiumChanged(bool value) async {
    premium = value;
    if (!value) _applyFreeLimits();
    await loadMyBackgrounds();
    notifyListeners();
  }

  /// Without Premium, anything previously chosen falls back to a free option.
  void _applyFreeLimits() {
    if (!freeThemes.contains(presetId)) presetId = 'neon';
    if (!freeVisualizers.contains(visualizerStyle)) visualizerStyle = VisualizerStyle.pulse;
    if (!freeCoverStyles.contains(coverStyle)) coverStyle = CoverStyle.glass;
    pickedPrimary = pickedSecondary = null;
    if (backgroundKind == BackgroundKind.animated) {
      backgroundKind = BackgroundKind.none;
      backgroundPath = null;
      imagePalette = const [];
    }
  }

  String presetId = 'neon';
  bool dynamicColors = true;
  bool visualizerOn = true;
  VisualizerStyle visualizerStyle = VisualizerStyle.pulse;
  double sensitivity = 1.0;
  BackgroundKind backgroundKind = BackgroundKind.none;
  String? backgroundPath;
  double backgroundDim = 0.55;
  double backgroundBlur = 6;
  CoverStyle coverStyle = CoverStyle.glass;

  void setCoverStyle(CoverStyle s) {
    coverStyle = s;
    notifyListeners();
    _save();
  }

  UiStyle uiStyle = UiStyle.crystal;

  void setUiStyle(UiStyle s) {
    uiStyle = s;
    _retarget(); // Jardín brings its own fixed colors
    _save();
  }

  /// Neon colors follow the cover of the song that is playing.
  bool coverColors = true;

  /// How see-through the cover is in the "Álbum" style (1 = solid).
  double coverOpacity = 0.75;

  void setCoverOpacity(double v) {
    coverOpacity = v.clamp(0.25, 1.0);
    notifyListeners();
    _save();
  }

  /// The 12 real colors of the background image (when [dynamicColors] is on).
  List<Color> imagePalette = const [];
  List<Color> _coverPalette = const [];
  String? _coverPath;

  /// Swatches the user tapped; null = choose automatically.
  Color? pickedPrimary, pickedSecondary;

  ThemePreset get preset => uiStyle == UiStyle.garden
      ? gardenPreset
      : themePresets.firstWhere((t) => t.id == presetId, orElse: () => themePresets.first);

  bool get _hasBackground => backgroundKind != BackgroundKind.none;
  bool get _useImage => dynamicColors && imagePalette.isNotEmpty && _hasBackground;
  bool get _useCover => coverColors && _coverPalette.isNotEmpty;

  (Color, Color) get _target {
    if (uiStyle == UiStyle.garden) return (gardenPreset.primary, gardenPreset.secondary);
    // What the user chose by hand always wins.
    if (_useImage && (pickedPrimary != null || pickedSecondary != null)) {
      final auto = bestPair(imagePalette)!;
      return (_legible(pickedPrimary ?? auto.$1), _legible(pickedSecondary ?? auto.$2));
    }
    final pair = _useCover ? bestPair(_coverPalette) : (_useImage ? bestPair(imagePalette) : null);
    if (pair != null) return (_legible(pair.$1), _legible(pair.$2));
    return (preset.primary, preset.secondary);
  }

  // Colors actually on screen; they glide towards [_target] when it changes.
  Color? _p, _s, _fromP, _fromS;
  Timer? _anim;

  Color get primary => _p ?? _target.$1;
  Color get secondary => _s ?? _target.$2;

  /// Keeps the image's real hue and only fixes the brightness, so buttons stay
  /// readable on the theme's background.
  Color _legible(Color c) {
    final h = HSLColor.fromColor(c);
    final dark = preset.brightness == Brightness.dark;
    return h.withLightness(dark ? h.lightness.clamp(0.55, 0.8) : h.lightness.clamp(0.25, 0.45)).toColor();
  }

  /// Tapping a swatch: for the buttons or for the animations.
  void pickPaletteColor(Color c, {required bool forButtons}) {
    if (forButtons) {
      pickedPrimary = c;
    } else {
      pickedSecondary = c;
    }
    _retarget();
    _save();
  }

  void resetPaletteColors() {
    pickedPrimary = pickedSecondary = null;
    _retarget();
    _save();
  }

  void _retarget({bool animate = true}) {
    final (tp, ts) = _target;
    _anim?.cancel();
    if (!animate || _p == null || _s == null) {
      _p = tp;
      _s = ts;
      notifyListeners();
      return;
    }
    _fromP = _p;
    _fromS = _s;
    const steps = 24; // ~600 ms
    var i = 0;
    _anim = Timer.periodic(const Duration(milliseconds: 25), (t) {
      i++;
      final k = Curves.easeInOut.transform(i / steps);
      _p = Color.lerp(_fromP, tp, k);
      _s = Color.lerp(_fromS, ts, k);
      if (i >= steps) t.cancel();
      notifyListeners();
    });
  }

  /// Called by the player whenever the song changes.
  Future<void> setCoverSource(String? coverPath) async {
    if (coverPath == _coverPath) return;
    _coverPath = coverPath;
    if (coverPath == null) {
      _coverPalette = const [];
    } else {
      final found = await extractPalette(coverPath);
      if (_coverPath != coverPath) return; // a newer song arrived meanwhile
      _coverPalette = found;
    }
    if (coverColors) _retarget();
  }

  void setCoverColors(bool v) {
    coverColors = v;
    _retarget();
    _save();
  }

  ThemeData get theme {
    final b = preset.brightness;
    final scheme = ColorScheme.fromSeed(seedColor: primary, brightness: b).copyWith(
      primary: primary,
      secondary: secondary,
      surface: preset.base,
    );
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: preset.base,
      // Jardín reads like a storybook.
      fontFamily: uiStyle == UiStyle.garden ? 'serif' : 'Segoe UI',
      sliderTheme: SliderThemeData(
        trackHeight: 3,
        activeTrackColor: primary,
        thumbColor: primary,
        inactiveTrackColor: primary.withValues(alpha: 0.2),
        overlayColor: primary.withValues(alpha: 0.15),
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
      ),
    );
  }

  Future<void> load() async {
    final j = await store.read('settings');
    if (j is Map) {
      presetId = j['preset'] as String? ?? presetId;
      dynamicColors = j['dynamic'] as bool? ?? dynamicColors;
      coverColors = j['cover'] as bool? ?? coverColors;
      visualizerOn = j['viz'] as bool? ?? visualizerOn;
      visualizerStyle = VisualizerStyle.values.asNameMap()[j['vizStyle']] ?? visualizerStyle;
      sensitivity = (j['sens'] as num?)?.toDouble() ?? sensitivity;
      backgroundKind = BackgroundKind.values.asNameMap()[j['bgKind']] ?? backgroundKind;
      backgroundPath = j['bgPath'] as String?;
      backgroundDim = (j['bgDim'] as num?)?.toDouble() ?? backgroundDim;
      backgroundBlur = (j['bgBlur'] as num?)?.toDouble() ?? backgroundBlur;
      backgroundAsset = j['bgAsset'] as String?;
      coverStyle = CoverStyle.values.asNameMap()[j['coverStyle']] ?? coverStyle;
      uiStyle = UiStyle.values.asNameMap()[j['uiStyle']] ?? uiStyle;
      coverOpacity = (j['coverOpacity'] as num?)?.toDouble() ?? coverOpacity;
      final pp = j['pickP'] as int?, ps = j['pickS'] as int?;
      pickedPrimary = pp == null ? null : Color(pp);
      pickedSecondary = ps == null ? null : Color(ps);
      if (backgroundPath != null && !File(backgroundPath!).existsSync()) {
        backgroundPath = null;
        backgroundKind = BackgroundKind.none;
      }
    }
    if (!premium) _applyFreeLimits();
    await _extractColors();
    await loadMyBackgrounds();
    notifyListeners();
  }

  Future<void> _save() => store.write('settings', {
        'preset': presetId,
        'dynamic': dynamicColors,
        'cover': coverColors,
        'viz': visualizerOn,
        'vizStyle': visualizerStyle.name,
        'sens': sensitivity,
        'bgKind': backgroundKind.name,
        'bgPath': backgroundPath,
        'bgDim': backgroundDim,
        'bgBlur': backgroundBlur,
        'bgAsset': backgroundAsset,
        'coverStyle': coverStyle.name,
        'uiStyle': uiStyle.name,
        'coverOpacity': coverOpacity,
        'pickP': pickedPrimary?.toARGB32(),
        'pickS': pickedSecondary?.toARGB32(),
      });

  void _changed() {
    notifyListeners();
    _save();
  }

  void setPreset(String id) {
    presetId = id;
    _retarget();
    _changed();
  }

  void setDynamicColors(bool v) {
    dynamicColors = v;
    _retarget();
    _changed();
  }

  void setVisualizer(bool v) {
    visualizerOn = v;
    _changed();
  }

  void setVisualizerStyle(VisualizerStyle s) {
    visualizerStyle = s;
    _changed();
  }

  void setSensitivity(double v) {
    sensitivity = v;
    _changed();
  }

  void setDim(double v) {
    backgroundDim = v;
    _changed();
  }

  void setBlur(double v) {
    backgroundBlur = v;
    _changed();
  }

  void clearBackground() {
    backgroundKind = BackgroundKind.none;
    backgroundPath = null;
    backgroundAsset = null;
    imagePalette = const [];
    pickedPrimary = pickedSecondary = null;
    _retarget();
    _changed();
  }

  /// Gallery item in use as background (null when it's the user's own file).
  String? backgroundAsset;

  /// Copies an image or GIF into the app folder and uses it as background.
  Future<void> setBackgroundImage(String source) async {
    final ext = p.extension(source).toLowerCase();
    final dest = p.join(store.backgroundsDir.path, 'bg_${DateTime.now().millisecondsSinceEpoch}$ext');
    await File(source).copy(dest);
    backgroundAsset = null;
    await _useBackgroundFile(dest);
  }

  Future<void> _useBackgroundFile(String dest) async {
    pickedPrimary = pickedSecondary = null;
    final ext = p.extension(dest).toLowerCase();
    _deleteOldBackground();
    backgroundPath = dest;
    backgroundKind = (ext == '.gif' || ext == '.webp') ? BackgroundKind.animated : BackgroundKind.image;
    await _extractColors();
    _changed();
  }

  /// Turns a video into a light looping GIF with the FFmpeg built into the app
  /// (no separate install). Returns an error message, or null on success.
  Future<String?> setBackgroundVideo(String source, {int seconds = 6}) async {
    // Saved in "Mis fondos" so the user can come back to it later.
    final dest = p.join(_mineDir.path, 'mio_${DateTime.now().microsecondsSinceEpoch}.gif');
    if (!await _videoToGif(source, dest, seconds: seconds)) {
      return 'No se pudo convertir ese video. Prueba con otro (MP4 funciona mejor).';
    }
    await loadMyBackgrounds();
    await useMyBackground(dest);
    return null;
  }

  /// 10 fps, longest side 480 px, 96-color palette: a 6 s loop of a few MB.
  /// Smooth enough for a background, which is also dimmed and blurred.
  Future<bool> _videoToGif(String source, String dest, {int seconds = 6}) async {
    final args = [
      '-y', '-t', '$seconds', '-i', source,
      '-vf', "fps=10,scale='if(gt(iw,ih),480,-2)':'if(gt(iw,ih),-2,480)':flags=lanczos,"
          'split[a][b];[a]palettegen=max_colors=96:stats_mode=diff[p];'
          '[b][p]paletteuse=dither=bayer:bayer_scale=4:diff_mode=rectangle',
      '-loop', '0', '-an', dest,
    ];
    try {
      final session = await FFmpegKit.executeWithArguments(args);
      return ReturnCode.isSuccess(await session.getReturnCode()) && File(dest).existsSync() && File(dest).lengthSync() > 0;
    } catch (_) {
      return false;
    }
  }

  // ---------------- "Mis fondos": the user's own backgrounds ----------------
  // Kept on this device only (never shipped in the app): files imported from
  // the app, plus anything dropped in the shared folder NeonPlayer/Fondos.

  List<String> myBackgrounds = [];

  Directory get _mineDir => Directory(p.join(store.backgroundsDir.path, 'mine'))..createSync(recursive: true);

  /// Shared folder users can fill from the PC, WhatsApp, etc.
  static String? get sharedFolder {
    if (Platform.isAndroid) return '/storage/emulated/0/NeonPlayer/Fondos';
    final home = Platform.environment['USERPROFILE'];
    return home == null ? null : p.join(home, 'Pictures', 'NeonPlayer Fondos');
  }

  static const _bgExts = {'.jpg', '.jpeg', '.png', '.webp', '.gif', '.bmp'};

  Future<void> loadMyBackgrounds() async {
    final found = <String>[];
    // The shared folder and more than one background are Premium.
    for (final dir in [_mineDir.path, if (premium) ?sharedFolder]) {
      try {
        final d = Directory(dir);
        if (!await d.exists()) continue;
        await for (final e in d.list()) {
          if (e is File && _bgExts.contains(p.extension(e.path).toLowerCase())) found.add(e.path);
        }
      } catch (_) {
        // No permission to read the shared folder yet: skip it.
      }
    }
    found.sort((a, b) => File(b).statSync().modified.compareTo(File(a).statSync().modified));
    myBackgrounds = premium ? found : found.take(1).toList();
    notifyListeners();
  }

  /// Copies images/GIFs (and converts videos) into "Mis fondos".
  /// Returns how many were added.
  Future<int> addMyBackgrounds(List<String> sources) async {
    var added = 0;
    for (final src in sources) {
      final ext = p.extension(src).toLowerCase();
      final stamp = DateTime.now().microsecondsSinceEpoch;
      if (_bgExts.contains(ext)) {
        await File(src).copy(p.join(_mineDir.path, 'mio_$stamp$ext'));
        added++;
      } else if (const {'.mp4', '.mov', '.webm', '.mkv', '.3gp'}.contains(ext)) {
        final out = p.join(_mineDir.path, 'mio_$stamp.gif');
        if (await _videoToGif(src, out)) added++;
      }
    }
    await loadMyBackgrounds();
    return added;
  }

  bool isImported(String path) => path.startsWith(_mineDir.path);

  Future<void> removeMyBackground(String path) async {
    if (!isImported(path)) return; // files in the shared folder are the user's to delete
    if (backgroundPath == path) clearBackground();
    try {
      await File(path).delete();
    } catch (_) {}
    await loadMyBackgrounds();
  }

  Future<void> useMyBackground(String path) async {
    backgroundAsset = null;
    pickedPrimary = pickedSecondary = null; // a new picture starts on automatic
    final ext = p.extension(path).toLowerCase();
    _deleteOldBackground();
    backgroundPath = path;
    backgroundKind = (ext == '.gif' || ext == '.webp') ? BackgroundKind.animated : BackgroundKind.image;
    await _extractColors();
    _changed();
  }

  void _deleteOldBackground() {
    final old = backgroundPath;
    // Only throw away the app's own temporary copies, never "Mis fondos".
    if (old != null && old.startsWith(store.backgroundsDir.path) && !old.startsWith(_mineDir.path)) {
      try {
        File(old).deleteSync();
      } catch (_) {}
    }
  }

  Future<void> _extractColors() async {
    final path = backgroundPath;
    imagePalette = path == null ? const [] : await extractPalette(path);
    _retarget();
  }
}
