/// Node in the immersive folder tree.
/// Only directories that directly or transitively contain at least one video
/// are represented in this tree.
class FolderNode {
  const FolderNode({
    required this.name,
    required this.path,
    required this.locationId,
    required this.directVideoCount,
    required this.totalVideoCount,
    this.children = const [],
  });

  final String name;
  final String path;
  final int locationId;
  final int directVideoCount;
  final int totalVideoCount;
  final List<FolderNode> children;

  bool get hasChildren => children.isNotEmpty;
}
