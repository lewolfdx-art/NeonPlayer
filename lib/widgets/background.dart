import 'dart:io';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../services/settings_service.dart';

/// Full-window background: the user's image / GIF / converted video, or a neon gradient.
class AppBackground extends StatelessWidget {
  const AppBackground({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<SettingsService>();
    final path = s.backgroundPath;
    final size = MediaQuery.sizeOf(context);
    final dpr = MediaQuery.devicePixelRatioOf(context);

    Widget layer;
    if (s.backgroundKind != BackgroundKind.none && path != null) {
      layer = Image.file(
        File(path),
        key: ValueKey(path),
        fit: BoxFit.cover,
        width: double.infinity,
        height: double.infinity,
        gaplessPlayback: true,
        // Decode at screen size, never at the original resolution: saves lots of RAM.
        cacheWidth: (size.width * dpr).round().clamp(320, 2560),
        filterQuality: FilterQuality.medium,
      );
      // Flutter freezes GIFs on their first frame when the phone has animations
      // turned off (developer options "animation scale = 0" or accessibility).
      // A moving background is something the user picked on purpose, so let it play.
      layer = MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: false),
        child: layer,
      );
      if (s.backgroundBlur > 0) {
        layer = ImageFiltered(
          imageFilter: ImageFilter.blur(sigmaX: s.backgroundBlur, sigmaY: s.backgroundBlur, tileMode: TileMode.clamp),
          child: layer,
        );
      }
    } else {
      layer = DecoratedBox(
        decoration: BoxDecoration(
          gradient: RadialGradient(
            center: const Alignment(-0.6, -0.8),
            radius: 1.6,
            colors: [s.primary.withValues(alpha: 0.18), s.preset.base, s.secondary.withValues(alpha: 0.14)],
            stops: const [0, 0.55, 1],
          ),
        ),
        child: const SizedBox.expand(),
      );
    }

    return Stack(
      fit: StackFit.expand,
      children: [
        ColoredBox(color: s.preset.base),
        AnimatedSwitcher(duration: const Duration(milliseconds: 600), child: layer),
        // Dim layer keeps text and buttons readable on any picture.
        if (s.backgroundKind != BackgroundKind.none)
          ColoredBox(color: s.preset.base.withValues(alpha: s.backgroundDim)),
      ],
    );
  }
}
