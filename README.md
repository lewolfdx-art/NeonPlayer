# NeonPlayer 🎧

Reproductor de música personal (Flutter/Dart) para **Windows y Android**, con estética neón.

## Funciones
- Biblioteca de tus carpetas locales: **MP3, FLAC, WAV, OGG** (con FLAC/WAV sin pérdida y etiqueta HI-RES cuando pasa de 48 kHz)
- Reproducir/pausa, siguiente/anterior, aleatorio, repetir (todo / una), cola
- Listas de reproducción, favoritos y búsqueda; vistas por artista, álbum y género
- Carátulas y datos que se leen de las etiquetas del archivo
- Letras sincronizadas con un archivo `.lrc` que tenga el mismo nombre que la canción (`Cancion.mp3` → `Cancion.lrc`)
- Estadísticas de 7 días, del mes y del año: canciones y artistas más escuchados, y tiempo total
- 7 temas: Neón Cian, Synthwave, Matrix, Brasa, Hielo, Claro y Papel
- Fondo personalizado: imagen, GIF o **video convertido en una animación WebP ligera** (necesita [FFmpeg](https://ffmpeg.org) en el PATH)
- **Colores automáticos** sacados del fondo (se pueden desactivar)
- **Animaciones del sonido** que reaccionan a la música (se pueden activar o desactivar): Onda, Barras, Puntos, **Latido musical** y Pulso
- Atajos: `Ctrl+Espacio` reproduce o pausa, `Ctrl+←/→` cambia de canción, `Ctrl+↑/↓` sube o baja el volumen, y las teclas multimedia funcionan con la ventana activa

## Ejecutar
```bash
flutter run -d windows
```
```bash
flutter run -d android
```
También puedes abrir la carpeta en **Android Studio** (con el plugin de Flutter) y darle a ▶.

## Estructura
```
lib/
  main.dart                  arranque y providers
  models/track.dart          datos de una canción
  services/
    library_service.dart     escaneo de carpetas, favoritos, listas, historial
    player_service.dart      motor de audio (flutter_soloud), cola, datos del espectro
    settings_service.dart    temas, fondo, colores automáticos, conversión de video
    lyrics.dart              lector de .lrc
  widgets/visualizer.dart    las 5 animaciones
  screens/                   biblioteca, reproduciendo, listas, estadísticas, ajustes
```

## Pendiente (versión 2)
- Controles en el panel de medios de Windows (SMTC) cuando la ventana no está activa (necesita instalar Rust)
- Notificación y pantalla de bloqueo en Android
- Sincronización entre dispositivos

## Versión final (release)
```bash
flutter build apk --release --split-per-abi
```
```bash
flutter build windows --release
```
```bash
"D:\Inno Setup 5\ISCC.exe" installer\NeonPlayer.iss
```
El instalador queda en `build\installer\NeonPlayer-Setup-1.0.0.exe`.

## Ícono y pantalla de inicio
Los diseños están en `assets/branding/` (`icon_full.svg` es el ícono completo; `icon_fg.svg` es la versión transparente). Si los cambias, vuelve a generarlos:
```bash
dart run flutter_launcher_icons
```
```bash
dart run flutter_native_splash:create
```
