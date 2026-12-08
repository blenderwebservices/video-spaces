import 'package:flutter/material.dart';
import '../core/constants.dart';

/// Persisted application preferences.
class AppSettings {
  const AppSettings({
    this.themeMode = ThemeMode.light,
    this.playerPreference = PlayerPreference.integrated,
    this.defaultPerspective = ViewPerspective.grid,
    this.hoverScrubbingEnabled = true,
    this.includeSubfoldersInView = true,
  });

  final ThemeMode themeMode;
  final PlayerPreference playerPreference;
  final ViewPerspective defaultPerspective;
  final bool hoverScrubbingEnabled;
  final bool includeSubfoldersInView;

  AppSettings copyWith({
    ThemeMode? themeMode,
    PlayerPreference? playerPreference,
    ViewPerspective? defaultPerspective,
    bool? hoverScrubbingEnabled,
    bool? includeSubfoldersInView,
  }) {
    return AppSettings(
      themeMode: themeMode ?? this.themeMode,
      playerPreference: playerPreference ?? this.playerPreference,
      defaultPerspective: defaultPerspective ?? this.defaultPerspective,
      hoverScrubbingEnabled:
          hoverScrubbingEnabled ?? this.hoverScrubbingEnabled,
      includeSubfoldersInView:
          includeSubfoldersInView ?? this.includeSubfoldersInView,
    );
  }
}

/// Real-time scanning and thumbnail indexing progress reported to the UI.
class ScanProgress {
  const ScanProgress({
    required this.isScanning,
    this.locationName = '',
    this.phaseLabel = '',
    this.discoveredVideos = 0,
    this.processedVideos = 0,
    this.currentFileName = '',
    this.isCancelling = false,
  });

  static const idle = ScanProgress(isScanning: false);

  final bool isScanning;
  final String locationName;
  final String phaseLabel;
  final int discoveredVideos;
  final int processedVideos;
  final String currentFileName;
  final bool isCancelling;

  /// Null means indeterminate progress (while traversing directories).
  double? get fraction {
    if (!isScanning || discoveredVideos <= 0) return null;
    return (processedVideos / discoveredVideos).clamp(0.0, 1.0);
  }

  ScanProgress copyWith({
    bool? isScanning,
    String? locationName,
    String? phaseLabel,
    int? discoveredVideos,
    int? processedVideos,
    String? currentFileName,
    bool? isCancelling,
  }) {
    return ScanProgress(
      isScanning: isScanning ?? this.isScanning,
      locationName: locationName ?? this.locationName,
      phaseLabel: phaseLabel ?? this.phaseLabel,
      discoveredVideos: discoveredVideos ?? this.discoveredVideos,
      processedVideos: processedVideos ?? this.processedVideos,
      currentFileName: currentFileName ?? this.currentFileName,
      isCancelling: isCancelling ?? this.isCancelling,
    );
  }
}
