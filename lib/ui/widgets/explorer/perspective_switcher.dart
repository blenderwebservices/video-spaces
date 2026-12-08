import 'package:flutter/material.dart';

import '../../../core/constants.dart';
import '../../../core/theme/app_theme.dart';

/// Floating bottom-right selector to switch instantly between Grid, List,
/// and Immersive Gallery perspectives.
class PerspectiveSwitcher extends StatelessWidget {
  const PerspectiveSwitcher({
    super.key,
    required this.current,
    required this.onChanged,
  });

  final ViewPerspective current;
  final ValueChanged<ViewPerspective> onChanged;

  @override
  Widget build(BuildContext context) {
    final palette = VideoSpacesPalette.of(context);

    return Material(
      elevation: 6,
      shadowColor: Colors.black.withValues(alpha: 0.16),
      borderRadius: BorderRadius.circular(12),
      color: palette.canvasBg,
      child: Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: palette.border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _ModeButton(
              icon: Icons.grid_view_rounded,
              tooltip: 'Cuadrícula',
              selected: current == ViewPerspective.grid,
              onTap: () => onChanged(ViewPerspective.grid),
            ),
            const SizedBox(width: 2),
            _ModeButton(
              icon: Icons.view_list_rounded,
              tooltip: 'Lista detallada',
              selected: current == ViewPerspective.list,
              onTap: () => onChanged(ViewPerspective.list),
            ),
            const SizedBox(width: 2),
            _ModeButton(
              icon: Icons.photo_library_outlined,
              tooltip: 'Galería inmersiva',
              selected: current == ViewPerspective.gallery,
              onTap: () => onChanged(ViewPerspective.gallery),
            ),
          ],
        ),
      ),
    );
  }
}

class _ModeButton extends StatelessWidget {
  const _ModeButton({
    required this.icon,
    required this.tooltip,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = VideoSpacesPalette.of(context);

    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          width: 34,
          height: 32,
          decoration: BoxDecoration(
            color: selected ? palette.accentSoft : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Icon(
            icon,
            size: 18,
            color: selected ? palette.accent : palette.textSecondary,
          ),
        ),
      ),
    );
  }
}
