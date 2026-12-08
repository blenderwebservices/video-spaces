import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../models/video_item.dart';
import '../../state/library_controller.dart';
import '../dialogs/video_tags_dialog.dart';

/// Integrated minimalist video player powered by `media_kit` (libmpv/FFmpeg)
/// with ordered folder playlist playback, playback speed controls, frame
/// capture, and native-player handoff.
class VideoPlayerScreen extends StatefulWidget {
  const VideoPlayerScreen({
    super.key,
    required this.video,
    required this.controller,
    this.playlist = const [],
    this.initialIndex = 0,
    this.sortOrderLabel = '',
  });

  final VideoItem video;
  final LibraryController controller;
  final List<VideoItem> playlist;
  final int initialIndex;
  final String sortOrderLabel;

  @override
  State<VideoPlayerScreen> createState() => _VideoPlayerScreenState();
}

class _VideoPlayerScreenState extends State<VideoPlayerScreen> {
  late final Player _player;
  late final VideoController _videoController;
  final FocusNode _focusNode = FocusNode();

  late final List<VideoItem> _queue;
  late int _currentIndex;
  bool _autoNext = true;

  bool _isPlaying = false;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  double _volume = 100.0;
  double _rate = 1.0;
  bool _muted = false;
  bool _capturingFrame = false;

  final List<StreamSubscription<dynamic>> _subs = [];

