import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../models/gallery_models.dart';
import '../services/device_media_service.dart';
import '../state/gallery_controller.dart';
import '../theme/solarium_theme.dart';
import '../widgets/sample_artwork.dart';
import '../widgets/selection_bars.dart';
import '../widgets/vault_pin_dialog.dart';

Future<bool> _authenticateVaultFolder(
  BuildContext context,
  GalleryController ctrl,
  SolariumPalette palette, {
  String title = 'Unlock Vault',
  String subtitle = 'Use your fingerprint to unlock',
}) async {
  final pin = ctrl.settings.vaultPin;
  final hasPin = pin != null && pin.isNotEmpty;
  final wantsBio = ctrl.settings.vaultUseBiometric;
  if (!ctrl.settings.vaultProtectionEnabled && !wantsBio) return true;

  Future<String> tryBiometric() async {
    try {
      final raw = await const MethodChannel(
        'solarium/device_storage',
      ).invokeMethod<dynamic>('authenticateBiometric', {
        'title': title,
        'subtitle': subtitle,
      });
      if (raw is bool) return raw ? 'success' : 'cancelled';
      if (raw is Map) {
        if (raw['authenticated'] == true) return 'success';
        final status = raw['status']?.toString() ?? 'error';
        final msg = raw['message']?.toString();
        if (context.mounted &&
            (status == 'unavailable' || status == 'error') &&
            msg != null &&
            msg.isNotEmpty) {
          _showToast(context, msg);
        }
        return status;
      }
      return 'unavailable';
    } catch (_) {
      if (context.mounted) {
        _showToast(
          context,
          'Biometric authentication unavailable. Use PIN instead.',
        );
      }
      return 'unavailable';
    }
  }

  if (wantsBio) {
    final status = await tryBiometric();
    if (status == 'success') return true;
    if (status == 'cancelled') return false;
    if (status != 'use_pin' && status != 'unavailable') return false;
  }
  if (!context.mounted) return false;
  if (!hasPin) return false;
  return showMorphingVaultPinDialog(
    context: context,
    palette: palette,
    expectedPin: pin,
    allowBiometricFallback: wantsBio,
    onBiometricTap: () async => (await tryBiometric()) == 'success',
  );
}

class VaultScreen extends StatefulWidget {
  const VaultScreen({super.key, required this.controller});

  final GalleryController controller;

  @override
  State<VaultScreen> createState() => _VaultScreenState();
}

