import 'package:flutter/material.dart';

import '../../../core/constants.dart';
import '../../../core/theme/app_theme.dart';
import '../../../state/library_controller.dart';
import 'location_tree_section.dart';
import 'status_card.dart';

/// Left immersive sidebar inspired by TagSpaces.
class SidebarPanel extends StatelessWidget {
  const SidebarPanel({
    super.key,
    required this.controller,
    this.onNavigate,
  });

  final LibraryController controller;
  final VoidCallback? onNavigate;

  @override
  Widget build(BuildContext context) {
    final palette = VideoSpacesPalette.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      width: 280,
      decoration: BoxDecoration(
        color: palette.sidebarBg,
        border: Border(
          right: BorderSide(color: palette.border),
        ),
      ),
      child: Column(
        children: [
          // 1. Top Header: Logo, Version, Theme Toggle & "+ Escanear carpeta"
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(7),
                      child: Image.asset(
                        'assets/logo-videospaces-icon.png',
                        width: 28,
                        height: 28,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => Container(
                          width: 28,
                          height: 28,
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(
                              colors: [AppColors.accent, AppColors.accentHover],
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                            ),
                            borderRadius: BorderRadius.circular(7),
                          ),
                          child: const Icon(
                            Icons.play_arrow_rounded,
                            color: Colors.white,
                            size: 19,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 9),
                    Flexible(
                      child: Text(
                        AppConstants.appName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.3,
                          color: palette.textPrimary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: palette.border.withValues(alpha: 0.7),
                        borderRadius: BorderRadius.circular(5),
                      ),
                      child: Text(
                        AppConstants.appVersion,
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                          color: palette.textSecondary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Tooltip(
                      message: isDark
                          ? 'Cambiar a modo claro'
                          : 'Cambiar a modo oscuro',
                      child: IconButton(
                        onPressed: controller.toggleThemeMode,
                        visualDensity: VisualDensity.compact,
                        icon: Icon(
                          isDark
                              ? Icons.light_mode_outlined
                              : Icons.dark_mode_outlined,
                          size: 18,
                          color: palette.textSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                SizedBox(
                  height: 38,
                  child: FilledButton.icon(
                    onPressed: controller.scanProgress.isScanning
                        ? null
                        : () => controller.pickAndScanFolder(),
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.accent,
                      foregroundColor: Colors.white,
                      disabledBackgroundColor:
                          AppColors.accent.withValues(alpha: 0.45),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(9),
                      ),
                      elevation: 0,
                      textStyle: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: const Text('Escanear carpeta'),
                  ),
                ),
              ],
            ),
          ),

          Divider(height: 1, color: palette.border),

          // 2. Immersive Locations & Folder Tree
          Expanded(
            child: LocationTreeSection(
              controller: controller,
              onItemSelected: onNavigate,
            ),
          ),

          // 3. Fixed Bottom Status Card (Scan Progress / Library Stats)
          SidebarStatusCard(
            scanProgress: controller.scanProgress,
            totalVideos: controller.totalLibraryVideos,
            totalSizeBytes: controller.totalLibraryBytes,
            onCancelScan: controller.cancelScan,
            onRefreshDrives: () => controller.refreshConnectivity(),
          ),

          Divider(height: 1, color: palette.border),

          // 4. Bottom Navigation Dock
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 6, 6, 8),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                _DockTab(
                  icon: Icons.folder_copy_outlined,
                  activeIcon: Icons.folder_copy_rounded,
                  label: 'Ubicaciones',
                  selected: controller.activeSection == NavSection.locations,
                  onTap: () {
                    controller.selectSection(NavSection.locations);
                    onNavigate?.call();
                  },
                ),
                _DockTab(
                  icon: Icons.sell_outlined,
                  activeIcon: Icons.sell_rounded,
                  label: 'Etiquetas',
                  selected: controller.activeSection == NavSection.tags,
                  onTap: () {
                    controller.selectSection(NavSection.tags);
                    onNavigate?.call();
                  },
                ),
                _DockTab(
                  icon: Icons.favorite_border_rounded,
                  activeIcon: Icons.favorite_rounded,
                  label: 'Favoritos',
                  selected: controller.activeSection == NavSection.favorites,
                  onTap: () {
                    controller.selectSection(NavSection.favorites);
                    onNavigate?.call();
                  },
                ),
                _DockTab(
                  icon: Icons.history_rounded,
                  activeIcon: Icons.history_rounded,
                  label: 'Historial',
                  selected: controller.activeSection == NavSection.history,
                  onTap: () {
                    controller.selectSection(NavSection.history);
                    onNavigate?.call();
                  },
                ),
                _DockTab(
                  icon: Icons.tune_rounded,
                  activeIcon: Icons.tune_rounded,
                  label: 'Ajustes',
                  selected: controller.activeSection == NavSection.settings,
                  onTap: () {
                    controller.selectSection(NavSection.settings);
                    onNavigate?.call();
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _DockTab extends StatelessWidget {
  const _DockTab({
    required this.icon,
    required this.activeIcon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final IconData activeIcon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = VideoSpacesPalette.of(context);

    return Expanded(
      child: Tooltip(
        message: label,
        child: Material(
          color: selected ? palette.accentSoft : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(8),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    selected ? activeIcon : icon,
                    size: 17,
                    color: selected ? palette.accent : palette.textSecondary,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 9.5,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                      color: selected ? palette.accent : palette.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
