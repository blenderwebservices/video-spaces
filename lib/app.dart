import 'package:flutter/material.dart';

import 'core/constants.dart';
import 'core/theme/app_theme.dart';
import 'state/library_controller.dart';
import 'ui/screens/home_shell.dart';

class VideoSpacesApp extends StatelessWidget {
  const VideoSpacesApp({
    super.key,
    required this.controller,
  });

  final LibraryController controller;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        return MaterialApp(
          title: '${AppConstants.appName} Explorer',
          debugShowCheckedModeBanner: false,
          theme: AppTheme.light(),
          darkTheme: AppTheme.dark(),
          themeMode: controller.settings.themeMode,
          home: HomeShell(controller: controller),
        );
      },
    );
  }
}
