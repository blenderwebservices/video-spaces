import 'dart:async';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../core/constants.dart';
import '../models/app_settings.dart';
import '../models/folder_node.dart';
import '../models/scanned_location.dart';
import '../models/video_item.dart';
import '../models/video_tag.dart';
import '../services/database_service.dart';
import '../services/folder_tree_builder.dart';
import '../services/media_probe_service.dart';
import '../services/platform_service.dart';
import '../services/video_scanner_service.dart';

/// Immutable navigation entry for Back / Forward browsing history.
@immutable
class NavigationEntry {
  const NavigationEntry({
    required this.section,
    this.locationId,
    this.folderPath,
  });

  final NavSection section;
  final int? locationId;
  final String? folderPath;

  @override
  bool operator ==(Object other) {
    return other is NavigationEntry &&
        other.section == section &&
        other.locationId == locationId &&
        other.folderPath == folderPath;
  }

  @override
  int get hashCode => Object.hash(section, locationId, folderPath);
}

/// Central application state controller for VideoSpaces Explorer.
class LibraryController extends ChangeNotifier {
  LibraryController({
    required this.db,
    required this.scanner,
    required this.mediaProbe,
    required this.platform,
    this.enableConnectivityPolling = true,
  });

  final DatabaseService db;
  final VideoScannerService scanner;
  final MediaProbeService mediaProbe;
  final PlatformService platform;
  final bool enableConnectivityPolling;

  bool _isInitialized = false;
  bool get isInitialized => _isInitialized;

  List<ScannedLocation> _locations = const [];
  List<ScannedLocation> get locations => _locations;

  List<VideoItem> _allVideos = const [];
  List<VideoItem> get allVideos => _allVideos;

  List<VideoTag> _tags = const [];
  List<VideoTag> get tags => _tags;

  Map<int, List<FolderNode>> _folderTrees = const {};
  Map<int, List<FolderNode>> get folderTrees => _folderTrees;

  AppSettings _settings = const AppSettings();
  AppSettings get settings => _settings;

  ScanProgress _scanProgress = ScanProgress.idle;
  ScanProgress get scanProgress => _scanProgress;

  bool _scanCancelRequested = false;

  // Navigation & UI state
  final List<NavigationEntry> _navHistory = [
    const NavigationEntry(section: NavSection.locations),
  ];
  int _navIndex = 0;

  NavigationEntry get currentNav => _navHistory[_navIndex];
  NavSection get activeSection => currentNav.section;
  int? get selectedLocationId => currentNav.locationId;
  String? get selectedFolderPath => currentNav.folderPath;

  bool get canGoBack => _navIndex > 0;
  bool get canGoForward => _navIndex < _navHistory.length - 1;

  bool _sidebarCollapsed = false;
  bool get sidebarCollapsed => _sidebarCollapsed;

  ViewPerspective _perspective = ViewPerspective.grid;
  ViewPerspective get perspective => _perspective;

  VideoSortBy _sortBy = VideoSortBy.nameAsc;
  VideoSortBy get sortBy => _sortBy;

  String _searchQuery = '';
  String get searchQuery => _searchQuery;

  // Tag & media filters (used in Tags/Filters view and combinable with search)
  int? _filterTagId;
  int? get filterTagId => _filterTagId;

  String? _filterExtension;
  String? get filterExtension => _filterExtension;

  String? _filterResolution;
  String? get filterResolution => _filterResolution;

  int _cacheSizeBytes = 0;
  int get cacheSizeBytes => _cacheSizeBytes;

  Timer? _connectivityTimer;

  // ---------------------------------------------------------------------------
  // Lifecycle
  // ---------------------------------------------------------------------------

  Future<void> initialize() async {
    _settings = await db.loadSettings();
    _perspective = _settings.defaultPerspective;
    await _reloadFromDb();
    await refreshConnectivity(notify: false);
    _cacheSizeBytes = await mediaProbe.getCacheSizeBytes();

    // Auto-select first location on startup if available.
    if (_locations.isNotEmpty) {
      final first = _locations.first;
      _navHistory
        ..clear()
        ..add(
          NavigationEntry(
            section: NavSection.locations,
            locationId: first.id,
            folderPath: first.rootPath,
          ),
        );
      _navIndex = 0;
    }

    _isInitialized = true;
    notifyListeners();

    if (enableConnectivityPolling) {
      _connectivityTimer?.cancel();
      _connectivityTimer = Timer.periodic(
        const Duration(seconds: 8),
        (_) => refreshConnectivity(),
      );
    }
  }

