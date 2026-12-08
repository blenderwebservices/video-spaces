import 'package:intl/intl.dart';

/// Human-readable formatting helpers for video metadata and storage metrics.
class AppFormatters {
  static String formatDuration(int? durationMs) {
    if (durationMs == null || durationMs <= 0) return '--:--';
    final totalSeconds = (durationMs / 1000).round();
    final hours = totalSeconds ~/ 3600;
    final minutes = (totalSeconds % 3600) ~/ 60;
    final seconds = totalSeconds % 60;
    final mm = minutes.toString().padLeft(2, '0');
    final ss = seconds.toString().padLeft(2, '0');
    if (hours > 0) {
      return '$hours:$mm:$ss';
    }
    return '$mm:$ss';
  }

  static String formatBytes(int bytes) {
    if (bytes <= 0) return '0 B';
    const units = ['B', 'KB', 'MB', 'GB', 'TB'];
    var value = bytes.toDouble();
    var unitIndex = 0;
    while (value >= 1024 && unitIndex < units.length - 1) {
      value /= 1024;
      unitIndex++;
    }
    final decimals = unitIndex <= 1 ? 0 : (unitIndex == 2 ? 1 : 2);
    return '${value.toStringAsFixed(decimals)} ${units[unitIndex]}';
  }

  static String resolutionBadge(int? width, int? height) {
    if (width == null || height == null || width <= 0 || height <= 0) {
      return '';
    }
    final maxDim = width > height ? width : height;
    final minDim = width < height ? width : height;
    if (maxDim >= 7600 || minDim >= 4300) return '8K';
    if (maxDim >= 3800 || minDim >= 2100) return '4K';
    if (maxDim >= 2500 || minDim >= 1400) return '1440p';
    if (maxDim >= 1900 || minDim >= 1040) return '1080p';
    if (maxDim >= 1260 || minDim >= 700) return '720p';
    if (minDim >= 460) return '480p';
    return 'SD';
  }

  static String resolutionDimensions(int? width, int? height) {
    if (width == null || height == null || width <= 0 || height <= 0) {
      return '—';
    }
    return '${width}x$height';
  }

  static String formatDate(DateTime? date) {
    if (date == null) return '—';
    return DateFormat('dd/MM/yyyy HH:mm').format(date);
  }

  static String formatShortDate(DateTime? date) {
    if (date == null) return '—';
    return DateFormat('dd MMM yyyy').format(date);
  }
}
