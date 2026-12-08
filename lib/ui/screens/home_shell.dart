import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/constants.dart';
import '../../core/theme/app_theme.dart';
import '../../models/video_item.dart';
import '../../state/library_controller.dart';
import '../dialogs/video_tags_dialog.dart';
import '../widgets/explorer/empty_state.dart';
import '../widgets/explorer/perspective_switcher.dart';
import '../widgets/explorer/video_gallery_view.dart';
import '../widgets/explorer/video_grid_view.dart';
import '../widgets/explorer/video_list_view.dart';
import '../widgets/sections/settings_view.dart';
import '../widgets/sections/tags_filters_bar.dart';
import '../widgets/sidebar/sidebar_panel.dart';
import '../widgets/top_bar/top_bar.dart';
import 'video_player_screen.dart';

class _FocusSearchIntent extends Intent {
  const _FocusSearchIntent();
}

/// Main adaptive two-panel workspace shell (Desktop-first for macOS/Windows,
/// automatically collapsing to a Drawer on narrow mobile viewports for
/// Android/iOS readiness).
class HomeShell extends StatefulWidget {
  const HomeShell({
    super.key,
    required this.controller,
  });

  final LibraryController controller;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();

  @override
  void dispose() {
    _searchController.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  Future<void> _openVideo(
    VideoItem video, {
    List<VideoItem>? playlist,
  }) async {
    if (!File(video.filePath).existsSync()) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'El archivo no está disponible. Verifica si la unidad externa está conectada.',
            ),
          ),
        );
      }
      return;
    }

    if (widget.controller.settings.playerPreference ==
        PlayerPreference.nativeSystem) {
      await widget.controller.recordVideoPlayed(video);
      await widget.controller.platform.openInNativePlayer(video.filePath);
      return;
    }

    final queue = (playlist ?? widget.controller.visibleVideos)
        .where((v) => File(v.filePath).existsSync())
        .toList();
    final idx = queue.indexWhere((v) => v.id == video.id);

    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => VideoPlayerScreen(
          video: video,
          controller: widget.controller,
          playlist: queue.isNotEmpty ? queue : [video],
          initialIndex: idx >= 0 ? idx : 0,
          sortOrderLabel: widget.controller.sortBy.label,
        ),
      ),
    );
  }

  Future<void> _playCurrentFolder() async {
    final videos = widget.controller.visibleVideos;
    if (videos.isEmpty) return;
    await _openVideo(videos.first, playlist: videos);
  }

  Future<void> _openNativePlayer(VideoItem video) async {
    await widget.controller.recordVideoPlayed(video);
    await widget.controller.platform.openInNativePlayer(video.filePath);
  }

  Future<void> _editTags(VideoItem video) async {
    await showDialog<void>(
      context: context,
      builder: (_) => VideoTagsDialog(
        video: video,
        allTags: widget.controller.tags,
        onSave: (ids) => widget.controller.updateVideoTags(video, ids),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDesktop =
        MediaQuery.sizeOf(context).width >= AppConstants.desktopBreakpoint;

    return Shortcuts(
      shortcuts: <ShortcutActivator, Intent>{
        SingleActivator(
          LogicalKeyboardKey.keyK,
          meta: Platform.isMacOS,
          control: !Platform.isMacOS,
        ): const _FocusSearchIntent(),
      },
      child: Actions(
        actions: <Type, Action<Intent>>{
          _FocusSearchIntent: CallbackAction<_FocusSearchIntent>(
            onInvoke: (_) {
              _searchFocusNode.requestFocus();
              return null;
            },
          ),
        },
        child: AnimatedBuilder(
          animation: widget.controller,
          builder: (context, _) {
            final palette = VideoSpacesPalette.of(context);

            return Scaffold(
              key: _scaffoldKey,
              backgroundColor: palette.canvasBg,
              drawer: isDesktop
                  ? null
                  : Drawer(
                      width: 288,
                      child: SafeArea(
                        child: SidebarPanel(
                          controller: widget.controller,
                          onNavigate: () => Navigator.of(context).maybePop(),
                        ),
                      ),
                    ),
              body: SafeArea(
                child: Row(
                  children: [
                    if (isDesktop && !widget.controller.sidebarCollapsed)
                      SidebarPanel(controller: widget.controller),

                    // Right Main Canvas
                    Expanded(
                      child: Column(
                        children: [
                          ExplorerTopBar(
                            controller: widget.controller,
                            searchController: _searchController,
                            searchFocusNode: _searchFocusNode,
                            isDesktop: isDesktop,
                            onPlayFolder: _playCurrentFolder,
                            onToggleSidebar: () {
                              if (isDesktop) {
                                widget.controller.toggleSidebar();
                              } else {
                                _scaffoldKey.currentState?.openDrawer();
                              }
                            },
                          ),
                          Expanded(child: _buildMainContent(context, palette)),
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
    );
  }

  Widget _buildMainContent(BuildContext context, VideoSpacesPalette palette) {
    final c = widget.controller;

    if (!c.isInitialized) {
      return const Center(
        child: CircularProgressIndicator(color: AppColors.accent),
      );
    }

    if (c.activeSection == NavSection.settings) {
      return SettingsView(controller: c);
    }

    final videos = c.visibleVideos;
    final selectedLoc = c.selectedLocation;

    return Column(
      children: [
        // Disconnected drive banner if viewing an unplugged external location
        if (c.activeSection == NavSection.locations &&
            selectedLoc != null &&
            !selectedLoc.isConnected)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
            color: AppColors.warning.withValues(alpha: 0.14),
            child: Row(
              children: [
                const Icon(
                  Icons.usb_off_rounded,
                  size: 18,
                  color: AppColors.warning,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    '"${selectedLoc.name}" está desconectada. Conecta la unidad para reproducir o re-escanear los videos indexados.',
                    style: TextStyle(fontSize: 12.5, color: palette.textPrimary),
                  ),
                ),
                TextButton(
                  onPressed: () => c.refreshConnectivity(),
                  child: const Text('Comprobar'),
                ),
              ],
            ),
          ),

        // Tags & Filters Bar when in Etiquetas/Filtros section
        if (c.activeSection == NavSection.tags)
          TagsFiltersBar(controller: c),

        // Main Video Explorer + Floating Perspective Switcher
        Expanded(
          child: Stack(
            children: [
              if (videos.isEmpty)
                _buildEmptyState()
              else
                _buildVideoPerspective(videos),

              // Floating Bottom-Right Perspective Switcher
              if (videos.isNotEmpty)
                Positioned(
                  right: 20,
                  bottom: 20,
                  child: PerspectiveSwitcher(
                    current: c.perspective,
                    onChanged: c.setPerspective,
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildVideoPerspective(List<VideoItem> videos) {
    final c = widget.controller;
    switch (c.perspective) {
      case ViewPerspective.grid:
        return VideoGridView(
          videos: videos,
          hoverScrubbingEnabled: c.settings.hoverScrubbingEnabled,
          onOpenVideo: _openVideo,
          onOpenNative: _openNativePlayer,
          onToggleFavorite: c.toggleFavorite,
          onEditTags: _editTags,
          onRevealInFolder: (v) => c.platform.revealInFileManager(v.filePath),
        );
      case ViewPerspective.list:
        return VideoListView(
          videos: videos,
          onOpenVideo: _openVideo,
          onOpenNative: _openNativePlayer,
          onToggleFavorite: c.toggleFavorite,
          onEditTags: _editTags,
          onRevealInFolder: (v) => c.platform.revealInFileManager(v.filePath),
        );
      case ViewPerspective.gallery:
        return VideoGalleryView(
          videos: videos,
          hoverScrubbingEnabled: c.settings.hoverScrubbingEnabled,
          onOpenVideo: _openVideo,
          onOpenNative: _openNativePlayer,
          onToggleFavorite: c.toggleFavorite,
          onEditTags: _editTags,
          onRevealInFolder: (v) => c.platform.revealInFileManager(v.filePath),
        );
    }
  }

  Widget _buildEmptyState() {
    final c = widget.controller;

    if (c.searchQuery.trim().isNotEmpty) {
      return ExplorerEmptyState(
        icon: Icons.search_off_rounded,
        title: 'Sin coincidencias para "${c.searchQuery.trim()}"',
        subtitle:
            'Intenta buscar por otro nombre, formato (MP4, MKV) o resolución (4K, 1080p).',
      );
    }

    switch (c.activeSection) {
      case NavSection.locations:
        if (c.locations.isEmpty) {
          return ExplorerEmptyState(
            icon: Icons.video_collection_outlined,
            title: 'Bienvenido a VideoSpaces',
            subtitle:
                'Escanea carpetas locales, discos duros externos o memorias USB para indexar y explorar tus videos en un árbol limpio sin carpetas vacías.',
            actionLabel: 'Escanear primera carpeta',
            onAction: () => c.pickAndScanFolder(),
          );
        }
        return const ExplorerEmptyState(
          icon: Icons.folder_off_outlined,
          title: 'No hay videos en esta carpeta',
          subtitle:
              'Selecciona otra subcarpeta en el árbol izquierdo o re-escanea la ubicación.',
        );

      case NavSection.tags:
        return const ExplorerEmptyState(
          icon: Icons.sell_outlined,
          title: 'Sin videos para estos filtros',
          subtitle:
              'Prueba limpiar los filtros seleccionados o asigna etiquetas a tus videos desde el menú contextual.',
        );

      case NavSection.favorites:
        return const ExplorerEmptyState(
          icon: Icons.favorite_border_rounded,
          title: 'Aún no tienes favoritos',
          subtitle:
              'Pulsa el icono de corazón en cualquier video para tenerlo siempre a mano.',
        );

      case NavSection.history:
        return const ExplorerEmptyState(
          icon: Icons.history_rounded,
          title: 'Tu historial está vacío',
          subtitle:
              'Los videos que reproduzcas aparecerán aquí ordenados del más reciente al más antiguo.',
        );

      case NavSection.settings:
        return const SizedBox.shrink();
    }
  }
}
