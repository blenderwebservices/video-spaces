import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';

import 'app.dart';
import 'services/database_service.dart';
import 'services/media_probe_service.dart';
import 'services/platform_service.dart';
import 'services/video_scanner_service.dart';
import 'state/library_controller.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();

  final controller = LibraryController(
    db: DatabaseService(),
    scanner: VideoScannerService(),
    mediaProbe: MediaProbeService(),
    platform: PlatformService(),
  );

  // Start loading persisted library immediately.
  controller.initialize();

  runApp(VideoSpacesApp(controller: controller));
}
