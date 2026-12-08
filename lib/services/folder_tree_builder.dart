import 'package:path/path.dart' as p;

import '../models/folder_node.dart';
import '../models/scanned_location.dart';
import '../models/video_item.dart';

/// Builds the "Immersive Folder Tree" from indexed videos.
///
/// Only directories that directly or transitively contain at least one video
/// are included in the resulting tree, automatically hiding empty folders or
/// folders containing only unrelated files.
class FolderTreeBuilder {
  /// Builds child [FolderNode] trees for a given [location] based on its [videos].
  static List<FolderNode> buildForLocation(
    ScannedLocation location,
    List<VideoItem> videos,
  ) {
    final locationId = location.id;
    if (locationId == null) return const [];

    final normalizedRoot = p.normalize(location.rootPath);
    final rootBuilder = _MutableNode(
      name: location.name,
      path: normalizedRoot,
      locationId: locationId,
    );

    for (final video in videos) {
      if (video.locationId != locationId) continue;

      final normalizedFolder = p.normalize(video.folderPath);
      if (normalizedFolder == normalizedRoot) {
        rootBuilder.directVideoCount++;
        rootBuilder.totalVideoCount++;
        continue;
      }

      if (!p.isWithin(normalizedRoot, normalizedFolder)) {
        continue;
      }

      final rel = p.relative(normalizedFolder, from: normalizedRoot);
      if (rel.isEmpty || rel == '.') {
        rootBuilder.directVideoCount++;
        rootBuilder.totalVideoCount++;
        continue;
      }

      final segments = p.split(rel);
      rootBuilder.totalVideoCount++;

      var current = rootBuilder;
      var currentPath = normalizedRoot;
      for (var i = 0; i < segments.length; i++) {
        final segment = segments[i];
        currentPath = p.join(currentPath, segment);
        final child = current.children.putIfAbsent(
          segment,
          () => _MutableNode(
            name: segment,
            path: currentPath,
            locationId: locationId,
          ),
        );
        child.totalVideoCount++;
        if (i == segments.length - 1) {
          child.directVideoCount++;
        }
        current = child;
      }
    }

    return rootBuilder.toImmutableChildren();
  }
}

class _MutableNode {
  _MutableNode({
    required this.name,
    required this.path,
    required this.locationId,
  });

  final String name;
  final String path;
  final int locationId;
  int directVideoCount = 0;
  int totalVideoCount = 0;
  final Map<String, _MutableNode> children = {};

  List<FolderNode> toImmutableChildren() {
    final sorted = children.values.toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

    return sorted
        .where((node) => node.totalVideoCount > 0)
        .map(
          (node) => FolderNode(
            name: node.name,
            path: node.path,
            locationId: node.locationId,
            directVideoCount: node.directVideoCount,
            totalVideoCount: node.totalVideoCount,
            children: node.toImmutableChildren(),
          ),
        )
        .toList();
  }
}
