/// A root directory added by the user (internal disk, external HDD/SSD, USB/SD).
class ScannedLocation {
  const ScannedLocation({
    this.id,
    required this.name,
    required this.rootPath,
    required this.createdAt,
    this.lastScannedAt,
    this.isConnected = true,
    this.videoCount = 0,
    this.totalSizeBytes = 0,
    this.totalDurationMs = 0,
  });

  final int? id;
  final String name;
  final String rootPath;
  final DateTime createdAt;
  final DateTime? lastScannedAt;

  /// Runtime status — false when an external HDD/USB drive is unplugged.
  final bool isConnected;
  final int videoCount;
  final int totalSizeBytes;
  final int totalDurationMs;

  bool get isExternalDrive {
    final normalized = rootPath.toLowerCase();
    // macOS external mounts under /Volumes/, or Windows non-C drive letters.
    if (normalized.startsWith('/volumes/')) return true;
    if (normalized.length >= 2 &&
        normalized[1] == ':' &&
        !normalized.startsWith('c:')) {
      return true;
    }
    return false;
  }

  ScannedLocation copyWith({
    int? id,
    String? name,
    String? rootPath,
    DateTime? createdAt,
    DateTime? lastScannedAt,
    bool? isConnected,
    int? videoCount,
    int? totalSizeBytes,
    int? totalDurationMs,
  }) {
    return ScannedLocation(
      id: id ?? this.id,
      name: name ?? this.name,
      rootPath: rootPath ?? this.rootPath,
      createdAt: createdAt ?? this.createdAt,
      lastScannedAt: lastScannedAt ?? this.lastScannedAt,
      isConnected: isConnected ?? this.isConnected,
      videoCount: videoCount ?? this.videoCount,
      totalSizeBytes: totalSizeBytes ?? this.totalSizeBytes,
      totalDurationMs: totalDurationMs ?? this.totalDurationMs,
    );
  }

  Map<String, Object?> toMap() => {
        if (id != null) 'id': id,
        'name': name,
        'root_path': rootPath,
        'created_at': createdAt.millisecondsSinceEpoch,
        'last_scanned_at': lastScannedAt?.millisecondsSinceEpoch,
      };

  factory ScannedLocation.fromMap(Map<String, Object?> map) {
    return ScannedLocation(
      id: map['id'] as int?,
      name: map['name'] as String,
      rootPath: map['root_path'] as String,
      createdAt: DateTime.fromMillisecondsSinceEpoch(map['created_at'] as int),
      lastScannedAt: map['last_scanned_at'] != null
          ? DateTime.fromMillisecondsSinceEpoch(map['last_scanned_at'] as int)
          : null,
      videoCount: (map['video_count'] as int?) ?? 0,
      totalSizeBytes: (map['total_size_bytes'] as int?) ?? 0,
      totalDurationMs: (map['total_duration_ms'] as int?) ?? 0,
    );
  }
}
