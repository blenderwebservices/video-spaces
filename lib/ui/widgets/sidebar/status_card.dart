import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/formatters.dart';
import '../../../models/app_settings.dart';

/// Fixed bottom widget inside the left sidebar showing live scan progress
/// (with cancel button) or quick library stats when idle.
class SidebarStatusCard extends StatelessWidget {
  const SidebarStatusCard({
    super.key,
    required this.scanProgress,
    required this.totalVideos,
    required this.totalSizeBytes,
    required this.onCancelScan,
    required this.onRefreshDrives,
  });

  final ScanProgress scanProgress;
  final int totalVideos;
  final int totalSizeBytes;
  final VoidCallback onCancelScan;
  final VoidCallback onRefreshDrives;

  @override
  Widget build(BuildContext context) {
    final palette = VideoSpacesPalette.of(context);

    return Container(
      margin: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: palette.canvasBg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: palette.border),
      ),
      child: scanProgress.isScanning
          ? _buildScanningState(palette)
          : _buildIdleStats(palette),
    );
  }

  Widget _buildScanningState(VideoSpacesPalette palette) {
    final fraction = scanProgress.fraction;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: palette.accent,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                scanProgress.phaseLabel,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: palette.textPrimary,
                ),
              ),
            ),
            InkWell(
              onTap: scanProgress.isCancelling ? null : onCancelScan,
              borderRadius: BorderRadius.circular(4),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                child: Text(
                  'Cancelar',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: scanProgress.isCancelling
                        ? palette.textSecondary
                        : AppColors.danger,
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: fraction,
            minHeight: 5,
            backgroundColor: palette.sidebarBg,
            color: palette.accent,
          ),
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            Expanded(
              child: Text(
                scanProgress.currentFileName.isNotEmpty
                    ? scanProgress.currentFileName
                    : scanProgress.locationName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11, color: palette.textSecondary),
              ),
            ),
            const SizedBox(width: 6),
            Text(
              fraction != null
                  ? '${scanProgress.processedVideos}/${scanProgress.discoveredVideos}'
                  : '${scanProgress.discoveredVideos}',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: palette.textSecondary,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildIdleStats(VideoSpacesPalette palette) {
    return Row(
      children: [
        Container(
          width: 32,
          height: 32,
          decoration: BoxDecoration(
            color: palette.accentSoft,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Icon(
            Icons.video_library_outlined,
            size: 17,
            color: palette.accent,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '$totalVideos ${totalVideos == 1 ? 'video' : 'videos'}',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: palette.textPrimary,
                ),
              ),
              const SizedBox(height: 1),
              Text(
                '${AppFormatters.formatBytes(totalSizeBytes)} indexados',
                style: TextStyle(
                  fontSize: 11,
                  color: palette.textSecondary,
                ),
              ),
            ],
          ),
        ),
        Tooltip(
          message: 'Verificar discos conectados',
          child: IconButton(
            icon: Icon(
              Icons.refresh_rounded,
              size: 16,
              color: palette.textSecondary,
            ),
            visualDensity: VisualDensity.compact,
            onPressed: onRefreshDrives,
          ),
        ),
      ],
    );
  }
}
