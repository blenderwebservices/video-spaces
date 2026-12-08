/// User-defined tag for organizing and filtering videos.
class VideoTag {
  const VideoTag({
    this.id,
    required this.name,
    required this.colorValue,
  });

  final int? id;
  final String name;
  final int colorValue;

  Map<String, Object?> toMap() => {
        if (id != null) 'id': id,
        'name': name,
        'color_value': colorValue,
      };

  factory VideoTag.fromMap(Map<String, Object?> map) {
    return VideoTag(
      id: map['id'] as int?,
      name: map['name'] as String,
      colorValue: (map['color_value'] as int?) ?? 0xFF10B981,
    );
  }
}
