import 'dart:io';

import 'package:file_picker/file_picker.dart';

/// Platform abstraction layer for desktop (macOS/Windows) and future mobile
/// (Android/iOS) filesystem and native-app operations.
class PlatformService {
  static bool get isDesktop =>
      Platform.isMacOS || Platform.isWindows || Platform.isLinux;

  static bool get isMobile => Platform.isAndroid || Platform.isIOS;

  /// Opens the OS-native directory picker dialog.
  Future<String?> pickDirectory({String? dialogTitle}) async {
    final uri = await FilePicker.pickDirectory(
      dialogTitle: dialogTitle ?? 'Seleccionar carpeta para escanear',
    );
    if (uri == null) return null;
    if (uri.scheme == 'file') {
      return uri.toFilePath();
    }
    return uri.toString();
  }

  /// Checks whether a scanned root path (internal or external USB/HDD) is
  /// currently accessible/mounted.
  Future<bool> isPathConnected(String path) async {
    try {
      return await Directory(path).exists();
    } catch (_) {
      return false;
    }
  }

  /// Opens a video file in the operating system's default external player.
  Future<bool> openInNativePlayer(String filePath) async {
    try {
      if (Platform.isMacOS) {
        final result = await Process.run('open', [filePath]);
        return result.exitCode == 0;
      } else if (Platform.isWindows) {
        final result = await Process.run(
          'cmd',
          ['/c', 'start', '', filePath],
          runInShell: true,
        );
        return result.exitCode == 0;
      } else if (Platform.isLinux) {
        final result = await Process.run('xdg-open', [filePath]);
        return result.exitCode == 0;
      }
      return false;
    } catch (_) {
      return false;
    }
  }

  /// Reveals a file or folder in Finder (macOS) or Explorer (Windows).
  Future<bool> revealInFileManager(String targetPath, {bool isDirectory = false}) async {
    try {
      if (Platform.isMacOS) {
        final args = isDirectory ? [targetPath] : ['-R', targetPath];
        final result = await Process.run('open', args);
        return result.exitCode == 0;
      } else if (Platform.isWindows) {
        final args = isDirectory ? [targetPath] : ['/select,$targetPath'];
        final result = await Process.run('explorer', args);
        return result.exitCode == 0;
      } else if (Platform.isLinux) {
        final dirPath =
            isDirectory ? targetPath : File(targetPath).parent.path;
        final result = await Process.run('xdg-open', [dirPath]);
        return result.exitCode == 0;
      }
      return false;
    } catch (_) {
      return false;
    }
  }
}
