import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart' as sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../core/constants.dart';
import '../models/app_settings.dart';
import '../models/scanned_location.dart';
import '../models/video_item.dart';
import '../models/video_tag.dart';

/// Persistent local SQLite database for VideoSpaces.
///
/// Uses native `sqflite` on macOS/iOS/Android and `sqflite_common_ffi` on
/// Windows/Linux (and in headless Dart unit tests).
class DatabaseService {
  DatabaseService({this.customDbPath, this.useFfi = false});

  final String? customDbPath;
  final bool useFfi;

  Database? _db;

  Future<Database> get database async {
    if (_db != null && _db!.isOpen) return _db!;
    _db = await _open();
    return _db!;
  }

  Future<Database> _open() async {
    final bool shouldUseFfi =
        useFfi || Platform.isWindows || Platform.isLinux;

    String dbPath;
    if (customDbPath != null) {
      dbPath = customDbPath!;
    } else {
      final supportDir = await getApplicationSupportDirectory();
      final dir = Directory(p.join(supportDir.path, 'database'));
      if (!dir.existsSync()) {
        dir.createSync(recursive: true);
      }
      dbPath = p.join(dir.path, 'videospaces.db');
    }

    if (shouldUseFfi) {
      sqfliteFfiInit();
      return databaseFactoryFfi.openDatabase(
        dbPath,
        options: OpenDatabaseOptions(
          version: 1,
          onConfigure: _onConfigure,
          onCreate: _onCreate,
        ),
      );
    }

    return sqflite.openDatabase(
      dbPath,
      version: 1,
      onConfigure: _onConfigure,
      onCreate: _onCreate,
    );
  }

  Future<void> _onConfigure(Database db) async {
    await db.execute('PRAGMA foreign_keys = ON');
  }

  Future<void> _onCreate(Database db, int version) async {
    await db.execute('''
      CREATE TABLE locations (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        root_path TEXT NOT NULL UNIQUE,
        created_at INTEGER NOT NULL,
        last_scanned_at INTEGER
      )
    ''');

    await db.execute('''
      CREATE TABLE videos (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        location_id INTEGER NOT NULL,
        file_path TEXT NOT NULL,
        folder_path TEXT NOT NULL,
        file_name TEXT NOT NULL,
        extension TEXT NOT NULL,
        size_bytes INTEGER NOT NULL DEFAULT 0,
        duration_ms INTEGER,
        width INTEGER,
        height INTEGER,
        codec TEXT,
        thumbnail_path TEXT,
        preview_paths_json TEXT,
        modified_at INTEGER,
        indexed_at INTEGER,
        is_favorite INTEGER NOT NULL DEFAULT 0,
        last_played_at INTEGER,
        play_count INTEGER NOT NULL DEFAULT 0,
        UNIQUE(location_id, file_path),
        FOREIGN KEY (location_id) REFERENCES locations(id) ON DELETE CASCADE
      )
    ''');

    await db.execute(
      'CREATE INDEX idx_videos_location ON videos(location_id)',
    );
    await db.execute(
      'CREATE INDEX idx_videos_folder ON videos(folder_path)',
    );
    await db.execute(
      'CREATE INDEX idx_videos_favorite ON videos(is_favorite)',
    );
    await db.execute(
      'CREATE INDEX idx_videos_last_played ON videos(last_played_at)',
    );

    await db.execute('''
      CREATE TABLE tags (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL UNIQUE,
        color_value INTEGER NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE video_tags (
        video_id INTEGER NOT NULL,
        tag_id INTEGER NOT NULL,
        PRIMARY KEY (video_id, tag_id),
        FOREIGN KEY (video_id) REFERENCES videos(id) ON DELETE CASCADE,
        FOREIGN KEY (tag_id) REFERENCES tags(id) ON DELETE CASCADE
      )
    ''');

    await db.execute('''
      CREATE TABLE settings (
        key TEXT PRIMARY KEY,
        value TEXT NOT NULL
      )
    ''');

    // Seed a few helpful default tags.
    final defaultTags = [
      const VideoTag(name: '4K / Alta calidad', colorValue: 0xFF10B981),
      const VideoTag(name: 'Por editar', colorValue: 0xFFF59E0B),
      const VideoTag(name: 'Proyectos', colorValue: 0xFF3B82F6),
      const VideoTag(name: 'Personal', colorValue: 0xFF8B5CF6),
    ];
    for (final tag in defaultTags) {
      await db.insert('tags', tag.toMap());
    }
  }

  Future<void> close() async {
    if (_db != null && _db!.isOpen) {
      await _db!.close();
      _db = null;
    }
  }

  // ---------------------------------------------------------------------------
  // Locations CRUD
  // ---------------------------------------------------------------------------

