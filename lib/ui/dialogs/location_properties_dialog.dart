import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../models/scanned_location.dart';

/// Displays metadata and storage details for a scanned location.
class LocationPropertiesDialog extends StatelessWidget {
  const LocationPropertiesDialog({
    super.key,
    required this.location,
  });

  final ScannedLocation location;

  @override
  Widget build(BuildContext context) {
    final palette = VideoSpacesPalette.of(context);
    return AlertDialog(
      title: Row(
        children: [
          Icon(
            location.isExternalDrive ? Icons.usb_rounded : Icons.folder_rounded,
            color: palette.accent,
            size: 22,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              location.name,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _PropRow(label: 'Ruta', value: location.rootPath),
            const SizedBox(height: 10),
            _PropRow(
              label: 'Estado',
              value: location.isConnected ? 'Conectado' : 'Desconectado',
              valueColor:
                  location.isConnected ? palette.accent : AppColors.warning,
            ),
            const SizedBox(height: 10),
            _PropRow(
              label: 'Tipo de unidad',
              value: location.isExternalDrive
                  ? 'Unidad externa / USB'
                  : 'Almacenamiento local',
            ),
            const SizedBox(height: 10),
            _PropRow(
              label: 'Videos indexados',
              value: '${location.videoCount}',
            ),
            const SizedBox(height: 10),
            _PropRow(
              label: 'Duración total',
              value: AppFormatters.formatDuration(
                location.totalDurationMs > 0 ? location.totalDurationMs : null,
              ),
            ),
            const SizedBox(height: 10),
            _PropRow(
              label: 'Espacio total',
              value: AppFormatters.formatBytes(location.totalSizeBytes),
            ),
            const SizedBox(height: 10),
            _PropRow(
              label: 'Agregada el',
              value: AppFormatters.formatDate(location.createdAt),
            ),
            const SizedBox(height: 10),
            _PropRow(
              label: 'Último escaneo',
              value: AppFormatters.formatDate(location.lastScannedAt),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cerrar'),
        ),
      ],
    );
  }
}

class _PropRow extends StatelessWidget {
  const _PropRow({
    required this.label,
    required this.value,
    this.valueColor,
  });

  final String label;
  final String value;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    final palette = VideoSpacesPalette.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 130,
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: palette.textSecondary,
            ),
          ),
        ),
        Expanded(
          child: SelectableText(
            value,
            style: TextStyle(
              fontSize: 13,
              color: valueColor ?? palette.textPrimary,
            ),
          ),
        ),
      ],
    );
  }
}
