import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../../../models/folder_node.dart';
import '../../../models/scanned_location.dart';
import '../../../state/library_controller.dart';
import '../../dialogs/location_properties_dialog.dart';

/// Renders the "UBICACIONES ESCANEADAS" section and the immersive folder tree
/// (only displaying folders that contain at least one video).
class LocationTreeSection extends StatefulWidget {
  const LocationTreeSection({
    super.key,
    required this.controller,
    this.onItemSelected,
  });

  final LibraryController controller;
  final VoidCallback? onItemSelected;

  @override
  State<LocationTreeSection> createState() => _LocationTreeSectionState();
}

class _LocationTreeSectionState extends State<LocationTreeSection> {
  final Set<int> _expandedLocations = {};
  final Set<String> _expandedFolders = {};

  @override
  Widget build(BuildContext context) {
    final palette = VideoSpacesPalette.of(context);
    final locations = widget.controller.locations;

    // Auto-expand the currently selected location so its immersive tree is visible.
    final activeLocId = widget.controller.selectedLocationId;
    if (activeLocId != null && locations.any((l) => l.id == activeLocId)) {
      _expandedLocations.add(activeLocId);
    }

    if (locations.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'UBICACIONES ESCANEADAS',
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.7,
                color: palette.textSecondary,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'Aún no has agregado carpetas o discos externos. Usa "+ Escanear carpeta" para comenzar.',
              style: TextStyle(
                fontSize: 12,
                height: 1.45,
                color: palette.textSecondary,
              ),
            ),
          ],
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(10, 6, 10, 12),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(6, 4, 6, 8),
          child: Row(
            children: [
              Text(
                'UBICACIONES ESCANEADAS',
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.7,
                  color: palette.textSecondary,
                ),
              ),
              const Spacer(),
              Text(
                '${locations.length}',
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w600,
                  color: palette.textSecondary,
                ),
              ),
            ],
          ),
        ),
        for (final loc in locations) _buildLocationBlock(context, loc, palette),
      ],
    );
  }

  Widget _buildLocationBlock(
    BuildContext context,
    ScannedLocation loc,
    VideoSpacesPalette palette,
  ) {
    final locId = loc.id;
    if (locId == null) return const SizedBox.shrink();

    final children = widget.controller.folderTrees[locId] ?? const [];
    final isExpanded = _expandedLocations.contains(locId);
    final isSelectedRoot = widget.controller.selectedLocationId == locId &&
        widget.controller.selectedFolderPath == loc.rootPath;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Opacity(
          opacity: loc.isConnected ? 1.0 : 0.6,
          child: Material(
            color: isSelectedRoot ? palette.accentSoft : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
            child: InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () {
                widget.controller.selectLocation(loc);
                if (children.isNotEmpty) {
                  setState(() => _expandedLocations.add(locId));
                }
                widget.onItemSelected?.call();
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 7),
                child: Row(
                  children: [
                    GestureDetector(
                      onTap: children.isEmpty
                          ? null
                          : () {
                              setState(() {
                                if (isExpanded) {
                                  _expandedLocations.remove(locId);
                                } else {
                                  _expandedLocations.add(locId);
                                }
                              });
                            },
                      child: SizedBox(
                        width: 18,
                        height: 18,
                        child: children.isEmpty
                            ? const SizedBox.shrink()
                            : Icon(
                                isExpanded
                                    ? Icons.keyboard_arrow_down_rounded
                                    : Icons.keyboard_arrow_right_rounded,
                                size: 16,
                                color: palette.textSecondary,
                              ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Icon(
                      loc.isExternalDrive
                          ? Icons.storage_rounded
                          : Icons.work_outline_rounded,
                      size: 16,
                      color: isSelectedRoot
                          ? palette.accent
                          : (loc.isConnected
                              ? palette.textPrimary
                              : palette.textSecondary),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            loc.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: isSelectedRoot
                                  ? FontWeight.w600
                                  : FontWeight.w500,
                              color: isSelectedRoot
                                  ? palette.accent
                                  : palette.textPrimary,
                            ),
                          ),
                          if (!loc.isConnected)
                            Row(
                              children: [
                                Container(
                                  width: 6,
                                  height: 6,
                                  decoration: const BoxDecoration(
                                    color: AppColors.warning,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  'Desconectado',
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    color: palette.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: isSelectedRoot
                            ? palette.accent.withValues(alpha: 0.16)
                            : palette.border.withValues(alpha: 0.65),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        '${loc.videoCount}',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                          color: isSelectedRoot
                              ? palette.accent
                              : palette.textSecondary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 2),
                    PopupMenuButton<String>(
                      icon: Icon(
                        Icons.more_vert_rounded,
                        size: 16,
                        color: palette.textSecondary,
                      ),
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(
                        minWidth: 24,
                        minHeight: 24,
                      ),
                      tooltip: 'Opciones de ubicación',
                      onSelected: (action) =>
                          _handleLocationAction(context, loc, action),
                      itemBuilder: (context) => [
                        PopupMenuItem(
                          value: 'rescan',
                          enabled: loc.isConnected &&
                              !widget.controller.scanProgress.isScanning,
                          child: const Row(
                            children: [
                              Icon(Icons.sync_rounded, size: 16),
                              SizedBox(width: 8),
                              Text('Re-escanear'),
                            ],
                          ),
                        ),
                        PopupMenuItem(
                          value: 'reveal',
                          enabled: loc.isConnected,
                          child: const Row(
                            children: [
                              Icon(Icons.folder_open_rounded, size: 16),
                              SizedBox(width: 8),
                              Text('Abrir carpeta'),
                            ],
                          ),
                        ),
                        const PopupMenuItem(
                          value: 'properties',
                          child: Row(
                            children: [
                              Icon(Icons.info_outline_rounded, size: 16),
                              SizedBox(width: 8),
                              Text('Propiedades'),
                            ],
                          ),
                        ),
                        const PopupMenuDivider(),
                        const PopupMenuItem(
                          value: 'remove',
                          child: Row(
                            children: [
                              Icon(
                                Icons.link_off_rounded,
                                size: 16,
                                color: AppColors.danger,
                              ),
                              SizedBox(width: 8),
                              Text(
                                'Desvincular',
                                style: TextStyle(color: AppColors.danger),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (isExpanded && children.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 2, bottom: 4),
            child: Column(
              children: [
                for (final child in children)
                  _buildFolderNode(
                    context,
                    child,
                    depth: 1,
                    isConnected: loc.isConnected,
                    palette: palette,
                  ),
              ],
            ),
          ),
        const SizedBox(height: 2),
      ],
    );
  }

  Widget _buildFolderNode(
    BuildContext context,
    FolderNode node, {
    required int depth,
    required bool isConnected,
    required VideoSpacesPalette palette,
  }) {
    final isExpanded = _expandedFolders.contains(node.path);
    final isSelected = widget.controller.selectedLocationId == node.locationId &&
        widget.controller.selectedFolderPath == node.path;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Opacity(
          opacity: isConnected ? 1.0 : 0.55,
          child: Material(
            color: isSelected ? palette.accentSoft : Colors.transparent,
            borderRadius: BorderRadius.circular(7),
            child: InkWell(
              borderRadius: BorderRadius.circular(7),
              onTap: () {
                widget.controller.selectFolder(node.locationId, node.path);
                if (node.hasChildren) {
                  setState(() => _expandedFolders.add(node.path));
                }
                widget.onItemSelected?.call();
              },
              child: Padding(
                padding: EdgeInsets.fromLTRB(8.0 + depth * 14.0, 5.5, 8, 5.5),
                child: Row(
                  children: [
                    GestureDetector(
                      onTap: !node.hasChildren
                          ? null
                          : () {
                              setState(() {
                                if (isExpanded) {
                                  _expandedFolders.remove(node.path);
                                } else {
                                  _expandedFolders.add(node.path);
                                }
                              });
                            },
                      child: SizedBox(
                        width: 16,
                        height: 16,
                        child: node.hasChildren
                            ? Icon(
                                isExpanded
                                    ? Icons.keyboard_arrow_down_rounded
                                    : Icons.keyboard_arrow_right_rounded,
                                size: 15,
                                color: palette.textSecondary,
                              )
                            : const SizedBox.shrink(),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Icon(
                      isExpanded
                          ? Icons.folder_open_rounded
                          : Icons.folder_rounded,
                      size: 15,
                      color: isSelected
                          ? palette.accent
                          : palette.textSecondary,
                    ),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Text(
                        node.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight:
                              isSelected ? FontWeight.w600 : FontWeight.w400,
                          color: isSelected
                              ? palette.accent
                              : palette.textPrimary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      '(${node.totalVideoCount})',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w500,
                        color: isSelected
                            ? palette.accent
                            : palette.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (isExpanded && node.hasChildren)
          for (final child in node.children)
            _buildFolderNode(
              context,
              child,
              depth: depth + 1,
              isConnected: isConnected,
              palette: palette,
            ),
      ],
    );
  }

  Future<void> _handleLocationAction(
    BuildContext context,
    ScannedLocation loc,
    String action,
  ) async {
    switch (action) {
      case 'rescan':
        await widget.controller.rescanLocation(loc);
      case 'reveal':
        await widget.controller.platform
            .revealInFileManager(loc.rootPath, isDirectory: true);
      case 'properties':
        if (context.mounted) {
          await showDialog<void>(
            context: context,
            builder: (_) => LocationPropertiesDialog(location: loc),
          );
        }
      case 'remove':
        if (context.mounted) {
          final confirmed = await showDialog<bool>(
            context: context,
            builder: (ctx) => AlertDialog(
              title: const Text('Desvincular ubicación'),
              content: Text(
                '¿Quieres quitar "${loc.name}" de VideoSpaces? Los archivos en tu disco no serán eliminados.',
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(false),
                  child: const Text('Cancelar'),
                ),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.danger,
                  ),
                  onPressed: () => Navigator.of(ctx).pop(true),
                  child: const Text('Desvincular'),
                ),
              ],
            ),
          );
          if (confirmed == true) {
            await widget.controller.removeLocation(loc);
          }
        }
    }
  }
}
