import 'dart:io';

import 'package:flutter/material.dart';

import '../../../core/constants.dart';
import '../../../core/theme/app_theme.dart';
import '../../../state/library_controller.dart';

/// Top bar with sidebar toggle, navigation history (Back/Forward), clickable
/// breadcrumbs, centered Global Search (⌘K / Ctrl+K), and sort selector.
class ExplorerTopBar extends StatelessWidget {
  const ExplorerTopBar({
    super.key,
    required this.controller,
    required this.searchController,
    required this.searchFocusNode,
    required this.isDesktop,
    required this.onToggleSidebar,
    this.onPlayFolder,
  });

  final LibraryController controller;
  final TextEditingController searchController;
  final FocusNode searchFocusNode;
  final bool isDesktop;
  final VoidCallback onToggleSidebar;
  final VoidCallback? onPlayFolder;

  @override
  Widget build(BuildContext context) {
    final palette = VideoSpacesPalette.of(context);
    final shortcutLabel = Platform.isMacOS ? '⌘K' : 'Ctrl+K';

    return Container(
      height: 58,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(
        color: palette.canvasBg,
        border: Border(bottom: BorderSide(color: palette.border)),
      ),
      child: Row(
        children: [
          // Sidebar collapse/expand or mobile drawer button
          Tooltip(
            message: isDesktop
                ? (controller.sidebarCollapsed
                    ? 'Mostrar barra lateral'
                    : 'Ocultar barra lateral')
                : 'Abrir menú',
            child: IconButton(
              onPressed: onToggleSidebar,
              visualDensity: VisualDensity.compact,
              icon: Icon(
                isDesktop
                    ? Icons.view_sidebar_outlined
                    : Icons.menu_rounded,
                size: 19,
                color: palette.textSecondary,
              ),
            ),
          ),

          // History Back / Forward
          Tooltip(
            message: 'Atrás',
            child: IconButton(
              onPressed: controller.canGoBack ? controller.goBack : null,
              visualDensity: VisualDensity.compact,
              icon: Icon(
                Icons.arrow_back_ios_new_rounded,
                size: 15,
                color: controller.canGoBack
                    ? palette.textPrimary
                    : palette.border,
              ),
            ),
          ),
          Tooltip(
            message: 'Adelante',
            child: IconButton(
              onPressed: controller.canGoForward ? controller.goForward : null,
              visualDensity: VisualDensity.compact,
              icon: Icon(
                Icons.arrow_forward_ios_rounded,
                size: 15,
                color: controller.canGoForward
                    ? palette.textPrimary
                    : palette.border,
              ),
            ),
          ),

          const SizedBox(width: 8),

          // Breadcrumbs / Section Title
          Expanded(
            flex: 5,
            child: _buildTitleOrBreadcrumbs(palette),
          ),

          const SizedBox(width: 10),

          if (controller.activeSection != NavSection.settings &&
              controller.visibleVideos.isNotEmpty &&
              onPlayFolder != null) ...[
            Tooltip(
              message:
                  'Reproducir ${controller.visibleVideos.length} videos (${controller.sortBy.label})',
              child: FilledButton.icon(
                onPressed: onPlayFolder,
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.accent,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  minimumSize: const Size(0, 34),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                icon: const Icon(Icons.play_arrow_rounded, size: 17),
                label: Text(
                  'Reproducir (${controller.visibleVideos.length})',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
          ],

          // Centered Global Search Bar (Buscar ⌘K)
          if (controller.activeSection != NavSection.settings)
            Flexible(
              flex: 4,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 360),
                child: SizedBox(
                  height: 36,
                  child: TextField(
                    controller: searchController,
                    focusNode: searchFocusNode,
                    onChanged: controller.setSearchQuery,
                    style: TextStyle(fontSize: 13, color: palette.textPrimary),
                    decoration: InputDecoration(
                      hintText: 'Buscar por nombre, 4K, MP4...',
                      hintStyle: TextStyle(
                        fontSize: 12.5,
                        color: palette.textSecondary,
                      ),
                      prefixIcon: Icon(
                        Icons.search_rounded,
                        size: 17,
                        color: palette.textSecondary,
                      ),
                      suffixIcon: controller.searchQuery.isNotEmpty
                          ? IconButton(
                              onPressed: () {
                                searchController.clear();
                                controller.setSearchQuery('');
                              },
                              icon: Icon(
                                Icons.close_rounded,
                                size: 16,
                                color: palette.textSecondary,
                              ),
                            )
                          : Padding(
                              padding: const EdgeInsets.only(right: 8),
                              child: Center(
                                widthFactor: 1.0,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: palette.canvasBg,
                                    borderRadius: BorderRadius.circular(5),
                                    border: Border.all(color: palette.border),
                                  ),
                                  child: Text(
                                    shortcutLabel,
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w600,
                                      color: palette.textSecondary,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 0,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(18),
                        borderSide: BorderSide(color: palette.border),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(18),
                        borderSide: BorderSide(color: palette.border),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(18),
                        borderSide: BorderSide(
                          color: palette.accent,
                          width: 1.4,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),

          if (controller.activeSection != NavSection.settings &&
              controller.activeSection != NavSection.history) ...[
            const SizedBox(width: 8),
            PopupMenuButton<VideoSortBy>(
              tooltip: 'Ordenar videos',
              onSelected: controller.setSortBy,
              icon: Icon(
                Icons.sort_rounded,
                size: 19,
                color: palette.textSecondary,
              ),
              itemBuilder: (context) => VideoSortBy.values
                  .map((mode) => _sortItem(mode, mode.label))
                  .toList(),
            ),
          ],
        ],
      ),
    );
  }

  PopupMenuItem<VideoSortBy> _sortItem(VideoSortBy value, String label) {
    final active = controller.sortBy == value;
    return PopupMenuItem(
      value: value,
      child: Row(
        children: [
          Icon(
            active ? Icons.check_rounded : Icons.circle_outlined,
            size: 15,
            color: active ? AppColors.accent : Colors.transparent,
          ),
          const SizedBox(width: 8),
          Text(
            label,
            style: TextStyle(
              fontWeight: active ? FontWeight.w600 : FontWeight.w400,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTitleOrBreadcrumbs(VideoSpacesPalette palette) {
    switch (controller.activeSection) {
      case NavSection.locations:
        final crumbs = controller.breadcrumbs;
        if (crumbs.isEmpty) {
          return Text(
            'Explorador de Videos',
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: palette.textPrimary,
            ),
          );
        }

        final locId = controller.selectedLocationId;
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (var i = 0; i < crumbs.length; i++) ...[
                if (i > 0)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Icon(
                      Icons.chevron_right_rounded,
                      size: 16,
                      color: palette.textSecondary,
                    ),
                  ),
                InkWell(
                  borderRadius: BorderRadius.circular(6),
                  onTap: locId == null
                      ? null
                      : () => controller.selectFolder(locId, crumbs[i].path),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 4,
                    ),
                    child: Text(
                      crumbs[i].label,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: i == crumbs.length - 1
                            ? FontWeight.w600
                            : FontWeight.w400,
                        color: i == crumbs.length - 1
                            ? palette.textPrimary
                            : palette.textSecondary,
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        );

      case NavSection.tags:
        return Text(
          'Etiquetas y Filtros',
          style: TextStyle(
            fontSize: 14.5,
            fontWeight: FontWeight.w600,
            color: palette.textPrimary,
          ),
        );

      case NavSection.favorites:
        return Text(
          'Videos Favoritos',
          style: TextStyle(
            fontSize: 14.5,
            fontWeight: FontWeight.w600,
            color: palette.textPrimary,
          ),
        );

      case NavSection.history:
        return Text(
          'Historial de Reproducción',
          style: TextStyle(
            fontSize: 14.5,
            fontWeight: FontWeight.w600,
            color: palette.textPrimary,
          ),
        );

      case NavSection.settings:
        return Text(
          'Preferencias',
          style: TextStyle(
            fontSize: 14.5,
            fontWeight: FontWeight.w600,
            color: palette.textPrimary,
          ),
        );
    }
  }
}