  @override
  void dispose() {
    _connectivityTimer?.cancel();
    mediaProbe.dispose();
    super.dispose();
  }

  Future<void> _reloadFromDb() async {
    final loadedLocations = await db.getLocations();
    final loadedVideos = await db.getAllVideos();
    final loadedTags = await db.getTags();

    // Preserve previous connected flags until connectivity check updates them.
    final prevConn = {
      for (final l in _locations)
        if (l.id != null) l.id!: l.isConnected,
    };

    _locations = loadedLocations
        .map(
          (loc) => loc.copyWith(
            isConnected: prevConn[loc.id] ?? true,
          ),
        )
        .toList();
    _allVideos = loadedVideos;
    _tags = loadedTags;
    _rebuildFolderTrees();
  }

  void _rebuildFolderTrees() {
    final nextTrees = <int, List<FolderNode>>{};
    for (final loc in _locations) {
      if (loc.id == null) continue;
      nextTrees[loc.id!] = FolderTreeBuilder.buildForLocation(loc, _allVideos);
    }
    _folderTrees = nextTrees;
  }

  /// Checks whether each saved root folder / external USB drive is mounted.
  Future<void> refreshConnectivity({bool notify = true}) async {
    if (_locations.isEmpty) return;
    var changed = false;
    final updated = <ScannedLocation>[];

    for (final loc in _locations) {
      final connected = await platform.isPathConnected(loc.rootPath);
      if (connected != loc.isConnected) {
        changed = true;
      }
      updated.add(loc.copyWith(isConnected: connected));
    }

    if (changed) {
      _locations = updated;
      if (notify) notifyListeners();
    }
  }

  // ---------------------------------------------------------------------------
  // Computed Library Stats & Filtered Videos
  // ---------------------------------------------------------------------------

  int get totalLibraryVideos => _allVideos.length;

  int get totalLibraryBytes =>
      _allVideos.fold<int>(0, (sum, item) => sum + item.sizeBytes);

  ScannedLocation? get selectedLocation {
    final id = selectedLocationId;
    if (id == null) return null;
    for (final loc in _locations) {
      if (loc.id == id) return loc;
    }
    return null;
  }

  /// Breadcrumb segments for the currently selected folder within its location.
  List<({String label, String path})> get breadcrumbs {
    final loc = selectedLocation;
    if (loc == null) return const [];
    final currentPath = p.normalize(selectedFolderPath ?? loc.rootPath);
    final rootPath = p.normalize(loc.rootPath);

    final crumbs = <({String label, String path})>[
      (label: loc.name, path: rootPath),
    ];

    if (currentPath != rootPath && p.isWithin(rootPath, currentPath)) {
      final rel = p.relative(currentPath, from: rootPath);
      final parts = p.split(rel);
      var running = rootPath;
      for (final part in parts) {
        running = p.join(running, part);
        crumbs.add((label: part, path: running));
      }
    }
    return crumbs;
  }

  /// Returns videos visible for the active view, search query, and filters.
  List<VideoItem> get visibleVideos {
    Iterable<VideoItem> result = _allVideos;

    switch (activeSection) {
      case NavSection.locations:
        final locId = selectedLocationId;
        final folder = selectedFolderPath;
        if (locId != null) {
          result = result.where((v) => v.locationId == locId);
          if (folder != null) {
            final normalizedFolder = p.normalize(folder);
            if (_settings.includeSubfoldersInView) {
              result = result.where((v) {
                final vf = p.normalize(v.folderPath);
                return vf == normalizedFolder ||
                    p.isWithin(normalizedFolder, vf);
              });
            } else {
              result = result.where(
                (v) => p.normalize(v.folderPath) == normalizedFolder,
              );
            }
          }
        }
        break;

      case NavSection.tags:
        if (_filterTagId != null) {
          result = result.where((v) => v.tagIds.contains(_filterTagId));
        }
        if (_filterExtension != null) {
          result = result.where(
            (v) => v.extension.toLowerCase() == _filterExtension!.toLowerCase(),
          );
        }
        if (_filterResolution != null) {
          result = result.where((v) => v.resolutionBadge == _filterResolution);
        }
        break;

      case NavSection.favorites:
        result = result.where((v) => v.isFavorite);
        break;

      case NavSection.history:
        final played = result.where((v) => v.lastPlayedAt != null).toList()
          ..sort(
            (a, b) => b.lastPlayedAt!.compareTo(a.lastPlayedAt!),
          );
        result = played;
        break;

      case NavSection.settings:
        return const [];
    }

    // Apply global real-time search (name, extension, resolution, codec, duration).
    final q = _searchQuery.trim().toLowerCase();
    if (q.isNotEmpty) {
      final tokens = q.split(RegExp(r'\s+')).where((t) => t.isNotEmpty);
      result = result.where((v) {
        final haystack = [
          v.fileName,
          v.formatBadge,
          v.extension,
          v.resolutionBadge,
          v.codec ?? '',
          v.formattedDuration,
        ].join(' ').toLowerCase();
        return tokens.every(haystack.contains);
      });
    }

    final list = result.toList();
    if (activeSection != NavSection.history) {
      _applySort(list);
    }
    return list;
  }

