# VideoSpaces Explorer

Aplicación nativa multiplataforma para la exploración, catalogación y reproducción local de archivos de video en discos internos, HDD/SSD externos y memorias USB/SD, con interfaz minimalista inspirada en **TagSpaces**.

## Plataformas Objetivo

- **Fase 1 (Escritorio):** macOS y Windows
- **Fase 2 (Móvil):** Android e iOS *(arquitectura compartida y layout adaptable listos)*
- **Web:** Deshabilitado intencionalmente por el momento

## Stack Tecnológico

- **Framework:** Flutter (Dart) — una sola base de código nativa para `macos`, `windows`, `android` e `ios`.
- **Motor Multimedia y Reproductor:** `media_kit` (`libmpv` + FFmpeg embebido) con soporte para `.mp4`, `.mkv`, `.mov`, `.avi`, `.webm`, `.flv`, `.m4v`, control de velocidad, captura de fotogramas y extracción automática de miniaturas y vistas previas (*hover scrubbing*). Detecta automáticamente `ffmpeg`/`ffprobe` del sistema cuando están disponibles.
- **Base de Datos Local:** SQLite (`sqflite` en macOS/iOS/Android y `sqflite_common_ffi` en Windows) para ubicaciones, árbol inmersivo, metadatos, etiquetas, favoritos, historial y preferencias.

## Ejecutar en Desarrollo

### macOS
```bash
flutter pub get
flutter run -d macos
```

### Windows
```bash
flutter pub get
flutter run -d windows
```

### Pruebas y Análisis Estático
```bash
flutter analyze
flutter test
```