  static const _speeds = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0];

  VideoItem get _currentVideo => _queue[_currentIndex];

  @override
  void initState() {
    super.initState();
    _queue = widget.playlist.isNotEmpty ? widget.playlist : [widget.video];
    _currentIndex = widget.initialIndex.clamp(0, _queue.length - 1);
    _player = Player();
    _videoController = VideoController(_player);

    _subs.addAll([
      _player.stream.playing.listen((v) {
        if (mounted) setState(() => _isPlaying = v);
      }),
      _player.stream.position.listen((v) {
        if (mounted) setState(() => _position = v);
      }),
      _player.stream.duration.listen((v) {
        if (mounted) setState(() => _duration = v);
      }),
      _player.stream.volume.listen((v) {
        if (mounted) setState(() => _volume = v);
      }),
      _player.stream.rate.listen((v) {
        if (mounted) setState(() => _rate = v);
      }),
      _player.stream.completed.listen((done) {
        if (done && _autoNext && _currentIndex + 1 < _queue.length) {
          _openQueueIndex(_currentIndex + 1);
        }
      }),
    ]);

    _openQueueIndex(_currentIndex);
  }

  void _openQueueIndex(int index) {
    if (index < 0 || index >= _queue.length) return;
    setState(() {
      _currentIndex = index;
      _position = Duration.zero;
    });
    final target = _queue[index];
    widget.controller.recordVideoPlayed(target);
    _player.open(Media(target.filePath));
  }

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    _focusNode.dispose();
    _player.dispose();
    super.dispose();
  }

  VideoItem get _liveVideo {
    return widget.controller.allVideos
            .where((v) => v.id == _currentVideo.id)
            .firstOrNull ??
        _currentVideo;
  }

  Future<void> _captureFrame() async {
    if (_capturingFrame) return;
    setState(() => _capturingFrame = true);
    try {
      final bytes = await _player.screenshot(format: 'image/png');
      if (bytes == null || bytes.isEmpty) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('No se pudo capturar el fotograma.')),
          );
        }
        return;
      }

      final baseDir = await getDownloadsDirectory() ??
          await getApplicationDocumentsDirectory();
      final capturesDir = Directory(p.join(baseDir.path, 'VideoSpaces Captures'));
      if (!capturesDir.existsSync()) {
        capturesDir.createSync(recursive: true);
      }

      final baseName = p.basenameWithoutExtension(_currentVideo.fileName);
      final stamp = DateTime.now().millisecondsSinceEpoch;
      final outPath = p.join(capturesDir.path, '${baseName}_frame_$stamp.png');
      await File(outPath).writeAsBytes(bytes, flush: true);

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Fotograma guardado en ${p.basename(outPath)}'),
            action: SnackBarAction(
              label: 'Mostrar',
              onPressed: () =>
                  widget.controller.platform.revealInFileManager(outPath),
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _capturingFrame = false);
    }
  }

  void _seekRelative(int deltaSeconds) {
    final targetMs = (_position.inMilliseconds + deltaSeconds * 1000)
        .clamp(0, _duration.inMilliseconds);
    _player.seek(Duration(milliseconds: targetMs));
  }

  @override
  Widget build(BuildContext context) {
    final maxMs = _duration.inMilliseconds > 0
        ? _duration.inMilliseconds.toDouble()
        : 1.0;
    final posMs = _position.inMilliseconds.toDouble().clamp(0.0, maxMs);

    return KeyboardListener(
      focusNode: _focusNode,
      autofocus: true,
      onKeyEvent: (event) {
        if (event is! KeyDownEvent) return;
        if (event.logicalKey == LogicalKeyboardKey.space) {
          _player.playOrPause();
        } else if (event.logicalKey == LogicalKeyboardKey.escape) {
          Navigator.of(context).maybePop();
        } else if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
          _seekRelative(10);
        } else if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
          _seekRelative(-10);
        }
      },
      child: Scaffold(
        backgroundColor: const Color(0xFF0A0C10),
        body: SafeArea(
          child: Column(
            children: [
              // Minimalist Top Bar
              AnimatedBuilder(
                animation: widget.controller,
                builder: (context, _) {
                  final live = _liveVideo;
                  return Container(
                    height: 54,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    color: const Color(0xFF111318),
                    child: Row(
                      children: [
                        IconButton(
                          tooltip: 'Volver al explorador (Esc)',
                          onPressed: () => Navigator.of(context).pop(),
                          icon: const Icon(
                            Icons.arrow_back_rounded,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                live.fileName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Text(
                                [
                                  if (_queue.length > 1)
                                    'Video ${_currentIndex + 1} de ${_queue.length}${widget.sortOrderLabel.isNotEmpty ? ' • ${widget.sortOrderLabel}' : ''}',
                                  if (live.resolutionBadge.isNotEmpty)
                                    live.resolutionBadge,
                                  live.formatBadge,
                                  live.formattedSize,
                                ].join(' • '),
                                style: const TextStyle(
                                  color: Color(0xFF9CA3AF),
                                  fontSize: 11.5,
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: live.isFavorite
                              ? 'Quitar de favoritos'
                              : 'Agregar a favoritos',
                          onPressed: () =>
                              widget.controller.toggleFavorite(live),
                          icon: Icon(
                            live.isFavorite
                                ? Icons.favorite_rounded
                                : Icons.favorite_border_rounded,
                            color: live.isFavorite
                                ? const Color(0xFFFF4D6D)
                                : Colors.white70,
                          ),
                        ),
                        IconButton(
                          tooltip: 'Etiquetas',
                          onPressed: () {
                            showDialog<void>(
                              context: context,
                              builder: (_) => VideoTagsDialog(
                                video: live,
                                allTags: widget.controller.tags,
                                onSave: (ids) => widget.controller
                                    .updateVideoTags(live, ids),
                              ),
                            );
                          },
                          icon: const Icon(
                            Icons.sell_outlined,
                            color: Colors.white70,
                          ),
                        ),
                        IconButton(
                          tooltip: 'Abrir en reproductor del sistema',
                          onPressed: () => widget.controller.platform
                              .openInNativePlayer(live.filePath),
                          icon: const Icon(
                            Icons.open_in_new_rounded,
                            color: Colors.white70,
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),

              // Video Canvas
              Expanded(
                child: GestureDetector(
                  onTap: _player.playOrPause,
                  child: Center(
                    child: Video(
                      controller: _videoController,
                      controls: NoVideoControls,
                    ),
                  ),
                ),
              ),

              // Minimalist Bottom Controls Bar
              Container(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
                color: const Color(0xFF111318),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Seekbar
                    Row(
                      children: [
                        Text(
                          AppFormatters.formatDuration(_position.inMilliseconds),
                          style: const TextStyle(
                            color: Color(0xFFD1D5DB),
                            fontSize: 11.5,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                        Expanded(
                          child: SliderTheme(
                            data: SliderTheme.of(context).copyWith(
                              trackHeight: 3.5,
                              thumbShape: const RoundSliderThumbShape(
                                enabledThumbRadius: 6,
                              ),
                              activeTrackColor: AppColors.accent,
                              inactiveTrackColor: Colors.white24,
                              thumbColor: AppColors.accent,
                            ),
                            child: Slider(
                              value: posMs,
                              min: 0,
                              max: maxMs,
                              onChanged: (v) => _player.seek(
                                Duration(milliseconds: v.round()),
                              ),
                            ),
                          ),
                        ),
                        Text(
                          AppFormatters.formatDuration(_duration.inMilliseconds),
                          style: const TextStyle(
                            color: Color(0xFF9CA3AF),
                            fontSize: 11.5,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),

                    // Action Buttons Row
                    Row(
                      children: [
                        if (_queue.length > 1)
                          IconButton(
                            tooltip: 'Video anterior',
                            onPressed: _currentIndex > 0
                                ? () => _openQueueIndex(_currentIndex - 1)
                                : null,
                            icon: const Icon(
                              Icons.skip_previous_rounded,
                              color: Colors.white70,
                            ),
                          ),
                        // Play / Pause + Skip ±10s
                        IconButton(
                          tooltip: 'Retroceder 10s',
                          onPressed: () => _seekRelative(-10),
                          icon: const Icon(
                            Icons.replay_10_rounded,
                            color: Colors.white70,
                          ),
                        ),
                        IconButton(
                          tooltip: _isPlaying ? 'Pausar (Espacio)' : 'Reproducir',
                          onPressed: _player.playOrPause,
                          icon: Container(
                            width: 38,
                            height: 38,
                            decoration: const BoxDecoration(
                              color: AppColors.accent,
                              shape: BoxShape.circle,
                            ),
                            child: Icon(
                              _isPlaying
                                  ? Icons.pause_rounded
                                  : Icons.play_arrow_rounded,
                              color: Colors.white,
                              size: 24,
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Avanzar 10s',
                          onPressed: () => _seekRelative(10),
                          icon: const Icon(
                            Icons.forward_10_rounded,
                            color: Colors.white70,
                          ),
                        ),
                        if (_queue.length > 1)
                          IconButton(
                            tooltip: 'Siguiente video',
                            onPressed: _currentIndex + 1 < _queue.length
                                ? () => _openQueueIndex(_currentIndex + 1)
                                : null,
                            icon: const Icon(
                              Icons.skip_next_rounded,
                              color: Colors.white70,
                            ),
                          ),
                        if (_queue.length > 1)
                          TextButton(
                            onPressed: () =>
                                setState(() => _autoNext = !_autoNext),
                            child: Text(
                              _autoNext ? 'Auto: ON' : 'Auto: OFF',
                              style: TextStyle(
                                color: _autoNext
                                    ? AppColors.accent
                                    : Colors.white54,
                                fontSize: 11.5,
                              ),
                            ),
                          ),

                        const SizedBox(width: 12),

                        // Volume Control
                        IconButton(
                          tooltip: _muted ? 'Activar sonido' : 'Silenciar',
                          onPressed: () {
                            setState(() => _muted = !_muted);
                            _player.setVolume(_muted ? 0 : (_volume > 0 ? _volume : 80));
                          },
                          icon: Icon(
                            _muted || _volume == 0
                                ? Icons.volume_off_rounded
                                : Icons.volume_up_rounded,
                            color: Colors.white70,
                            size: 20,
                          ),
                        ),
                        SizedBox(
                          width: 96,
                          child: SliderTheme(
                            data: SliderTheme.of(context).copyWith(
                              trackHeight: 2.5,
                              thumbShape: const RoundSliderThumbShape(
                                enabledThumbRadius: 5,
                              ),
                              activeTrackColor: Colors.white,
                              inactiveTrackColor: Colors.white24,
                              thumbColor: Colors.white,
                            ),
                            child: Slider(
                              value: _muted ? 0 : _volume.clamp(0, 100),
                              min: 0,
                              max: 100,
                              onChanged: (v) {
                                setState(() => _muted = v == 0);
                                _player.setVolume(v);
                              },
                            ),
                          ),
                        ),

                        const Spacer(),

                        // Playback Speed Selector
                        PopupMenuButton<double>(
                          tooltip: 'Velocidad de reproducción',
                          onSelected: (speed) => _player.setRate(speed),
                          itemBuilder: (_) => _speeds
                              .map(
                                (s) => PopupMenuItem(
                                  value: s,
                                  child: Text(
                                    '${s}x',
                                    style: TextStyle(
                                      fontWeight: _rate == s
                                          ? FontWeight.w700
                                          : FontWeight.w400,
                                      color: _rate == s
                                          ? AppColors.accent
                                          : null,
                                    ),
                                  ),
                                ),
                              )
                              .toList(),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white10,
                              borderRadius: BorderRadius.circular(7),
                            ),
                            child: Text(
                              '${_rate}x',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),

                        const SizedBox(width: 10),

                        // Capture Frame Button
                        FilledButton.icon(
                          onPressed: _capturingFrame ? null : _captureFrame,
                          style: FilledButton.styleFrom(
                            backgroundColor: Colors.white12,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8),
                            ),
                          ),
                          icon: _capturingFrame
                              ? const SizedBox(
                                  width: 14,
                                  height: 14,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Icon(
                                  Icons.camera_alt_outlined,
                                  size: 16,
                                ),
                          label: const Text(
                            'Capturar fotograma',
                            style: TextStyle(fontSize: 12),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
