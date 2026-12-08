import 'package:flutter/material.dart';

import '../../../core/constants.dart';
import '../../../core/theme/app_theme.dart';
import '../../../state/library_controller.dart';

/// Filter & tag management bar displayed above the video explorer when the
/// user selects the "Etiquetas/Filtros" dock tab.
class TagsFiltersBar extends StatelessWidget {
  const TagsFiltersBar({
    super.key,
    required this.controller,
  });

  final LibraryController controller;

  static const _resolutionOptions = ['4K', '1440p', '1080p', '720p', 'SD'];

  @override
  Widget build(BuildContext context) {
    final palette = VideoSpacesPalette.of(context);
    final hasActiveFilters = controller.filterTagId != null ||
        controller.filterExtension != null ||
        controller.filterResolution != null;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 12),
      decoration: BoxDecoration(
        color: palette.surfaceMuted,
        border: Border(bottom: BorderSide(color: palette.border)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Tags Row
          Row(
            children: [
              Text(
                'ETIQUETAS',
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.6,
                  color: palette.textSecondary,
                ),
              ),
              const SizedBox(width: 10),
              TextButton.icon(
                onPressed: () => _showCreateTagDialog(context),
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                icon: const Icon(Icons.add_rounded, size: 15),
                label: const Text('Nueva etiqueta', style: TextStyle(fontSize: 12)),
              ),
              const Spacer(),
              if (hasActiveFilters)
                TextButton(
                  onPressed: controller.clearFilters,
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: const Text(
                    'Limpiar filtros',
                    style: TextStyle(fontSize: 12),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              for (final tag in controller.tags)
                InputChip(
                  label: Text(tag.name, style: const TextStyle(fontSize: 12)),
                  avatar: CircleAvatar(
                    radius: 5,
                    backgroundColor: Color(tag.colorValue),
                  ),
                  selected: controller.filterTagId == tag.id,
                  selectedColor: Color(tag.colorValue).withValues(alpha: 0.2),
                  onPressed: () => controller.setTagFilter(tag.id),
                  onDeleted: () => controller.deleteTag(tag),
                  deleteIconColor: palette.textSecondary,
                  visualDensity: VisualDensity.compact,
                ),
            ],
          ),
          const SizedBox(height: 10),

          // Format & Resolution quick filter pills
          Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                'FORMATO:',
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.6,
                  color: palette.textSecondary,
                ),
              ),
              for (final ext in AppConstants.videoExtensions)
                FilterChip(
                  label: Text(
                    ext.replaceFirst('.', '').toUpperCase(),
                    style: const TextStyle(fontSize: 11.5),
                  ),
                  selected: controller.filterExtension == ext,
                  selectedColor: palette.accentSoft,
                  checkmarkColor: palette.accent,
                  visualDensity: VisualDensity.compact,
                  onSelected: (_) => controller.setExtensionFilter(ext),
                ),
              const SizedBox(width: 8),
              Text(
                'CALIDAD:',
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.6,
                  color: palette.textSecondary,
                ),
              ),
              for (final res in _resolutionOptions)
                FilterChip(
                  label: Text(res, style: const TextStyle(fontSize: 11.5)),
                  selected: controller.filterResolution == res,
                  selectedColor: palette.accentSoft,
                  checkmarkColor: palette.accent,
                  visualDensity: VisualDensity.compact,
                  onSelected: (_) => controller.setResolutionFilter(res),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _showCreateTagDialog(BuildContext context) async {
    final nameController = TextEditingController();
    const swatchColors = [
      0xFF10B981,
      0xFF3B82F6,
      0xFFF59E0B,
      0xFFEF4444,
      0xFF8B5CF6,
      0xFFEC4899,
      0xFF14B8A6,
    ];
    var selectedColor = swatchColors.first;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) => AlertDialog(
          title: const Text('Crear etiqueta'),
          content: SizedBox(
            width: 320,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: nameController,
                  autofocus: true,
                  decoration: const InputDecoration(
                    hintText: 'Ej. Drone, Documentales, B-Roll...',
                  ),
                ),
                const SizedBox(height: 14),
                const Text(
                  'Color',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 10,
                  children: swatchColors.map((hex) {
                    final active = selectedColor == hex;
                    return GestureDetector(
                      onTap: () => setState(() => selectedColor = hex),
                      child: Container(
                        width: 26,
                        height: 26,
                        decoration: BoxDecoration(
                          color: Color(hex),
                          shape: BoxShape.circle,
                          border: active
                              ? Border.all(color: Colors.black87, width: 2.5)
                              : null,
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () {
                if (nameController.text.trim().isNotEmpty) {
                  controller.createTag(nameController.text, selectedColor);
                }
                Navigator.of(ctx).pop();
              },
              child: const Text('Crear'),
            ),
          ],
        ),
      ),
    );
    nameController.dispose();
  }
}
