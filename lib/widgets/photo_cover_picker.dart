import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../models/gallery_models.dart';
import '../state/gallery_controller.dart';
import '../theme/solarium_theme.dart';
import 'sample_artwork.dart';

class CoverPickerResult {
  const CoverPickerResult({this.cover, this.reset = false});

  final MediaItem? cover;
  final bool reset;
}

Future<CoverPickerResult?> showPhotoCoverPicker({
  required BuildContext context,
  required GalleryController controller,
  required SolariumPalette palette,
  required AlbumItem selectedAlbum,
}) {
  return showModalBottomSheet<CoverPickerResult>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (context) => _PhotoCoverPickerSheet(
      controller: controller,
      palette: palette,
      selectedAlbum: selectedAlbum,
    ),
  );
}

class _PhotoCoverPickerSheet extends StatefulWidget {
  const _PhotoCoverPickerSheet({
    required this.controller,
    required this.palette,
    required this.selectedAlbum,
  });

  final GalleryController controller;
  final SolariumPalette palette;
  final AlbumItem selectedAlbum;

  @override
  State<_PhotoCoverPickerSheet> createState() => _PhotoCoverPickerSheetState();
}

class _PhotoCoverPickerSheetState extends State<_PhotoCoverPickerSheet> {
  late final List<AlbumItem> _photoAlbums;
  late AlbumItem _album;

  @override
  void initState() {
    super.initState();
    _photoAlbums =
        widget.controller.visibleAlbums
            .where((album) => !album.isVideoAlbum && album.hasPhotos)
            .toList()
          ..sort(
            (a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()),
          );
    _album = _photoAlbums.firstWhere(
      (album) => album.id == widget.selectedAlbum.id,
      orElse: () =>
          _photoAlbums.isEmpty ? widget.selectedAlbum : _photoAlbums.first,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await widget.controller.ensureAlbumItemsLoaded(
        _album.id,
        loadAllPages: true,
      );
      if (!mounted) return;
      final loaded = widget.controller.allAlbums
          .where((candidate) => candidate.id == _album.id)
          .firstOrNull;
      if (loaded != null) setState(() => _album = loaded);
    });
  }

  Future<void> _selectAlbum(AlbumItem album) async {
    HapticFeedback.selectionClick();
    await widget.controller.ensureAlbumItemsLoaded(
      album.id,
      loadAllPages: true,
    );
    if (!mounted) return;
    final loaded = widget.controller.allAlbums
        .where((candidate) => candidate.id == album.id)
        .firstOrNull;
    setState(() => _album = loaded ?? album);
  }

  List<MediaItem> get _photos => _album.items.where((item) {
    if (item.isVideo) return false;
    final mime = item.assetEntity?.mimeType?.toLowerCase() ?? '';
    return mime.isEmpty ||
        mime.startsWith('image/') ||
        const {
          '.jpg',
          '.jpeg',
          '.png',
          '.webp',
          '.heic',
          '.gif',
        }.any((extension) => item.title.toLowerCase().endsWith(extension));
  }).toList();

  @override
  Widget build(BuildContext context) {
    final palette = widget.palette;
    return Material(
      color: palette.background,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      clipBehavior: Clip.antiAlias,
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.82,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
          child: Column(
            children: [
              Container(
                width: 42,
                height: 5,
                decoration: BoxDecoration(
                  color: palette.textSecondary,
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Choose album cover',
                      style: TextStyle(
                        color: palette.textPrimary,
                        fontSize: 19,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
              Align(
                alignment: Alignment.centerLeft,
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final album in _photoAlbums)
                      ChoiceChip(
                        label: Text(album.title),
                        selected: album.id == _album.id,
                        onSelected: (_) => _selectAlbum(album),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Expanded(
                child: _photos.isEmpty
                    ? Center(
                        child: Text(
                          'No photos available in this album',
                          style: TextStyle(color: palette.textSecondary),
                        ),
                      )
                    : GridView.builder(
                        cacheExtent: 900,
                        gridDelegate:
                            const SliverGridDelegateWithFixedCrossAxisCount(
                              crossAxisCount: 4,
                              crossAxisSpacing: 5,
                              mainAxisSpacing: 5,
                            ),
                        itemCount: _photos.length,
                        itemBuilder: (context, index) {
                          final photo = _photos[index];
                          return RepaintBoundary(
                            child: GestureDetector(
                              onTap: () {
                                HapticFeedback.lightImpact();
                                Navigator.pop(
                                  context,
                                  CoverPickerResult(cover: photo),
                                );
                              },
                              child: MediaArtworkTile(
                                item: photo,
                                borderRadius: 8,
                                thumbnailSize: 360,
                                showBadges: false,
                              ),
                            ),
                          );
                        },
                      ),
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: () {
                    HapticFeedback.lightImpact();
                    Navigator.pop(
                      context,
                      const CoverPickerResult(reset: true),
                    );
                  },
                  icon: const Icon(Icons.refresh_rounded),
                  label: const Text('Reset to default cover'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
