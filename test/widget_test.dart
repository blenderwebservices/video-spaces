import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'package:video_spaces/app.dart';
import 'package:video_spaces/core/constants.dart';
import 'package:video_spaces/core/utils/formatters.dart';
import 'package:video_spaces/models/scanned_location.dart';
import 'package:video_spaces/models/video_item.dart';
import 'package:video_spaces/services/database_service.dart';
import 'package:video_spaces/services/folder_tree_builder.dart';
import 'package:video_spaces/services/media_probe_service.dart';
import 'package:video_spaces/services/platform_service.dart';
import 'package:video_spaces/services/video_scanner_service.dart';
import 'package:video_spaces/state/library_controller.dart';

class _NoopMediaProbeService extends MediaProbeService {
  _NoopMediaProbeService({super.customCacheDirPath});

  @override
  Future<MediaProbeResult> probeVideo(
    VideoItem item, {
    bool generateHoverPreviews = true,
  }) async {
    return const MediaProbeResult(
      durationMs: 125000,
      width: 1920,
      height: 1080,
      codec: 'H264',
    );
  }
}

void main() {
  group('AppFormatters', () {
    test('formats durations, bytes, and resolution badges accurately', () {
      expect(AppFormatters.formatDuration(765000), '12:45');
      expect(AppFormatters.formatDuration(3661000), '1:01:01');
      expect(AppFormatters.formatDuration(null), '--:--');

      expect(AppFormatters.formatBytes(1024 * 1024 * 512), '512.0 MB');
      expect(AppFormatters.resolutionBadge(3840, 2160), '4K');
      expect(AppFormatters.resolutionBadge(1920, 1080), '1080p');
      expect(AppFormatters.resolutionBadge(1280, 720), '720p');
    });
  });

  group('FolderTreeBuilder (Immersive Tree)', () {
    test('only keeps folders containing videos and computes recursive counts', () {
      final location = ScannedLocation(
        id: 1,
        name: 'Disco Externo 2TB',
        rootPath: '/Volumes/Externo',
        createdAt: DateTime(2026, 1, 1),
      );

      final videos = [
        const VideoItem(
          id: 1,
          locationId: 1,
          filePath: '/Volumes/Externo/Vacaciones_2026/Playa/clip1.mp4',
          folderPath: '/Volumes/Externo/Vacaciones_2026/Playa',
          fileName: 'clip1.mp4',
          extension: '.mp4',
          sizeBytes: 1000,
        ),
        const VideoItem(
          id: 2,
          locationId: 1,
          filePath: '/Volumes/Externo/Vacaciones_2026/Playa/clip2.mkv',
          folderPath: '/Volumes/Externo/Vacaciones_2026/Playa',
          fileName: 'clip2.mkv',
          extension: '.mkv',
          sizeBytes: 2000,
        ),
        const VideoItem(
          id: 3,
          locationId: 1,
          filePath: '/Volumes/Externo/Vacaciones_2026/intro.mov',
          folderPath: '/Volumes/Externo/Vacaciones_2026',
          fileName: 'intro.mov',
          extension: '.mov',
          sizeBytes: 1500,
        ),
        const VideoItem(
          id: 4,
          locationId: 1,
          filePath: '/Volumes/Externo/root_video.mp4',
          folderPath: '/Volumes/Externo',
          fileName: 'root_video.mp4',
          extension: '.mp4',
          sizeBytes: 500,
        ),
      ];

      final tree = FolderTreeBuilder.buildForLocation(location, videos);
      expect(tree.length, 1);
      expect(tree.first.name, 'Vacaciones_2026');
      expect(tree.first.directVideoCount, 1);
      expect(tree.first.totalVideoCount, 3);
      expect(tree.first.children.length, 1);
      expect(tree.first.children.first.name, 'Playa');
      expect(tree.first.children.first.totalVideoCount, 2);
    });
  });

  group('VideoScannerService', () {
    test('discovers only valid video files and skips empty/hidden folders', () async {
      final tempDir = await Directory.systemTemp.createTemp('vs_scan_test_');
      try {
        // Valid video folders
        final mediaDir = Directory(p.join(tempDir.path, 'Proyectos', 'Camara'));
        await mediaDir.create(recursive: true);
        await File(p.join(mediaDir.path, 'toma1.mp4')).writeAsBytes([1, 2, 3]);
        await File(p.join(mediaDir.path, 'toma2.MKV')).writeAsBytes([4, 5, 6]);

        // Irrelevant files & folders
        final docsDir = Directory(p.join(tempDir.path, 'Documentos'));
        await docsDir.create(recursive: true);
        await File(p.join(docsDir.path, 'notas.txt')).writeAsString('hola');
        await Directory(p.join(tempDir.path, 'CarpetaVacia')).create();

        // Hidden directory should be skipped
        final hiddenDir = Directory(p.join(tempDir.path, '.git'));
        await hiddenDir.create();
        await File(p.join(hiddenDir.path, 'hidden.mp4')).writeAsBytes([9, 9]);

        final scanner = VideoScannerService();
        final found = await scanner.scanDirectory(
          locationId: 1,
          rootPath: tempDir.path,
          isCancelled: () => false,
        );

        expect(found.length, 2);
        expect(
          found.map((v) => v.fileName).toSet(),
          {'toma1.mp4', 'toma2.MKV'},
        );
      } finally {
        await tempDir.delete(recursive: true);
      }
    });
  });

  group('DatabaseService & LibraryController', () {
    test('persists locations, scans videos, toggles favorites, and filters search', () async {
      final tempDir = await Directory.systemTemp.createTemp('vs_db_test_');
      final mediaRoot = Directory(p.join(tempDir.path, 'MiBiblioteca'));
      await mediaRoot.create(recursive: true);
      await File(p.join(mediaRoot.path, 'viaje_4k.mp4')).writeAsBytes([1, 2, 3, 4]);
      final subDir = Directory(p.join(mediaRoot.path, 'Drone'));
      await subDir.create();
      await File(p.join(subDir.path, 'costa.mov')).writeAsBytes([1, 2, 3, 4, 5]);

      final db = DatabaseService(
        customDbPath: p.join(tempDir.path, 'test.db'),
        useFfi: true,
      );
      final controller = LibraryController(
        db: db,
        scanner: VideoScannerService(),
        mediaProbe: _NoopMediaProbeService(
          customCacheDirPath: p.join(tempDir.path, 'cache'),
        ),
        platform: PlatformService(),
        enableConnectivityPolling: false,
      );

      try {
        await controller.initialize();
        await controller.scanFolderPath(mediaRoot.path);

        expect(controller.locations.length, 1);
        expect(controller.allVideos.length, 2);
        expect(controller.folderTrees[controller.locations.first.id]!.length, 1);
        expect(
          controller.folderTrees[controller.locations.first.id]!.first.name,
          'Drone',
        );

        // Favorite toggle
        final firstVideo = controller.allVideos.first;
        await controller.toggleFavorite(firstVideo);
        controller.selectSection(NavSection.favorites);
        expect(controller.visibleVideos.length, 1);

        // Search filter by format
        controller.selectSection(NavSection.locations);
        controller.setSearchQuery('mov');
        expect(controller.visibleVideos.length, 1);
        expect(controller.visibleVideos.first.fileName, 'costa.mov');
      } finally {
        controller.dispose();
        await db.close();
        await tempDir.delete(recursive: true);
      }
    });
  });

  testWidgets('VideoSpacesApp renders TagSpaces-inspired desktop workspace', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final tempDir =
        (await tester.runAsync(() => Directory.systemTemp.createTemp('vs_ui_test_')))!;
    final db = DatabaseService(
      customDbPath: p.join(tempDir.path, 'ui.db'),
      useFfi: true,
    );
    final controller = LibraryController(
      db: db,
      scanner: VideoScannerService(),
      mediaProbe: _NoopMediaProbeService(
        customCacheDirPath: p.join(tempDir.path, 'cache'),
      ),
      platform: PlatformService(),
      enableConnectivityPolling: false,
    );

    await tester.runAsync(() => controller.initialize());
    await tester.pumpWidget(VideoSpacesApp(controller: controller));
    await tester.pumpAndSettle();

    expect(find.text('VideoSpaces'), findsOneWidget);
    expect(find.text('Escanear carpeta'), findsOneWidget);
    expect(find.text('UBICACIONES ESCANEADAS'), findsOneWidget);
    expect(find.text('Bienvenido a VideoSpaces'), findsOneWidget);

    await tester.runAsync(() async {
      controller.dispose();
      await db.close();
      await tempDir.delete(recursive: true);
    });
  });
}
