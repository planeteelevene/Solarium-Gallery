import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../models/gallery_models.dart';
import '../state/gallery_controller.dart';
import '../theme/solarium_theme.dart';
import '../widgets/floating_nav_bar.dart';
import '../widgets/media_carousel_strip.dart';
import '../widgets/micro_interactions.dart';
import '../widgets/more_options_sheet.dart';
import '../widgets/photo_cover_picker.dart';
import '../widgets/sample_artwork.dart';
import '../widgets/selection_bars.dart';
import '../widgets/solarium_logo.dart';
import 'album_detail_screen.dart';
import 'media_viewer_screen.dart';
import 'settings_screen.dart';
import 'solarium_wrapped_screen.dart';
import 'video_player_screen.dart';

Route<T> _fadeAlbumRoute<T>(Widget page) => PageRouteBuilder<T>(
  opaque: true,
  transitionDuration: const Duration(milliseconds: 120),
  reverseTransitionDuration: const Duration(milliseconds: 100),
  pageBuilder: (_, _, _) => page,
  transitionsBuilder: (_, animation, _, child) => FadeTransition(
    opacity: CurvedAnimation(parent: animation, curve: Curves.easeOut),
    child: child,
  ),
);

enum _AlbumDropZone { none, group, reorder }

class AlbumsScreen extends StatefulWidget {
  const AlbumsScreen({super.key, required this.controller});

  final GalleryController controller;

  @override
  State<AlbumsScreen> createState() => _AlbumsScreenState();
}

class _WrappedBackdropPainter extends CustomPainter {
  const _WrappedBackdropPainter(this.lineColor);

  final Color lineColor;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = lineColor.withValues(alpha: .22)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    for (var index = -2; index < 9; index++) {
      final offset = index * size.width * .18;
      canvas.drawLine(
        Offset(offset, 0),
        Offset(offset + size.height, size.height),
        paint,
      );
      canvas.drawCircle(
        Offset(size.width * .78, size.height * .22),
        size.width * (.08 + index.abs() * .012),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _WrappedBackdropPainter oldDelegate) =>
      oldDelegate.lineColor != lineColor;
}

class _AlbumsScreenState extends State<AlbumsScreen> {
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();
  final GlobalKey<ExpressiveRefreshIndicatorState> _refreshKey =
      GlobalKey<ExpressiveRefreshIndicatorState>();
  final ScrollController _albumsScrollController = ScrollController();
  final ScrollController _exploreScrollController = ScrollController();
  DateTime? _lastBackPress;

  // Drag-and-drop state for album cards
  bool _isDraggingAlbum = false;
  bool _albumSelectionMode = false;
  final Set<String> _selectedAlbumIds = <String>{};
  double _albumPinchBase = 4;
  double _explorePinchBase = 4;
  int _lastAlbumPinchColumn = 4;
  bool _exploreOffsetRestored = false;

  // Trash multi-select + drag-to-select state
  final ScrollController _trashScrollController = ScrollController();
  final GlobalKey _trashScrollViewKey = GlobalKey();
  final GlobalKey _trashGridKey = GlobalKey();
  final Set<String> _trashSelectedIds = <String>{};
  bool _trashSelectionMode = false;
  bool _isTrashDragSelecting = false;
  bool _trashDragSelectValue = true;
  int? _trashDragAnchorIndex;
  int? _trashLastHoveredIndex;
  Set<String> _trashPreDragSelected = <String>{};
  Timer? _trashAutoScrollTimer;
  Offset? _trashDragGlobalPos;

  @override
  void initState() {
    super.initState();
    widget.controller.activeViewerOpener = _openActiveVideoViewer;
    _albumsScrollController.addListener(_saveAlbumsPosition);
    _exploreScrollController.addListener(_handleExploreScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final offset = widget.controller.getTabScrollOffset(MainNavTab.albums);
      if (widget.controller.settings.rememberScrollPosition &&
          offset > 0 &&
          _albumsScrollController.hasClients) {
        _albumsScrollController.jumpTo(offset);
      }
    });
  }

  void _saveAlbumsPosition() {
    if (_albumsScrollController.hasClients &&
        widget.controller.settings.rememberScrollPosition) {
      widget.controller.saveTabScrollOffset(
        MainNavTab.albums,
        _albumsScrollController.offset,
      );
    }
  }

  void _handleExploreScroll() {
    if (!_exploreScrollController.hasClients) return;
    if (widget.controller.settings.rememberScrollPosition) {
      widget.controller.saveTabScrollOffset(
        MainNavTab.explore,
        _exploreScrollController.offset,
      );
    }
    if (_exploreScrollController.position.extentAfter < 900) {
      widget.controller.loadMoreExploreItems();
    }
  }

