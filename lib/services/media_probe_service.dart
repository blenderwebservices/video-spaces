import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:media_kit/media_kit.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../core/constants.dart';
import '../models/video_item.dart';

/// Result of probing a video file for metadata and cached preview frames.
class MediaProbeResult {
  const MediaProbeResult({
    this.durationMs,
    this.width,
    this.height,
    this.codec,
    this.thumbnailPath,
    this.previewPaths = const [],
  });

  final int? durationMs;
  final int? width;
  final int? height;
  final String? codec;
  final String? thumbnailPath;
  final List<String> previewPaths;
}

/// Extracts video metadata and generates cached thumbnails + hover-scrubbing
/// keyframes.
///
/// Strategy:
/// 1. If system `ffmpeg` and `ffprobe` are available on desktop, uses them for
///    ultrafast WebP thumbnail generation.
/// 2. Otherwise automatically falls back to `media_kit` (embedded libmpv/FFmpeg),
///    requiring zero external system dependencies across macOS, Windows,
///    Android, and iOS.
class MediaProbeService {
  MediaProbeService({this.customCacheDirPath});

  final String? customCacheDirPath;

  Directory? _cacheDir;
  String? _ffmpegPath;
  String? _ffprobePath;
  bool _checkedSystemBinaries = false;
  Player? _headlessPlayer;

  Future<Directory> getCacheDirectory() async {
    if (_cacheDir != null && _cacheDir!.existsSync()) return _cacheDir!;
    if (customCacheDirPath != null) {
      _cacheDir = Directory(customCacheDirPath!);
    } else {
      final baseDir = await getApplicationSupportDirectory();
      _cacheDir = Directory(p.join(baseDir.path, 'thumbnails_cache'));
    }
    if (!_cacheDir!.existsSync()) {
      _cacheDir!.createSync(recursive: true);
    }
    return _cacheDir!;
  }

  /// Calculates total disk usage (in bytes) of the cached thumbnails.
  Future<int> getCacheSizeBytes() async {
    final dir = await getCacheDirectory();
    if (!dir.existsSync()) return 0;
    var total = 0;
    await for (final entity in dir.list(recursive: true, followLinks: false)) {
      if (entity is File) {
        try {
          total += await entity.length();
        } catch (_) {}
      }
    }
    return total;
  }

  /// Deletes all generated cached thumbnails and hover-scrub preview frames.
  Future<void> clearCache() async {
    final dir = await getCacheDirectory();
    if (dir.existsSync()) {
      await for (final entity in dir.list(recursive: false, followLinks: false)) {
        try {
          await entity.delete(recursive: true);
        } catch (_) {}
      }
    }
  }

  Future<void> _detectSystemBinaries() async {
    if (_checkedSystemBinaries) return;
    _checkedSystemBinaries = true;

    if (!Platform.isMacOS && !Platform.isWindows && !Platform.isLinux) {
      return;
    }

    _ffmpegPath = await _findExecutable('ffmpeg');
    _ffprobePath = await _findExecutable('ffprobe');
  }

  Future<String?> _findExecutable(String name) async {
    final candidates = <String>[
      name,
      if (Platform.isMacOS) ...[
        '/opt/homebrew/bin/$name',
        '/usr/local/bin/$name',
      ],
    ];

    for (final candidate in candidates) {
      try {
        final result = await Process.run(candidate, ['-version']);
        if (result.exitCode == 0) return candidate;
      } catch (_) {}
    }
    return null;
  }

  String _cacheKey(VideoItem item) {
    final raw =
        '${item.filePath}|${item.sizeBytes}|${item.modifiedAt?.millisecondsSinceEpoch ?? 0}';
    return sha1.convert(utf8.encode(raw)).toString();
  }

  /// Probes metadata and generates thumbnail + hover-scrubbing previews.
  Future<MediaProbeResult> probeVideo(
    VideoItem item, {
    bool generateHoverPreviews = true,
  }) async {
    if (!File(item.filePath).existsSync()) {
      return const MediaProbeResult();
    }

    await _detectSystemBinaries();
    final cacheDir = await getCacheDirectory();
    final key = _cacheKey(item);

    if (_ffprobePath != null && _ffmpegPath != null) {
      final result = await _probeWithFfmpeg(
        item: item,
        cacheDir: cacheDir,
        key: key,
        generateHoverPreviews: generateHoverPreviews,
      );
      if (result.durationMs != null || result.thumbnailPath != null) {
        return result;
      }
    }

    return _probeWithMediaKit(
      item: item,
      cacheDir: cacheDir,
      key: key,
      generateHoverPreviews: generateHoverPreviews,
    );
  }