  void _applySort(List<VideoItem> list) {
    switch (_sortBy) {
      case VideoSortBy.nameAsc:
        list.sort(
          (a, b) => a.fileName.toLowerCase().compareTo(b.fileName.toLowerCase()),
        );
      case VideoSortBy.nameDesc:
        list.sort(
          (a, b) => b.fileName.toLowerCase().compareTo(a.fileName.toLowerCase()),
        );
      case VideoSortBy.dateDesc:
        list.sort((a, b) {
          final da = a.modifiedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
          final db = b.modifiedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
          return db.compareTo(da);
        });
      case VideoSortBy.dateAsc:
        list.sort((a, b) {
          final da = a.modifiedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
          final db = b.modifiedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
          return da.compareTo(db);
        });
      case VideoSortBy.sizeDesc:
        list.sort((a, b) => b.sizeBytes.compareTo(a.sizeBytes));
      case VideoSortBy.sizeAsc:
        list.sort((a, b) => a.sizeBytes.compareTo(b.sizeBytes));
      case VideoSortBy.durationDesc:
        list.sort((a, b) => (b.durationMs ?? 0).compareTo(a.durationMs ?? 0));
    }
  }

  // ---------------------------------------------------------------------------
  // Navigation & UI Actions
  // ---------------------------------------------------------------------------

  void _pushNav(NavigationEntry entry) {
    if (entry == currentNav) return;
    if (_navIndex < _navHistory.length - 1) {
      _navHistory.removeRange(_navIndex + 1, _navHistory.length);
    }
    _navHistory.add(entry);
    _navIndex = _navHistory.length - 1;
    notifyListeners();
  }

  void selectSection(NavSection section) {
    if (section == NavSection.locations) {
      final locId = selectedLocationId ?? _locations.firstOrNull?.id;
      final loc = _locations.where((l) => l.id == locId).firstOrNull;
      _pushNav(
        NavigationEntry(
          section: NavSection.locations,
          locationId: loc?.id,
          folderPath: selectedFolderPath ?? loc?.rootPath,
        ),
      );
    } else {
      _pushNav(
        NavigationEntry(
          section: section,
          locationId: selectedLocationId,
          folderPath: selectedFolderPath,
        ),
      );
    }
  }

  void selectLocation(ScannedLocation location) {
    _pushNav(
      NavigationEntry(
        section: NavSection.locations,
        locationId: location.id,
        folderPath: location.rootPath,
      ),
    );
  }

  void selectFolder(int locationId, String folderPath) {
    _pushNav(
      NavigationEntry(
        section: NavSection.locations,
        locationId: locationId,
        folderPath: folderPath,
      ),
    );
  }

  void goBack() {
    if (!canGoBack) return;
    _navIndex--;
    notifyListeners();
  }

  void goForward() {
    if (!canGoForward) return;
    _navIndex++;
    notifyListeners();
  }

  void toggleSidebar() {
    _sidebarCollapsed = !_sidebarCollapsed;
    notifyListeners();
  }

  void setPerspective(ViewPerspective value) {
    if (_perspective == value) return;
    _perspective = value;
    notifyListeners();
  }

  void setSortBy(VideoSortBy value) {
    if (_sortBy == value) return;
    _sortBy = value;
    notifyListeners();
  }

  void setSearchQuery(String query) {
    if (_searchQuery == query) return;
    _searchQuery = query;
    notifyListeners();
  }

  void setTagFilter(int? tagId) {
    _filterTagId = _filterTagId == tagId ? null : tagId;
    notifyListeners();
  }

  void setExtensionFilter(String? extension) {
    _filterExtension = _filterExtension == extension ? null : extension;
    notifyListeners();
  }