  Future<List<ScannedLocation>> getLocations() async {
    final db = await database;
    final rows = await db.rawQuery('''
      SELECT l.*,
             COUNT(v.id) AS video_count,
             COALESCE(SUM(v.size_bytes), 0) AS total_size_bytes,
             COALESCE(SUM(v.duration_ms), 0) AS total_duration_ms
      FROM locations l
      LEFT JOIN videos v ON v.location_id = l.id
      GROUP BY l.id
      ORDER BY l.created_at ASC
    ''');
    return rows.map(ScannedLocation.fromMap).toList();
  }

  Future<ScannedLocation> upsertLocation({
    required String name,
    required String rootPath,
  }) async {
    final db = await database;
    final existing = await db.query(
      'locations',
      where: 'root_path = ?',
      whereArgs: [rootPath],
      limit: 1,
    );
    final now = DateTime.now();
    if (existing.isNotEmpty) {
      final id = existing.first['id'] as int;
      await db.update(
        'locations',
        {
          'name': name,
          'last_scanned_at': now.millisecondsSinceEpoch,
        },
        where: 'id = ?',
        whereArgs: [id],
      );
      return ScannedLocation.fromMap(existing.first).copyWith(
        name: name,
        lastScannedAt: now,
      );
    }

    final id = await db.insert('locations', {
      'name': name,
      'root_path': rootPath,
      'created_at': now.millisecondsSinceEpoch,
      'last_scanned_at': now.millisecondsSinceEpoch,
    });
    return ScannedLocation(
      id: id,
      name: name,
      rootPath: rootPath,
      createdAt: now,
      lastScannedAt: now,
    );
  }

  Future<void> updateLocationLastScanned(int locationId, DateTime timestamp) async {
    final db = await database;
    await db.update(
      'locations',
      {'last_scanned_at': timestamp.millisecondsSinceEpoch},
      where: 'id = ?',
      whereArgs: [locationId],
    );
  }

  Future<void> deleteLocation(int locationId) async {
    final db = await database;
    await db.delete(
      'locations',
      where: 'id = ?',
      whereArgs: [locationId],
    );
  }

  // ---------------------------------------------------------------------------
  // Videos CRUD
  // ---------------------------------------------------------------------------

  Future<List<VideoItem>> getAllVideos() async {
    final db = await database;
    final rows = await db.query('videos', orderBy: 'file_name COLLATE NOCASE ASC');
    final tagMap = await _loadAllVideoTagIds(db);
    return rows.map((row) {
      final id = row['id'] as int;
      return VideoItem.fromMap(row, tagIds: tagMap[id] ?? const []);
    }).toList();
  }

  Future<Map<String, VideoItem>> getVideosByLocationMap(int locationId) async {
    final db = await database;
    final rows = await db.query(
      'videos',
      where: 'location_id = ?',
      whereArgs: [locationId],
    );
    return {
      for (final row in rows)
        row['file_path'] as String: VideoItem.fromMap(row),
    };
  }

  Future<Map<int, List<int>>> _loadAllVideoTagIds(Database db) async {
    final rows = await db.query('video_tags');
    final map = <int, List<int>>{};
    for (final row in rows) {
      final videoId = row['video_id'] as int;
      final tagId = row['tag_id'] as int;
      map.putIfAbsent(videoId, () => []).add(tagId);
    }
    return map;
  }

  /// Syncs the discovered videos for a location, preserving existing metadata,
  /// favorites, play counts, and tags for unchanged files.
  Future<List<VideoItem>> syncLocationVideos(
    int locationId,
    List<VideoItem> discovered,
  ) async {
    final db = await database;
    final existingByPath = await getVideosByLocationMap(locationId);
    final discoveredPaths = <String>{};
    final result = <VideoItem>[];

    await db.transaction((txn) async {
      for (final item in discovered) {
        discoveredPaths.add(item.filePath);
        final existing = existingByPath[item.filePath];
        if (existing == null) {
          final id = await txn.insert('videos', item.toMap());
          result.add(item.copyWith(id: id));
        } else {
          final fileChanged = existing.sizeBytes != item.sizeBytes ||
              existing.modifiedAt?.millisecondsSinceEpoch !=
                  item.modifiedAt?.millisecondsSinceEpoch;

          final merged = existing.copyWith(
            folderPath: item.folderPath,
            fileName: item.fileName,
            extension: item.extension,
            sizeBytes: item.sizeBytes,
            modifiedAt: item.modifiedAt,
            indexedAt: DateTime.now(),
            // Reset metadata only if file size/mtime changed.
            durationMs: fileChanged ? null : existing.durationMs,
            width: fileChanged ? null : existing.width,
            height: fileChanged ? null : existing.height,
            codec: fileChanged ? null : existing.codec,
            thumbnailPath: fileChanged ? null : existing.thumbnailPath,
            previewPaths: fileChanged ? const [] : existing.previewPaths,
          );

          await txn.update(
            'videos',
            merged.toMap(),
            where: 'id = ?',
            whereArgs: [existing.id],
          );
          result.add(merged);
        }
      }

      // Remove files that no longer exist on disk inside this location.
      for (final entry in existingByPath.entries) {
        if (!discoveredPaths.contains(entry.key) && entry.value.id != null) {
          await txn.delete(
            'videos',
            where: 'id = ?',
            whereArgs: [entry.value.id],
          );
        }
      }
    });

    return result;
  }