class _VaultScreenState extends State<VaultScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.controller.migrateLegacyVaultItems();
    });
  }

  @override
  Widget build(BuildContext context) {
    final palette = SolariumPalette.fromSettings(
      widget.controller.settings,
      MediaQuery.platformBrightnessOf(context),
    );
    return _PrivacyScaffold(
      title: 'Vault',
      palette: palette,
      child: ListenableBuilder(
        listenable: widget.controller,
        builder: (context, _) {
          final groups = widget.controller.vaultAlbumGroups;
          final looseItems = widget.controller.looseVaultItems;
          if (groups.isEmpty && looseItems.isEmpty) {
            return _PrivacyEmptyState(
              palette: palette,
              icon: Icons.lock_open_rounded,
              title: 'Vault is empty',
              subtitle: 'Locked albums and photos will appear here.',
            );
          }
          return CustomScrollView(
            slivers: [
              if (groups.isNotEmpty) ...[
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
                    child: Text(
                      'LOCKED FOLDERS',
                      style: TextStyle(
                        color: palette.textSecondary,
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.0,
                      ),
                    ),
                  ),
                ),
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  sliver: SliverList.separated(
                    itemCount: groups.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 10),
                    itemBuilder: (context, index) {
                      final group = groups[index];
                      final groupItems = widget.controller.vaultItemsForGroup(
                        group.vaultBatchId,
                      );
                      final count = groupItems.isNotEmpty
                          ? groupItems.length
                          : group.itemCount;
                      final cover = groupItems.isNotEmpty
                          ? groupItems.first
                          : null;
                      return Material(
                        color: palette.elevated,
                        borderRadius: BorderRadius.circular(18),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: () async {
                            final ok = await _authenticateVaultFolder(
                              context,
                              widget.controller,
                              palette,
                              title: 'Unlock "${group.title}"',
                              subtitle:
                                  'Use fingerprint to browse this locked folder',
                            );
                            if (!ok || !context.mounted) return;
                            Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => _SettingsVaultFolderScreen(
                                  controller: widget.controller,
                                  palette: palette,
                                  group: group,
                                ),
                              ),
                            );
                          },
                          child: Padding(
                            padding: const EdgeInsets.all(10),
                            child: Row(
                              children: [
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(12),
                                  child: SizedBox(
                                    width: 56,
                                    height: 56,
                                    child: Stack(
                                      fit: StackFit.expand,
                                      children: [
                                        if (cover != null)
                                          MediaArtworkTile(
                                            item: cover,
                                            showBadges: false,
                                            thumbnailSize: 220,
                                          )
                                        else
                                          Container(
                                            color: palette.background,
                                            child: Icon(
                                              Icons.folder_outlined,
                                              color: palette.textSecondary,
                                            ),
                                          ),
                                        Container(
                                          color: Colors.black.withValues(
                                            alpha: 0.42,
                                          ),
                                          alignment: Alignment.center,
                                          child: const Icon(
                                            Icons.lock_rounded,
                                            color: Colors.white,
                                            size: 20,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        group.title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: palette.textPrimary,
                                          fontSize: 15,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      const SizedBox(height: 3),
                                      Text(
                                        '$count ${count == 1 ? 'item' : 'items'} · ${group.displaySize}',
                                        style: TextStyle(
                                          color: palette.textSecondary,
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'Restore folder',
                                  onPressed: () async {
                                    final confirmed =
                                        await showSolariumConfirmDialog(
                                          context: context,
                                          palette: palette,
                                          title: 'Restore "${group.title}"?',
                                          message:
                                              '$count ${count == 1 ? 'item' : 'items'} · ${group.displaySize}\n\nThis folder and all its items will be restored to your gallery.',
                                          confirmLabel: 'Restore folder',
                                        );
                                    if (!confirmed || !context.mounted) return;
                                    widget.controller.restoreVaultAlbumGroup(
                                      group.vaultBatchId,
                                    );
                                    _showToast(
                                      context,
                                      'Restored "${group.title}" from Vault',
                                    );
                                  },
                                  icon: Icon(
                                    Icons.lock_open_rounded,
                                    color: palette.accentSoftText,
                                    size: 21,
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
              ],
              if (looseItems.isNotEmpty) ...[
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 18, 16, 8),
                    child: Text(
                      'LEGACY / UNGROUPED',
                      style: TextStyle(
                        color: palette.textSecondary,
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.0,
                      ),
                    ),
                  ),
                ),
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
                  sliver: SliverList.separated(
                    itemCount: looseItems.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 10),
                    itemBuilder: (context, index) => _VaultItemCard(
                      item: looseItems[index],
                      palette: palette,
                      onRestore: () {
                        HapticFeedback.lightImpact();
                        widget.controller.restoreFromVault({
                          looseItems[index].id,
                        });
                        _showToast(context, 'Item restored from Vault');
                      },
                      onDelete: () async {
                        HapticFeedback.lightImpact();
                        final deleted = await widget.controller
                            .permanentlyDeleteVaultItems({
                              looseItems[index].id,
                            });
                        if (context.mounted && deleted) {
                          _showToast(context, 'Item permanently deleted');
                        }
                      },
                    ),
                  ),
                ),
              ] else
                const SliverToBoxAdapter(child: SizedBox(height: 32)),
            ],
          );
        },
      ),
    );
  }
}

class _SettingsVaultFolderScreen extends StatelessWidget {
  const _SettingsVaultFolderScreen({
    required this.controller,
    required this.palette,
    required this.group,
  });

  final GalleryController controller;
  final SolariumPalette palette;
  final VaultAlbumGroup group;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final items = controller.vaultItemsForGroup(group.vaultBatchId);
        final count = items.isNotEmpty ? items.length : group.itemCount;
        return Scaffold(
          backgroundColor: palette.background,
          appBar: AppBar(
            backgroundColor: palette.background,
            surfaceTintColor: Colors.transparent,
            foregroundColor: palette.textPrimary,
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  group.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: palette.textPrimary,
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Text(
                  '$count ${count == 1 ? 'item' : 'items'} · ${group.displaySize}',
                  style: TextStyle(
                    color: palette.textSecondary,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
            actions: [
              IconButton(
                tooltip: 'Restore folder',
                onPressed: () async {
                  final confirmed = await showSolariumConfirmDialog(
                    context: context,
                    palette: palette,
                    title: 'Restore "${group.title}"?',
                    message:
                        '$count ${count == 1 ? 'item' : 'items'} · ${group.displaySize}\n\nThis folder and all its items will be restored to your gallery.',
                    confirmLabel: 'Restore folder',
                  );
                  if (!confirmed || !context.mounted) return;
                  controller.restoreVaultAlbumGroup(group.vaultBatchId);
                  _showToast(context, 'Restored "${group.title}" from Vault');
                  Navigator.of(context).pop();
                },
                icon: Icon(
                  Icons.lock_open_rounded,
                  color: palette.accentSoftText,
                ),
              ),
              IconButton(
                tooltip: 'Delete permanently',
                onPressed: () async {
                  final confirmed = await showSolariumDeleteConfirmation(
                    context: context,
                    palette: palette,
                    title: 'Delete "${group.title}" permanently?',
                    message:
                        '$count ${count == 1 ? 'item' : 'items'} · ${group.displaySize}\n\nThis cannot be undone.',
                    confirmLabel: 'Delete permanently',
                  );
                  if (!confirmed || !context.mounted) return;
                  final ok = await controller.permanentlyDeleteVaultAlbumGroup(
                    group.vaultBatchId,
                  );
                  if (!context.mounted) return;
                  _showToast(
                    context,
                    ok
                        ? 'Deleted "${group.title}" permanently'
                        : 'Could not delete "${group.title}"',
                  );
                  if (ok) Navigator.of(context).pop();
                },
                icon: const Icon(
                  Icons.delete_forever_outlined,
                  color: Color(0xFFFF8A80),
                ),
              ),
            ],
          ),
          body: items.isEmpty
              ? Center(
                  child: Text(
                    'No remaining items in this locked folder.',
                    style: TextStyle(
                      color: palette.textSecondary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 32),
                  itemCount: items.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 10),
                  itemBuilder: (context, index) => _VaultItemCard(
                    item: items[index],
                    palette: palette,
                    onRestore: () {
                      HapticFeedback.lightImpact();
                      controller.restoreFromVault({items[index].id});
                      _showToast(context, 'Item restored from Vault');
                    },
                    onDelete: () async {
                      HapticFeedback.lightImpact();
                      final deleted = await controller
                          .permanentlyDeleteVaultItems({items[index].id});
                      if (context.mounted && deleted) {
                        _showToast(context, 'Item permanently deleted');
                      }
                    },
                  ),
                ),
        );
      },
    );
  }
}

class HiddenAlbumsScreen extends StatefulWidget {
  const HiddenAlbumsScreen({super.key, required this.controller});

  final GalleryController controller;

  @override
  State<HiddenAlbumsScreen> createState() => _HiddenAlbumsScreenState();
}

class _HiddenAlbumsScreenState extends State<HiddenAlbumsScreen> {
  final TextEditingController _searchController = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = SolariumPalette.fromSettings(
      widget.controller.settings,
      MediaQuery.platformBrightnessOf(context),
    );
    return _PrivacyScaffold(
      title: 'Hidden Albums',
      palette: palette,
      actions: [
        IconButton(
          tooltip: 'Choose album to hide',
          onPressed: () {
            HapticFeedback.lightImpact();
            _showHideAlbumPicker(context, widget.controller, palette);
          },
          icon: const Icon(Icons.add_rounded),
        ),
      ],
      child: ListenableBuilder(
        listenable: widget.controller,
        builder: (context, _) {
          final query = _query.trim().toLowerCase();
          final albums = widget.controller.hiddenAlbums.where((album) {
            if (query.isEmpty) return true;
            return album.title.toLowerCase().contains(query) ||
                (album.pathEntity?.name.toLowerCase().contains(query) ?? false);
          }).toList();
          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                child: Container(
                  height: 44,
                  decoration: BoxDecoration(
                    color: palette.pill,
                    borderRadius: BorderRadius.circular(22),
                  ),
                  child: TextField(
                    controller: _searchController,
                    textAlign: TextAlign.start,
                    textAlignVertical: TextAlignVertical.center,
                    onChanged: (value) => setState(() => _query = value),
                    style: TextStyle(
                      color: palette.textPrimary,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                    decoration: InputDecoration(
                      hintText: 'Search hidden albums...',
                      hintStyle: TextStyle(
                        color: palette.textSecondary,
                        fontWeight: FontWeight.w500,
                      ),
                      prefixIcon: Icon(
                        Icons.search_rounded,
                        color: palette.textSecondary,
                        size: 20,
                      ),
                      prefixIconConstraints: const BoxConstraints(
                        minWidth: 44,
                        minHeight: 44,
                      ),
                      suffixIcon: _query.isEmpty
                          ? null
                          : IconButton(
                              onPressed: () {
                                _searchController.clear();
                                setState(() => _query = '');
                              },
                              icon: Icon(
                                Icons.clear_rounded,
                                color: palette.textSecondary,
                                size: 18,
                              ),
                            ),
                      suffixIconConstraints: const BoxConstraints(
                        minWidth: 44,
                        minHeight: 44,
                      ),
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      disabledBorder: InputBorder.none,
                      isDense: true,
                      contentPadding: const EdgeInsets.only(right: 16),
                    ),
                  ),
                ),
              ),
              Expanded(
                child: albums.isEmpty
                    ? _PrivacyEmptyState(
                        palette: palette,
                        icon: Icons.visibility_rounded,
                        title: query.isEmpty
                            ? 'No hidden albums'
                            : 'No matching albums',
                        subtitle: query.isEmpty
                            ? 'Albums you hide will appear here for restoration.'
                            : 'Try a different album name.',
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                        itemCount: albums.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 10),
                        itemBuilder: (context, index) {
                          final album = albums[index];
                          return _PrivacyAlbumCard(
                            album: album,
                            palette: palette,
                            actionLabel: 'Unhide',
                            onAction: () async {
                              HapticFeedback.lightImpact();
                              await widget.controller.unhideAlbum(album.id);
                              if (context.mounted) {
                                _showToast(
                                  context,
                                  '${album.title} restored to Albums',
                                );
                              }
                            },
                          );
                        },
                      ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class ExcludedFoldersScreen extends StatelessWidget {
  const ExcludedFoldersScreen({super.key, required this.controller});

  final GalleryController controller;

  @override
  Widget build(BuildContext context) {
    final palette = SolariumPalette.fromSettings(
      controller.settings,
      MediaQuery.platformBrightnessOf(context),
    );
    return _PrivacyScaffold(
      title: 'Excluded Folders',
      palette: palette,
      actions: [
        IconButton(
          tooltip: 'Add folder to exclude',
          onPressed: () {
            HapticFeedback.lightImpact();
            _showFolderPicker(context, controller, palette);
          },
          icon: const Icon(Icons.create_new_folder_rounded),
        ),
      ],
      child: ListenableBuilder(
        listenable: controller,
        builder: (context, _) {
          final folders = controller.excludedDirectories;
          if (folders.isEmpty) {
            return _PrivacyEmptyState(
              palette: palette,
              icon: Icons.folder_open_rounded,
              title: 'No excluded folders',
              subtitle: 'Folders excluded from scans will appear here.',
            );
          }
          return ListView.separated(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
            itemCount: folders.length,
            separatorBuilder: (_, _) => const SizedBox(height: 10),
            itemBuilder: (context, index) {
              final folder = folders[index];
              return _ExcludedFolderCard(
                folder: folder,
                palette: palette,
                onRestore: () async {
                  HapticFeedback.lightImpact();
                  await controller.restoreExcludedDirectory(folder.path);
                  if (context.mounted) {
                    _showToast(context, '${folder.name} included in gallery');
                  }
                },
              );
            },
          );
        },
      ),
    );
  }
}

class _PrivacyScaffold extends StatelessWidget {
  const _PrivacyScaffold({
    required this.title,
    required this.palette,
    required this.child,
    this.actions = const [],
  });

  final String title;
  final SolariumPalette palette;
  final Widget child;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        title: Text(title),
        actions: actions,
      ),
      body: child,
    );
  }
}

class _PrivacyEmptyState extends StatelessWidget {
  const _PrivacyEmptyState({
    required this.palette,
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final SolariumPalette palette;
  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: palette.textSecondary, size: 42),
            const SizedBox(height: 14),
            Text(
              title,
              style: TextStyle(
                color: palette.textPrimary,
                fontSize: 18,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              subtitle,
              textAlign: TextAlign.center,
              style: TextStyle(color: palette.textSecondary),
            ),
          ],
        ),
      ),
    );
  }
}

class _VaultItemCard extends StatelessWidget {
  const _VaultItemCard({
    required this.item,
    required this.palette,
    required this.onRestore,
    required this.onDelete,
  });

  final MediaItem item;
  final SolariumPalette palette;
  final VoidCallback onRestore;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    return _PrivacyCard(
      palette: palette,
      leading: item.assetEntity == null
          ? const ColoredBox(color: Colors.black)
          : DeviceAssetThumbnail(
              asset: item.assetEntity!,
              size: 112,
              fit: BoxFit.cover,
            ),
      title: item.title,
      subtitle: item.dateLabel,
      actions: [
        _PillButton(label: 'Restore', palette: palette, onTap: onRestore),
        _PillButton(
          label: 'Delete',
          palette: palette,
          destructive: true,
          onTap: onDelete,
        ),
      ],
    );
  }
}

