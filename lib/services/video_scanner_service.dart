import 'dart:async';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../core/constants.dart';
import '../models/video_item.dart';

/// Asynchronous recursive filesystem scanner for local video files.
class VideoScannerService {
  /// Scans [rootPath] recursively for supported video files.
  ///
  /// Supports cooperative cancellation via [isCancelled] and reports live
  /// discovery counts via [onProgress].
  Future<List<VideoItem>> scanDirectory({
    required int locationId,
    required String rootPath,
    required bool Function() isCancelled,
    void Function(int discoveredCount, String currentFileName)? onProgress,
  }) async {
    final rootDir = Directory(rootPath);
    if (!await rootDir.exists()) {
      return const [];
    }

    final discovered = <VideoItem>[];
    final queue = <Directory>[rootDir];
    final visitedPaths = <String>{};

    while (queue.isNotEmpty) {
      if (isCancelled()) break;

      final currentDir = queue.removeLast();
      String canonicalDir;
      try {
        canonicalDir = await currentDir.resolveSymbolicLinks();
      } catch (_) {
        canonicalDir = p.normalize(currentDir.path);
      }
      if (!visitedPaths.add(canonicalDir)) {
        continue;
      }

      Stream<FileSystemEntity> entries;
      try {
        entries = currentDir.list(recursive: false, followLinks: false);
      } catch (_) {
        // Skip unreadable system/protected directories gracefully.
        continue;
      }

      try {
        await for (final entity in entries) {
          if (isCancelled()) break;

          final baseName = p.basename(entity.path);
          if (baseName.startsWith('.')) {
            continue;
          }

          if (entity is Directory) {
            if (!AppConstants.ignoredDirectoryNames.contains(baseName)) {
              queue.add(entity);
            }
          } else if (entity is File) {
            final ext = p.extension(baseName).toLowerCase();
            if (!AppConstants.videoExtensions.contains(ext)) {
              continue;
            }

            try {
              final stat = await entity.stat();
              if (stat.size <= 0) continue;

              final normalizedPath = p.normalize(entity.path);
              final folderPath = p.normalize(p.dirname(normalizedPath));

              discovered.add(
                VideoItem(
                  locationId: locationId,
                  filePath: normalizedPath,
                  folderPath: folderPath,
                  fileName: baseName,
                  extension: ext,
                  sizeBytes: stat.size,
                  modifiedAt: stat.modified,
                  indexedAt: DateTime.now(),
                ),
              );

              if (discovered.length % 5 == 0 || discovered.length == 1) {
                onProgress?.call(discovered.length, baseName);
                // Yield briefly to keep desktop/mobile UI animations at 60fps.
                await Future<void>.delayed(Duration.zero);
              }
            } catch (_) {
              // Ignore transient or unreadable files.
            }
          }
        }
      } catch (_) {
        // Ignore directory stream errors on restricted folders.
      }
    }

    onProgress?.call(discovered.length, '');
    return discovered;
  }
}
