import 'dart:io';

import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/formatters.dart';
import '../../../models/video_item.dart';

/// Detailed table/list view showing name, size, codec, resolution, modified
/// date, and duration.
class VideoListView extends StatelessWidget {
  const VideoListView({
    super.key,
    required this.videos,
    required this.onOpenVideo,
    required this.onOpenNative,
    required this.onToggleFavorite,
    required this.onEditTags,
    required this.onRevealInFolder,
  });

  final List<VideoItem> videos;
  final ValueChanged<VideoItem> onOpenVideo;
  final ValueChanged<VideoItem> onOpenNative;
  final ValueChanged<VideoItem> onToggleFavorite;
  final ValueChanged<VideoItem> onEditTags;
  final ValueChanged<VideoItem> onRevealInFolder;

  @override
  Widget build(BuildContext context) {
    final palette = VideoSpacesPalette.of(context);

    return Column(
      children: [
        // Table Header
        Container(
          height: 36,
          padding: const EdgeInsets.symmetric(horizontal: 18),
          decoration: BoxDecoration(
            color: palette.surfaceMuted,
            border: Border(bottom: BorderSide(color: palette.border)),
          ),
          child: Row(
            children: [
              const Expanded(flex: 5, child: _HeaderCell('Nombre')),
              const SizedBox(width: 90, child: _HeaderCell('Tamaño')),
              const SizedBox(width: 90, child: _HeaderCell('Códec')),
              const SizedBox(width: 110, child: _HeaderCell('Resolución')),
              const SizedBox(width: 130, child: _HeaderCell('Modificado')),
              const SizedBox(width: 80, child: _HeaderCell('Duración')),
              const SizedBox(width: 84, child: SizedBox.shrink()),
            ],
          ),
        ),
        Expanded(
          child: ListView.separated(
            padding: const EdgeInsets.only(bottom: 84),
            itemCount: videos.length,
            separatorBuilder: (_, _) => Divider(
              height: 1,
              color: palette.border.withValues(alpha: 0.7),
            ),
            itemBuilder: (context, index) {
              final video = videos[index];
              final thumbExists = video.thumbnailPath != null &&
                  File(video.thumbnailPath!).existsSync();

              return InkWell(
                onDoubleTap: () => onOpenVideo(video),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 8,
                  ),
                  child: Row(
                    children: [
                      // Thumbnail + Name + Format badge
                      Expanded(
                        flex: 5,
                        child: Row(
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(5),
                              child: SizedBox(
                                width: 58,
                                height: 34,
                                child: thumbExists
                                    ? Image.file(
                                        File(video.thumbnailPath!),
                                        fit: BoxFit.cover,
                                      )
                                    : Container(
                                        color: palette.sidebarBg,
                                        child: Icon(
                                          Icons.movie_outlined,
                                          size: 16,
                                          color: palette.textSecondary,
                                        ),
                                      ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    video.fileName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w500,
                                      color: palette.textPrimary,
                                    ),
                                  ),
                                  const SizedBox(height: 1),
                                  Text(
                                    video.formatBadge,
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w600,
                                      color: palette.accent,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      SizedBox(
                        width: 90,
                        child: Text(
                          video.formattedSize,
                          style: TextStyle(
                            fontSize: 12.5,
                            color: palette.textSecondary,
                          ),
                        ),
                      ),
                      SizedBox(
                        width: 90,
                        child: Text(
                          video.codec ?? '—',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.5,
                            color: palette.textSecondary,
                          ),
                        ),
                      ),
                      SizedBox(
                        width: 110,
                        child: Text(
                          AppFormatters.resolutionDimensions(
                            video.width,
                            video.height,
                          ),
                          style: TextStyle(
                            fontSize: 12.5,
                            color: palette.textSecondary,
                          ),
                        ),
                      ),
                      SizedBox(
                        width: 130,
                        child: Text(
                          AppFormatters.formatShortDate(video.modifiedAt),
                          style: TextStyle(
                            fontSize: 12.5,
                            color: palette.textSecondary,
                          ),
                        ),
                      ),
                      SizedBox(
                        width: 80,
                        child: Text(
                          video.formattedDuration,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: palette.textPrimary,
                          ),
                        ),
                      ),
                      SizedBox(
                        width: 84,
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            IconButton(
                              onPressed: () => onToggleFavorite(video),
                              visualDensity: VisualDensity.compact,
                              icon: Icon(
                                video.isFavorite
                                    ? Icons.favorite_rounded
                                    : Icons.favorite_border_rounded,
                                size: 17,
                                color: video.isFavorite
                                    ? const Color(0xFFFF4D6D)
                                    : palette.textSecondary,
                              ),
                            ),
                            PopupMenuButton<String>(
                              icon: Icon(
                                Icons.more_vert_rounded,
                                size: 17,
                                color: palette.textSecondary,
                              ),
                              padding: EdgeInsets.zero,
                              onSelected: (action) {
                                switch (action) {
                                  case 'play':
                                    onOpenVideo(video);
                                  case 'native':
                                    onOpenNative(video);
                                  case 'tags':
                                    onEditTags(video);
                                  case 'reveal':
                                    onRevealInFolder(video);
                                }
                              },
                              itemBuilder: (_) => const [
                                PopupMenuItem(
                                  value: 'play',
                                  child: Text('Reproducir'),
                                ),
                                PopupMenuItem(
                                  value: 'native',
                                  child: Text('Reproductor del sistema'),
                                ),
                                PopupMenuItem(
                                  value: 'tags',
                                  child: Text('Etiquetas'),
                                ),
                                PopupMenuItem(
                                  value: 'reveal',
                                  child: Text('Mostrar en carpeta'),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _HeaderCell extends StatelessWidget {
  const _HeaderCell(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final palette = VideoSpacesPalette.of(context);
    return Text(
      text.toUpperCase(),
      style: TextStyle(
        fontSize: 10.5,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.6,
        color: palette.textSecondary,
      ),
    );
  }
}
