import 'dart:convert';
import '../core/utils/formatters.dart';

/// Represents an indexed local video file and its cached metadata/thumbnails.
class VideoItem {
  const VideoItem({
    this.id,
    required this.locationId,
    required this.filePath,
    required this.folderPath,
    required this.fileName,
    required this.extension,
    required this.sizeBytes,
    this.durationMs,
    this.width,
    this.height,
    this.codec,
    this.thumbnailPath,
    this.previewPaths = const [],
    this.modifiedAt,
    this.indexedAt,
    this.isFavorite = false,
    this.lastPlayedAt,
    this.playCount = 0,
    this.tagIds = const [],
  });

  final int? id;
  final int locationId;
  final String filePath;
  final String folderPath;
  final String fileName;
  final String extension;
  final int sizeBytes;
  final int? durationMs;
  final int? width;
  final int? height;
  final String? codec;
  final String? thumbnailPath;
  final List<String> previewPaths;
  final DateTime? modifiedAt;
  final DateTime? indexedAt;
  final bool isFavorite;
  final DateTime? lastPlayedAt;
  final int playCount;
  final List<int> tagIds;

  String get formatBadge => extension.replaceFirst('.', '').toUpperCase();

  String get resolutionBadge => AppFormatters.resolutionBadge(width, height);

  String get formattedDuration => AppFormatters.formatDuration(durationMs);

  String get formattedSize => AppFormatters.formatBytes(sizeBytes);

  bool get needsMetadataProbe =>
      durationMs == null || thumbnailPath == null || thumbnailPath!.isEmpty;

  VideoItem copyWith({
    int? id,
    int? locationId,
    String? filePath,
    String? folderPath,
    String? fileName,
    String? extension,
    int? sizeBytes,
    int? durationMs,
    int? width,
    int? height,
    String? codec,
    String? thumbnailPath,
    List<String>? previewPaths,
    DateTime? modifiedAt,
    DateTime? indexedAt,
    bool? isFavorite,
    DateTime? lastPlayedAt,
    int? playCount,
    List<int>? tagIds,
  }) {
    return VideoItem(
      id: id ?? this.id,
      locationId: locationId ?? this.locationId,
      filePath: filePath ?? this.filePath,
      folderPath: folderPath ?? this.folderPath,
      fileName: fileName ?? this.fileName,
      extension: extension ?? this.extension,
      sizeBytes: sizeBytes ?? this.sizeBytes,
      durationMs: durationMs ?? this.durationMs,
      width: width ?? this.width,
      height: height ?? this.height,
      codec: codec ?? this.codec,
      thumbnailPath: thumbnailPath ?? this.thumbnailPath,
      previewPaths: previewPaths ?? this.previewPaths,
      modifiedAt: modifiedAt ?? this.modifiedAt,
      indexedAt: indexedAt ?? this.indexedAt,
      isFavorite: isFavorite ?? this.isFavorite,
      lastPlayedAt: lastPlayedAt ?? this.lastPlayedAt,
      playCount: playCount ?? this.playCount,
      tagIds: tagIds ?? this.tagIds,
    );
  }

  Map<String, Object?> toMap() => {
        if (id != null) 'id': id,
        'location_id': locationId,
        'file_path': filePath,
        'folder_path': folderPath,
        'file_name': fileName,
        'extension': extension,
        'size_bytes': sizeBytes,
        'duration_ms': durationMs,
        'width': width,
        'height': height,
        'codec': codec,
        'thumbnail_path': thumbnailPath,
        'preview_paths_json': jsonEncode(previewPaths),
        'modified_at': modifiedAt?.millisecondsSinceEpoch,
        'indexed_at': indexedAt?.millisecondsSinceEpoch,
        'is_favorite': isFavorite ? 1 : 0,
        'last_played_at': lastPlayedAt?.millisecondsSinceEpoch,
        'play_count': playCount,
      };

  factory VideoItem.fromMap(
    Map<String, Object?> map, {
    List<int> tagIds = const [],
  }) {
    List<String> parsedPreviews = const [];
    final rawPreviews = map['preview_paths_json'] as String?;
    if (rawPreviews != null && rawPreviews.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawPreviews);
        if (decoded is List) {
          parsedPreviews = decoded.whereType<String>().toList();
        }
      } catch (_) {}
    }

    return VideoItem(
      id: map['id'] as int?,
      locationId: map['location_id'] as int,
      filePath: map['file_path'] as String,
      folderPath: map['folder_path'] as String,
      fileName: map['file_name'] as String,
      extension: map['extension'] as String,
      sizeBytes: (map['size_bytes'] as int?) ?? 0,
      durationMs: map['duration_ms'] as int?,
      width: map['width'] as int?,
      height: map['height'] as int?,
      codec: map['codec'] as String?,
      thumbnailPath: map['thumbnail_path'] as String?,
      previewPaths: parsedPreviews,
      modifiedAt: map['modified_at'] != null
          ? DateTime.fromMillisecondsSinceEpoch(map['modified_at'] as int)
          : null,
      indexedAt: map['indexed_at'] != null
          ? DateTime.fromMillisecondsSinceEpoch(map['indexed_at'] as int)
          : null,
      isFavorite: ((map['is_favorite'] as int?) ?? 0) == 1,
      lastPlayedAt: map['last_played_at'] != null
          ? DateTime.fromMillisecondsSinceEpoch(map['last_played_at'] as int)
          : null,
      playCount: (map['play_count'] as int?) ?? 0,
      tagIds: tagIds,
    );
  }
}
