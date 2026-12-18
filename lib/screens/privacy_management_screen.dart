import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../models/gallery_models.dart';
import '../services/device_media_service.dart';
import '../state/gallery_controller.dart';
import '../theme/solarium_theme.dart';
import '../widgets/selection_bars.dart';

class VaultScreen extends StatelessWidget {
  const VaultScreen({super.key, required this.controller});

  final GalleryController controller;

  @override
  Widget build(BuildContext context) {
    final palette = SolariumPalette.fromSettings(
      controller.settings,
      MediaQuery.platformBrightnessOf(context),
    );
    return _PrivacyScaffold(
      title: 'Vault',
      palette: palette,
      child: ListenableBuilder(
        listenable: controller,
        builder: (context, _) {
          final items = controller.vaultItems;
          if (items.isEmpty) {
            return _PrivacyEmptyState(
              palette: palette,
              icon: Icons.lock_open_rounded,
              title: 'Vault is empty',
              subtitle: 'Vaulted photos and videos will appear here.',
            );
          }
          return ListView.separated(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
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
                final deleted = await controller.permanentlyDeleteVaultItems({
                  items[index].id,
                });
                if (context.mounted && deleted) {
                  _showToast(context, 'Item permanently deleted');
                }
              },
            ),
          );
        },
      ),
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
                child: TextField(
                  controller: _searchController,
                  onChanged: (value) => setState(() => _query = value),
                  style: TextStyle(color: palette.textPrimary),
                  decoration: InputDecoration(
                    hintText: 'Search hidden albums...',
                    prefixIcon: const Icon(Icons.search_rounded),
                    suffixIcon: _query.isEmpty
                        ? null
                        : IconButton(
                            onPressed: () {
                              _searchController.clear();
                              setState(() => _query = '');
                            },
                            icon: const Icon(Icons.clear_rounded),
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

Future<void> _showFolderPicker(
  BuildContext context,
  GalleryController controller,
  SolariumPalette palette,
) async {
  final candidates = controller.discoveredDirectories
      .where((directory) => !directory.isExcluded)
      .toList();
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.black,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    builder: (sheetContext) => SafeArea(
      child: SizedBox(
        height: MediaQuery.sizeOf(sheetContext).height * 0.72,
        child: Column(
          children: [
            const SizedBox(height: 10),
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: palette.textSecondary,
                borderRadius: BorderRadius.circular(99),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 12, 8),
              child: Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Choose a folder to exclude',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 18,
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
            Expanded(
              child: candidates.isEmpty
                  ? _PrivacyEmptyState(
                      palette: palette,
                      icon: Icons.folder_open_rounded,
                      title: 'No folders available',
                      subtitle: 'Refresh media access to discover folders.',
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                      itemCount: candidates.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (context, index) {
                        final folder = candidates[index];
                        return ListTile(
                          tileColor: palette.card,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                          leading: const Icon(Icons.folder_rounded),
                          title: Text(folder.name),
                          subtitle: Text(folder.path),
                          trailing: const Icon(Icons.add_rounded),
                          onTap: () async {
                            HapticFeedback.lightImpact();
                            await controller.toggleDirectoryExcluded(
                              folder.path,
                            );
                            if (sheetContext.mounted)
                              Navigator.pop(sheetContext);
                            if (context.mounted) {
                              _showToast(context, '${folder.name} excluded');
                            }
                          },
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    ),
  );
}

void _showToast(BuildContext context, String message) {
  showSolariumToast(context, message, bottom: 24);
}