  Future<MediaProbeResult> _probeWithFfmpeg({
    required VideoItem item,
    required Directory cacheDir,
    required String key,
    required bool generateHoverPreviews,
  }) async {
    int? durationMs;
    int? width;
    int? height;
    String? codec;

    try {
      final probe = await Process.run(_ffprobePath!, [
        '-v',
        'quiet',
        '-print_format',
        'json',
        '-show_format',
        '-show_streams',
        item.filePath,
      ]);

      if (probe.exitCode == 0) {
        final data = jsonDecode(probe.stdout as String) as Map<String, dynamic>;
        final format = data['format'] as Map<String, dynamic>?;
        final durationStr = format?['duration']?.toString();
        if (durationStr != null) {
          final secs = double.tryParse(durationStr);
          if (secs != null && secs > 0) {
            durationMs = (secs * 1000).round();
          }
        }

        final streams = data['streams'] as List<dynamic>? ?? const [];
        for (final s in streams) {
          if (s is Map<String, dynamic> && s['codec_type'] == 'video') {
            width = s['width'] as int?;
            height = s['height'] as int?;
            codec = (s['codec_name'] as String?)?.toUpperCase();
            break;
          }
        }
      }
    } catch (_) {}

    final durationSec = (durationMs ?? 10000) / 1000.0;
    final mainThumbPath = p.join(cacheDir.path, '${key}_main.webp');
    String? savedMainThumb;

    if (File(mainThumbPath).existsSync()) {
      savedMainThumb = mainThumbPath;
    } else {
      final seekSec = (durationSec * 0.15).clamp(0.0, durationSec > 1 ? durationSec - 0.5 : 0.0);
      final ok = await _extractFfmpegFrame(
        inputPath: item.filePath,
        outputPath: mainThumbPath,
        seekSeconds: seekSec,
        maxWidth: 480,
      );
      if (ok) savedMainThumb = mainThumbPath;
    }

    final previewPaths = <String>[];
    if (generateHoverPreviews && durationSec >= 2.0) {
      const count = AppConstants.hoverPreviewFrameCount;
      for (var i = 0; i < count; i++) {
        final ratio = (i + 0.5) / count;
        final previewFile = p.join(cacheDir.path, '${key}_p$i.webp');
        if (File(previewFile).existsSync()) {
          previewPaths.add(previewFile);
          continue;
        }
        final ok = await _extractFfmpegFrame(
          inputPath: item.filePath,
          outputPath: previewFile,
          seekSeconds: durationSec * ratio,
          maxWidth: 360,
        );
        if (ok) previewPaths.add(previewFile);
      }
    }

    return MediaProbeResult(
      durationMs: durationMs,
      width: width,
      height: height,
      codec: codec,
      thumbnailPath: savedMainThumb,
      previewPaths: previewPaths,
    );
  }

  Future<bool> _extractFfmpegFrame({
    required String inputPath,
    required String outputPath,
    required double seekSeconds,
    required int maxWidth,
  }) async {
    try {
      final result = await Process.run(_ffmpegPath!, [
        '-y',
        '-ss',
        seekSeconds.toStringAsFixed(2),
        '-i',
        inputPath,
        '-vframes',
        '1',
        '-vf',
        'scale=$maxWidth:-2',
        '-q:v',
        '72',
        outputPath,
      ]);
      return result.exitCode == 0 && File(outputPath).existsSync();
    } catch (_) {
      return false;
    }
  }

  /// Embedded cross-platform extraction using `media_kit` (libmpv).
  Future<MediaProbeResult> _probeWithMediaKit({
    required VideoItem item,
    required Directory cacheDir,
    required String key,
    required bool generateHoverPreviews,
  }) async {
    try {
      _headlessPlayer ??= Player(
        configuration: const PlayerConfiguration(
          muted: true,
        ),
      );
      final player = _headlessPlayer!;

      await player.setVolume(0);
      await player.open(Media(item.filePath), play: false);

      // Wait briefly for duration and video parameters to settle.
      Duration duration = player.state.duration;
      if (duration == Duration.zero) {
        try {
          duration = await player.stream.duration
              .firstWhere((d) => d > Duration.zero)
              .timeout(const Duration(seconds: 4));
        } catch (_) {
          duration = player.state.duration;
        }
      }

      VideoParams params = player.state.videoParams;
      if (params.w == null || params.h == null) {
        try {
          params = await player.stream.videoParams
              .firstWhere((vp) => (vp.w ?? 0) > 0 && (vp.h ?? 0) > 0)
              .timeout(const Duration(seconds: 2));
        } catch (_) {
          params = player.state.videoParams;
        }
      }

      final durationMs =
          duration > Duration.zero ? duration.inMilliseconds : null;
      final width = params.dw ?? params.w;
      final height = params.dh ?? params.h;
      final codec = player.state.track.video.codec?.toUpperCase();

      // Main thumbnail capture
      final mainThumbPath = p.join(cacheDir.path, '${key}_main.jpg');
      String? savedMainThumb;

      if (File(mainThumbPath).existsSync()) {
        savedMainThumb = mainThumbPath;
      } else {
        if (durationMs != null && durationMs > 1500) {
          await player.seek(Duration(milliseconds: (durationMs * 0.15).round()));
          await Future<void>.delayed(const Duration(milliseconds: 180));
        }
        final bytes = await player.screenshot(format: 'image/jpeg');
        if (bytes != null && bytes.isNotEmpty) {
          await File(mainThumbPath).writeAsBytes(bytes, flush: true);
          savedMainThumb = mainThumbPath;
        }
      }

      // Hover-scrubbing preview strip
      final previewPaths = <String>[];
      if (generateHoverPreviews && durationMs != null && durationMs >= 2000) {
        const count = AppConstants.hoverPreviewFrameCount;
        for (var i = 0; i < count; i++) {
          final previewFile = p.join(cacheDir.path, '${key}_p$i.jpg');
          if (File(previewFile).existsSync()) {
            previewPaths.add(previewFile);
            continue;
          }
          final ratio = (i + 0.5) / count;
          await player.seek(Duration(milliseconds: (durationMs * ratio).round()));
          await Future<void>.delayed(const Duration(milliseconds: 140));
          final bytes = await player.screenshot(format: 'image/jpeg');
          if (bytes != null && bytes.isNotEmpty) {
            await File(previewFile).writeAsBytes(bytes, flush: true);
            previewPaths.add(previewFile);
          }
        }
      }

      await player.stop();

      return MediaProbeResult(
        durationMs: durationMs,
        width: width,
        height: height,
        codec: codec,
        thumbnailPath: savedMainThumb,
        previewPaths: previewPaths,
      );
    } catch (_) {
      return const MediaProbeResult();
    }
  }

  Future<void> dispose() async {
    await _headlessPlayer?.dispose();
    _headlessPlayer = null;
  }
}