  @override
  void dispose() {
    widget.controller.activeViewerOpener = null;
    _trashAutoScrollTimer?.cancel();
    _trashScrollController.dispose();
    _albumsScrollController.removeListener(_saveAlbumsPosition);
    _albumsScrollController.dispose();
    _exploreScrollController.removeListener(_handleExploreScroll);
    _exploreScrollController.dispose();
    _searchController.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  void _openActiveVideoViewer() {
    final item = widget.controller.activeVideoItem;
    if (item == null) return;
    Navigator.of(context).push(
      _fadeAlbumRoute(
        VideoPlayerScreen(
          controller: widget.controller,
          albumTitle: widget.controller.activeVideoAlbumTitle,
          item: item,
          playlist: widget.controller.activeVideoItems,
          initialIndex: widget.controller.activeVideoIndex,
        ),
      ),
    );
  }

  void _openSettings({String? initialFocusSection}) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => SettingsScreen(
          controller: widget.controller,
          initialSearchQuery: initialFocusSection,
        ),
      ),
    );
  }

  void _openAlbum(AlbumItem album) {
    HapticFeedback.selectionClick();
    if (_albumSelectionMode) {
      _toggleAlbumSelection(album);
      return;
    }
    if (album.isGroup) {
      final palette = SolariumPalette.fromSettings(
        widget.controller.settings,
        MediaQuery.platformBrightnessOf(context),
      );
      Navigator.of(context).push(
        _fadeAlbumRoute(
          _NestedAlbumScreen(
            controller: widget.controller,
            group: album,
            palette: palette,
          ),
        ),
      );
      return;
    }
    Navigator.of(context).push(
      _fadeAlbumRoute(
        AlbumDetailScreen(
          controller: widget.controller,
          albumId: album.id,
          cachedCoverPath: album.cachedCoverPath,
        ),
      ),
    );
  }

  void _toggleAlbumSelection(AlbumItem album) {
    final key = _albumSelectionKey(album);
    final selecting = !_selectedAlbumIds.contains(key);
    setState(() {
      _albumSelectionMode = true;
      if (!_selectedAlbumIds.add(key)) _selectedAlbumIds.remove(key);
    });
    _showAlbumToast(
      selecting ? 'Selected ${album.title}' : 'Deselected ${album.title}',
    );
  }

  String _albumSelectionKey(AlbumItem album) => album.id;

  double get _albumToastBottom {
    if (!_albumSelectionMode) return 112;
    final hasGroups = _selectedAlbumGroups().isNotEmpty;
    final stackHeight = 44 + 8 + 43 + 8 + (hasGroups ? 43 + 8 : 0) + 44;
    return 14 + stackHeight + 14;
  }

  void _showAlbumToast(String message) {
    showSolariumToast(context, message, bottom: _albumToastBottom);
  }

  void _clearAlbumSelection() {
    setState(() => _selectedAlbumIds.clear());
  }

  void _closeAlbumSelection() {
    setState(() {
      _albumSelectionMode = false;
      _selectedAlbumIds.clear();
    });
  }

  List<AlbumItem> _selectedAlbums() {
    return widget.controller.visibleAlbums
        .where((album) => _selectedAlbumIds.contains(_albumSelectionKey(album)))
        .toList();
  }

  void _toggleSelectAllAlbums(List<AlbumItem> albums) {
    setState(() {
      if (_selectedAlbumIds.length == albums.length && albums.isNotEmpty) {
        _selectedAlbumIds.clear();
      } else {
        _selectedAlbumIds
          ..clear()
          ..addAll(albums.map(_albumSelectionKey));
      }
    });
  }

  void _applyAlbumAction(
    String message,
    void Function(AlbumItem album) action,
  ) {
    final selected = _selectedAlbums();
    if (selected.isEmpty) return;
    for (final album in selected) {
      action(album);
    }
    _clearAlbumSelection();
    _showAlbumToast(message);
  }

  void _setSelectedAlbumsPinned(bool pinned) {
    final selected = _selectedAlbums();
    if (selected.isEmpty) return;
    for (final album in selected.where((album) => album.isPinned != pinned)) {
      widget.controller.togglePinAlbum(album.id);
    }
    _clearAlbumSelection();
    _showAlbumToast(
      pinned ? 'Pinned selected albums' : 'Unpinned selected albums',
    );
  }

  Future<void> _setSelectedAlbumCover() async {
    final selected = _selectedAlbums();
    if (selected.length != 1) return;
    final album = selected.single;
    final palette = SolariumPalette.fromSettings(
      widget.controller.settings,
      MediaQuery.platformBrightnessOf(context),
    );
    HapticFeedback.lightImpact();
    final result = await showPhotoCoverPicker(
      context: context,
      controller: widget.controller,
      palette: palette,
      selectedAlbum: album,
    );
    if (!mounted || result == null) return;
    if (result.reset) {
      widget.controller.resetAlbumCover(album.id);
    } else if (result.cover != null) {
      widget.controller.changeAlbumCover(album.id, result.cover!);
    } else {
      return;
    }
    _clearAlbumSelection();
    _showAlbumToast(result.reset ? 'Album cover reset' : 'Album cover updated');
  }

  Future<void> _deleteSelectedAlbums() async {
    if (_selectedAlbumIds.isEmpty) return;
    final palette = SolariumPalette.fromSettings(
      widget.controller.settings,
      MediaQuery.platformBrightnessOf(context),
    );
    final selected = widget.controller.visibleAlbums
        .where((album) => _selectedAlbumIds.contains(_albumSelectionKey(album)))
        .toList();
    final confirmed = await showSolariumDeleteConfirmation(
      context: context,
      palette: palette,
      title: 'Move folders to Trash?',
      message:
          'Move ${selected.length} selected folder${selected.length == 1 ? '' : 's'} to Trash?',
      confirmLabel: 'Delete',
    );
    if (!confirmed || !mounted) {
      _clearAlbumSelection();
      return;
    }
    for (final album in selected) {
      final ids = album.items.map((item) => item.id).toSet();
      if (ids.isNotEmpty) {
        await widget.controller.moveItemsToTrash(album.id, ids);
      }
    }
    _clearAlbumSelection();
    _showAlbumToast(
      'Deleted ${selected.length} folder${selected.length == 1 ? '' : 's'}',
    );
  }

  List<AlbumItem> _selectedAlbumGroups() {
    return _selectedAlbums().where((album) => album.isGroup).toList();
  }

  Future<void> _renameSelectedAlbumGroup() async {
    final groups = _selectedAlbumGroups();
    if (groups.length != 1) {
      _showAlbumToast(
        groups.isEmpty
            ? 'Select a grouped album first'
            : 'Select one grouped album to rename',
      );
      return;
    }
    final palette = SolariumPalette.fromSettings(
      widget.controller.settings,
      MediaQuery.platformBrightnessOf(context),
    );
    final renamed = await showSolariumRenameDialog(
      context: context,
      palette: palette,
      title: 'Rename album group',
      initialValue: groups.single.title,
    );
    if (renamed == null || !mounted) return;
    widget.controller.renameAlbum(groups.single.id, renamed);
    _clearAlbumSelection();
    _showAlbumToast('Renamed group to $renamed');
  }

  void _ungroupSelectedAlbums() {
    final groups = _selectedAlbumGroups();
    if (groups.isEmpty) return;
    final count = groups.length;
    widget.controller.ungroupAlbums(groups.map((group) => group.id));
    _clearAlbumSelection();
    _showAlbumToast('Ungrouped $count album group${count == 1 ? '' : 's'}');
  }

  void _openMediaViewer(List<MediaItem> items, int index, String title) {
    if (items.isEmpty || index < 0 || index >= items.length) return;
    final tappedMediaId = items[index].id;
    final resolvedIndex = items.indexWhere((item) => item.id == tappedMediaId);
    if (resolvedIndex < 0) return;
    HapticFeedback.selectionClick();
    final item = items[index];
    if (item.isVideo) {
      Navigator.of(context).push(
        _fadeAlbumRoute(
          VideoPlayerScreen(
            controller: widget.controller,
            albumTitle: title,
            item: item,
            playlist: items,
            initialIndex: index,
          ),
        ),
      );
      return;
    }
    Navigator.of(context).push(
      PageRouteBuilder(
        opaque: false,
        barrierColor: Colors.transparent,
        transitionDuration: Duration.zero,
        reverseTransitionDuration: Duration.zero,
        pageBuilder: (_, _, _) => MediaViewerScreen(
          controller: widget.controller,
          albumId: item.sourceAlbumId ?? 'search',
          albumTitle: title,
          items: items,
          initialIndex: resolvedIndex,
        ),
        transitionsBuilder: (_, animation, _, child) =>
            FadeTransition(opacity: animation, child: child),
      ),
    );
  }

  void _openMoreOptions(GalleryController ctrl, SolariumPalette palette) {
    ctrl.dismissNavigationHint();
    showMoreOptionsSheet(
      context: context,
      controller: ctrl,
      palette: palette,
      onOpenSettings: () => _openSettings(),
      onOpenStorageInsights: () =>
          _openSettings(initialFocusSection: 'Storage Insights'),
      onOpenBackupRestore: () =>
          _openSettings(initialFocusSection: 'Backup & Restore'),
    );
  }

  // Retained for compatibility with older callers; group cards now use the
  // dedicated nested album route below.
  // ignore: unused_element
  Future<void> _showGroupFolderSheet(
    AlbumItem group,
    SolariumPalette palette,
  ) async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: palette.card,
      isScrollControlled: true,
      builder: (sheetCtx) {
        return ListenableBuilder(
          listenable: widget.controller,
          builder: (context, _) {
            final liveGroup = widget.controller.allAlbums.firstWhere(
              (a) => a.id == group.id,
              orElse: () => group,
            );
            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 22),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            liveGroup.title,
                            style: TextStyle(
                              color: palette.textPrimary,
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Rename group',
                          onPressed: () async {
                            final renamed = await showSolariumRenameDialog(
                              context: context,
                              palette: palette,
                              title: 'Rename folder group',
                              initialValue: liveGroup.title,
                            );
                            if (renamed != null) {
                              widget.controller.renameAlbum(
                                liveGroup.id,
                                renamed,
                              );
                            }
                          },
                          icon: Icon(
                            Icons.edit_outlined,
                            color: palette.textSecondary,
                            size: 20,
                          ),
                        ),
                        TextButton(
                          onPressed: () {
                            Navigator.pop(sheetCtx);
                            widget.controller.ungroupAlbum(liveGroup.id);
                            showSolariumToast(this.context, 'Folder ungrouped');
                          },
                          child: Text(
                            'Ungroup',
                            style: TextStyle(
                              color: palette.accentSoftText,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        maxHeight: MediaQuery.sizeOf(context).height * 0.48,
                      ),
                      child: ListView.builder(
                        shrinkWrap: true,
                        itemCount: liveGroup.groupedAlbums.length,
                        itemBuilder: (context, idx) {
                          final member = liveGroup.groupedAlbums[idx];
                          return ListTile(
                            onTap: () {
                              Navigator.pop(sheetCtx);
                              if (member.isGroup) {
                                _showGroupFolderSheet(member, palette);
                              } else {
                                Navigator.of(this.context).push(
                                  _fadeAlbumRoute(
                                    AlbumDetailScreen(
                                      controller: widget.controller,
                                      albumId: member.id,
                                      cachedCoverPath: member.cachedCoverPath,
                                    ),
                                  ),
                                );
                              }
                            },
                            leading: SizedBox(
                              width: 44,
                              height: 44,
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(10),
                                child: AlbumCoverArtwork(album: member),
                              ),
                            ),
                            title: Text(
                              member.title,
                              style: TextStyle(
                                color: palette.textPrimary,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            subtitle: Text(
                              member.isGroup
                                  ? '${member.groupedAlbums.length} subfolders · ${member.formattedCount} items'
                                  : member.tileSubtitle,
                              style: TextStyle(
                                color: palette.textSecondary,
                                fontSize: 12,
                              ),
                            ),
                            trailing: Icon(
                              Icons.chevron_right_rounded,
                              color: palette.textSecondary,
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _showCreateAlbumDialog(SolariumPalette palette) async {
    final nameController = TextEditingController();
    bool isVideo = widget.controller.albumFilter == AlbumFilter.videoAlbums;
    bool isGroup = false;

    final created = await showDialog<bool>(
      context: context,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            return AlertDialog(
              backgroundColor: palette.card,
              title: Text(
                'New Album',
                style: TextStyle(
                  color: palette.textPrimary,
                  fontWeight: FontWeight.w800,
                ),
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: nameController,
                    autofocus: true,
                    style: TextStyle(color: palette.textPrimary),
                    decoration: InputDecoration(
                      hintText: 'Album name',
                      hintStyle: TextStyle(color: palette.textSecondary),
                      filled: true,
                      fillColor: palette.pill,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: BorderSide(color: palette.border),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      'Video album',
                      style: TextStyle(
                        color: palette.textPrimary,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    value: isVideo,
                    onChanged: (v) => setModalState(() => isVideo = v),
                  ),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      'Create custom album group',
                      style: TextStyle(
                        color: palette.textPrimary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    value: isGroup,
                    onChanged: (value) =>
                        setModalState(() => isGroup = value ?? false),
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context, false),
                  child: Text(
                    'Cancel',
                    style: TextStyle(color: palette.textSecondary),
                  ),
                ),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: palette.accentPill,
                    foregroundColor: Colors.white,
                  ),
                  onPressed: () => Navigator.pop(context, true),
                  child: const Text('Create'),
                ),
              ],
            );
          },
        );
      },
    );

    if (created == true && nameController.text.trim().isNotEmpty) {
      if (!isGroup) {
        widget.controller.createAlbum(nameController.text, isVideo: isVideo);
        showSolariumToast(
          context,
          'Created album ${nameController.text.trim()}',
        );
      } else {
        final selected = <String>{};
        final albums = widget.controller.visibleAlbums.toList()
          ..sort(
            (a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()),
          );
        await showDialog<void>(
          context: context,
          builder: (dialogContext) => StatefulBuilder(
            builder: (dialogContext, setDialogState) => AlertDialog(
              backgroundColor: palette.card,
              title: Text(
                'Choose folders',
                style: TextStyle(
                  color: palette.textPrimary,
                  fontWeight: FontWeight.w800,
                ),
              ),
              content: SizedBox(
                width: double.maxFinite,
                height: 320,
                child: ListView(
                  children: albums
                      .map(
                        (album) => CheckboxListTile(
                          title: Text(
                            album.title,
                            style: TextStyle(color: palette.textPrimary),
                          ),
                          subtitle: Text(
                            '${album.formattedCount} items',
                            style: TextStyle(
                              color: palette.textSecondary,
                              fontSize: 12,
                            ),
                          ),
                          value: selected.contains(album.id),
                          onChanged: (value) => setDialogState(() {
                            if (value == true) {
                              selected.add(album.id);
                            } else {
                              selected.remove(album.id);
                            }
                          }),
                        ),
                      )
                      .toList(),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  onPressed: () {
                    widget.controller.createAlbumGroup(
                      nameController.text,
                      selected.toList(),
                    );
                    Navigator.pop(dialogContext);
                  },
                  child: const Text('Create group'),
                ),
              ],
            ),
          ),
        );
        if (selected.length >= 2) {
          showSolariumToast(
            context,
            'Created group ${nameController.text.trim()}',
          );
        }
      }
    }
    nameController.dispose();
  }

  void _handleCornerBack(GalleryController ctrl) {
    if (ctrl.isSearching) {
      ctrl.toggleSearch(false);
      _searchController.clear();
      return;
    }
    if (ctrl.activeTab == MainNavTab.trash && _trashSelectionMode) {
      _exitTrashSelection();
      return;
    }
    if (ctrl.activeTab != MainNavTab.albums) {
      ctrl.setActiveTab(MainNavTab.albums);
      return;
    }
    Navigator.of(context).maybePop();
  }

  // Trash drag-to-select helpers
  void _exitTrashSelection() {
    setState(() {
      _trashSelectionMode = false;
      _trashSelectedIds.clear();
      _isTrashDragSelecting = false;
      _trashDragAnchorIndex = null;
      _trashLastHoveredIndex = null;
    });
    _trashAutoScrollTimer?.cancel();
  }

  void _toggleTrashSelectAll(List<MediaItem> items) {
    HapticFeedback.lightImpact();
    setState(() {
      _trashSelectionMode = true;
      if (_trashSelectedIds.length == items.length && items.isNotEmpty) {
        _trashSelectedIds.clear();
      } else {
        _trashSelectedIds
          ..clear()
          ..addAll(items.map((m) => m.id));
      }
    });
  }

  void _onTrashLongPressStart(List<MediaItem> items, Offset globalPosition) {
    final idx = hitTestSliverGridIndex(
      scrollViewKey: _trashScrollViewKey,
      sliverGridKey: _trashGridKey,
      scrollController: _trashScrollController,
      globalPosition: globalPosition,
      crossAxisCount: 5,
      crossAxisSpacing: 4,
      mainAxisSpacing: 4,
      childAspectRatio: 1.0,
      itemCount: items.length,
      horizontalPadding: 14,
    );
    if (idx == null) return;
    HapticFeedback.lightImpact();
    final item = items[idx];
    final shouldSelect = !_trashSelectedIds.contains(item.id);
    setState(() {
      _trashSelectionMode = true;
      _isTrashDragSelecting = true;
      _trashDragSelectValue = shouldSelect;
      _trashDragAnchorIndex = idx;
      _trashLastHoveredIndex = idx;
      _trashPreDragSelected = Set<String>.from(_trashSelectedIds);
      if (shouldSelect) {
        _trashSelectedIds.add(item.id);
      } else {
        _trashSelectedIds.remove(item.id);
      }
    });
  }

  void _onTrashLongPressMove(List<MediaItem> items, Offset globalPosition) {
    if (!_isTrashDragSelecting || _trashDragAnchorIndex == null) return;
    _trashDragGlobalPos = globalPosition;
    _updateTrashDragRange(items, globalPosition);
    _updateTrashAutoScroll(items, globalPosition);
  }

  void _updateTrashDragRange(List<MediaItem> items, Offset globalPosition) {
    final idx = hitTestSliverGridIndex(
      scrollViewKey: _trashScrollViewKey,
      sliverGridKey: _trashGridKey,
      scrollController: _trashScrollController,
      globalPosition: globalPosition,
      crossAxisCount: 5,
      crossAxisSpacing: 4,
      mainAxisSpacing: 4,
      childAspectRatio: 1.0,
      itemCount: items.length,
      horizontalPadding: 14,
    );
    if (idx == null || idx == _trashLastHoveredIndex) return;
    _trashLastHoveredIndex = idx;
    final start = idx < _trashDragAnchorIndex! ? idx : _trashDragAnchorIndex!;
    final end = idx > _trashDragAnchorIndex! ? idx : _trashDragAnchorIndex!;
    final next = Set<String>.from(_trashPreDragSelected);
    for (var i = start; i <= end; i++) {
      if (_trashDragSelectValue) {
        next.add(items[i].id);
      } else {
        next.remove(items[i].id);
      }
    }
    HapticFeedback.lightImpact();
    setState(() {
      _trashSelectedIds
        ..clear()
        ..addAll(next);
    });
  }

  void _updateTrashAutoScroll(List<MediaItem> items, Offset globalPosition) {
    final box =
        _trashScrollViewKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !_trashScrollController.hasClients) return;
    final top = box.localToGlobal(Offset.zero).dy;
    final bottom = top + box.size.height;

    double delta = 0;
    if (globalPosition.dy < top + 56) {
      delta = -10;
    } else if (globalPosition.dy > bottom - 84) {
      delta = 10;
    }

    if (delta == 0) {
      _trashAutoScrollTimer?.cancel();
      _trashAutoScrollTimer = null;
      return;
    }

    _trashAutoScrollTimer ??= Timer.periodic(const Duration(milliseconds: 24), (
      _,
    ) {
      if (!_isTrashDragSelecting || !_trashScrollController.hasClients) {
        _trashAutoScrollTimer?.cancel();
        _trashAutoScrollTimer = null;
        return;
      }
      final pos = _trashScrollController.position;
      final nextOffset = (pos.pixels + delta).clamp(0.0, pos.maxScrollExtent);
      if (nextOffset != pos.pixels) {
        _trashScrollController.jumpTo(nextOffset);
        if (_trashDragGlobalPos != null) {
          _updateTrashDragRange(items, _trashDragGlobalPos!);
        }
      }
    });
  }

  void _onTrashLongPressEnd() {
    _trashAutoScrollTimer?.cancel();
    _trashAutoScrollTimer = null;
    if (_isTrashDragSelecting) {
      setState(() {
        _isTrashDragSelecting = false;
        _trashDragAnchorIndex = null;
        _trashLastHoveredIndex = null;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final ctrl = widget.controller;
        final palette = SolariumPalette.fromSettings(
          ctrl.settings,
          MediaQuery.platformBrightnessOf(context),
        );
        final albums = ctrl.filteredAlbums;
        final selectedGroups = _selectedAlbumGroups();
        final selectedAlbums = _selectedAlbums();
        final hasPinnedSelection = selectedAlbums.any(
          (album) => album.isPinned,
        );
        final allSelectedPinned =
            selectedAlbums.isNotEmpty &&
            selectedAlbums.every((album) => album.isPinned);
        final showTrashSelectionBar =
            ctrl.activeTab == MainNavTab.trash && _trashSelectionMode;
        final trashItems = ctrl.trashItems;

        return WillPopScope(
          onWillPop: () async {
            if (ctrl.isSearching) {
              _handleCornerBack(ctrl);
              return false;
            }
            if (showTrashSelectionBar) {
              _exitTrashSelection();
              return false;
            }
            if (_albumSelectionMode) {
              _closeAlbumSelection();
              return false;
            }
            if (ctrl.activeTab == MainNavTab.albums &&
                ctrl.albumFilter == AlbumFilter.videoAlbums) {
              ctrl.setAlbumFilter(AlbumFilter.photoAlbums);
              showSolariumToast(context, 'Photo Albums', bottom: 112);
              return false;
            }
            if (ctrl.activeTab != MainNavTab.albums) {
              ctrl.setActiveTab(MainNavTab.albums);
              showSolariumToast(context, 'Albums', bottom: 112);
              return false;
            }
            final now = DateTime.now();
            if (_lastBackPress != null &&
                now.difference(_lastBackPress!) <= const Duration(seconds: 2)) {
              await SystemNavigator.pop();
              return false;
            }
            _lastBackPress = now;
            showSolariumToast(context, 'Tap back again to exit', bottom: 112);
            return false;
          },
          child: Scaffold(
            backgroundColor: palette.background,
            body: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onLongPress: () {
                if (_isDraggingAlbum || _isTrashDragSelecting) return;
                HapticFeedback.lightImpact();
                _openMoreOptions(ctrl, palette);
              },
              child: Stack(
                children: [
                  SafeArea(
                    bottom: false,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (ctrl.activeTab != MainNavTab.trash)
                          _buildTopBar(ctrl, palette),
                        Expanded(
                          child: switch (ctrl.activeTab) {
                            MainNavTab.albums => _buildAlbumsBody(
                              ctrl,
                              palette,
                              albums,
                            ),
                            MainNavTab.trash => _buildTrashBody(ctrl, palette),
                            MainNavTab.highlights => _buildHighlightsBody(
                              ctrl,
                              palette,
                            ),
                            MainNavTab.explore => _buildExploreBody(
                              ctrl,
                              palette,
                            ),
                            MainNavTab.favourites => _buildFavouritesBody(
                              ctrl,
                              palette,
                            ),
                            MainNavTab.vault => _buildVaultBody(ctrl, palette),
                          },
                        ),
                      ],
                    ),
                  ),
                  if (showTrashSelectionBar)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: MediaQuery.paddingOf(context).bottom + 14,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          FloatingSelectionCountPill(
                            palette: palette,
                            selectedCount: _trashSelectedIds.length,
                            allSelected:
                                trashItems.isNotEmpty &&
                                _trashSelectedIds.length == trashItems.length,
                            onClose: _exitTrashSelection,
                            onToggleSelectAll: () =>
                                _toggleTrashSelectAll(trashItems),
                          ),
                          const SizedBox(height: 8),
                          TrashSelectionActionBar(
                            palette: palette,
                            onRestore: () async {
                              if (_trashSelectedIds.isEmpty) return;
                              final count = _trashSelectedIds.length;
                              await ctrl.restoreTrashItems(
                                Set<String>.from(_trashSelectedIds),
                              );
                              if (!mounted) return;
                              _exitTrashSelection();
                              showSolariumToast(
                                this.context,
                                'Restored $count item${count == 1 ? '' : 's'}',
                              );
                            },
                            onDeletePermanently: () async {
                              if (_trashSelectedIds.isEmpty) return;
                              final count = _trashSelectedIds.length;
                              final confirmed =
                                  await showSolariumDeleteConfirmation(
                                    context: this.context,
                                    palette: palette,
                                    title: 'Delete permanently?',
                                    message:
                                        'Permanently delete $count item${count == 1 ? '' : 's'}? This cannot be undone.',
                                    confirmLabel: 'Permanently Delete',
                                  );
                              if (!confirmed) return;
                              final ok = await ctrl.permanentlyDeleteTrashItems(
                                Set<String>.from(_trashSelectedIds),
                              );
                              if (!mounted) return;
                              if (!ok) {
                                showSolariumToast(
                                  this.context,
                                  'Storage permission is required to delete',
                                );
                                return;
                              }
                              _exitTrashSelection();
                              showSolariumToast(
                                this.context,
                                'Deleted $count item${count == 1 ? '' : 's'} permanently',
                              );
                            },
                          ),
                        ],
                      ),
                    )
                  else if (_albumSelectionMode)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: MediaQuery.paddingOf(context).bottom + 14,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          FloatingSelectionCountPill(
                            palette: palette,
                            selectedCount: _selectedAlbumIds.length,
                            allSelected:
                                albums.isNotEmpty &&
                                _selectedAlbumIds.length == albums.length,
                            onClose: _closeAlbumSelection,
                            onToggleSelectAll: () =>
                                _toggleSelectAllAlbums(albums),
                          ),
                          const SizedBox(height: 8),
                          AlbumMultiSelectActionBar(
                            palette: palette,
                            enabled: _selectedAlbumIds.isNotEmpty,
                            showCover: _selectedAlbumIds.length == 1,
                            hasPinned: hasPinnedSelection,
                            allPinned: allSelectedPinned,
                            onCover: _setSelectedAlbumCover,
                            onPin: () => _setSelectedAlbumsPinned(true),
                            onUnpin: () => _setSelectedAlbumsPinned(false),
                            onHide: () => _applyAlbumAction(
                              'Hidden selected album${_selectedAlbumIds.length == 1 ? '' : 's'}',
                              (album) => ctrl.hideAlbum(album.id),
                            ),
                            onExclude: () => _applyAlbumAction(
                              'Excluded selected album${_selectedAlbumIds.length == 1 ? '' : 's'}',
                              (album) => ctrl.excludeAlbum(album.id),
                            ),
                            onDelete: _deleteSelectedAlbums,
                          ),
                          const SizedBox(height: 8),
                          if (selectedGroups.isNotEmpty)
                            AlbumGroupSelectionActionBar(
                              palette: palette,
                              onRename: _renameSelectedAlbumGroup,
                              onUngroup: _ungroupSelectedAlbums,
                            ),
                          if (selectedGroups.isNotEmpty)
                            const SizedBox(height: 8),
                        ],
                      ),
                    )
                  else
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: MediaQuery.paddingOf(context).bottom + 12,
                      child: SolariumFloatingNavBar(
                        palette: palette,
                        activeTab: ctrl.activeTab,
                        visibleTabs: ctrl.settings.visibleNavTabs,
                        navigationOrder: ctrl.settings.navigationOrder,
                        onReorder: ctrl.setNavigationOrder,
                        isSearching: ctrl.isSearching,
                        onSelectTab: (tab) {
                          if (tab != MainNavTab.trash && _trashSelectionMode) {
                            _exitTrashSelection();
                          }
                          ctrl.setActiveTab(tab);
                        },
                        onToggleSearch: () {
                          ctrl.toggleSearch();
                          if (!ctrl.isSearching) {
                            _searchController.clear();
                          } else if (ctrl.activeTab != MainNavTab.albums) {
                            ctrl.setActiveTab(MainNavTab.albums);
                          }
                          if (ctrl.isSearching) {
                            WidgetsBinding.instance.addPostFrameCallback((_) {
                              if (mounted) {
                                _searchController.selection =
                                    TextSelection.collapsed(
                                      offset: _searchController.text.length,
                                    );
                                _searchFocusNode.requestFocus();
                              }
                            });
                          }
                        },
                        onOpenSettings: _openSettings,
                        onOpenSidebar: () => _openMoreOptions(ctrl, palette),
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildTopBar(GalleryController ctrl, SolariumPalette palette) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
      child: Align(
        alignment: Alignment.centerLeft,
        child: GestureDetector(
          onTap: () => ctrl.setActiveTab(MainNavTab.albums),
          child: const SolariumLogo(size: 38),
        ),
      ),
    );
  }

  Widget _buildAlbumsBody(
    GalleryController ctrl,
    SolariumPalette palette,
    List<AlbumItem> albums,
  ) {
    final searchResults = ctrl.isSearching
        ? ctrl.performUniversalSearch()
        : null;
    final showUniversalMedia =
        ctrl.isSearching &&
        (ctrl.searchQuery.trim().isNotEmpty ||
            ctrl.searchType != UniversalSearchType.all);

    return ExpressiveRefreshIndicator(
      key: _refreshKey,
      color: palette.accentSoftText,
      onRefresh: ctrl.loadDeviceMedia,
      child: GestureDetector(
        onScaleStart: (details) {
          _albumPinchBase = ctrl.albumGridColumns.toDouble();
          _lastAlbumPinchColumn = ctrl.albumGridColumns;
        },
        onScaleUpdate: (details) {
          if (details.scale == 1.0) return;
          final next = (_albumPinchBase / details.scale).round().clamp(1, 10);
          if (next != _lastAlbumPinchColumn) {
            _lastAlbumPinchColumn = next;
            HapticFeedback.selectionClick();
          }
          ctrl.setAlbumGridColumns(next);
        },
        child: CustomScrollView(
          physics: const BouncingScrollPhysics(
            parent: AlwaysScrollableScrollPhysics(),
          ),
          controller: _albumsScrollController,
          cacheExtent: 1200,
          slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Row(
                            children: [
                              Flexible(
                                child: Text(
                                  'Albums',
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: palette.textPrimary,
                                    fontSize: 21,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                '${albums.length}',
                                style: TextStyle(
                                  color: palette.textSecondary,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        _HeaderActionChip(
                          palette: palette,
                          label: ctrl.sortModeLabel,
                          onTap: ctrl.cycleSortMode,
                        ),
                        const SizedBox(width: 6),
                        _HeaderIconChip(
                          palette: palette,
                          icon: ctrl.sortAscending
                              ? Icons.arrow_upward_rounded
                              : Icons.arrow_downward_rounded,
                          onTap: ctrl.toggleSortDirection,
                        ),
                        const SizedBox(width: 6),
                        _HeaderIconChip(
                          palette: palette,
                          icon: Icons.grid_view_rounded,
                          onTap: ctrl.cycleAlbumGridColumns,
                        ),
                        const SizedBox(width: 6),
                        _HeaderIconChip(
                          palette: palette,
                          icon: Icons.add_rounded,
                          isAccent: true,
                          onTap: () => _showCreateAlbumDialog(palette),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(
                          child: _FilterPill(
                            label: 'All',
                            selected: ctrl.albumFilter == AlbumFilter.all,
                            palette: palette,
                            onTap: () => ctrl.setAlbumFilter(AlbumFilter.all),
                          ),
                        ),
                        const SizedBox(width: 3),
                        Expanded(
                          child: _FilterPill(
                            label: 'Photo albums',
                            selected:
                                ctrl.albumFilter == AlbumFilter.photoAlbums,
                            palette: palette,
                            onTap: () =>
                                ctrl.setAlbumFilter(AlbumFilter.photoAlbums),
                          ),
                        ),
                        const SizedBox(width: 3),
                        Expanded(
                          child: _FilterPill(
                            label: 'Video albums',
                            selected:
                                ctrl.albumFilter == AlbumFilter.videoAlbums,
                            palette: palette,
                            onTap: () =>
                                ctrl.setAlbumFilter(AlbumFilter.videoAlbums),
                          ),
                        ),
                      ],
                    ),
                    AnimatedSize(
                      duration: const Duration(milliseconds: 300),
                      curve: Curves.easeOutCubic,
                      child: ctrl.isSearching
                          ? Padding(
                              padding: const EdgeInsets.only(top: 12),
                              child: AnimatedSwitcher(
                                duration: const Duration(milliseconds: 260),
                                switchInCurve: Curves.easeOutCubic,
                                switchOutCurve: Curves.easeInCubic,
                                transitionBuilder: (child, animation) {
                                  final offset = Tween<Offset>(
                                    begin: const Offset(0, -0.08),
                                    end: Offset.zero,
                                  ).animate(animation);
                                  return FadeTransition(
                                    opacity: animation,
                                    child: SlideTransition(
                                      position: offset,
                                      child: ScaleTransition(
                                        scale: Tween<double>(
                                          begin: 0.98,
                                          end: 1,
                                        ).animate(animation),
                                        child: child,
                                      ),
                                    ),
                                  );
                                },
                                child: Container(
                                  key: const ValueKey('album-search'),
                                  height: 44,
                                  decoration: BoxDecoration(
                                    color: palette.pill,
                                    borderRadius: BorderRadius.circular(22),
                                    border: Border.all(color: palette.border),
                                  ),
                                  child: TextField(
                                    controller: _searchController,
                                    focusNode: _searchFocusNode,
                                    onChanged: ctrl.updateSearchQuery,
                                    style: TextStyle(
                                      color: palette.textPrimary,
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                    ),
                                    decoration: InputDecoration(
                                      hintText: 'Search folders, images, GIFs, videos...',
                                      hintStyle: TextStyle(
                                        color: palette.textSecondary,
                                      ),
                                      prefixIcon: Icon(
                                        Icons.search_rounded,
                                        color: palette.textSecondary,
                                        size: 20,
                                      ),
                                      suffixIcon:
                                          _searchController.text.isNotEmpty
                                          ? IconButton(
                                              icon: Icon(
                                                Icons.clear_rounded,
                                                color: palette.textSecondary,
                                                size: 18,
                                              ),
                                              onPressed: () {
                                                _searchController.clear();
                                                ctrl.updateSearchQuery('');
                                              },
                                            )
                                          : null,
                                      border: InputBorder.none,
                                      contentPadding:
                                          const EdgeInsets.symmetric(
                                            vertical: 10,
                                          ),
                                    ),
                                  ),
                                ),
                              ),
                            )
                          : const SizedBox.shrink(),
                    ),
                    if (ctrl.isSearching) ...[
                      const SizedBox(height: 10),
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            for (final entry in const [
                              (UniversalSearchType.all, 'All'),
                              (UniversalSearchType.folders, 'Folders'),
                              (UniversalSearchType.images, 'Images'),
                              (UniversalSearchType.gifs, 'GIFs'),
                              (UniversalSearchType.videos, 'Videos'),
                            ]) ...[
                              _FilterPill(
                                label: entry.$2,
                                selected: ctrl.searchType == entry.$1,
                                palette: palette,
                                onTap: () => ctrl.setSearchType(entry.$1),
                              ),
                              const SizedBox(width: 6),
                            ],
                          ],
                        ),
                      ),
                    ],
                    if (_isDraggingAlbum) ...[
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 7,
                        ),
                        decoration: BoxDecoration(
                          color: palette.accentIconBg,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: palette.accent),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.folder_copy_outlined,
                              size: 15,
                              color: palette.accentSoftText,
                            ),
                            const SizedBox(width: 8),
                            Text(
                              'Drop on center to group · Drop on edge to reorder',
                              style: TextStyle(
                                color: palette.textPrimary,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    if (ctrl.isLimitedAccess) ...[
                      const SizedBox(height: 10),
                      GestureDetector(
                        onTap: ctrl.requestMoreLimitedPhotos,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: palette.accentIconBg,
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(color: palette.border),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.photo_library_outlined,
                                size: 16,
                                color: palette.accentSoftText,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'Limited media access · Tap to select more',
                                  style: TextStyle(
                                    color: palette.textPrimary,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              Icon(
                                Icons.chevron_right_rounded,
                                size: 18,
                                color: palette.textSecondary,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 16),
                  ],
                ),
              ),
            ),
            if (showUniversalMedia && searchResults != null) ...[
              if (searchResults.albums.isEmpty &&
                  searchResults.mediaItems.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 90),
                      child: Text(
                        'No matching folders or media found',
                        style: TextStyle(
                          color: palette.textSecondary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                )
              else ...[
                if (searchResults.albums.isNotEmpty) ...[
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                      child: Text(
                        'Folders (${searchResults.albums.length})',
                        style: TextStyle(
                          color: palette.accentSoftText,
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                    sliver: SliverGrid(
                      delegate: SliverChildBuilderDelegate((context, index) {
                        final album = searchResults.albums[index];
                        return _AlbumGridTile(
                          album: album,
                          columns: ctrl.albumGridColumns,
                          onTap: () => _openAlbum(album),
                        );
                      }, childCount: searchResults.albums.length),
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: ctrl.albumGridColumns,
                        crossAxisSpacing: 8,
                        mainAxisSpacing: 8,
                        childAspectRatio: 1.0,
                      ),
                    ),
                  ),
                ],
                if (searchResults.mediaItems.isNotEmpty) ...[
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                      child: Text(
                        'Media (${searchResults.mediaItems.length})',
                        style: TextStyle(
                          color: palette.accentSoftText,
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 110),
                    sliver: SliverGrid(
                      delegate: SliverChildBuilderDelegate((context, index) {
                        final item = searchResults.mediaItems[index];
                        return GestureDetector(
                          onTap: () => _openMediaViewer(
                            searchResults.mediaItems,
                            index,
                            'Search Results',
                          ),
                          child: MediaArtworkTile(
                            item: item,
                            borderRadius: 10,
                            showBadges: ctrl.settings.showMediaBadges,
                            thumbnailSize: 200,
                          ),
                        );
                      }, childCount: searchResults.mediaItems.length),
                      gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 4,
                            crossAxisSpacing: 4,
                            mainAxisSpacing: 4,
                          ),
                    ),
                  ),
                ] else
                  const SliverToBoxAdapter(child: SizedBox(height: 100)),
              ],
            ] else if (ctrl.loadStatus == MediaLoadStatus.loading &&
                albums.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: Center(
                  child: CircularProgressIndicator(
                    color: palette.accentSoftText,
                    strokeWidth: 2.8,
                  ),
                ),
              )
            else if (ctrl.loadStatus == MediaLoadStatus.permissionDenied)
              SliverFillRemaining(
                hasScrollBody: false,
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(28, 0, 28, 96),
                    child: Container(
                      padding: const EdgeInsets.all(22),
                      decoration: BoxDecoration(
                        color: palette.card,
                        borderRadius: BorderRadius.circular(24),
                        border: Border.all(color: palette.border),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 52,
                            height: 52,
                            decoration: BoxDecoration(
                              color: palette.accentIconBg,
                              borderRadius: BorderRadius.circular(16),
                            ),
                            child: Icon(
                              Icons.photo_library_outlined,
                              color: palette.accentSoftText,
                              size: 26,
                            ),
                          ),
                          const SizedBox(height: 14),
                          Text(
                            'Media access required',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: palette.textPrimary,
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'Allow Solarium Gallery to access your device photos, videos, and albums.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: palette.textSecondary,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              height: 1.4,
                            ),
                          ),
                          const SizedBox(height: 18),
                          Wrap(
                            alignment: WrapAlignment.center,
                            spacing: 10,
                            runSpacing: 10,
                            children: [
                              FilledButton(
                                style: FilledButton.styleFrom(
                                  backgroundColor: palette.accentPill,
                                  foregroundColor: Colors.white,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(20),
                                  ),
                                ),
                                onPressed: () => ctrl.loadDeviceMedia(
                                  forcePermissionPrompt: true,
                                ),
                                child: const Text(
                                  'Grant access',
                                  style: TextStyle(fontWeight: FontWeight.w700),
                                ),
                              ),
                              OutlinedButton(
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: palette.textPrimary,
                                  side: BorderSide(color: palette.border),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(20),
                                  ),
                                ),
                                onPressed: ctrl.openPermissionSettings,
                                child: const Text(
                                  'Settings',
                                  style: TextStyle(fontWeight: FontWeight.w700),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              )
            else if (albums.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 90),
                    child: Text(
                      ctrl.loadError != null
                          ? 'Unable to load device media'
                          : 'No albums found on this device',
                      style: TextStyle(
                        color: palette.textSecondary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              )
            else
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 110),
                sliver: SliverGrid(
                  delegate: SliverChildBuilderDelegate((context, index) {
                    final album = albums[index];
                    return _DraggableAlbumGridTile(
                      album: album,
                      columns: ctrl.albumGridColumns,
                      palette: palette,
                      selected: _selectedAlbumIds.contains(
                        _albumSelectionKey(album),
                      ),
                      onTap: () => _openAlbum(album),
                      onLongPress: () => _toggleAlbumSelection(album),
                      onDragStarted: () {
                        HapticFeedback.lightImpact();
                        setState(() => _isDraggingAlbum = true);
                      },
                      onDragEnded: () {
                        if (mounted) {
                          setState(() => _isDraggingAlbum = false);
                        }
                      },
                      onReorderOnto: (draggedId) {
                        HapticFeedback.lightImpact();
                        ctrl.reorderAlbumById(draggedId, album.id);
                      },
                      onGroupOnto: (draggedId) {
                        HapticFeedback.mediumImpact();
                        ctrl.groupAlbums(draggedId, album.id);
                        showSolariumToast(
                          context,
                          album.isGroup
                              ? 'Added to ${album.title}'
                              : 'Created "${album.title} Group"',
                        );
                      },
                    );
                  }, childCount: albums.length),
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: ctrl.albumGridColumns,
                    crossAxisSpacing: 8,
                    mainAxisSpacing: 8,
                    childAspectRatio: 1.0,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildTrashBody(GalleryController ctrl, SolariumPalette palette) {
    final items = ctrl.trashItems;
    final allSelected =
        items.isNotEmpty && _trashSelectedIds.length == items.length;

    return GestureDetector(
      onLongPressStart: (d) => _onTrashLongPressStart(items, d.globalPosition),
      onLongPressMoveUpdate: (d) =>
          _onTrashLongPressMove(items, d.globalPosition),
      onLongPressEnd: (_) => _onTrashLongPressEnd(),
      onLongPressCancel: _onTrashLongPressEnd,
      child: CustomScrollView(
        key: _trashScrollViewKey,
        controller: _trashScrollController,
        cacheExtent: 1200,
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 14),
              child: Row(
                children: [
                  Material(
                    color: palette.elevated,
                    shape: const CircleBorder(),
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: () {
                        if (_trashSelectionMode) {
                          _exitTrashSelection();
                        } else {
                          ctrl.setActiveTab(MainNavTab.albums);
                        }
                      },
                      child: SizedBox(
                        width: 40,
                        height: 40,
                        child: Icon(
                          Icons.arrow_back_rounded,
                          color: palette.textPrimary,
                          size: 20,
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
                          'Trash',
                          style: TextStyle(
                            color: palette.textPrimary,
                            fontSize: 19,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          items.isEmpty
                              ? (ctrl.settings.trashAutoDelete ==
                                        TrashAutoDeleteOption.off
                                    ? 'Auto-deletes manually'
                                    : 'Auto-deletes after ${ctrl.settings.trashAutoDelete.name.replaceAll('days', '')} days')
                              : '${items.length} items · Hold & drag to select',
                          style: TextStyle(
                            color: palette.textSecondary,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (items.isNotEmpty)
                    PopupMenuButton<String>(
                      color: palette.elevated,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(18),
                        side: BorderSide(color: palette.border),
                      ),
                      onSelected: (value) async {
                        if (value == 'select_all') {
                          setState(() {
                            _trashSelectionMode = true;
                            _trashSelectedIds
                              ..clear()
                              ..addAll(items.map((m) => m.id));
                          });
                        } else if (value == 'deselect') {
                          _exitTrashSelection();
                        } else if (value == 'restore_all') {
                          await ctrl.restoreTrashItems(
                            items.map((m) => m.id).toSet(),
                          );
                          _exitTrashSelection();
                          if (mounted) {
                            showSolariumToast(context, 'Restored all items');
                          }
                        } else if (value == 'empty') {
                          final confirmed = await showSolariumDeleteConfirmation(
                            context: context,
                            palette: palette,
                            title: 'Delete all permanently?',
                            message:
                                'Permanently remove all ${items.length} items in Trash? This cannot be undone.',
                            confirmLabel: 'Delete all permanently',
                          );
                          if (!confirmed) return;
                          final ok = await ctrl.emptyTrash();
                          _exitTrashSelection();
                          if (mounted) {
                            showSolariumToast(
                              context,
                              ok
                                  ? 'Trash emptied permanently'
                                  : 'Storage permission is required to delete',
                            );
                          }
                        }
                      },
                      itemBuilder: (_) => [
                        if (!allSelected)
                          PopupMenuItem(
                            value: 'select_all',
                            child: Text(
                              'Select all',
                              style: TextStyle(
                                color: palette.textPrimary,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        if (_trashSelectedIds.isNotEmpty)
                          PopupMenuItem(
                            value: 'deselect',
                            child: Text(
                              'Deselect',
                              style: TextStyle(
                                color: palette.textPrimary,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        PopupMenuItem(
                          value: 'restore_all',
                          child: Text(
                            'Restore all',
                            style: TextStyle(
                              color: palette.textPrimary,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        const PopupMenuItem(
                          value: 'empty',
                          child: Text(
                            'Delete all permanently',
                            style: TextStyle(
                              color: Color(0xFFFF8A80),
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                      child: Container(
                        width: 38,
                        height: 38,
                        decoration: BoxDecoration(
                          color: palette.elevated,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          Icons.more_vert_rounded,
                          color: palette.textPrimary,
                          size: 20,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          if (items.isEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 100),
                  child: Text(
                    'Trash is empty',
                    style: TextStyle(
                      color: palette.textSecondary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 150),
              sliver: SliverGrid(
                key: _trashGridKey,
                delegate: SliverChildBuilderDelegate((context, index) {
                  final item = items[index];
                  final isSelected = _trashSelectedIds.contains(item.id);
                  return GestureDetector(
                    onTap: () {
                      HapticFeedback.lightImpact();
                      setState(() {
                        _trashSelectionMode = true;
                        if (isSelected) {
                          _trashSelectedIds.remove(item.id);
                        } else {
                          _trashSelectedIds.add(item.id);
                        }
                      });
                    },
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          MediaArtworkTile(
                            item: item,
                            showBadges: ctrl.settings.showMediaBadges,
                            thumbnailSize: 180,
                          ),
                          IgnorePointer(
                            child: SelectionTileOverlay(
                              isSelected: isSelected,
                              palette: palette,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }, childCount: items.length),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 5,
                  crossAxisSpacing: 4,
                  mainAxisSpacing: 4,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildFavouritesBody(GalleryController ctrl, SolariumPalette palette) {
    final favs = ctrl.favoriteMediaItems;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 110),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                'Favourites',
                style: TextStyle(
                  color: palette.textPrimary,
                  fontSize: 21,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '${favs.length}',
                style: TextStyle(
                  color: palette.textSecondary,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Expanded(
            child: favs.isEmpty
                ? Center(
                    child: Text(
                      'No favourite media yet',
                      style: TextStyle(
                        color: palette.textSecondary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  )
                : GridView.builder(
                    cacheExtent: 1200,
                    addAutomaticKeepAlives: true,
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 4,
                          crossAxisSpacing: 4,
                          mainAxisSpacing: 4,
                        ),
                    itemCount: favs.length,
                    itemBuilder: (context, index) {
                      final item = favs[index];
                      return GestureDetector(
                        onTap: () =>
                            _openMediaViewer(favs, index, 'Favourites'),
                        child: MediaArtworkTile(
                          item: item,
                          borderRadius: 10,
                          showBadges: ctrl.settings.showMediaBadges,
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildVaultBody(GalleryController ctrl, SolariumPalette palette) {
    final vault = ctrl.vaultItems;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 110),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                'Vault',
                style: TextStyle(
                  color: palette.textPrimary,
                  fontSize: 21,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '${vault.length}',
                style: TextStyle(
                  color: palette.textSecondary,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const Spacer(),
              if (vault.isNotEmpty)
                _HeaderActionChip(
                  palette: palette,
                  label: 'Restore all',
                  onTap: () {
                    ctrl.restoreFromVault(vault.map((m) => m.id).toSet());
                    showSolariumToast(context, 'Restored items from Vault');
                  },
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'Private protected items · Tap an item to restore to its album',
            style: TextStyle(
              color: palette.textSecondary,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 14),
          Expanded(
            child: vault.isEmpty
                ? Center(
                    child: Text(
                      'Vault is empty',
                      style: TextStyle(
                        color: palette.textSecondary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  )
                : GridView.builder(
                    cacheExtent: 1200,
                    addAutomaticKeepAlives: true,
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 4,
                          crossAxisSpacing: 4,
                          mainAxisSpacing: 4,
                        ),
                    itemCount: vault.length,
                    itemBuilder: (context, index) {
                      final item = vault[index];
                      return GestureDetector(
                        onTap: () {
                          ctrl.restoreFromVault({item.id});
                          showSolariumToast(
                            context,
                            'Restored ${item.title} from Vault',
                          );
                        },
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            MediaArtworkTile(
                              item: item,
                              borderRadius: 10,
                              showBadges: ctrl.settings.showMediaBadges,
                            ),
                            Positioned(
                              top: 4,
                              right: 4,
                              child: Container(
                                padding: const EdgeInsets.all(4),
                                decoration: BoxDecoration(
                                  color: Colors.black.withValues(alpha: 0.65),
                                  shape: BoxShape.circle,
                                ),
                                child: const Icon(
                                  Icons.lock_open_rounded,
                                  color: Colors.white,
                                  size: 13,
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildHighlightsBody(GalleryController ctrl, SolariumPalette palette) {
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            palette.background,
            palette.accentPill.withValues(alpha: .24),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: Stack(
        children: [
          Positioned.fill(
            child: CustomPaint(
              painter: _WrappedBackdropPainter(palette.border),
            ),
          ),
          SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 42, 24, 118),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.auto_awesome_rounded,
                    color: palette.accentSoftText,
                    size: 34,
                  ),
                  const Spacer(),
                  Text(
                    'Solarium Wrapped',
                    style: TextStyle(
                      color: palette.textPrimary,
                      fontSize: 42,
                      height: .95,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Your photos, videos and moments — the year in review.',
                    style: TextStyle(
                      color: palette.textSecondary,
                      fontSize: 17,
                      height: 1.25,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 28),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: () => Navigator.of(context).push(
                        PageRouteBuilder<void>(
                          opaque: true,
                          pageBuilder: (_, _, _) =>
                              SolariumWrappedScreen(controller: ctrl),
                        ),
                      ),
                      style: FilledButton.styleFrom(
                        backgroundColor: palette.accentPill,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 17),
                      ),
                      child: const Text(
                        'Start Recap',
                        style: TextStyle(fontWeight: FontWeight.w900),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Center(
                    child: TextButton(
                      onPressed: () => _showWrappedPrivacyFilters(palette),
                      child: Text(
                        'Hide people, places or dates',
                        style: TextStyle(
                          color: palette.textSecondary,
                          decoration: TextDecoration.underline,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _showWrappedPrivacyFilters(SolariumPalette palette) {
    var hidePeople = false;
    var hidePlaces = false;
    var hideDates = false;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: palette.card,
      showDragHandle: true,
      builder: (context) => StatefulBuilder(
        builder: (context, setModalState) => Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Recap privacy filters',
                style: TextStyle(
                  color: palette.textPrimary,
                  fontSize: 20,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Choose what Solarium Wrapped should leave out.',
                style: TextStyle(color: palette.textSecondary),
              ),
              SwitchListTile.adaptive(
                title: const Text('People'),
                value: hidePeople,
                onChanged: (value) => setModalState(() => hidePeople = value),
              ),
              SwitchListTile.adaptive(
                title: const Text('Places'),
                value: hidePlaces,
                onChanged: (value) => setModalState(() => hidePlaces = value),
              ),
              SwitchListTile.adaptive(
                title: const Text('Sensitive dates'),
                value: hideDates,
                onChanged: (value) => setModalState(() => hideDates = value),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildExploreBody(GalleryController ctrl, SolariumPalette palette) {
    ctrl.ensureExploreIndex();
    final albums = ctrl.visibleAlbums;
    final media = ctrl.exploreMediaItems;
    if (!_exploreOffsetRestored) {
      _exploreOffsetRestored = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_exploreScrollController.hasClients) return;
        final offset = ctrl.getTabScrollOffset(MainNavTab.explore);
        if (ctrl.settings.rememberScrollPosition && offset > 0) {
          _exploreScrollController.jumpTo(
            offset.clamp(
              0.0,
              _exploreScrollController.position.maxScrollExtent,
            ),
          );
        }
      });
    }
    return ListView(
      controller: _exploreScrollController,
      cacheExtent: 1200,
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 110),
      children: [
        Text(
          'Explore',
          style: TextStyle(
            color: palette.textPrimary,
            fontSize: 21,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 14),
        Text(
          'Collections',
          style: TextStyle(
            color: palette.textSecondary,
            fontSize: 13,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: 48,
          child: ListView(
            scrollDirection: Axis.horizontal,
            physics: const BouncingScrollPhysics(),
            children: albums.map((album) {
              return Padding(
                padding: const EdgeInsets.only(right: 8),
                child: GestureDetector(
                  onTap: () => _openAlbum(album),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: palette.card,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: palette.border),
                    ),
                    child: Text(
                      '${album.title} · ${album.shortBadgeCount}',
                      style: TextStyle(
                        color: palette.textPrimary,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
        ),
        const SizedBox(height: 18),
        Text(
          'All media',
          style: TextStyle(
            color: palette.textSecondary,
            fontSize: 13,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 8),
        if (media.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 40),
            child: Center(
              child: Text(
                ctrl.isExploreConsolidating
                    ? 'Preparing your media...'
                    : 'No media discovered',
                style: TextStyle(color: palette.textSecondary),
              ),
            ),
          )
        else
          GestureDetector(
            onScaleStart: (_) =>
                _explorePinchBase = ctrl.exploreGridColumns.toDouble(),
            onScaleUpdate: (details) {
              if (details.scale == 1.0) return;
              ctrl.setExploreGridColumns(
                (_explorePinchBase / details.scale).round().clamp(1, 10),
              );
            },
            child: GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              cacheExtent: 1200,
              addAutomaticKeepAlives: true,
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: ctrl.exploreGridColumns,
                crossAxisSpacing: 5,
                mainAxisSpacing: 5,
              ),
              itemCount: media.length,
              itemBuilder: (context, index) => RepaintBoundary(
                child: GestureDetector(
                  onTap: () => _openMediaViewer(media, index, 'All media'),
                  child: MediaArtworkTile(
                    item: media[index],
                    borderRadius: 10,
                    thumbnailSize: 260,
                  ),
                ),
              ),
            ),
          ),
        if (ctrl.isExploreConsolidating || ctrl.hasMoreExploreItems)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 18),
            child: Center(
              child: Text(
                ctrl.isExploreConsolidating
                    ? 'Indexing more media…'
                    : 'Scroll for more',
                style: TextStyle(
                  color: palette.textSecondary,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        /* Legacy collection chips remain a separate curated strip. */
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: albums.map((album) {
            return GestureDetector(
              onTap: () => _openAlbum(album),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: palette.card,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: palette.border),
                ),
                child: Text(
                  '${album.title} · ${album.shortBadgeCount}',
                  style: TextStyle(
                    color: palette.textPrimary,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            );
          }).toList(),
        ),
      ],
    );
  }
}

class _NestedAlbumScreen extends StatelessWidget {
  const _NestedAlbumScreen({
    required this.controller,
    required this.group,
    required this.palette,
  });

  final GalleryController controller;
  final AlbumItem group;
  final SolariumPalette palette;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final liveGroup = controller.allAlbums.firstWhere(
          (album) => album.id == group.id,
          orElse: () => group,
        );
        final children = liveGroup.groupedAlbums;
        return Scaffold(
          backgroundColor: palette.background,
          body: SafeArea(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 6, 16, 12),
                  child: Row(
                    children: [
                      IconButton(
                        tooltip: 'Back',
                        onPressed: () => Navigator.of(context).pop(),
                        icon: Icon(
                          Icons.arrow_back_rounded,
                          color: palette.textPrimary,
                        ),
                      ),
                      Expanded(
                        child: Text(
                          liveGroup.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: palette.textPrimary,
                            fontSize: 22,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      Text(
                        '${children.length} albums',
                        style: TextStyle(
                          color: palette.textSecondary,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Text(
                    'Albums / ${liveGroup.title}',
                    style: TextStyle(
                      color: palette.textSecondary,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Expanded(
                  child: children.isEmpty
                      ? Center(
                          child: Text(
                            'No nested albums',
                            style: TextStyle(color: palette.textSecondary),
                          ),
                        )
                      : GridView.builder(
                          cacheExtent: 1200,
                          addAutomaticKeepAlives: true,
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                          physics: const BouncingScrollPhysics(),
                          gridDelegate:
                              const SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: 2,
                                crossAxisSpacing: 10,
                                mainAxisSpacing: 10,
                                childAspectRatio: 1,
                              ),
                          itemCount: children.length,
                          itemBuilder: (context, index) {
                            final child = children[index];
                            return _AlbumGridTile(
                              album: child,
                              columns: 2,
                              onTap: () {
                                HapticFeedback.selectionClick();
                                if (child.isGroup) {
                                  Navigator.of(context).push(
                                    _fadeAlbumRoute(
                                      _NestedAlbumScreen(
                                        controller: controller,
                                        group: child,
                                        palette: palette,
                                      ),
                                    ),
                                  );
                                } else {
                                  Navigator.of(context).push(
                                    _fadeAlbumRoute(
                                      AlbumDetailScreen(
                                        controller: controller,
                                        albumId: child.id,
                                        cachedCoverPath: child.cachedCoverPath,
                                      ),
                                    ),
                                  );
                                }
                              },
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _DraggableAlbumGridTile extends StatefulWidget {
  const _DraggableAlbumGridTile({
    required this.album,
    required this.columns,
    required this.palette,
    required this.selected,
    required this.onTap,
    required this.onLongPress,
    required this.onDragStarted,
    required this.onDragEnded,
    required this.onReorderOnto,
    required this.onGroupOnto,
  });

  final AlbumItem album;
  final int columns;
  final SolariumPalette palette;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onLongPress;
  final VoidCallback onDragStarted;
  final VoidCallback onDragEnded;
  final ValueChanged<String> onReorderOnto;
  final ValueChanged<String> onGroupOnto;

  @override
  State<_DraggableAlbumGridTile> createState() =>
      _DraggableAlbumGridTileState();
}

class _DraggableAlbumGridTileState extends State<_DraggableAlbumGridTile> {
  _AlbumDropZone _dropZone = _AlbumDropZone.none;
  bool _reorderLeftEdge = true;

  _AlbumDropZone _resolveZone(Offset globalOffset) {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return _AlbumDropZone.group;
    final local = box.globalToLocal(globalOffset);
    final ratioX = (local.dx / box.size.width).clamp(0.0, 1.0);
    final ratioY = (local.dy / box.size.height).clamp(0.0, 1.0);
    final centreDistance = Offset(ratioX - 0.5, ratioY - 0.5).distance;
    // The centre/body is the grouping target. Reordering is reserved for a
    // narrow outer edge so users never need to nudge a card into a corner.
    if (centreDistance <= 0.46) return _AlbumDropZone.group;
    if (ratioX < 0.10) {
      _reorderLeftEdge = true;
      return _AlbumDropZone.reorder;
    }
    if (ratioX > 0.90) {
      _reorderLeftEdge = false;
      return _AlbumDropZone.reorder;
    }
    return _AlbumDropZone.group;
  }

  @override
  Widget build(BuildContext context) {
    return DragTarget<String>(
      hitTestBehavior: HitTestBehavior.opaque,
      onWillAcceptWithDetails: (details) => details.data != widget.album.id,
      onMove: (details) {
        if (details.data == widget.album.id) return;
        final next = _resolveZone(details.offset);
        if (next != _dropZone) {
          setState(() => _dropZone = next);
        }
      },
      onLeave: (_) {
        if (_dropZone != _AlbumDropZone.none) {
          setState(() => _dropZone = _AlbumDropZone.none);
        }
      },
      onAcceptWithDetails: (details) {
        final zone = _dropZone == _AlbumDropZone.none
            ? _resolveZone(details.offset)
            : _dropZone;
        setState(() => _dropZone = _AlbumDropZone.none);
        if (zone == _AlbumDropZone.reorder) {
          widget.onReorderOnto(details.data);
        } else {
          widget.onGroupOnto(details.data);
        }
      },
      builder: (context, candidateData, _) {
        final isTargeted = candidateData.isNotEmpty;
        final tile = ViewportEntrance(
          delay: 12,
          child: RepaintBoundary(
            child: _AlbumGridTile(
              album: widget.album,
              columns: widget.columns,
              onTap: null,
            ),
          ),
        );

        Widget wrapped = tile;
        if (isTargeted && _dropZone == _AlbumDropZone.group) {
          wrapped = IgnorePointer(
            child: AnimatedScale(
              scale: 1.04,
              duration: const Duration(milliseconds: 120),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  tile,
                  Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(13),
                      border: Border.all(
                        color: widget.palette.sliderActive,
                        width: 2.5,
                      ),
                      color: widget.palette.accent.withValues(alpha: 0.24),
                    ),
                    alignment: Alignment.center,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: widget.palette.accentPill,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        'Group into ${widget.album.title}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        } else if (isTargeted && _dropZone == _AlbumDropZone.reorder) {
          wrapped = IgnorePointer(
            child: Stack(
              fit: StackFit.expand,
              children: [
                tile,
                Align(
                  alignment: _reorderLeftEdge
                      ? Alignment.centerLeft
                      : Alignment.centerRight,
                  child: Container(
                    width: 4,
                    margin: const EdgeInsets.symmetric(vertical: 4),
                    decoration: BoxDecoration(
                      color: widget.palette.sliderActive,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
              ],
            ),
          );
        }

        final selectionChild = GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          onLongPress: widget.onLongPress,
          child: Stack(
            fit: StackFit.expand,
            children: [
              wrapped,
              if (widget.selected)
                Positioned.fill(
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: widget.palette.sliderActive,
                          width: 3,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
        if (!widget.selected) return selectionChild;

        return LongPressDraggable<String>(
          data: widget.album.id,
          delay: const Duration(milliseconds: 260),
          maxSimultaneousDrags: widget.selected ? 1 : 0,
          hapticFeedbackOnStart: true,
          onDragStarted: widget.onDragStarted,
          onDragEnd: (_) => widget.onDragEnded(),
          onDraggableCanceled: (_, _) => widget.onDragEnded(),
          feedback: Material(
            color: Colors.transparent,
            child: Transform.scale(
              scale: 1.08,
              child: Opacity(
                opacity: 0.92,
                child: SizedBox(width: 92, height: 96, child: tile),
              ),
            ),
          ),
          childWhenDragging: Opacity(opacity: 0.3, child: tile),
          child: selectionChild,
        );
      },
    );
  }
}

class _HeaderActionChip extends StatelessWidget {
  const _HeaderActionChip({
    required this.palette,
    required this.label,
    required this.onTap,
  });

  final SolariumPalette palette;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return MicroPress(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutBack,
        decoration: BoxDecoration(
          color: palette.pill,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Container(
          height: 36,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          alignment: Alignment.center,
          child: Text(
            label,
            style: TextStyle(
              color: palette.textPrimary,
              fontSize: 13,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
    );
  }
}

class _HeaderIconChip extends StatelessWidget {
  const _HeaderIconChip({
    required this.palette,
    required this.icon,
    required this.onTap,
    this.isAccent = false,
  });

  final SolariumPalette palette;
  final IconData icon;
  final VoidCallback onTap;
  final bool isAccent;

  @override
  Widget build(BuildContext context) {
    return MicroPress(
      onTap: onTap,
      pressedScale: 0.9,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutBack,
        decoration: BoxDecoration(
          color: isAccent ? palette.accentPill : palette.pill,
          borderRadius: BorderRadius.circular(isAccent ? 28 : 6),
        ),
        child: SizedBox(
          width: 36,
          height: 36,
          child: Icon(
            icon,
            size: 18,
            color: isAccent ? Colors.white : palette.textPrimary,
          ),
        ),
      ),
    );
  }
}

class _FilterPill extends StatelessWidget {
  const _FilterPill({
    required this.label,
    required this.selected,
    required this.palette,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final SolariumPalette palette;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return MicroPress(
      onTap: onTap,
      pressedScale: 0.93,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        curve: Curves.easeOutCubic,
        height: 42,
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        decoration: BoxDecoration(
          color: selected ? palette.accentPill : palette.pill,
          borderRadius: BorderRadius.circular(selected ? 28 : 6),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected ? Colors.white : palette.textPrimary,
            fontSize: selected ? 13.5 : 13,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}

class _AlbumGridTile extends StatelessWidget {
  const _AlbumGridTile({
    required this.album,
    required this.columns,
    required this.onTap,
  });

  final AlbumItem album;
  final int columns;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final titleSize = columns >= 4 ? 10.5 : (columns == 3 ? 12.0 : 14.0);
    final metaSize = columns >= 4 ? 8.8 : (columns == 3 ? 10.0 : 11.5);

    return MicroPress(
      onTap: onTap,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(13),
        child: Stack(
          fit: StackFit.expand,
          children: [
            AlbumCoverArtwork(album: album),
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    stops: const [0.35, 0.72, 1.0],
                    colors: [
                      Colors.transparent,
                      Colors.black.withValues(alpha: 0.45),
                      Colors.black.withValues(alpha: 0.88),
                    ],
                  ),
                ),
              ),
            ),
            if (album.isPinned)
              Positioned(
                top: 6,
                left: 6,
                child: Container(
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.55),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.push_pin_rounded,
                    color: Colors.white,
                    size: 11,
                  ),
                ),
              ),
            if (album.isGroup)
              Positioned(
                top: 6,
                right: 6,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.6),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.folder_copy_rounded,
                        color: Colors.white,
                        size: 12,
                      ),
                      const SizedBox(width: 3),
                      Text(
                        '${album.groupedAlbums.length}',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 9,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            Positioned(
              left: 7,
              right: 7,
              bottom: 6,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    album.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: titleSize,
                      fontWeight: FontWeight.w800,
                      height: 1.15,
                    ),
                  ),
                  const SizedBox(height: 1),
                  Text(
                    album.tileSubtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.82),
                      fontSize: metaSize,
                      fontWeight: FontWeight.w600,
                      height: 1.15,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