  void setResolutionFilter(String? resolution) {
    _filterResolution = _filterResolution == resolution ? null : resolution;
    notifyListeners();
  }

  void clearFilters() {
    _filterTagId = null;
    _filterExtension = null;
    _filterResolution = null;
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // Scanning & Indexing Workflow
  // ---------------------------------------------------------------------------

  Future<String?> pickAndScanFolder() async {
    final selectedPath = await platform.pickDirectory();
    if (selectedPath == null || selectedPath.trim().isEmpty) return null;
    await scanFolderPath(selectedPath);
    return selectedPath;
  }

  Future<void> scanFolderPath(String rootPath, {String? customName}) async {
    if (_scanProgress.isScanning) return;

    final normalizedRoot = p.normalize(rootPath);
    final displayName = customName ??
        (p.basename(normalizedRoot).isNotEmpty
            ? p.basename(normalizedRoot)
            : normalizedRoot);

    _scanCancelRequested = false;
    _scanProgress = ScanProgress(
      isScanning: true,
      locationName: displayName,
      phaseLabel: 'Escaneando archivos de video...',
    );
    notifyListeners();

    try {
      final location = await db.upsertLocation(
        name: displayName,
        rootPath: normalizedRoot,
      );
      final locationId = location.id!;

      final discovered = await scanner.scanDirectory(
        locationId: locationId,
        rootPath: normalizedRoot,
        isCancelled: () => _scanCancelRequested,
        onProgress: (count, currentFile) {
          _scanProgress = _scanProgress.copyWith(
            discoveredVideos: count,
            currentFileName: currentFile,
          );
          notifyListeners();
        },
      );

      if (_scanCancelRequested) {
        await _reloadFromDb();
        await refreshConnectivity(notify: false);
        return;
      }

      final synced = await db.syncLocationVideos(locationId, discovered);
      await db.updateLocationLastScanned(locationId, DateTime.now());
      await _reloadFromDb();
      await refreshConnectivity(notify: false);

      // Navigate directly to the newly scanned location so the user sees it immediately.
      final refreshedLoc =
          _locations.where((l) => l.id == locationId).firstOrNull;
      if (refreshedLoc != null) {
        selectLocation(refreshedLoc);
      }

      // Phase 2: Extract metadata + cached thumbnails & hover previews.
      final toProbe = synced.where((v) => v.needsMetadataProbe).toList();
      if (toProbe.isNotEmpty && !_scanCancelRequested) {
        _scanProgress = ScanProgress(
          isScanning: true,
          locationName: displayName,
          phaseLabel: 'Generando miniaturas y metadatos...',
          discoveredVideos: toProbe.length,
          processedVideos: 0,
        );
        notifyListeners();

        for (var i = 0; i < toProbe.length; i++) {
          if (_scanCancelRequested) break;
          final video = toProbe[i];
          _scanProgress = _scanProgress.copyWith(
            processedVideos: i,
            currentFileName: video.fileName,
          );
          notifyListeners();

          final result = await mediaProbe.probeVideo(
            video,
            generateHoverPreviews: _settings.hoverScrubbingEnabled,
          );

          if (video.id != null &&
              (result.durationMs != null ||
                  result.thumbnailPath != null ||
                  result.width != null)) {
            await db.updateVideoMetadata(
              videoId: video.id!,
              durationMs: result.durationMs,
              width: result.width,
              height: result.height,
              codec: result.codec,
              thumbnailPath: result.thumbnailPath,
              previewPaths: result.previewPaths,
            );

            // Update in-memory list incrementally so cards show thumbnails live!
            final idx = _allVideos.indexWhere((v) => v.id == video.id);
            if (idx != -1) {
              _allVideos[idx] = _allVideos[idx].copyWith(
                durationMs: result.durationMs ?? _allVideos[idx].durationMs,
                width: result.width ?? _allVideos[idx].width,
                height: result.height ?? _allVideos[idx].height,
                codec: result.codec ?? _allVideos[idx].codec,
                thumbnailPath:
                    result.thumbnailPath ?? _allVideos[idx].thumbnailPath,
                previewPaths: result.previewPaths.isNotEmpty
                    ? result.previewPaths
                    : _allVideos[idx].previewPaths,
              );
            }
          }

          _scanProgress = _scanProgress.copyWith(processedVideos: i + 1);
          notifyListeners();
        }
      }

      _cacheSizeBytes = await mediaProbe.getCacheSizeBytes();
    } finally {
      _scanProgress = ScanProgress.idle;
      _scanCancelRequested = false;
      notifyListeners();
    }
  }

  Future<void> rescanLocation(ScannedLocation location) async {
    await scanFolderPath(location.rootPath, customName: location.name);
  }

  void cancelScan() {
    if (!_scanProgress.isScanning) return;
    _scanCancelRequested = true;
    _scanProgress = _scanProgress.copyWith(
      isCancelling: true,
      phaseLabel: 'Cancelando escaneo...',
    );
    notifyListeners();
  }

  Future<void> removeLocation(ScannedLocation location) async {
    if (location.id == null) return;
    await db.deleteLocation(location.id!);
    await _reloadFromDb();

    if (selectedLocationId == location.id) {
      final fallback = _locations.firstOrNull;
      _pushNav(
        NavigationEntry(
          section: NavSection.locations,
          locationId: fallback?.id,
          folderPath: fallback?.rootPath,
        ),
      );
    } else {
      notifyListeners();
    }
  }

  // ---------------------------------------------------------------------------
  // Video Actions: Favorites, History, Tags, Settings, Cache
  // ---------------------------------------------------------------------------

  Future<void> toggleFavorite(VideoItem video) async {
    if (video.id == null) return;
    final nextVal = !video.isFavorite;
    await db.setVideoFavorite(video.id!, nextVal);
    final idx = _allVideos.indexWhere((v) => v.id == video.id);
    if (idx != -1) {
      _allVideos[idx] = _allVideos[idx].copyWith(isFavorite: nextVal);
      notifyListeners();
    }
  }

  Future<void> recordVideoPlayed(VideoItem video) async {
    if (video.id == null) return;
    await db.recordVideoPlayed(video.id!);
    final idx = _allVideos.indexWhere((v) => v.id == video.id);
    if (idx != -1) {
      _allVideos[idx] = _allVideos[idx].copyWith(
        lastPlayedAt: DateTime.now(),
        playCount: _allVideos[idx].playCount + 1,
      );
      notifyListeners();
    }
  }

  Future<void> clearHistory() async {
    await db.clearPlaybackHistory();
    _allVideos = _allVideos
        .map(
          (v) => VideoItem(
            id: v.id,
            locationId: v.locationId,
            filePath: v.filePath,
            folderPath: v.folderPath,
            fileName: v.fileName,
            extension: v.extension,
            sizeBytes: v.sizeBytes,
            durationMs: v.durationMs,
            width: v.width,
            height: v.height,
            codec: v.codec,
            thumbnailPath: v.thumbnailPath,
            previewPaths: v.previewPaths,
            modifiedAt: v.modifiedAt,
            indexedAt: v.indexedAt,
            isFavorite: v.isFavorite,
            lastPlayedAt: null,
            playCount: 0,
            tagIds: v.tagIds,
          ),
        )
        .toList();
    notifyListeners();
  }

  Future<void> createTag(String name, int colorValue) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return;
    await db.createTag(trimmed, colorValue);
    _tags = await db.getTags();
    notifyListeners();
  }