class _PrivacyAlbumCard extends StatelessWidget {
  const _PrivacyAlbumCard({
    required this.album,
    required this.palette,
    required this.actionLabel,
    required this.onAction,
  });

  final AlbumItem album;
  final SolariumPalette palette;
  final String actionLabel;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    return _PrivacyCard(
      palette: palette,
      leading: album.coverAsset == null
          ? const ColoredBox(color: Colors.black)
          : DeviceAssetThumbnail(
              asset: album.coverAsset!,
              size: 112,
              fit: BoxFit.cover,
            ),
      title: album.title,
      subtitle: '${album.displayItemCount} items',
      actions: [
        _PillButton(label: actionLabel, palette: palette, onTap: onAction),
      ],
    );
  }
}

class _ExcludedFolderCard extends StatelessWidget {
  const _ExcludedFolderCard({
    required this.folder,
    required this.palette,
    required this.onRestore,
  });

  final DiscoveredDirectory folder;
  final SolariumPalette palette;
  final VoidCallback onRestore;

  @override
  Widget build(BuildContext context) {
    return _PrivacyCard(
      palette: palette,
      leading: const Icon(Icons.folder_off_rounded, color: Colors.white),
      title: folder.name,
      subtitle: folder.mediaCount > 0
          ? '${folder.path}\n${folder.mediaCount} media files'
          : folder.path,
      actions: [
        _PillButton(label: 'Include', palette: palette, onTap: onRestore),
      ],
    );
  }
}

