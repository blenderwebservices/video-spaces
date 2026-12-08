import 'package:flutter/material.dart';

import '../../../models/video_item.dart';
import 'video_card.dart';

/// Edge-to-edge immersive gallery view with large thumbnails for rapid visual review.
class VideoGalleryView extends StatelessWidget {
  const VideoGalleryView({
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
      padding: const EdgeInsets.fromLTRB(6, 6, 6, 84),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 380,
        mainAxisSpacing: 6,
        crossAxisSpacing: 6,
        childAspectRatio: 16 / 9,
      ),
      itemCount: videos.length,
      itemBuilder: (context, index) {
        final video = videos[index];
        return VideoCard(
          video: video,
          hoverScrubbingEnabled: hoverScrubbingEnabled,
          immersiveGallery: true,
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
