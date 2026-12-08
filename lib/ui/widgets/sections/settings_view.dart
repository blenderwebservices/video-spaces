import 'package:flutter/material.dart';

import '../../../core/constants.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/formatters.dart';
import '../../../state/library_controller.dart';

/// Preferences panel for appearance, default player, hover scrubbing,
/// thumbnail cache management, and supported formats.
class SettingsView extends StatelessWidget {
  const SettingsView({
    super.key,
    required this.controller,
  });

  final LibraryController controller;

  @override
  Widget build(BuildContext context) {
    final palette = VideoSpacesPalette.of(context);
    final settings = controller.settings;

    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 700),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _SectionHeader(title: 'APARIENCIA', palette: palette),
                _SettingsCard(
                  palette: palette,
                  children: [
                    ListTile(
                      title: const Text('Tema de la interfaz'),
                      subtitle: const Text(
                        'Estética clara minimalista inspirada en TagSpaces o modo oscuro',
                      ),
                      trailing: SegmentedButton<ThemeMode>(
                        showSelectedIcon: false,
                        segments: const [
                          ButtonSegment(
                            value: ThemeMode.light,
                            label: Text('Claro'),
                            icon: Icon(Icons.light_mode_outlined, size: 16),
                          ),
                          ButtonSegment(
                            value: ThemeMode.dark,
                            label: Text('Oscuro'),
                            icon: Icon(Icons.dark_mode_outlined, size: 16),
                          ),
                        ],
                        selected: {
                          settings.themeMode == ThemeMode.dark
                              ? ThemeMode.dark
                              : ThemeMode.light,
                        },
                        onSelectionChanged: (values) {
                          controller.updateSettings(
                            settings.copyWith(themeMode: values.first),
                          );
                        },
                      ),
                    ),
                    Divider(height: 1, color: palette.border),
                    SwitchListTile(
                      title: const Text('Vista previa al pasar el cursor'),
                      subtitle: const Text(
                        'Activa Hover Scrubbing en las tarjetas de video',
                      ),
                      value: settings.hoverScrubbingEnabled,
                      activeThumbColor: AppColors.accent,
                      onChanged: (v) => controller.updateSettings(
                        settings.copyWith(hoverScrubbingEnabled: v),
                      ),
                    ),
                    Divider(height: 1, color: palette.border),
                    SwitchListTile(
                      title: const Text('Incluir subcarpetas en la vista'),
                      subtitle: const Text(
                        'Muestra videos de subcarpetas al seleccionar una carpeta padre',
                      ),
                      value: settings.includeSubfoldersInView,
                      activeThumbColor: AppColors.accent,
                      onChanged: (v) => controller.updateSettings(
                        settings.copyWith(includeSubfoldersInView: v),
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 22),
                _SectionHeader(title: 'REPRODUCCIÓN', palette: palette),
                _SettingsCard(
                  palette: palette,
                  children: [
                    ListTile(
                      title: const Text('Reproductor predeterminado'),
                      subtitle: const Text(
                        'Al hacer doble clic en un video',
                      ),
                      trailing: SegmentedButton<PlayerPreference>(
                        showSelectedIcon: false,
                        segments: const [
                          ButtonSegment(
                            value: PlayerPreference.integrated,
                            label: Text('Integrado'),
                          ),
                          ButtonSegment(
                            value: PlayerPreference.nativeSystem,
                            label: Text('Nativo SO'),
                          ),
                        ],
                        selected: {settings.playerPreference},
                        onSelectionChanged: (values) {
                          controller.updateSettings(
                            settings.copyWith(playerPreference: values.first),
                          );
                        },
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 22),
                _SectionHeader(title: 'CACHÉ Y ALMACENAMIENTO', palette: palette),
                _SettingsCard(
                  palette: palette,
                  children: [
                    ListTile(
                      title: const Text('Caché local de miniaturas'),
                      subtitle: Text(
                        'Uso actual: ${AppFormatters.formatBytes(controller.cacheSizeBytes)}',
                      ),
                      trailing: OutlinedButton.icon(
                        onPressed: () async {
                          await controller.clearThumbnailCache();
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text(
                                  'Caché de miniaturas limpiado. Re-escanea una ubicación para regenerarlas.',
                                ),
                              ),
                            );
                          }
                        },
                        icon: const Icon(Icons.cleaning_services_outlined, size: 16),
                        label: const Text('Limpiar caché'),
                      ),
                    ),
                    Divider(height: 1, color: palette.border),
                    ListTile(
                      title: const Text('Historial de reproducción'),
                      subtitle: const Text(
                        'Elimina el registro local de videos reproducidos recientemente',
                      ),
                      trailing: OutlinedButton.icon(
                        onPressed: () async {
                          await controller.clearHistory();
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('Historial de reproducción borrado.'),
                              ),
                            );
                          }
                        },
                        icon: const Icon(Icons.delete_outline_rounded, size: 16),
                        label: const Text('Borrar historial'),
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 22),
                _SectionHeader(title: 'FORMATOS SOPORTADOS', palette: palette),
                _SettingsCard(
                  palette: palette,
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: AppConstants.videoExtensions
                            .map(
                              (ext) => Chip(
                                label: Text(
                                  ext.toUpperCase(),
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                backgroundColor: palette.sidebarBg,
                                side: BorderSide(color: palette.border),
                              ),
                            )
                            .toList(),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({
    required this.title,
    required this.palette,
  });

  final String title;
  final VideoSpacesPalette palette;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 8),
      child: Text(
        title,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.7,
          color: palette.textSecondary,
        ),
      ),
    );
  }
}

class _SettingsCard extends StatelessWidget {
  const _SettingsCard({
    required this.palette,
    required this.children,
  });

  final VideoSpacesPalette palette;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: palette.canvasBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: palette.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(children: children),
    );
  }
}
