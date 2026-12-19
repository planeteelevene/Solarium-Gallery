import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/solarium_strings.dart';
import '../models/gallery_models.dart';
import '../state/gallery_controller.dart';
import '../theme/solarium_theme.dart';
import 'animated_nav_icon.dart';
import 'file_browser_dialog.dart';
import 'sample_artwork.dart';
import 'selection_bars.dart';

Future<void> showStorageInsightsDialog({
  required BuildContext context,
  required GalleryController controller,
  required SolariumPalette palette,
}) async {
  final albums = controller.visibleAlbums
      .where((a) => a.sizeBytesMb > 0)
      .toList()
    ..sort((a, b) => b.sizeBytesMb.compareTo(a.sizeBytesMb));
  final totalMb = albums.fold<double>(0, (s, a) => s + a.sizeBytesMb);
  final videoMb = albums
      .where((a) => a.isVideoAlbum)
      .fold<double>(0, (s, a) => s + a.sizeBytesMb);
  final photoMb = totalMb - videoMb;
  String fmt(double mb) => mb >= 1024
      ? '${(mb / 1024).toStringAsFixed(1)} GB'
      : '${mb.round()} MB';
  final top = albums.take(6).toList();
  final maxMb = top.isEmpty ? 1.0 : top.first.sizeBytesMb;

  Widget stat(String label, String value, Color dot) => Expanded(
    child: Row(
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
        ),
        const SizedBox(width: 8),
        Flexible(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                value,
                style: TextStyle(
                  color: palette.textPrimary,
                  fontWeight: FontWeight.w800,
                  fontSize: 15,
                ),
              ),
              Text(
                label,
                style: TextStyle(
                  color: palette.textSecondary,
                  fontWeight: FontWeight.w600,
                  fontSize: 12,
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );

  await showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(
        SolariumStrings.tx('Storage Insights'),
        style: TextStyle(
          color: palette.textPrimary,
          fontWeight: FontWeight.w800,
        ),
      ),
      content: SizedBox(
        width: double.maxFinite,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                controller.totalSizeLabel,
                style: TextStyle(
                  color: palette.accentSoftText,
                  fontSize: 30,
                  fontWeight: FontWeight.w800,
                ),
              ),
              Text(
                '${controller.formattedTotalMediaCount} items in your library',
                style: TextStyle(
                  color: palette.textSecondary,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 14),
              if (totalMb > 0) ...[
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: SizedBox(
                    height: 10,
                    child: Row(
                      children: [
                        Expanded(
                          flex: (photoMb * 100).round().clamp(1, 1 << 30),
                          child: ColoredBox(color: palette.accent),
                        ),
                        if (videoMb > 0)
                          Expanded(
                            flex: (videoMb * 100).round().clamp(1, 1 << 30),
                            child: ColoredBox(color: palette.accentSoftText),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    stat(SolariumStrings.tx('Photos'), fmt(photoMb), palette.accent),
                    stat(SolariumStrings.tx('Videos'), fmt(videoMb), palette.accentSoftText),
                  ],
                ),
                const SizedBox(height: 18),
                Text(
                  SolariumStrings.tx('LARGEST FOLDERS'),
                  style: TextStyle(
                    color: palette.textSecondary,
                    fontSize: 11.5,
                    letterSpacing: 0.8,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 10),
              ] else
                Text(
                  SolariumStrings.tx('No size data yet.'),
                  style: TextStyle(color: palette.textSecondary),
                ),
              for (final a in top)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              a.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: palette.textPrimary,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            '${a.displaySize} · ${(a.sizeBytesMb / totalMb * 100).round()}%',
                            style: TextStyle(
                              color: palette.textSecondary,
                              fontWeight: FontWeight.w700,
                              fontSize: 12.5,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 5),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(
                          value: a.sizeBytesMb / maxMb,
                          minHeight: 6,
                          color: palette.accent,
                          backgroundColor: palette.pill,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(
            SolariumStrings.tx('Close'),
            style: TextStyle(color: palette.accentSoftText),
          ),
        ),
      ],
    ),
  );
}

Future<void> showBackupRestoreSheet({
  required BuildContext context,
  required GalleryController controller,
  required SolariumPalette palette,
}) async {
  Future<bool> ensureAccess() async {
    await controller.refreshPermissionSnapshot();
    if (controller.permissions.fullStorageAccess) return true;
    if (!context.mounted) return false;
    final open = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: Text(
          'Allow file access',
          style: TextStyle(
            color: palette.textPrimary,
            fontWeight: FontWeight.w800,
          ),
        ),
        content: Text(
          'To save and restore backups in a folder, Solarium Gallery needs '
          '"All files access". Turn it on in the next screen, then come back.',
          style: TextStyle(color: palette.textSecondary, height: 1.4),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx, false),
            child: Text(
              SolariumStrings.tx('Cancel'),
              style: TextStyle(color: palette.textSecondary),
            ),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogCtx, true),
            child: const Text('Open settings'),
          ),
        ],
      ),
    );
    if (open == true) await controller.openAllFilesAccessSettings();
    return false;
  }

  Future<Directory?> pickFolder() async {
    final roots = await controller.getAvailableBackupRoots();
    if (!context.mounted || roots.isEmpty) return null;
    Directory currentDir = roots.first;
    final currentAuto = controller.settings.autoCopyFolder;
    if (currentAuto != null && currentAuto.isNotEmpty) {
      final existing = Directory(currentAuto);
      if (await existing.exists()) currentDir = existing;
    }
    if (!context.mounted) return null;
    return showDialog<Directory>(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (dialogCtx, setDialogState) {
          List<Directory> subDirs = const [];
          try {
            subDirs = currentDir
                .listSync(followLinks: false)
                .whereType<Directory>()
                .where((d) => !d.path.split('/').last.startsWith('.'))
                .toList()
              ..sort(
                (a, b) => a.path.toLowerCase().compareTo(b.path.toLowerCase()),
              );
          } catch (_) {}
          return AlertDialog(
            title: Text(
              'Choose backup folder',
              style: TextStyle(
                color: palette.textPrimary,
                fontWeight: FontWeight.w800,
              ),
            ),
            content: SizedBox(
              width: double.maxFinite,
              height: 300,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      IconButton(
                        tooltip: SolariumStrings.tx('Parent folder'),
                        icon: const Icon(Icons.arrow_upward_rounded),
                        onPressed: () {
                          final parent = currentDir.parent;
                          if (parent.path != currentDir.path) {
                            setDialogState(() => currentDir = parent);
                          }
                        },
                      ),
                      Expanded(
                        child: Text(
                          currentDir.path,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: palette.textSecondary,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Expanded(
                    child: ListView.builder(
                      itemCount: subDirs.length,
                      itemBuilder: (_, i) {
                        final dir = subDirs[i];
                        final name = dir.path.split('/').last;
                        return ListTile(
                          leading: Icon(
                            Icons.folder_outlined,
                            color: palette.accentSoftText,
                          ),
                          title: Text(
                            name,
                            style: TextStyle(
                              color: palette.textPrimary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          onTap: () => setDialogState(() => currentDir = dir),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogCtx),
                child: Text(
                  SolariumStrings.tx('Cancel'),
                  style: TextStyle(color: palette.textSecondary),
                ),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: palette.accentPill,
                  foregroundColor: palette.accentPillText,
                ),
                onPressed: () => Navigator.pop(dialogCtx, currentDir),
                child: const Text('Use folder'),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> importFlow() async {
    if (!await ensureAccess() || !context.mounted) return;
    final path = await pickFileInApp(
      context: context,
      ctrl: controller,
      palette: palette,
      title: 'Select JSON backup file',
      extensions: const ['json'],
    );
    if (path == null || !context.mounted) return;
    final file = File(path);
    await controller.setBackupFolder(file.parent.path);
    final ok = await controller.importBackupFromFile(file);
    if (context.mounted) {
      showSolariumToast(
        context,
        ok ? 'Backup restored' : 'Failed to parse JSON backup file',
      );
    }
  }

  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: palette.menuSurface,
    isScrollControlled: true,
    builder: (sheetCtx) => ListenableBuilder(
      listenable: controller,
      builder: (sheetCtx, _) {
        final settings = controller.settings;
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  SolariumStrings.tx('Backup & Restore'),
                  style: TextStyle(
                    color: palette.textPrimary,
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 12),
                Container(
                  decoration: BoxDecoration(
                    color: palette.card,
                    borderRadius: BorderRadius.circular(22),
                    border: Border.all(
                      color: palette.border.withValues(alpha: 0.7),
                      width: 0.8,
                    ),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _MoreOptionRow(
                        palette: palette,
                        icon: Icons.folder_outlined,
                        title: 'Auto-copy to a folder',
                        onTap: () async {
                          if (!await ensureAccess()) return;
                          final picked = await pickFolder();
                          if (picked == null) return;
                          final ok = await controller.enableAutoCopy(
                            picked.path,
                          );
                          if (context.mounted) {
                            showSolariumToast(
                              context,
                              ok
                                  ? 'Auto-copy enabled (${picked.path})'
                                  : 'Could not write to ${picked.path}',
                            );
                          }
                        },
                      ),
                      _RowDivider(palette: palette),
                      _MoreOptionRow(
                        palette: palette,
                        icon: Icons.cloud_upload_outlined,
                        title: SolariumStrings.tr('save_copy_now'),
                        onTap: () async {
                          if (!await ensureAccess()) return;
                          final path = await controller
                              .exportBackupToDesignatedFolder();
                          if (context.mounted) {
                            showSolariumToast(
                              context,
                              path != null
                                  ? 'Backup saved to $path'
                                  : 'Could not save backup copy',
                            );
                          }
                        },
                      ),
                      if (settings.autoCopyEnabled) ...[
                        _RowDivider(palette: palette),
                        _MoreOptionRow(
                          palette: palette,
                          icon: Icons.cloud_off_outlined,
                          title: SolariumStrings.tr('turn_off_auto_copy'),
                          onTap: () {
                            controller.disableAutoCopy();
                            if (context.mounted) {
                              showSolariumToast(
                                context,
                                'Auto-copy turned off',
                              );
                            }
                          },
                        ),
                      ],
                      _RowDivider(palette: palette),
                      _MoreOptionRow(
                        palette: palette,
                        icon: Icons.upload_file_outlined,
                        title: SolariumStrings.tr('export_everything'),
                        onTap: () async {
                          if (!await ensureAccess()) return;
                          final picked = await pickFolder();
                          if (picked == null) return;
                          await controller.setBackupFolder(picked.path);
                          final savedPath = await controller
                              .exportBackupToDesignatedFolder(
                                folderPath: picked.path,
                              );
                          if (context.mounted) {
                            showSolariumToast(
                              context,
                              savedPath != null
                                  ? 'Backup saved to $savedPath'
                                  : 'Failed to save backup file',
                            );
                          }
                        },
                      ),
                      _RowDivider(palette: palette),
                      _MoreOptionRow(
                        palette: palette,
                        icon: Icons.file_download_outlined,
                        title: SolariumStrings.tr('import_everything'),
                        onTap: importFlow,
                      ),
                      _RowDivider(palette: palette),
                      _MoreOptionRow(
                        palette: palette,
                        icon: Icons.cloud_download_outlined,
                        title: SolariumStrings.tr('restore_from_copy'),
                        onTap: () async {
                          if (!await ensureAccess()) return;
                          final ok = await controller
                              .restoreFromSavedBackupFile();
                          if (!context.mounted) return;
                          if (ok) {
                            showSolariumToast(
                              context,
                              'Backup restored',
                            );
                          } else {
                            await importFlow();
                          }
                        },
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
  );
}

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
    backgroundColor: palette.menuSurface,
    clipBehavior: Clip.antiAlias,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    builder: (sheetCtx) {
      return ListenableBuilder(
        listenable: controller,
        builder: (menuContext, _) {
          final groupColor = palette.isDark
              ? const Color(0xFF26262A)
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
                  Material(
                    color: groupColor,
                    clipBehavior: Clip.antiAlias,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(22),
                      side: BorderSide(
                        color: palette.divider.withValues(alpha: 0.8),
                        width: 0.6,
                      ),
                    ),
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
    return Material(
      type: MaterialType.transparency,
      clipBehavior: Clip.hardEdge,
      child: InkWell(
        onTap: onTap,
        hoverColor: Colors.transparent,
        focusColor: Colors.transparent,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
          child: Row(
            children: [
              Icon(icon, color: palette.textSecondary, size: 20),
              const SizedBox(width: 16),
              Expanded(
                child: Text(
                  SolariumStrings.tx(title),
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
    backgroundColor: palette.menuSurface,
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
          MainNavTab.vault => Icons.lock_rounded,
          MainNavTab.albums => Icons.folder_outlined,
        };

        NavIconMotionKind motionKind(MainNavTab tab) => switch (tab) {
          MainNavTab.trash => NavIconMotionKind.trash,
          MainNavTab.highlights => NavIconMotionKind.sparkle,
          MainNavTab.explore => NavIconMotionKind.planet,
          MainNavTab.albums => NavIconMotionKind.folder,
          MainNavTab.favourites => NavIconMotionKind.heart,
          MainNavTab.vault => NavIconMotionKind.vault,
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
                const SizedBox(height: 12),
                Container(
                  decoration: BoxDecoration(
                    color: palette.card,
                    borderRadius: BorderRadius.circular(22),
                    border: Border.all(
                      color: palette.border.withValues(alpha: 0.7),
                      width: 0.8,
                    ),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
                        child: Text(
                          'Drag destinations to reorder the bottom navigation bar',
                          style: TextStyle(
                            color: palette.textSecondary,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxHeight: 460),
                        child: ReorderableListView.builder(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          buildDefaultDragHandles: false,
                          itemCount: options.length,
                          onReorder: (oldIndex, newIndex) {
                            HapticFeedback.mediumImpact();
                            if (newIndex > oldIndex) newIndex -= 1;
                            final movedTab = options[oldIndex];
                            final next = [...options]..removeAt(oldIndex);
                            next.insert(newIndex, movedTab);
                            HapticFeedback.lightImpact();
                            controller.setNavigationOrder(next);
                          },
                          itemBuilder: (context, index) {
                            final tab = options[index];
                            final isOn = visible.contains(tab);
                            return ListTile(
                              key: ValueKey(tab),
                              leading: SizedBox(
                                width: 32,
                                height: 32,
                                child: Center(
                                  child: AnimatedNavIcon(
                                    kind: motionKind(tab),
                                    icon: icon(tab),
                                    color: palette.accentSoftText,
                                    size: 21,
                                    isActive: true,
                                  ),
                                ),
                              ),
                              title: Text(
                                label(tab),
                                style: TextStyle(
                                  color: palette.textPrimary,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (tab != MainNavTab.albums)
                                    Transform.scale(
                                      scale: 0.82,
                                      child: Switch(
                                        value: isOn,
                                        onChanged: (_) => controller
                                            .toggleNavTabVisibility(tab),
                                        activeThumbColor: Colors.white,
                                        activeTrackColor:
                                            palette.switchActiveTrack,
                                        inactiveThumbColor:
                                            palette.textSecondary,
                                        inactiveTrackColor: palette.elevated,
                                      ),
                                    ),
                                  const SizedBox(width: 4),
                                  ReorderableDragStartListener(
                                    index: index,
                                    child: Padding(
                                      padding: const EdgeInsets.all(6),
                                      child: Icon(
                                        Icons.drag_handle_rounded,
                                        color: palette.textSecondary,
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
    backgroundColor: palette.menuSurface,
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
  String? newlyCreatedAlbumId;
  return showModalBottomSheet<AlbumItem>(
    context: context,
    backgroundColor: palette.menuSurface,
    isScrollControlled: true,
    builder: (sheetContext) => StatefulBuilder(
      builder: (sheetContext, setSheetState) => ListenableBuilder(
        listenable: controller,
        builder: (context, _) {
          final candidates =
              controller.visibleAlbums
                  .where((a) => !a.isGroup && a.id != excludeAlbumId)
                  .toList()
                ..sort(_naturalAlbumCompare);
          if (newlyCreatedAlbumId != null) {
            final newIndex = candidates.indexWhere(
              (album) => album.id == newlyCreatedAlbumId,
            );
            if (newIndex > 0) {
              final createdAlbum = candidates.removeAt(newIndex);
              candidates.insert(0, createdAlbum);
            }
          }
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
                          clipBehavior: Clip.antiAlias,
                          child: InkWell(
                            borderRadius: BorderRadius.circular(28),
                            hoverColor: Colors.transparent,
                            focusColor: Colors.transparent,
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
                              if (created) {
                                setSheetState(() {
                                  newlyCreatedAlbumId = controller.visibleAlbums
                                      .where(
                                        (album) =>
                                            album.title.toLowerCase() ==
                                                name.trim().toLowerCase() &&
                                            album.id != excludeAlbumId,
                                      )
                                      .firstOrNull
                                      ?.id;
                                });
                              }
                              showSolariumToast(
                                context,
                                created
                                    ? 'Created folder "$name"'
                                    : 'Could not create "$name"',
                                bottom: 112,
                              );
                            },
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 10,
                              ),
                              child: Text(
                                '+ New folder',
                                style: TextStyle(
                                  color: palette.accentPillText,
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
    builder: (dialogContext) {
      final colorScheme = Theme.of(dialogContext).colorScheme;
      return AlertDialog(
        backgroundColor: colorScheme.surfaceContainerHigh,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(solariumDialogRadius),
        ),
        title: Text(
          'New folder',
          style: TextStyle(
            color: colorScheme.onSurface,
            fontWeight: FontWeight.w800,
          ),
        ),
        content: TextField(
          controller: textController,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(hintText: 'Folder name'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(
              'Cancel',
              style: TextStyle(
                color: colorScheme.onSurfaceVariant,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: colorScheme.primary,
              foregroundColor: colorScheme.onPrimary,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
              ),
            ),
            onPressed: () => Navigator.pop(dialogContext, textController.text),
            child: const Text('Create'),
          ),
        ],
      );
    },
  );
  textController.dispose();
  final trimmed = result?.trim();
  return trimmed == null || trimmed.isEmpty ? null : trimmed;
}

Future<void> showSolariumTrashActionsSheet({
  required BuildContext context,
  required SolariumPalette palette,
  required VoidCallback onRestore,
  required VoidCallback onDeletePermanently,
}) async {
  final hostContext = Navigator.of(context).context;
  await showDialog<void>(
    context: hostContext,
    builder: (sheetCtx) {
      final colorScheme = Theme.of(sheetCtx).colorScheme;
      return Dialog(
        backgroundColor: colorScheme.surfaceContainerHigh,
        surfaceTintColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 40),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(18),
                ),
                leading: Icon(
                  Icons.restore_from_trash_rounded,
                  color: colorScheme.onSurface,
                ),
                title: Text(
                  'Restore',
                  style: TextStyle(
                    color: colorScheme.onSurface,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                onTap: () {
                  Navigator.pop(sheetCtx);
                  onRestore();
                },
              ),
              const SizedBox(height: 4),
              ListTile(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(18),
                ),
                leading: Icon(
                  Icons.delete_forever_rounded,
                  color: colorScheme.error,
                ),
                title: Text(
                  'Delete permanently',
                  style: TextStyle(
                    color: colorScheme.error,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                onTap: () async {
                  Navigator.pop(sheetCtx);
                  if (!hostContext.mounted) return;
                  final confirmed = await showSolariumDeleteConfirmation(
                    context: hostContext,
                    palette: palette,
                    title: 'Delete permanently?',
                    message: 'This item will be permanently deleted and cannot be recovered.',
                    confirmLabel: 'Delete permanently',
                  );
                  if (confirmed) {
                    onDeletePermanently();
                  }
                },
              ),
            ],
          ),
        ),
      );
    },
  );
}

Future<void> showFolderContextMenu({
  required BuildContext context,
  required GalleryController controller,
  required SolariumPalette palette,
  required AlbumItem album,
  required VoidCallback onChangeCover,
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
        builder: (menuContext, _) {
          final currentAlbum = controller.allAlbums.firstWhere(
            (a) => a.id == album.id,
            orElse: () => album,
          );
          final surfaceColor = palette.isDark
              ? const Color(0xFF1B1B1E)
              : palette.card;

          final card = Material(
            color: surfaceColor,
            borderRadius: BorderRadius.circular(22),
            clipBehavior: Clip.antiAlias,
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
                      title: 'Carousel Scrubber',
                      subtitle: 'Continuous bottom scrubber when swiping',
                      value: controller.settings.carouselEnabled,
                      onChanged: controller.setCarouselEnabled,
                    ),
                    if (!currentAlbum.isVideoAlbum) ...[
                      _RowDivider(palette: palette),
                      _FolderSwitchRow(
                        palette: palette,
                        icon: Icons.open_with_rounded,
                        title: 'Omnidirectional selection',
                        subtitle: controller.settings.omnidirectionalSelection
                            ? 'Drag-select across items in any direction'
                            : 'Long-press selects only the touched item',
                        value: controller.settings.omnidirectionalSelection,
                        onChanged: controller.setOmnidirectionalSelection,
                      ),
                    ],
                    _RowDivider(palette: palette),
                    _FolderSwitchRow(
                      palette: palette,
                      icon: Icons.delete_sweep_outlined,
                      title: 'Delete instantly',
                      subtitle: controller.settings.deleteInstantly
                          ? 'Delete immediately without asking'
                          : 'Ask for confirmation before deleting',
                      value: controller.settings.deleteInstantly,
                      onChanged: controller.setDeleteInstantly,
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
    return Material(
      type: MaterialType.transparency,
      clipBehavior: Clip.hardEdge,
      child: InkWell(
        onTap: () => onChanged(!value),
        hoverColor: Colors.transparent,
        focusColor: Colors.transparent,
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
                      SolariumStrings.tx(title),
                      style: TextStyle(
                        color: palette.textPrimary,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      SolariumStrings.tx(subtitle),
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
                  activeTrackColor: palette.switchActiveTrack,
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
    return Material(
      type: MaterialType.transparency,
      clipBehavior: Clip.hardEdge,
      child: InkWell(
        onTap: onTap,
        hoverColor: Colors.transparent,
        focusColor: Colors.transparent,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
          child: Row(
            children: [
              Icon(icon, color: palette.textSecondary, size: 20),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  SolariumStrings.tx(title),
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
  VoidCallback? onUseAs,
  required VoidCallback onToggleSlideshow,
  VoidCallback? onConfigureSlideshow,
  required VoidCallback onShowDetails,
  required VoidCallback onDelete,
  VoidCallback? onDeleteInstantly,
  VoidCallback? onRestore,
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
        builder: (menuContext, _) {
          final cardBg = palette.isDark
              ? const Color(0xFF1B1B1E)
              : palette.card;
          final innerBg = palette.isDark
              ? const Color(0xFF26262A)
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
                  clipBehavior: Clip.antiAlias,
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
                          Material(
                            color: innerBg,
                            borderRadius: BorderRadius.circular(20),
                            clipBehavior: Clip.antiAlias,
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                _MediaMenuRow(
                                  palette: palette,
                                  icon: Icons.share_outlined,
                                  title: SolariumStrings.tr('share'),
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
                                      ? SolariumStrings.tr(
                                          'remove_from_favourites',
                                        )
                                      : SolariumStrings.tr(
                                          'add_to_favourites',
                                        ),
                                  onTap: () {
                                    Navigator.pop(dialogCtx);
                                    onToggleFavorite();
                                  },
                                ),
                                _RowDivider(palette: palette),
                                _MediaMenuRow(
                                  palette: palette,
                                  icon: Icons.copy_outlined,
                                  title: SolariumStrings.tr('copy'),
                                  onTap: () {
                                    Navigator.pop(dialogCtx);
                                    onCopy();
                                  },
                                ),
                                _RowDivider(palette: palette),
                                _MediaMenuRow(
                                  palette: palette,
                                  icon: Icons.drive_file_move_outlined,
                                  title: SolariumStrings.tr('move'),
                                  onTap: () {
                                    Navigator.pop(dialogCtx);
                                    onMove();
                                  },
                                ),
                                _RowDivider(palette: palette),
                                _MediaMenuRow(
                                  palette: palette,
                                  icon: Icons.edit_outlined,
                                  title: SolariumStrings.tr('rename'),
                                  onTap: () {
                                    Navigator.pop(dialogCtx);
                                    onRename();
                                  },
                                ),
                                _RowDivider(palette: palette),
                                _MediaMenuRow(
                                  palette: palette,
                                  icon: Icons.tune_rounded,
                                  title: SolariumStrings.tr('edit'),
                                  onTap: () {
                                    Navigator.pop(dialogCtx);
                                    onEdit();
                                  },
                                ),
                                if (onUseAs != null && !item.isVideo) ...[
                                  _RowDivider(palette: palette),
                                  _MediaMenuRow(
                                    palette: palette,
                                    icon: Icons.wallpaper_rounded,
                                    title: SolariumStrings.tr('use_as'),
                                    onTap: () {
                                      Navigator.pop(dialogCtx);
                                      onUseAs();
                                    },
                                  ),
                                ],
                                if (item.isVideo) ...[
                                  _RowDivider(palette: palette),
                                  _MediaMenuRow(
                                    palette: palette,
                                    icon: controller.settings.startVideosMuted
                                        ? Icons.volume_off_outlined
                                        : Icons.volume_up_outlined,
                                    title: controller.settings.startVideosMuted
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
                                Material(
                                  type: MaterialType.transparency,
                                  clipBehavior: Clip.hardEdge,
                                  child: InkWell(
                                    hoverColor: Colors.transparent,
                                    focusColor: Colors.transparent,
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
                                                  palette.switchActiveTrack,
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
                                ),
                                _RowDivider(palette: palette),
                                _MediaMenuRow(
                                  palette: palette,
                                  icon: Icons.info_outline_rounded,
                                  title: SolariumStrings.tr('details'),
                                  onTap: () {
                                    Navigator.pop(dialogCtx);
                                    onShowDetails();
                                  },
                                ),
                                _RowDivider(palette: palette),
                                _MediaMenuRow(
                                  palette: palette,
                                  icon: Icons.delete_outline_rounded,
                                  title: SolariumStrings.tr('delete'),
                                  onTap: () {
                                    Navigator.pop(dialogCtx);
                                    onDelete();
                                  },
                                  onLongPress: onRestore == null
                                      ? null
                                      : () {
                                          HapticFeedback.lightImpact();
                                          Navigator.pop(dialogCtx);
                                          showSolariumTrashActionsSheet(
                                            context: context,
                                            palette: palette,
                                            onRestore: onRestore,
                                            onDeletePermanently:
                                                onDeleteInstantly ?? onDelete,
                                          );
                                        },
                                ),
                                if (onDeleteInstantly != null) ...[
                                  _RowDivider(palette: palette),
                                  _MediaMenuRow(
                                    palette: palette,
                                    icon: Icons.delete_forever_rounded,
                                    title: 'Delete Instantly',
                                    onTap: () {
                                      Navigator.pop(dialogCtx);
                                      onDeleteInstantly();
                                    },
                                  ),
                                ],
                              ],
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
    this.onLongPress,
  });

  final SolariumPalette palette;
  final IconData icon;
  final String title;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    return Material(
      type: MaterialType.transparency,
      clipBehavior: Clip.hardEdge,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        hoverColor: Colors.transparent,
        focusColor: Colors.transparent,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
          child: Row(
            children: [
              Icon(icon, color: palette.accentSoftText, size: 20),
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  SolariumStrings.tx(title),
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
      ),
    );
  }
}
