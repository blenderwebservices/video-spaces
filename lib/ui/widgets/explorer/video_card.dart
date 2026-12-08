import 'dart:io';

import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../../../models/video_item.dart';

/// Video thumbnail card supporting Hover Scrubbing across cached keyframes,
/// duration/resolution/format metadata badges, and context actions.
class VideoCard extends StatefulWidget {
  const VideoCard({
    super.key,
    required this.video,
    required this.hoverScrubbingEnabled,
    required this.onOpen,
    required this.onOpenNative,
    required this.onToggleFavorite,
    required this.onEditTags,
    required this.onRevealInFolder,
    this.immersiveGallery = false,
  });

  final VideoItem video;
  final bool hoverScrubbingEnabled;
  final VoidCallback onOpen;
  final VoidCallback onOpenNative;
  final VoidCallback onToggleFavorite;
  final VoidCallback onEditTags;
  final VoidCallback onRevealInFolder;
  final bool immersiveGallery;

  @override
  State<VideoCard> createState() => _VideoCardState();
}

class _VideoCardState extends State<VideoCard> {
  bool _hovered = false;
  double? _scrubRatio;

  String? get _activeThumbnailPath {
    final previews = widget.video.previewPaths;
    if (_hovered &&
        widget.hoverScrubbingEnabled &&
        _scrubRatio != null &&
        previews.isNotEmpty) {
      final index =
          (_scrubRatio! * previews.length).floor().clamp(0, previews.length - 1);
      final candidate = previews[index];
      if (File(candidate).existsSync()) return candidate;
    }
    final mainThumb = widget.video.thumbnailPath;
    if (mainThumb != null && File(mainThumb).existsSync()) {
      return mainThumb;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final palette = VideoSpacesPalette.of(context);
    final thumbPath = _activeThumbnailPath;
    final resBadge = widget.video.resolutionBadge;

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() {
        _hovered = false;
        _scrubRatio = null;
      }),
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onDoubleTap: widget.onOpen,
        onTap: widget.immersiveGallery ? widget.onOpen : null,
        onSecondaryTapDown: (details) =>
            _showContextMenu(context, details.globalPosition),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          decoration: BoxDecoration(
            color: palette.canvasBg,
            borderRadius: BorderRadius.circular(widget.immersiveGallery ? 6 : 11),
            border: Border.all(
              color: _hovered ? palette.accent : palette.border,
              width: _hovered ? 1.3 : 1.0,
            ),
            boxShadow: _hovered
                ? [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.07),
                      blurRadius: 12,
                      offset: const Offset(0, 4),
                    ),
                  ]
                : null,
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 16:9 Thumbnail Area with Hover Scrubbing
              Expanded(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    return MouseRegion(
                      onHover: (event) {
                        if (!widget.hoverScrubbingEnabled ||
                            widget.video.previewPaths.isEmpty) {
                          return;
                        }
                        final ratio =
                            (event.localPosition.dx / constraints.maxWidth)
                                .clamp(0.0, 0.999);
                        if (_scrubRatio == null ||
                            (ratio - _scrubRatio!).abs() > 0.02) {
                          setState(() => _scrubRatio = ratio);
                        }
                      },
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          if (thumbPath != null)
                            Image.file(
                              File(thumbPath),
                              fit: BoxFit.cover,
                              gaplessPlayback: true,
                              errorBuilder: (_, _, _) =>
                                  _buildPlaceholder(palette),
                            )
                          else
                            _buildPlaceholder(palette),

                          // Subtle bottom gradient for badge readability
                          Positioned(
                            left: 0,
                            right: 0,
                            bottom: 0,
                            height: 44,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: [
                                    Colors.transparent,
                                    Colors.black.withValues(alpha: 0.65),
                                  ],
                                ),
                              ),
                            ),
                          ),

                          // Top-left: Resolution & Format badges
                          Positioned(
                            top: 8,
                            left: 8,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (resBadge.isNotEmpty) ...[
                                  _OverlayBadge(
                                    label: resBadge,
                                    backgroundColor: resBadge == '4K' ||
                                            resBadge == '8K'
                                        ? AppColors.accent.withValues(alpha: 0.9)
                                        : Colors.black.withValues(alpha: 0.68),
                                  ),
                                  const SizedBox(width: 4),
                                ],
                                _OverlayBadge(
                                  label: widget.video.formatBadge,
                                  backgroundColor:
                                      Colors.black.withValues(alpha: 0.68),
                                ),
                              ],
                            ),
                          ),

                          // Top-right: Favorite & More Actions
                          if (_hovered || widget.video.isFavorite)
                            Positioned(
                              top: 6,
                              right: 6,
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  _MiniIconAction(
                                    icon: widget.video.isFavorite
                                        ? Icons.favorite_rounded
                                        : Icons.favorite_border_rounded,
                                    color: widget.video.isFavorite
                                        ? const Color(0xFFFF4D6D)
                                        : Colors.white,
                                    tooltip: widget.video.isFavorite
                                        ? 'Quitar de favoritos'
                                        : 'Agregar a favoritos',
                                    onTap: widget.onToggleFavorite,
                                  ),
                                  if (_hovered) ...[
                                    const SizedBox(width: 4),
                                    Builder(
                                      builder: (btnCtx) => _MiniIconAction(
                                        icon: Icons.more_vert_rounded,
                                        color: Colors.white,
                                        tooltip: 'Opciones',
                                        onTap: () {
                                          final box = btnCtx.findRenderObject()
                                              as RenderBox;
                                          final pos = box.localToGlobal(
                                            Offset(0, box.size.height),
                                          );
                                          _showContextMenu(context, pos);
                                        },
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),

                          // Center Play button hint on hover (when not actively scrubbing)
                          if (_hovered && _scrubRatio == null)
                            Center(
                              child: GestureDetector(
                                onTap: widget.onOpen,
                                child: Container(
                                  width: 42,
                                  height: 42,
                                  decoration: BoxDecoration(
                                    color: AppColors.accent
                                        .withValues(alpha: 0.92),
                                    shape: BoxShape.circle,
                                  ),
                                  child: const Icon(
                                    Icons.play_arrow_rounded,
                                    color: Colors.white,
                                    size: 26,
                                  ),
                                ),
                              ),
                            ),

                          // Bottom-right: Duration badge
                          Positioned(
                            right: 8,
                            bottom: 8,
                            child: _OverlayBadge(
                              label: widget.video.formattedDuration,
                              backgroundColor:
                                  Colors.black.withValues(alpha: 0.78),
                            ),
                          ),

                          // Immersive gallery overlay filename
                          if (widget.immersiveGallery)
                            Positioned(
                              left: 8,
                              right: 60,
                              bottom: 8,
                              child: Text(
                                widget.video.fileName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  shadows: [
                                    Shadow(
                                      color: Colors.black87,
                                      blurRadius: 4,
                                    ),
                                  ],
                                ),
                              ),
                            ),

                          // Hover Scrubbing progress bar
                          if (_hovered &&
                              _scrubRatio != null &&
                              widget.video.previewPaths.isNotEmpty)
                            Positioned(
                              left: 0,
                              right: 0,
                              bottom: 0,
                              child: Container(
                                height: 3.5,
                                color: Colors.black.withValues(alpha: 0.45),
                                alignment: Alignment.centerLeft,
                                child: FractionallySizedBox(
                                  widthFactor: _scrubRatio!.clamp(0.04, 1.0),
                                  child: Container(color: AppColors.accent),
                                ),
                              ),
                            ),
                        ],
                      ),
                    );
                  },
                ),
              ),

              // Footer filename & size (Grid mode)
              if (!widget.immersiveGallery)
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 8, 10, 9),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.video.fileName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w500,
                          color: palette.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Row(
                        children: [
                          Text(
                            widget.video.formattedSize,
                            style: TextStyle(
                              fontSize: 11,
                              color: palette.textSecondary,
                            ),
                          ),
                          if (widget.video.codec != null &&
                              widget.video.codec!.isNotEmpty) ...[
                            Text(
                              ' • ${widget.video.codec}',
                              style: TextStyle(
                                fontSize: 11,
                                color: palette.textSecondary,
                              ),
                            ),
                          ],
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

  Widget _buildPlaceholder(VideoSpacesPalette palette) {
    return Container(
      color: palette.sidebarBg,
      child: Center(
        child: Icon(
          Icons.movie_outlined,
          size: 36,
          color: palette.textSecondary.withValues(alpha: 0.45),
        ),
      ),
    );
  }

  Future<void> _showContextMenu(BuildContext context, Offset position) async {
    final selected = await showMenu<String>(
      context: context,
      position: RelativeRect.fromLTRB(
        position.dx,
        position.dy,
        position.dx,
        position.dy,
      ),
      items: [
        const PopupMenuItem(
          value: 'play',
          child: Row(
            children: [
              Icon(Icons.play_arrow_rounded, size: 17),
              SizedBox(width: 8),
              Text('Reproducir'),
            ],
          ),
        ),
        const PopupMenuItem(
          value: 'native',
          child: Row(
            children: [
              Icon(Icons.open_in_new_rounded, size: 16),
              SizedBox(width: 8),
              Text('Abrir en reproductor del sistema'),
            ],
          ),
        ),
        PopupMenuItem(
          value: 'favorite',
          child: Row(
            children: [
              Icon(
                widget.video.isFavorite
                    ? Icons.favorite_rounded
                    : Icons.favorite_border_rounded,
                size: 16,
              ),
              const SizedBox(width: 8),
              Text(
                widget.video.isFavorite
                    ? 'Quitar de favoritos'
                    : 'Añadir a favoritos',
              ),
            ],
          ),
        ),
        const PopupMenuItem(
          value: 'tags',
          child: Row(
            children: [
              Icon(Icons.sell_outlined, size: 16),
              SizedBox(width: 8),
              Text('Asignar etiquetas'),
            ],
          ),
        ),
        const PopupMenuDivider(),
        const PopupMenuItem(
          value: 'reveal',
          child: Row(
            children: [
              Icon(Icons.folder_open_rounded, size: 16),
              SizedBox(width: 8),
              Text('Mostrar en carpeta'),
            ],
          ),
        ),
      ],
    );

    switch (selected) {
      case 'play':
        widget.onOpen();
      case 'native':
        widget.onOpenNative();
      case 'favorite':
        widget.onToggleFavorite();
      case 'tags':
        widget.onEditTags();
      case 'reveal':
        widget.onRevealInFolder();
    }
  }
}

class _OverlayBadge extends StatelessWidget {
  const _OverlayBadge({
    required this.label,
    required this.backgroundColor,
  });

  final String label;
  final Color backgroundColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2.5),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(5),
      ),
      child: Text(
        label,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 10.5,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.2,
        ),
      ),
    );
  }
}

class _MiniIconAction extends StatelessWidget {
  const _MiniIconAction({
    required this.icon,
    required this.color,
    required this.tooltip,
    required this.onTap,
  });

  final IconData icon;
  final Color color;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          width: 26,
          height: 26,
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.55),
            shape: BoxShape.circle,
          ),
          child: Icon(icon, size: 15, color: color),
        ),
      ),
    );
  }
}
