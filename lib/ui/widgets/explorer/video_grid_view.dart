import 'package:flutter/material.dart';

import '../../../models/video_item.dart';
import 'video_card.dart';

/// Responsive grid view of video cards with metadata & hover scrubbing.
class VideoGridView extends StatelessWidget {
  const VideoGridView({
    super.key,
    required this.videos,
    required this.hoverScrubbingEnabled,
    required this.onOpenVideo,
    required this.onOpenNative,
    required this.onToggleFavorite,
    required this.onEditTags,
    required this.onRevealInFolder,
  });

  final List<VideoItem> videos;
  final bool hoverScrubbingEnabled;
  final ValueChanged<VideoItem> onOpenVideo;
  final ValueChanged<VideoItem> onOpenNative;
  final ValueChanged<VideoItem> onToggleFavorite;
  final ValueChanged<VideoItem> onEditTags;
  final ValueChanged<VideoItem> onRevealInFolder;

  @override
  Widget build(BuildContext context) {
    return GridView.builder(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 84),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 270,
        mainAxisSpacing: 16,
        crossAxisSpacing: 16,
        childAspectRatio: 1.24,
      ),
      itemCount: videos.length,
      itemBuilder: (context, index) {
        final video = videos[index];
        return VideoCard(
          video: video,
          hoverScrubbingEnabled: hoverScrubbingEnabled,
          onOpen: () => onOpenVideo(video),
          onOpenNative: () => onOpenNative(video),
          onToggleFavorite: () => onToggleFavorite(video),
          onEditTags: () => onEditTags(video),
          onRevealInFolder: () => onRevealInFolder(video),
        );
      },
    );
  }
}
