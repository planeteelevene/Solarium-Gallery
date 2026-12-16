import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../models/gallery_models.dart';
import '../state/gallery_controller.dart';
import '../theme/solarium_theme.dart';
import 'sample_artwork.dart';
import 'selection_bars.dart';

Future<void> showMoreOptionsSheet({
  required BuildContext context,
  required GalleryController controller,
  required SolariumPalette palette,
  required VoidCallback onOpenSettings,
  VoidCallback? onOpenStorageInsights,
  VoidCallback? onOpenBackupRestore,
}) async {
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: palette.card,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    builder: (sheetCtx) {
      return ListenableBuilder(
        listenable: controller,
        builder: (context, _) {
          final groupColor = palette.isDark
              ? const Color(0xFF1A1623)
              : palette.elevated;

          return SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                      color: palette.textSecondary.withValues(alpha: 0.45),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'More options',
                    style: TextStyle(
                      color: palette.textPrimary,
                      fontSize: 17.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Container(
                    decoration: BoxDecoration(
                      color: groupColor,
                      borderRadius: BorderRadius.circular(22),
                      border: Border.all(
                        color: palette.divider.withValues(alpha: 0.8),
                        width: 0.6,
                      ),
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(22),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _MoreOptionRow(
                            palette: palette,
                            icon: Icons.grid_view_outlined,
                            title: 'Customise Navigation Bar',
                            trailingDot: controller.showNavigationHint,
                            onTap: () {
                              controller.dismissNavigationHint();
                              Navigator.pop(sheetCtx);
                              showCustomiseNavBarSheet(
                                context: context,
                                controller: controller,
                                palette: palette,
                              );
                            },
                          ),
                          _RowDivider(palette: palette),
                          _MoreOptionRow(
                            palette: palette,
                            icon: Icons.pie_chart_outline_rounded,
                            title: 'Storage & Gallery Insights',
                            onTap: () {
                              Navigator.pop(sheetCtx);
                              if (onOpenStorageInsights != null) {
                                onOpenStorageInsights();
                              } else {
                                onOpenSettings();
                              }
                            },
                          ),
                          _RowDivider(palette: palette),
                          _MoreOptionRow(
                            palette: palette,
                            icon: Icons.cloud_upload_outlined,
                            title: 'Backup & Restore',
                            onTap: () {
                              Navigator.pop(sheetCtx);
                              if (onOpenBackupRestore != null) {
                                onOpenBackupRestore();
                              } else {
                                onOpenSettings();
                              }
                            },
                          ),
                          _RowDivider(palette: palette),
                          _MoreOptionRow(
                            palette: palette,
                            icon: Icons.settings_outlined,
                            title: 'Settings',
                            onTap: () {
                              Navigator.pop(sheetCtx);
                              onOpenSettings();
                            },
                          ),
                        ],
                      ),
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

class _MoreOptionRow extends StatelessWidget {
  const _MoreOptionRow({
    required this.palette,
    required this.icon,
    required this.title,
    required this.onTap,
    this.trailingDot = false,
  });

  final SolariumPalette palette;
  final IconData icon;
  final String title;
  final VoidCallback onTap;
  final bool trailingDot;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
        child: Row(
          children: [
            Icon(icon, color: palette.textSecondary, size: 20),
            const SizedBox(width: 16),
            Expanded(
              child: Text(
                title,
                style: TextStyle(
                  color: palette.textPrimary,
                  fontSize: 14.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            if (trailingDot)
              Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  color: palette.accentSoftText,
                  shape: BoxShape.circle,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _RowDivider extends StatelessWidget {
  const _RowDivider({required this.palette});

  final SolariumPalette palette;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: Divider(height: 1, thickness: 0.7, color: palette.divider),
    );
  }
}

Future<void> showCustomiseNavBarSheet({
  required BuildContext context,
  required GalleryController controller,
  required SolariumPalette palette,
}) async {
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: palette.card,
    builder: (context) => ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final visible = controller.settings.visibleNavTabs;
        final options = controller.navBarOrder;

        String label(MainNavTab tab) => switch (tab) {
          MainNavTab.trash => 'Trash',
          MainNavTab.highlights => 'Highlights',
          MainNavTab.explore => 'Explore',
          MainNavTab.favourites => 'Favourites',
          MainNavTab.vault => 'Vault',
          MainNavTab.albums => 'Albums (pinned)',
        };

        IconData icon(MainNavTab tab) => switch (tab) {
          MainNavTab.trash => Icons.delete_outline_rounded,
          MainNavTab.highlights => Icons.auto_awesome_outlined,
          MainNavTab.explore => Icons.public_rounded,
          MainNavTab.favourites => Icons.favorite_border_rounded,
          MainNavTab.vault => Icons.lock_outline_rounded,
          MainNavTab.albums => Icons.folder_outlined,
        };

        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Customise Navigation Bar',
                  style: TextStyle(
                    color: palette.textPrimary,
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Choose which tabs appear in the floating bottom bar.',
                  style: TextStyle(
                    color: palette.textSecondary,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 12),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 520),
                  child: ReorderableListView.builder(
                    shrinkWrap: true,
                    buildDefaultDragHandles: false,
                    itemCount: options.length,
                    onReorderStart: (_) => HapticFeedback.mediumImpact(),
                    onReorderEnd: (_) => HapticFeedback.lightImpact(),
                    onReorder: (oldIndex, newIndex) {
                      HapticFeedback.selectionClick();
                      if (newIndex > oldIndex) newIndex -= 1;
                      final next = [...options]..removeAt(oldIndex);
                      next.insert(newIndex, options[oldIndex]);
                      controller.setNavigationOrder(next);
                    },
                    itemBuilder: (context, index) {
                      final tab = options[index];
                      final isOn = visible.contains(tab);
                      return ReorderableDelayedDragStartListener(
                        key: ValueKey(tab),
                        index: index,
                        child: SwitchListTile.adaptive(
                          value: isOn,
                          onChanged: tab == MainNavTab.albums
                              ? null
                              : (_) => controller.toggleNavTabVisibility(tab),
                          secondary: Icon(
                            icon(tab),
                            color: palette.accentSoftText,
                          ),
                          title: Text(
                            label(tab),
                            style: TextStyle(
                              color: palette.textPrimary,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          subtitle: const Text('Hold and drag to reorder'),
                          activeThumbColor: Colors.white,
                          activeTrackColor: palette.sliderActive,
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
    ),
  );
}

Future<void> showIgnoredAlbumsSheet({
  required BuildContext context,
  required GalleryController controller,
  required SolariumPalette palette,
}) async {
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: palette.card,
    builder: (context) => ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final ignored = controller.ignoredAlbums;
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 18, 16, 22),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Ignored & Hidden Albums',
                  style: TextStyle(
                    color: palette.textPrimary,
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 12),
                if (ignored.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 20),
                    child: Center(
                      child: Text(
                        'No hidden or excluded albums',
                        style: TextStyle(
                          color: palette.textSecondary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  )
                else
                  ...ignored.map(
                    (album) => ListTile(
                      leading: SizedBox(
                        width: 40,
                        height: 40,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(10),
                          child: AlbumCoverArtwork(album: album),
                        ),
                      ),
                      title: Text(
                        album.title,
                        style: TextStyle(
                          color: palette.textPrimary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      subtitle: Text(
                        album.isExcluded ? 'Excluded folder' : 'Hidden album',
                        style: TextStyle(
                          color: palette.textSecondary,
                          fontSize: 12,
                        ),
                      ),
                      trailing: TextButton(
                        onPressed: () => controller.unhideAlbum(album.id),
                        child: Text(
                          'Restore',
                          style: TextStyle(
                            color: palette.accentSoftText,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    ),
  );
}

Future<AlbumItem?> showTargetAlbumPickerSheet({
  required BuildContext context,
  required GalleryController controller,
  required SolariumPalette palette,
  required String title,
  String? excludeAlbumId,
}) async {
  return showModalBottomSheet<AlbumItem>(
    context: context,
    backgroundColor: palette.card,
    isScrollControlled: true,
    builder: (sheetContext) => ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final candidates =
            controller.visibleAlbums
                .where((a) => !a.isGroup && a.id != excludeAlbumId)
                .toList()
              ..sort(_naturalAlbumCompare);
        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height * 0.65,
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 18, 16, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          title,
                          style: TextStyle(
                            color: palette.textPrimary,
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      Material(
                        color: palette.accentPill,
                        borderRadius: BorderRadius.circular(28),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(28),
                          onTap: () async {
                            HapticFeedback.lightImpact();
                            final name = await _promptForFolderName(
                              context,
                              palette,
                            );
                            if (name == null || !context.mounted) return;
                            final created = await controller
                                .createStorageFolder(name);
                            if (!context.mounted) return;
                            showSolariumToast(
                              context,
                              created
                                  ? 'Created folder "$name"'
                                  : 'Could not create "$name"',
                              bottom: 112,
                            );
                          },
                          child: const Padding(
                            padding: EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 10,
                            ),
                            child: Text(
                              '+ New folder',
                              style: TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Flexible(
                    child: ListView.builder(
                      shrinkWrap: true,
                      itemCount: candidates.length,
                      itemBuilder: (context, index) {
                        final album = candidates[index];
                        return ListTile(
                          onTap: () => Navigator.pop(sheetContext, album),
                          leading: SizedBox(
                            width: 42,
                            height: 42,
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(10),
                              child: AlbumCoverArtwork(album: album),
                            ),
                          ),
                          title: Text(
                            album.title,
                            style: TextStyle(
                              color: palette.textPrimary,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          subtitle: Text(
                            album.tileSubtitle,
                            style: TextStyle(
                              color: palette.textSecondary,
                              fontSize: 12,
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    ),
  );
}

int _naturalAlbumCompare(AlbumItem a, AlbumItem b) {
  final left = a.title.trim().toLowerCase();
  final right = b.title.trim().toLowerCase();
  final pattern = RegExp(r'(\d+|\D+)');
  final leftParts = pattern.allMatches(left).map((m) => m.group(0)!).toList();
  final rightParts = pattern.allMatches(right).map((m) => m.group(0)!).toList();
  for (var i = 0; i < math.min(leftParts.length, rightParts.length); i++) {
    final l = leftParts[i];
    final r = rightParts[i];
    final lNumber = int.tryParse(l);
    final rNumber = int.tryParse(r);
    final comparison = lNumber != null && rNumber != null
        ? lNumber.compareTo(rNumber)
        : l.compareTo(r);
    if (comparison != 0) return comparison;
  }
  return leftParts.length.compareTo(rightParts.length);
}

Future<String?> _promptForFolderName(
  BuildContext context,
  SolariumPalette palette,
) async {
  final textController = TextEditingController();
  final result = await showDialog<String>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('New folder'),
      content: TextField(
        controller: textController,
        autofocus: true,
        textCapitalization: TextCapitalization.words,
        decoration: const InputDecoration(hintText: 'Folder name'),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(dialogContext, textController.text),
          child: const Text('Create'),
        ),
      ],
    ),
  );
  textController.dispose();
  final trimmed = result?.trim();
  return trimmed == null || trimmed.isEmpty ? null : trimmed;
}

Future<void> showFolderContextMenu({
  required BuildContext context,
  required GalleryController controller,
  required SolariumPalette palette,
  required AlbumItem album,
  required VoidCallback onChangeCover,
  required VoidCallback onHideAlbum,
  required VoidCallback onExcludeAlbum,
  required VoidCallback onDeleteAlbum,
  bool alignTopRight = true,
}) async {
  await showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Folder options',
    barrierColor: Colors.black.withValues(alpha: 0.45),
    transitionDuration: const Duration(milliseconds: 160),
    pageBuilder: (dialogCtx, _, _) {
      return ListenableBuilder(
        listenable: controller,
        builder: (context, _) {
          final currentAlbum = controller.allAlbums.firstWhere(
            (a) => a.id == album.id,
            orElse: () => album,
          );
          final surfaceColor = palette.isDark
              ? const Color(0xFF1B1726)
              : palette.card;

          final card = Material(
            color: surfaceColor,
            borderRadius: BorderRadius.circular(22),
            elevation: 0,
            child: Container(
              width: 286,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(22),
                border: Border.all(
                  color: palette.border.withValues(alpha: 0.7),
                  width: 0.8,
                ),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(22),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _FolderSwitchRow(
                      palette: palette,
                      icon: Icons.view_carousel_outlined,
                      title: 'Samsung-style Carousel',
                      subtitle: 'Continuous bottom scrubber when swiping',
                      value: controller.settings.carouselEnabled,
                      onChanged: controller.setCarouselEnabled,
                    ),
                    if (currentAlbum.isVideoAlbum) ...[
                      _RowDivider(palette: palette),
                      _FolderSwitchRow(
                        palette: palette,
                        icon: controller.settings.startVideosMuted
                            ? Icons.volume_off_outlined
                            : Icons.volume_up_outlined,
                        title: controller.settings.startVideosMuted
                            ? 'Start video muted'
                            : 'Start video with sound',
                        subtitle: controller.settings.startVideosMuted
                            ? 'Video playback starts muted'
                            : 'Video playback starts with sound',
                        value: !controller.settings.startVideosMuted,
                        onChanged: (withSound) =>
                            controller.setStartVideosMuted(!withSound),
                      ),
                    ],
                    _RowDivider(palette: palette),
                    _FolderActionRow(
                      palette: palette,
                      icon: Icons.push_pin_outlined,
                      title: currentAlbum.isPinned
                          ? 'Unpin album'
                          : 'Pin album to top',
                      onTap: () {
                        Navigator.pop(dialogCtx);
                        controller.togglePinAlbum(currentAlbum.id);
                      },
                    ),
                    _RowDivider(palette: palette),
                    _FolderActionRow(
                      palette: palette,
                      icon: Icons.image_outlined,
                      title: 'Change album cover',
                      onTap: () {
                        Navigator.pop(dialogCtx);
                        onChangeCover();
                      },
                    ),
                    _RowDivider(palette: palette),
                    _FolderActionRow(
                      palette: palette,
                      icon: Icons.visibility_off_outlined,
                      title: 'Hide album',
                      onTap: () {
                        Navigator.pop(dialogCtx);
                        onHideAlbum();
                      },
                    ),
                    _RowDivider(palette: palette),
                    _FolderActionRow(
                      palette: palette,
                      icon: Icons.folder_off_outlined,
                      title: 'Exclude folder from gallery',
                      onTap: () {
                        Navigator.pop(dialogCtx);
                        onExcludeAlbum();
                      },
                    ),
                    _RowDivider(palette: palette),
                    _FolderActionRow(
                      palette: palette,
                      icon: Icons.delete_outline_rounded,
                      title: 'Delete album',
                      onTap: () {
                        Navigator.pop(dialogCtx);
                        onDeleteAlbum();
                      },
                    ),
                  ],
                ),
              ),
            ),
          );

          return SafeArea(
            child: alignTopRight
                ? Align(
                    alignment: Alignment.topRight,
                    child: Padding(
                      padding: const EdgeInsets.only(top: 54, right: 14),
                      child: card,
                    ),
                  )
                : Center(child: card),
          );
        },
      );
    },
  );
}

class _FolderSwitchRow extends StatelessWidget {
  const _FolderSwitchRow({
    required this.palette,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final SolariumPalette palette;
  final IconData icon;
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: () => onChanged(!value),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        child: Row(
          children: [
            Icon(icon, color: palette.textSecondary, size: 20),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      color: palette.textPrimary,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 1),
                  Text(
                    subtitle,
                    style: TextStyle(
                      color: palette.textSecondary,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Transform.scale(
              scale: 0.85,
              child: Switch(
                value: value,
                onChanged: onChanged,
                activeThumbColor: Colors.white,
                activeTrackColor: palette.sliderActive,
                inactiveThumbColor: palette.textSecondary,
                inactiveTrackColor: palette.pill,
                trackOutlineColor: WidgetStateProperty.resolveWith(
                  (states) => states.contains(WidgetState.selected)
                      ? Colors.transparent
                      : palette.border,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FolderActionRow extends StatelessWidget {
  const _FolderActionRow({
    required this.palette,
    required this.icon,
    required this.title,
    required this.onTap,
  });

  final SolariumPalette palette;
  final IconData icon;
  final String title;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        child: Row(
          children: [
            Icon(icon, color: palette.textSecondary, size: 20),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                title,
                style: TextStyle(
                  color: palette.textPrimary,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Future<void> showMediaViewerOverflowMenu({
  required BuildContext context,
  required GalleryController controller,
  required SolariumPalette palette,
  required MediaItem item,
  required bool isSlideshowPlaying,
  required VoidCallback onShare,
  required VoidCallback onToggleFavorite,
  required VoidCallback onCopy,
  required VoidCallback onMove,
  required VoidCallback onRename,
  required VoidCallback onEdit,
  required VoidCallback onToggleSlideshow,
  VoidCallback? onConfigureSlideshow,
  required VoidCallback onShowDetails,
  required VoidCallback onDelete,
}) async {
  await showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Media options',
    barrierColor: Colors.black.withValues(alpha: 0.68),
    transitionDuration: const Duration(milliseconds: 160),
    pageBuilder: (dialogCtx, _, _) {
      return ListenableBuilder(
        listenable: controller,
        builder: (context, _) {
          final cardBg = palette.isDark
              ? const Color(0xFF1C1826)
              : palette.card;
          final innerBg = palette.isDark
              ? const Color(0xFF15111D)
              : palette.elevated;
          final subtitleParts = <String>[
            if (item.dateLabel.isNotEmpty) item.dateLabel,
            if (item.sizeLabel.isNotEmpty) item.sizeLabel,
          ];

          return SafeArea(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 22),
                child: Material(
                  color: cardBg,
                  borderRadius: BorderRadius.circular(26),
                  elevation: 0,
                  child: Container(
                    constraints: const BoxConstraints(maxWidth: 360),
                    padding: const EdgeInsets.fromLTRB(16, 18, 16, 16),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(26),
                      border: Border.all(
                        color: palette.border.withValues(alpha: 0.65),
                        width: 0.8,
                      ),
                    ),
                    child: SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  item.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: palette.textPrimary,
                                    fontSize: 14.5,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                if (subtitleParts.isNotEmpty) ...[
                                  const SizedBox(height: 2),
                                  Text(
                                    subtitleParts.join(' · '),
                                    style: TextStyle(
                                      color: palette.textSecondary,
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          const SizedBox(height: 14),
                          Container(
                            decoration: BoxDecoration(
                              color: innerBg,
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(20),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  _MediaMenuRow(
                                    palette: palette,
                                    icon: Icons.share_outlined,
                                    title: 'Share',
                                    onTap: () {
                                      Navigator.pop(dialogCtx);
                                      onShare();
                                    },
                                  ),
                                  _RowDivider(palette: palette),
                                  _MediaMenuRow(
                                    palette: palette,
                                    icon: item.isFavorite
                                        ? Icons.favorite_rounded
                                        : Icons.favorite_border_rounded,
                                    title: item.isFavorite
                                        ? 'Remove from Favourites'
                                        : 'Add to Favourites',
                                    onTap: () {
                                      Navigator.pop(dialogCtx);
                                      onToggleFavorite();
                                    },
                                  ),
                                  _RowDivider(palette: palette),
                                  _MediaMenuRow(
                                    palette: palette,
                                    icon: Icons.copy_outlined,
                                    title: 'Copy',
                                    onTap: () {
                                      Navigator.pop(dialogCtx);
                                      onCopy();
                                    },
                                  ),
                                  _RowDivider(palette: palette),
                                  _MediaMenuRow(
                                    palette: palette,
                                    icon: Icons.drive_file_move_outlined,
                                    title: 'Move',
                                    onTap: () {
                                      Navigator.pop(dialogCtx);
                                      onMove();
                                    },
                                  ),
                                  _RowDivider(palette: palette),
                                  _MediaMenuRow(
                                    palette: palette,
                                    icon: Icons.edit_outlined,
                                    title: 'Rename',
                                    onTap: () {
                                      Navigator.pop(dialogCtx);
                                      onRename();
                                    },
                                  ),
                                  _RowDivider(palette: palette),
                                  _MediaMenuRow(
                                    palette: palette,
                                    icon: Icons.tune_rounded,
                                    title: 'Edit',
                                    onTap: () {
                                      Navigator.pop(dialogCtx);
                                      onEdit();
                                    },
                                  ),
                                  if (item.isVideo) ...[
                                    _RowDivider(palette: palette),
                                    _MediaMenuRow(
                                      palette: palette,
                                      icon: controller.settings.startVideosMuted
                                          ? Icons.volume_off_outlined
                                          : Icons.volume_up_outlined,
                                      title:
                                          controller.settings.startVideosMuted
                                          ? 'Start video muted'
                                          : 'Start video with sound',
                                      onTap: () {
                                        Navigator.pop(dialogCtx);
                                        controller.setStartVideosMuted(
                                          !controller.settings.startVideosMuted,
                                        );
                                      },
                                    ),
                                  ],
                                  _RowDivider(palette: palette),
                                  _MediaMenuRow(
                                    palette: palette,
                                    icon: isSlideshowPlaying
                                        ? Icons.pause_presentation_rounded
                                        : Icons.slideshow_outlined,
                                    title: isSlideshowPlaying
                                        ? 'Pause Slideshow'
                                        : 'Start Slideshow',
                                    onTap: () {
                                      Navigator.pop(dialogCtx);
                                      if (isSlideshowPlaying ||
                                          onConfigureSlideshow == null) {
                                        onToggleSlideshow();
                                      } else {
                                        onConfigureSlideshow();
                                      }
                                    },
                                  ),
                                  if (onConfigureSlideshow != null) ...[
                                    _RowDivider(palette: palette),
                                    _MediaMenuRow(
                                      palette: palette,
                                      icon: Icons.timer_outlined,
                                      title:
                                          'Slideshow Settings (${controller.settings.slideshowIntervalSeconds}s${controller.settings.slideshowShuffle ? ' · Shuffle' : ''})',
                                      onTap: () {
                                        Navigator.pop(dialogCtx);
                                        onConfigureSlideshow();
                                      },
                                    ),
                                  ],
                                  _RowDivider(palette: palette),
                                  InkWell(
                                    onTap: () => controller.setCarouselEnabled(
                                      !controller.settings.carouselEnabled,
                                    ),
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 14,
                                        vertical: 9,
                                      ),
                                      child: Row(
                                        children: [
                                          Icon(
                                            Icons.view_carousel_outlined,
                                            color: palette.accentSoftText,
                                            size: 20,
                                          ),
                                          const SizedBox(width: 14),
                                          Expanded(
                                            child: Text(
                                              'Carousel Scrubber',
                                              style: TextStyle(
                                                color: palette.textPrimary,
                                                fontSize: 14,
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                          ),
                                          Transform.scale(
                                            scale: 0.82,
                                            child: Switch(
                                              value: controller
                                                  .settings
                                                  .carouselEnabled,
                                              onChanged:
                                                  controller.setCarouselEnabled,
                                              activeThumbColor: Colors.white,
                                              activeTrackColor:
                                                  palette.sliderActive,
                                              inactiveThumbColor:
                                                  palette.textSecondary,
                                              inactiveTrackColor:
                                                  palette.elevated,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                  _RowDivider(palette: palette),
                                  _MediaMenuRow(
                                    palette: palette,
                                    icon: Icons.info_outline_rounded,
                                    title: 'Details',
                                    onTap: () {
                                      Navigator.pop(dialogCtx);
                                      onShowDetails();
                                    },
                                  ),
                                  _RowDivider(palette: palette),
                                  _MediaMenuRow(
                                    palette: palette,
                                    icon: Icons.delete_outline_rounded,
                                    title: 'Delete',
                                    onTap: () {
                                      Navigator.pop(dialogCtx);
                                      onDelete();
                                    },
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      );
    },
  );
}

class _MediaMenuRow extends StatelessWidget {
  const _MediaMenuRow({
    required this.palette,
    required this.icon,
    required this.title,
    required this.onTap,
  });

  final SolariumPalette palette;
  final IconData icon;
  final String title;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        child: Row(
          children: [
            Icon(icon, color: palette.accentSoftText, size: 20),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                title,
                style: TextStyle(
                  color: palette.textPrimary,
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