class _PrivacyCard extends StatelessWidget {
  const _PrivacyCard({
    required this.palette,
    required this.leading,
    required this.title,
    required this.subtitle,
    required this.actions,
  });

  final SolariumPalette palette;
  final Widget leading;
  final String title;
  final String subtitle;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: palette.card,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: palette.border),
      ),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: SizedBox(width: 64, height: 64, child: leading),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: palette.textPrimary,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  subtitle,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: palette.textSecondary,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (actions.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Wrap(spacing: 6, runSpacing: 6, children: actions),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PillButton extends StatelessWidget {
  const _PillButton({
    required this.label,
    required this.palette,
    required this.onTap,
    this.destructive = false,
  });

  final String label;
  final SolariumPalette palette;
  final VoidCallback onTap;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: destructive ? const Color(0xFF4A2027) : palette.pill,
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
          child: Text(
            label,
            style: TextStyle(
              color: destructive
                  ? const Color(0xFFFFB4AB)
                  : palette.textPrimary,
              fontSize: 12,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      ),
    );
  }
}

Future<void> _showHideAlbumPicker(
  BuildContext context,
  GalleryController controller,
  SolariumPalette palette,
) async {
  final searchController = TextEditingController();
  var query = '';
  final selectedIds = <String>{};

  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: palette.menuSurface,
    clipBehavior: Clip.antiAlias,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    builder: (sheetContext) => StatefulBuilder(
      builder: (sheetContext, setSheetState) {
        return ListenableBuilder(
          listenable: controller,
          builder: (sheetContext, _) {
            final allCandidates = controller.visibleAlbums
                .where((a) => !a.isHidden && !a.isGroup)
                .toList()
              ..sort(
                (a, b) =>
                    a.title.toLowerCase().compareTo(b.title.toLowerCase()),
              );
            final q = query.trim().toLowerCase();
            final candidates = q.isEmpty
                ? allCandidates
                : allCandidates
                      .where((a) => a.title.toLowerCase().contains(q))
                      .toList();

            return SafeArea(
              top: false,
              child: SizedBox(
                height: MediaQuery.sizeOf(sheetContext).height * 0.78,
                child: Column(
                  children: [
                    const SizedBox(height: 10),
                    Container(
                      width: 36,
                      height: 4,
                      decoration: BoxDecoration(
                        color: palette.textSecondary.withValues(alpha: 0.45),
                        borderRadius: BorderRadius.circular(99),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 14, 12, 8),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              selectedIds.isEmpty
                                  ? 'Choose albums to hide'
                                  : '${selectedIds.length} selected',
                              style: TextStyle(
                                color: palette.textPrimary,
                                fontSize: 17.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          if (selectedIds.isNotEmpty)
                            TextButton(
                              onPressed: () =>
                                  setSheetState(selectedIds.clear),
                              child: Text(
                                'Clear',
                                style: TextStyle(
                                  color: palette.textSecondary,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          IconButton(
                            onPressed: () => Navigator.pop(sheetContext),
                            icon: const Icon(Icons.close_rounded),
                          ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                      child: Container(
                        height: 44,
                        decoration: BoxDecoration(
                          color: palette.pill,
                          borderRadius: BorderRadius.circular(22),
                        ),
                        child: TextField(
                          controller: searchController,
                          textAlign: TextAlign.start,
                          textAlignVertical: TextAlignVertical.center,
                          onChanged: (v) => setSheetState(() => query = v),
                          style: TextStyle(
                            color: palette.textPrimary,
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                          decoration: InputDecoration(
                            hintText: 'Search albums...',
                            hintStyle: TextStyle(
                              color: palette.textSecondary,
                              fontWeight: FontWeight.w500,
                            ),
                            prefixIcon: Icon(
                              Icons.search_rounded,
                              color: palette.textSecondary,
                              size: 20,
                            ),
                            prefixIconConstraints: const BoxConstraints(
                              minWidth: 44,
                              minHeight: 44,
                            ),
                            suffixIcon: query.isEmpty
                                ? null
                                : IconButton(
                                    onPressed: () {
                                      searchController.clear();
                                      setSheetState(() => query = '');
                                    },
                                    icon: Icon(
                                      Icons.clear_rounded,
                                      color: palette.textSecondary,
                                      size: 18,
                                    ),
                                  ),
                            suffixIconConstraints: const BoxConstraints(
                              minWidth: 44,
                              minHeight: 44,
                            ),
                            border: InputBorder.none,
                            enabledBorder: InputBorder.none,
                            focusedBorder: InputBorder.none,
                            disabledBorder: InputBorder.none,
                            isDense: true,
                            contentPadding: const EdgeInsets.only(right: 16),
                          ),
                        ),
                      ),
                    ),
                    Expanded(
                      child: candidates.isEmpty
                          ? _PrivacyEmptyState(
                              palette: palette,
                              icon: Icons.visibility_off_rounded,
                              title: q.isEmpty
                                  ? 'No albums available'
                                  : 'No matching albums',
                              subtitle: q.isEmpty
                                  ? 'All albums are already hidden.'
                                  : 'Try a different album name.',
                            )
                          : ListView.separated(
                              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                              itemCount: candidates.length,
                              separatorBuilder: (_, _) =>
                                  const SizedBox(height: 8),
                              itemBuilder: (context, index) {
                                final album = candidates[index];
                                final isSelected = selectedIds.contains(
                                  album.id,
                                );
                                return ListTile(
                                  tileColor: isSelected
                                      ? palette.accentPill.withValues(
                                          alpha: 0.25,
                                        )
                                      : palette.elevated,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(16),
                                    side: BorderSide(
                                      color: isSelected
                                          ? palette.accentSoftText
                                          : Colors.transparent,
                                      width: 1.2,
                                    ),
                                  ),
                                  leading: ClipRRect(
                                    borderRadius: BorderRadius.circular(10),
                                    child: SizedBox(
                                      width: 44,
                                      height: 44,
                                      child: album.coverAsset == null
                                          ? Icon(
                                              Icons.folder_rounded,
                                              color: palette.textSecondary,
                                            )
                                          : DeviceAssetThumbnail(
                                              asset: album.coverAsset!,
                                              size: 96,
                                              fit: BoxFit.cover,
                                            ),
                                    ),
                                  ),
                                  title: Text(
                                    album.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: palette.textPrimary,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  subtitle: Text(
                                    '${album.displayItemCount} item${album.displayItemCount == 1 ? '' : 's'}',
                                    style: TextStyle(
                                      color: palette.textSecondary,
                                    ),
                                  ),
                                  trailing: Icon(
                                    isSelected
                                        ? Icons.check_circle_rounded
                                        : Icons.circle_outlined,
                                    color: isSelected
                                        ? palette.accentSoftText
                                        : palette.textSecondary,
                                  ),
                                  onTap: () {
                                    HapticFeedback.selectionClick();
                                    setSheetState(() {
                                      if (!selectedIds.add(album.id)) {
                                        selectedIds.remove(album.id);
                                      }
                                    });
                                  },
                                );
                              },
                            ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                      child: SizedBox(
                        width: double.infinity,
                        child: FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor: palette.accentPill,
                            foregroundColor: palette.accentPillText,
                            disabledBackgroundColor: palette.pill,
                            disabledForegroundColor: palette.textSecondary,
                            shape: const StadiumBorder(),
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            elevation: 0,
                          ),
                          onPressed: selectedIds.isEmpty
                              ? null
                              : () async {
                                  HapticFeedback.lightImpact();
                                  final count = selectedIds.length;
                                  for (final id in selectedIds.toList()) {
                                    await controller.hideAlbum(id);
                                  }
                                  if (sheetContext.mounted) {
                                    Navigator.pop(sheetContext);
                                  }
                                  if (context.mounted) {
                                    _showToast(
                                      context,
                                      'Hidden $count album${count == 1 ? '' : 's'}',
                                    );
                                  }
                                },
                          child: Text(
                            selectedIds.isEmpty
                                ? 'Select albums to hide'
                                : 'Hide ${selectedIds.length} album${selectedIds.length == 1 ? '' : 's'}',
                            style: const TextStyle(
                              fontSize: 14,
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
        );
      },
    ),
  );
  searchController.dispose();
}

Future<void> _showFolderPicker(
  BuildContext context,
  GalleryController controller,
  SolariumPalette palette,
) async {
  var startedScan = false;
  var isScanning = controller.discoveredDirectories.isEmpty;
  final searchController = TextEditingController();
  var query = '';
  final selectedPaths = <String>{};

  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: palette.menuSurface,
    clipBehavior: Clip.antiAlias,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    builder: (sheetContext) => StatefulBuilder(
      builder: (sheetContext, setSheetState) {
        if (!startedScan) {
          startedScan = true;
          unawaited(
            controller.discoverDeviceDirectories().whenComplete(() {
              isScanning = false;
              if (sheetContext.mounted) {
                setSheetState(() {});
              }
            }),
          );
        }

        return ListenableBuilder(
          listenable: controller,
          builder: (sheetContext, _) {
            final byPath = <String, DiscoveredDirectory>{};
            for (final dir in controller.discoveredDirectories) {
              if (!dir.isExcluded && dir.path.isNotEmpty) {
                byPath[dir.path.toLowerCase()] = dir;
              }
            }
            final excludedPaths = controller.excludedDirectories
                .map((e) => e.path.toLowerCase())
                .toSet();
            for (final album in controller.visibleAlbums) {
              if (album.isGroup) continue;
              final rel = album.relativePath?.trim();
              if (rel == null || rel.isEmpty) continue;
              final normalized = rel.startsWith('/')
                  ? rel
                  : '/storage/emulated/0/$rel';
              final clean = normalized.endsWith('/')
                  ? normalized.substring(0, normalized.length - 1)
                  : normalized;
              final key = clean.toLowerCase();
              if (!byPath.containsKey(key) && !excludedPaths.contains(key)) {
                byPath[key] = DiscoveredDirectory(
                  name: album.title,
                  path: clean,
                  mediaCount: album.displayItemCount,
                );
              }
            }
            final allCandidates = byPath.values.toList()
              ..sort(
                (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
              );
            final q = query.trim().toLowerCase();
            final candidates = q.isEmpty
                ? allCandidates
                : allCandidates
                      .where(
                        (f) =>
                            f.name.toLowerCase().contains(q) ||
                            f.path.toLowerCase().contains(q),
                      )
                      .toList();

            return SafeArea(
              top: false,
              child: SizedBox(
                height: MediaQuery.sizeOf(sheetContext).height * 0.78,
                child: Column(
                  children: [
                    const SizedBox(height: 10),
                    Container(
                      width: 36,
                      height: 4,
                      decoration: BoxDecoration(
                        color: palette.textSecondary.withValues(alpha: 0.45),
                        borderRadius: BorderRadius.circular(99),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 14, 12, 8),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              'Choose folders to exclude',
                              style: TextStyle(
                                color: palette.textPrimary,
                                fontSize: 17.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          IconButton(
                            onPressed: () => Navigator.pop(sheetContext),
                            icon: const Icon(Icons.close_rounded),
                          ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                      child: Container(
                        height: 44,
                        decoration: BoxDecoration(
                          color: palette.pill,
                          borderRadius: BorderRadius.circular(22),
                        ),
                        child: TextField(
                          controller: searchController,
                          textAlign: TextAlign.start,
                          textAlignVertical: TextAlignVertical.center,
                          onChanged: (v) => setSheetState(() => query = v),
                          style: TextStyle(
                            color: palette.textPrimary,
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                          decoration: InputDecoration(
                            hintText: 'Search folders...',
                            hintStyle: TextStyle(
                              color: palette.textSecondary,
                              fontWeight: FontWeight.w500,
                            ),
                            prefixIcon: Icon(
                              Icons.search_rounded,
                              color: palette.textSecondary,
                              size: 20,
                            ),
                            prefixIconConstraints: const BoxConstraints(
                              minWidth: 44,
                              minHeight: 44,
                            ),
                            suffixIcon: query.isEmpty
                                ? null
                                : IconButton(
                                    onPressed: () {
                                      searchController.clear();
                                      setSheetState(() => query = '');
                                    },
                                    icon: Icon(
                                      Icons.clear_rounded,
                                      color: palette.textSecondary,
                                      size: 18,
                                    ),
                                  ),
                            suffixIconConstraints: const BoxConstraints(
                              minWidth: 44,
                              minHeight: 44,
                            ),
                            border: InputBorder.none,
                            enabledBorder: InputBorder.none,
                            focusedBorder: InputBorder.none,
                            disabledBorder: InputBorder.none,
                            isDense: true,
                            contentPadding: const EdgeInsets.only(right: 16),
                          ),
                        ),
                      ),
                    ),
                    Expanded(
                      child: allCandidates.isEmpty && isScanning
                          ? Center(
                              child: SolariumExpressiveLoader(
                                color: palette.textPrimary,
                                size: 48,
                                contained: true,
                                config: const SolariumLoaderConfig(
                                  showTrackRing: true,
                                ),
                              ),
                            )
                          : candidates.isEmpty
                          ? _PrivacyEmptyState(
                              palette: palette,
                              icon: Icons.folder_open_rounded,
                              title: q.isEmpty
                                  ? 'No folders available'
                                  : 'No matching folders',
                              subtitle: q.isEmpty
                                  ? 'All discovered folders are already excluded.'
                                  : 'Try a different folder name.',
                            )
                          : ListView.separated(
                              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                              itemCount: candidates.length,
                              separatorBuilder: (_, _) =>
                                  const SizedBox(height: 8),
                              itemBuilder: (context, index) {
                                final folder = candidates[index];
                                final isSelected = selectedPaths.contains(
                                  folder.path,
                                );
                                return ListTile(
                                  tileColor: isSelected
                                      ? palette.accentPill.withValues(
                                          alpha: 0.25,
                                        )
                                      : palette.elevated,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(16),
                                    side: BorderSide(
                                      color: isSelected
                                          ? palette.accentSoftText
                                          : Colors.transparent,
                                      width: 1.2,
                                    ),
                                  ),
                                  leading: Icon(
                                    Icons.folder_rounded,
                                    color: isSelected
                                        ? palette.accentSoftText
                                        : palette.textSecondary,
                                  ),
                                  title: Text(
                                    folder.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: palette.textPrimary,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  subtitle: Text(
                                    folder.mediaCount > 0
                                        ? '${folder.path} · ${folder.mediaCount} items'
                                        : folder.path,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: palette.textSecondary,
                                      fontSize: 12,
                                    ),
                                  ),
                                  trailing: Icon(
                                    isSelected
                                        ? Icons.check_circle_rounded
                                        : Icons.circle_outlined,
                                    color: isSelected
                                        ? palette.accentSoftText
                                        : palette.textSecondary,
                                  ),
                                  onTap: () {
                                    HapticFeedback.selectionClick();
                                    setSheetState(() {
                                      if (!selectedPaths.add(folder.path)) {
                                        selectedPaths.remove(folder.path);
                                      }
                                    });
                                  },
                                );
                              },
                            ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                      child: SizedBox(
                        width: double.infinity,
                        child: FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor: palette.accentPill,
                            foregroundColor: palette.accentPillText,
                            disabledBackgroundColor: palette.pill,
                            disabledForegroundColor: palette.textSecondary,
                            shape: const StadiumBorder(),
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            elevation: 0,
                          ),
                          onPressed: selectedPaths.isEmpty
                              ? null
                              : () async {
                                  HapticFeedback.lightImpact();
                                  final count = selectedPaths.length;
                                  for (final path in selectedPaths.toList()) {
                                    await controller.toggleDirectoryExcluded(
                                      path,
                                    );
                                  }
                                  unawaited(controller.loadDeviceMedia());
                                  if (sheetContext.mounted) {
                                    Navigator.pop(sheetContext);
                                  }
                                  if (context.mounted) {
                                    _showToast(
                                      context,
                                      'Excluded $count folder${count == 1 ? '' : 's'}',
                                    );
                                  }
                                },
                          child: Text(
                            selectedPaths.isEmpty
                                ? 'Select folders to exclude'
                                : 'Exclude ${selectedPaths.length} folder${selectedPaths.length == 1 ? '' : 's'}',
                            style: const TextStyle(
                              fontSize: 14,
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
        );
      },
    ),
  );
  searchController.dispose();
}

void _showToast(BuildContext context, String message) {
  showSolariumToast(context, message, bottom: 24);
}
