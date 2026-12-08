import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../models/video_item.dart';
import '../../models/video_tag.dart';

/// Dialog for assigning or unassigning tags on a video item.
class VideoTagsDialog extends StatefulWidget {
  const VideoTagsDialog({
    super.key,
    required this.video,
    required this.allTags,
    required this.onSave,
  });

  final VideoItem video;
  final List<VideoTag> allTags;
  final ValueChanged<List<int>> onSave;

  @override
  State<VideoTagsDialog> createState() => _VideoTagsDialogState();
}

class _VideoTagsDialogState extends State<VideoTagsDialog> {
  late Set<int> _selectedIds;

  @override
  void initState() {
    super.initState();
    _selectedIds = widget.video.tagIds.toSet();
  }

  @override
  Widget build(BuildContext context) {
    final palette = VideoSpacesPalette.of(context);

    return AlertDialog(
      title: Text(
        'Etiquetas — ${widget.video.fileName}',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 16),
      ),
      content: SizedBox(
        width: 360,
        child: widget.allTags.isEmpty
            ? Text(
                'No hay etiquetas creadas aún. Crea una desde la pestaña Etiquetas.',
                style: TextStyle(color: palette.textSecondary, fontSize: 13),
              )
            : Wrap(
                spacing: 8,
                runSpacing: 8,
                children: widget.allTags.map((tag) {
                  final id = tag.id;
                  if (id == null) return const SizedBox.shrink();
                  final isSelected = _selectedIds.contains(id);
                  final tagColor = Color(tag.colorValue);

                  return FilterChip(
                    label: Text(tag.name),
                    selected: isSelected,
                    selectedColor: tagColor.withValues(alpha: 0.2),
                    checkmarkColor: tagColor,
                    avatar: CircleAvatar(
                      radius: 5,
                      backgroundColor: tagColor,
                    ),
                    onSelected: (val) {
                      setState(() {
                        if (val) {
                          _selectedIds.add(id);
                        } else {
                          _selectedIds.remove(id);
                        }
                      });
                    },
                  );
                }).toList(),
              ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: () {
            widget.onSave(_selectedIds.toList());
            Navigator.of(context).pop();
          },
          child: const Text('Guardar'),
        ),
      ],
    );
  }
}
