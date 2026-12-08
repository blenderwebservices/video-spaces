## Especificación de Producto y Diseño UI/UX: VideoSpaces Explorer

### 1. Visión General del Producto

**VideoSpaces** es una aplicación nativa multiplataforma orientada inicialmente a escritorio (**macOS** y **Windows**) y preparada desde su arquitectura para expandirse posteriormente a dispositivos móviles (**Android** e **iOS**), sin soporte web por el momento. Está enfocada en la exploración, catalogación y reproducción local de archivos de video almacenados en discos duros internos, unidades externas (HDD/SSD) y memorias USB/SD. Su interfaz adopta una estética minimalista, limpia y funcional inspirada en **TagSpaces**, priorizando la densidad de información controlada, el bajo consumo de recursos y una navegación fluida por directorios.

---

### 2. Arquitectura Visual e Interfaz de Usuario (UI)

La aplicación utiliza una estructura dividida en dos paneles principales (barra lateral izquierda y área de trabajo derecha) con una paleta de colores neutros y acentos funcionales:

* **Paleta de Colores:**
* **Barra lateral (Sidebar):** Gris claro cálido (`#F3F4F6`) con bordes sutiles (`#E5E7EB`).
* **Área principal (Main Canvas):** Blanco puro (`#FFFFFF`) para maximizar el contraste de las miniaturas de video.
* **Acentos y Controles Activos:** Verde esmeralda/menta (`#10B981` / `#00B894`) para botones principales, indicadores de selección y estados activos.
* **Tipografía:** Sans-serif del sistema (Inter / SF Pro / Segoe UI), jerarquizada en pesos *Regular* para listados y *SemiBold* para encabezados y rutas.

#### A. Barra Lateral Izquierda (Explorador Inmersivo)

1. **Cabecera Superior:**

* Logotipo de la app y etiqueta de versión.
* **Botón Principal (`+ Escanear carpeta`):** Botón destacado con borde redondeado y acento verde esmeralda. Al hacer clic, abre el selector nativo del sistema operativo para elegir una carpeta raíz (local o unidad externa).
* **Indicador de estado / Tema:** Interruptor rápido para modo claro/oscuro o estado de indexación activa.

1. **Árbol de Ubicaciones y Carpetas Inmersivo:**

* **Sección "UBICACIONES ESCANEADAS":** Lista las carpetas raíz agregadas por el usuario (ej. `Disco Externo 2TB`, `Videos`, `Proyectos Cámara`), mostrando un icono de unidad/maletín y un menú contextual de tres puntos (`⋮`) para re-escanear, desvincular o ver propiedades.
* **Filtrado Inteligente (Árbol Inmersivo):** Al desplegar una ubicación, el árbol muestra **únicamente** las subcarpetas que contienen al menos un archivo de video válido (directamente o en subniveles), ocultando carpetas vacías o irrelevantes (como carpetas de sistema o documentos).
* **Contadores en línea:** Cada carpeta muestra un badge discreto con la cantidad total de videos contenidos (ej. `Vacaciones_2026 (24)`).

1. **Tarjeta de Estado Inferior (Widget Fijo):**

* Muestra el progreso en tiempo real cuando se escanea una nueva carpeta (ej. *"Escaneando archivos de video..."* con barra de progreso y botón de cancelar) o estadísticas rápidas de la biblioteca (total de videos y peso en GB).

1. **Barra de Navegación Inferior (Dock de Herramientas):**

* Pestañas con icono y etiqueta corta: `Ubicaciones` (activa con fondo menta suave), `Etiquetas/Filtros`, `Favoritos`, `Historial` y `Preferencias`.

#### B. Área Principal Derecha (Visor y Explorador de Videos)

1. **Barra Superior (Top Bar):**

* **Controles de Navegación:** Botón para colapsar/expandir la barra lateral, flechas de historial (`Atrás` / `Adelante`) y *breadcrumbs* (ruta de la carpeta actual).
* **Buscador Global (`Buscar ⌘K`):** Barra centrada con bordes redondeados para filtrar videos por nombre, extensión, resolución o duración en tiempo real.

1. **Área de Contenido (Grid / Galería de Videos):**

* **Vista de Galería (Por defecto):** Cuadrícula responsiva con miniaturas (*thumbnails*) generadas automáticamente a partir de un fotograma clave del video.
* **Metadatos en Tarjeta:** Cada miniatura superpone la duración (ej. `12:45`), etiqueta de resolución (`4K`, `1080p`), formato (`MP4`, `MKV`, `MOV`) y el nombre del archivo debajo.
* **Vista Previa al Pasar el Cursor (*Hover Scrubbing*):** Al mover el cursor horizontalmente sobre una miniatura, se previsualizan fotogramas clave del video sin necesidad de abrirlo.