  Future<void> updateVideoMetadata({
    required int videoId,
    int? durationMs,
    int? width,
    int? height,
    String? codec,
    String? thumbnailPath,
    List<String>? previewPaths,
  }) async {
    final db = await database;
    final updates = <String, Object?>{};
    if (durationMs != null) updates['duration_ms'] = durationMs;
    if (width != null) updates['width'] = width;
    if (height != null) updates['height'] = height;
    if (codec != null) updates['codec'] = codec;
    if (thumbnailPath != null) updates['thumbnail_path'] = thumbnailPath;
    if (previewPaths != null) {
      updates['preview_paths_json'] =
          VideoItem(
            locationId: 0,
            filePath: '',
            folderPath: '',
            fileName: '',
            extension: '',
            sizeBytes: 0,
            previewPaths: previewPaths,
          ).toMap()['preview_paths_json'];
    }
    if (updates.isEmpty) return;

    await db.update(
      'videos',
      updates,
      where: 'id = ?',
      whereArgs: [videoId],
    );
  }

  Future<void> setVideoFavorite(int videoId, bool isFavorite) async {
    final db = await database;
    await db.update(
      'videos',
      {'is_favorite': isFavorite ? 1 : 0},
      where: 'id = ?',
      whereArgs: [videoId],
    );
  }

  Future<void> recordVideoPlayed(int videoId) async {
    final db = await database;
    await db.rawUpdate(
      'UPDATE videos SET last_played_at = ?, play_count = play_count + 1 WHERE id = ?',
      [DateTime.now().millisecondsSinceEpoch, videoId],
    );
  }

  Future<void> clearPlaybackHistory() async {
    final db = await database;
    await db.update('videos', {'last_played_at': null, 'play_count': 0});
  }

  Future<void> clearThumbnailReferences() async {
    final db = await database;
    await db.update(
      'videos',
      {'thumbnail_path': null, 'preview_paths_json': '[]'},
    );
  }

  // ---------------------------------------------------------------------------
  // Tags CRUD
  // ---------------------------------------------------------------------------

  Future<List<VideoTag>> getTags() async {
    final db = await database;
    final rows = await db.query('tags', orderBy: 'name COLLATE NOCASE ASC');
    return rows.map(VideoTag.fromMap).toList();
  }

  Future<VideoTag> createTag(String name, int colorValue) async {
    final db = await database;
    final id = await db.insert('tags', {
      'name': name.trim(),
      'color_value': colorValue,
    });
    return VideoTag(id: id, name: name.trim(), colorValue: colorValue);
  }

  Future<void> deleteTag(int tagId) async {
    final db = await database;
    await db.delete('tags', where: 'id = ?', whereArgs: [tagId]);
  }

  Future<void> setVideoTags(int videoId, List<int> tagIds) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.delete('video_tags', where: 'video_id = ?', whereArgs: [videoId]);
      for (final tagId in tagIds) {
        await txn.insert(
          'video_tags',
          {'video_id': videoId, 'tag_id': tagId},
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
      }
    });
  }

  // ---------------------------------------------------------------------------
  // Settings CRUD
  // ---------------------------------------------------------------------------

  Future<AppSettings> loadSettings() async {
    final db = await database;
    final rows = await db.query('settings');
    final map = {
      for (final row in rows) row['key'] as String: row['value'] as String,
    };

    ThemeMode themeMode = ThemeMode.light;
    if (map['theme_mode'] == 'dark') themeMode = ThemeMode.dark;
    if (map['theme_mode'] == 'system') themeMode = ThemeMode.system;

    PlayerPreference playerPref = PlayerPreference.integrated;
    if (map['player_preference'] == 'nativeSystem') {
      playerPref = PlayerPreference.nativeSystem;
    }

    ViewPerspective perspective = ViewPerspective.grid;
    if (map['default_perspective'] == 'list') {
      perspective = ViewPerspective.list;
    } else if (map['default_perspective'] == 'gallery') {
      perspective = ViewPerspective.gallery;
    }

    return AppSettings(
      themeMode: themeMode,
      playerPreference: playerPref,
      defaultPerspective: perspective,
      hoverScrubbingEnabled: map['hover_scrubbing'] != 'false',
      includeSubfoldersInView: map['include_subfolders'] != 'false',
    );
  }

  Future<void> saveSettings(AppSettings settings) async {
    final db = await database;
    final entries = <String, String>{
      'theme_mode': settings.themeMode.name,
      'player_preference': settings.playerPreference.name,
      'default_perspective': settings.defaultPerspective.name,
      'hover_scrubbing': settings.hoverScrubbingEnabled.toString(),
      'include_subfolders': settings.includeSubfoldersInView.toString(),
    };
    await db.transaction((txn) async {
      for (final entry in entries.entries) {
        await txn.insert(
          'settings',
          {'key': entry.key, 'value': entry.value},
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
    });
  }
}