  Future<void> deleteTag(VideoTag tag) async {
    if (tag.id == null) return;
    await db.deleteTag(tag.id!);
    if (_filterTagId == tag.id) _filterTagId = null;
    await _reloadFromDb();
    notifyListeners();
  }

  Future<void> updateVideoTags(VideoItem video, List<int> tagIds) async {
    if (video.id == null) return;
    await db.setVideoTags(video.id!, tagIds);
    final idx = _allVideos.indexWhere((v) => v.id == video.id);
    if (idx != -1) {
      _allVideos[idx] = _allVideos[idx].copyWith(tagIds: List.of(tagIds));
      notifyListeners();
    }
  }

  Future<void> updateSettings(AppSettings next) async {
    _settings = next;
    await db.saveSettings(next);
    notifyListeners();
  }

  Future<void> toggleThemeMode() async {
    final nextMode = _settings.themeMode == ThemeMode.dark
        ? ThemeMode.light
        : ThemeMode.dark;
    await updateSettings(_settings.copyWith(themeMode: nextMode));
  }

  Future<void> clearThumbnailCache() async {
    await mediaProbe.clearCache();
    await db.clearThumbnailReferences();
    await _reloadFromDb();
    _cacheSizeBytes = await mediaProbe.getCacheSizeBytes();
    notifyListeners();
  }
}
