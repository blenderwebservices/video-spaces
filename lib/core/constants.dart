/// Core constants for VideoSpaces Explorer.
class AppConstants {
  static const String appName = 'VideoSpaces';
  static const String appVersion = 'v1.0.0';

  /// Supported video file extensions (lowercase, with leading dot).
  static const Set<String> videoExtensions = {
    '.mp4',
    '.mkv',
    '.mov',
    '.avi',
    '.webm',
    '.flv',
    '.m4v',
  };

  /// Directories skipped during recursive scanning to avoid noise and permission errors.
  static const Set<String> ignoredDirectoryNames = {
    '.git',
    '.svn',
    '.hg',
    '.Trash',
    '.Trashes',
    '.Spotlight-V100',
    '.fseventsd',
    '.TemporaryItems',
    '\$RECYCLE.BIN',
    'System Volume Information',
    'node_modules',
    '__MACOSX',
  };

  /// Default number of preview frames extracted for hover scrubbing.
  static const int hoverPreviewFrameCount = 5;

  /// Desktop vs mobile adaptive layout breakpoint.
  static const double desktopBreakpoint = 860.0;
}

/// Active sidebar dock sections matching the product specification.
enum NavSection {
  locations,
  tags,
  favorites,
  history,
  settings,
}

/// Visual perspective modes for the video explorer.
enum ViewPerspective {
  grid,
  list,
  gallery,
}

/// Sorting options for video lists and folder playlist playback.
enum VideoSortBy {
  nameAsc,
  nameDesc,
  dateDesc,
  dateAsc,
  sizeDesc,
  sizeAsc,
  durationDesc,
}

extension VideoSortByLabel on VideoSortBy {
  String get label {
    switch (this) {
      case VideoSortBy.nameAsc:
        return 'Nombre (A–Z)';
      case VideoSortBy.nameDesc:
        return 'Nombre (Z–A)';
      case VideoSortBy.dateDesc:
        return 'Fecha (Recientes)';
      case VideoSortBy.dateAsc:
        return 'Fecha (Antiguos)';
      case VideoSortBy.sizeDesc:
        return 'Tamaño (Mayor)';
      case VideoSortBy.sizeAsc:
        return 'Tamaño (Menor)';
      case VideoSortBy.durationDesc:
        return 'Duración (Mayor)';
    }
  }
}

/// Playback mode configured by the user.
enum PlayerPreference {
  integrated,
  nativeSystem,
}
