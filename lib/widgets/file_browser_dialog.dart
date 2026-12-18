import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../state/gallery_controller.dart';
import '../theme/solarium_theme.dart';

/// In-app file picker (same style as the backup picker). Lists folders and
/// files whose extension is in [extensions]; returns the chosen file path.
Future<String?> pickFileInApp({
  required BuildContext context,
  required GalleryController ctrl,
  required SolariumPalette palette,
  required String title,
  required List<String> extensions,
  String? startPath,
  List<String> startCandidates = const [],
  List<String> extraRoots = const [],
}) async {
  await ctrl.refreshPermissionSnapshot();
  if (!ctrl.permissions.fullStorageAccess) {
    if (!context.mounted) return null;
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
          'To browse your files, Solarium Gallery needs "All files access". '
          'Turn it on in the next screen, then come back and try again.',
          style: TextStyle(color: palette.textSecondary, height: 1.4),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx, false),
            child: Text(
              'Cancel',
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
    if (open == true) await ctrl.openAllFilesAccessSettings();
    return null;
  }

  final baseRoots = await ctrl.getAvailableBackupRoots();
  final roots = <Directory>[];
  for (final path in extraRoots) {
    final dir = Directory(path);
    if (await dir.exists()) roots.add(dir);
  }
  roots.addAll(baseRoots.where((r) => !roots.any((e) => e.path == r.path)));
  Directory currentDir = Directory('/storage/emulated/0/Download');
  for (final path in [...startCandidates, ?startPath]) {
    if (await Directory(path).exists()) {
      currentDir = Directory(path);
      break;
    }
  }
  if (!context.mounted) return null;

  String nameOf(FileSystemEntity e) =>
      e.uri.pathSegments.where((s) => s.isNotEmpty).lastOrNull ?? e.path;

  Future<(List<Directory>, List<File>)> listEntries(Directory dir) async {
    final dirs = <Directory>[];
    final files = <File>[];
    try {
      await for (final entity in dir.list(followLinks: false)) {
        final name = nameOf(entity);
        if (name.startsWith('.')) continue;
        if (entity is Directory) {
          dirs.add(entity);
        } else if (entity is File &&
            extensions.any((x) => name.toLowerCase().endsWith(x))) {
          files.add(entity);
        }
      }
      dirs.sort((a, b) => a.path.toLowerCase().compareTo(b.path.toLowerCase()));
      files.sort((a, b) => a.path.toLowerCase().compareTo(b.path.toLowerCase()));
    } catch (_) {}
    return (dirs, files);
  }

  var (subdirs, files) = await listEntries(currentDir);
  if (!context.mounted) return null;

  return showDialog<String>(
    context: context,
    builder: (dialogCtx) => StatefulBuilder(
      builder: (context, setDialogState) {
        Future<void> goTo(Directory dir) async {
          final (d, f) = await listEntries(dir);
          setDialogState(() {
            currentDir = dir;
            subdirs = d;
            files = f;
          });
        }

        final total = files.length + subdirs.length;
        return AlertDialog(
          title: Text(
            title,
            style: TextStyle(
              color: palette.textPrimary,
              fontWeight: FontWeight.w800,
            ),
          ),
          content: SizedBox(
            width: double.maxFinite,
            height: 360,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: palette.pill,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        icon: Icon(
                          Icons.arrow_upward_rounded,
                          size: 18,
                          color: palette.textPrimary,
                        ),
                        tooltip: 'Parent folder',
                        onPressed: () {
                          final parent = currentDir.parent;
                          if (parent.path != currentDir.path) goTo(parent);
                        },
                      ),
                      Expanded(
                        child: Text(
                          currentDir.path,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: palette.textPrimary,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final root in roots)
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: ActionChip(
                            backgroundColor: palette.pill,
                            label: Text(
                              nameOf(root),
                              style: TextStyle(
                                color: palette.textPrimary,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            onPressed: () => goTo(root),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: total == 0
                      ? Center(
                          child: Text(
                            'No ${extensions.join(' / ')} files or subfolders here',
                            style: TextStyle(
                              color: palette.textSecondary,
                              fontSize: 12.5,
                            ),
                          ),
                        )
                      : ListView.builder(
                          itemCount: total,
                          itemBuilder: (_, idx) {
                            if (idx < files.length) {
                              final file = files[idx];
                              return ListTile(
                                dense: true,
                                leading: Icon(
                                  Icons.description_outlined,
                                  color: palette.accentSoftText,
                                  size: 20,
                                ),
                                title: Text(
                                  nameOf(file),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: palette.textPrimary,
                                    fontWeight: FontWeight.w800,
                                    fontSize: 13,
                                  ),
                                ),
                                onTap: () => Navigator.pop(dialogCtx, file.path),
                              );
                            }
                            final sub = subdirs[idx - files.length];
                            return ListTile(
                              dense: true,
                              leading: Icon(
                                Icons.folder_rounded,
                                color: palette.textSecondary,
                                size: 20,
                              ),
                              title: Text(
                                nameOf(sub),
                                style: TextStyle(
                                  color: palette.textPrimary,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 13,
                                ),
                              ),
                              onTap: () => goTo(sub),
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
                'Cancel',
                style: TextStyle(color: palette.textSecondary),
              ),
            ),
          ],
        );
      },
    ),
  );
}