1. **Selector de Perspectivas (Barra Flotante Inferior Derecha):**

* Permite alternar instantáneamente entre modos de visualización:
* **Cuadrícula (Grid):** Miniaturas medianas con detalles.
* **Lista Detallada:** Tabla con columnas de nombre, tamaño, códec, resolución, fecha de modificación y duración.
* **Galería Inmersiva:** Miniaturas grandes sin márgenes, ideal para revisión visual rápida.

---

### 3. Flujo Funcional Principal

| Acción | Comportamiento del Sistema |
| --- | --- |
| **1. Escanear Carpeta** | El usuario pulsa `+ Escanear carpeta`, selecciona un directorio en su disco o memoria USB. El motor inicia un recorrido recursivo asíncrono buscando extensiones de video (`.mp4`, `.mkv`, `.mov`, `.avi`, `.webm`, `.flv`, `.m4v`). |
| **2. Indexación y Caché** | Se extraen metadatos (duración, resolución, tamaño) mediante `FFprobe` y se generan miniaturas en caché local (`.webp` de bajo peso) para no saturar el almacenamiento. |
| **3. Construcción del Árbol** | Se limpia la estructura de directorios en memoria para renderizar en el panel izquierdo solo las ramas que conducen a archivos de video. La carpeta raíz queda guardada de forma persistente. |
| **4. Unidades Desconectadas** | Si una memoria USB o disco externo guardado se desconecta, la ubicación permanece en la lista con un indicador visual tenue ("Desconectado"), reactivándose automáticamente al volver a conectarse. |
| **5. Reproducción** | Al hacer doble clic en un video, se abre en un reproductor integrado minimalista (con controles de velocidad y captura de fotograma) o en el reproductor nativo del sistema según la configuración del usuario. |

---

### 4. Stack Tecnológico Ajustado (Desktop-First → Mobile-Ready, Sin Web)

Para cubrir **macOS y Windows** en la fase inicial y habilitar **Android e iOS** en fases posteriores con una sola base de código nativa (sin objetivo web), se reemplaza la opción WebView/Electron por un stack nativo unificado en **Flutter**:

* **Framework Multiplataforma:** **Flutter (Dart)** para **Windows, Android e iOS** (`web` excluido) + **Target Nativo macOS (`macos_native/` en Swift + AppKit + AVFoundation + SQLite3)** compilado como binario universal (`x86_64` + `arm64`) **sin dependencia directa de Metal**, garantizando renderizado nativo instantáneo tanto en Apple Silicon como en equipos Intel Mac sin GPU Metal (como iMac con AMD Radeon HD 6770M). Ambas capas comparten exactamente la misma arquitectura visual TagSpaces, esquema SQLite y flujo funcional.
* **Arquitectura y Estado:** Capas desacopladas (`models`, `services`, `repositories`, `state`, `ui`) con `ChangeNotifier` / estado reactivo limpio y abstracción de plataforma (`PlatformAdapter`) para permisos, selectores de carpetas y reproductor externo en cada SO.
* **Procesamiento y Reproducción Multimedia:** **`media_kit`** (`libmpv` + FFmpeg embebido) para reproducción integrada multiplataforma (macOS, Windows, Android, iOS) con soporte de múltiples códecs (`.mp4`, `.mkv`, `.mov`, `.avi`, `.webm`, `.flv`, `.m4v`), control de velocidad, captura de fotogramas y extracción de metadatos/miniaturas sin depender de instalaciones externas. Opcionalmente aprovecha `FFmpeg` / `FFprobe` del sistema cuando están presentes en escritorio para acelerar la generación masiva de miniaturas en caché.
* **Base de Datos Local:** **SQLite** mediante `sqflite` (Android/iOS) y `sqflite_common_ffi` + `sqlite3_flutter_libs` (macOS/Windows) para persistir ubicaciones escaneadas, índice de videos, metadatos, etiquetas, favoritos, historial de reproducción, caché de miniaturas y preferencias.
* **Sistema de Archivos Nativo:** `dart:io` + `file_picker` / `path_provider` con acceso directo a discos internos, HDD/SSD externos y unidades USB en escritorio, y soporte futuro de SAF (Android) / Document Picker (iOS).

#### Hoja de Ruta por Plataforma

1. **Fase 1 (Actual — Escritorio):** macOS y Windows (explorador completo de 2 paneles, discos externos/USB, *hover scrubbing*, atajos de teclado `⌘K`/`Ctrl+K`, reproductor integrado y nativo).
2. **Fase 2 (Posterior — Móvil):** Android e iOS reutilizando los mismos modelos, SQLite, motor multimedia y lógica de estado con navegación responsiva táctil y permisos de almacenamiento móvil.
