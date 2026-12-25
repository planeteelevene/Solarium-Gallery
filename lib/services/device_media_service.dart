import 'package:flutter/foundation.dart';

import 'dart:ui' as ui;
import 'dart:async';
import 'dart:collection';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:photo_manager/photo_manager.dart';

import '../models/gallery_models.dart';
import 'thumbnail_queue.dart';

abstract class DeviceMediaService {
  Future<DevicePermissionSnapshot> checkCachedPermissions();
  Future<PermissionState> requestPermission();
  Future<bool> requestNotificationPermission();
  Future<void> openAllFilesAccessSettings();
  Future<bool> canManageMedia() async => false;
  Future<void> requestManageMediaPermission() async {}
  Future<void> openSettings();
  Future<void> presentLimited();
  Future<List<AlbumItem>> fetchAlbums();
  Future<List<MediaItem>> fetchAlbumMedia(
    AlbumItem album, {
    required int page,
    int pageSize = 90,
  });
  Future<List<DiscoveredDirectory>> discoverDirectories();
  Future<void> deleteAssetsPermanently(List<MediaItem> items);
  Future<bool> deleteDirectory(String directoryPath);
  Future<void> moveAssetsToTrash(List<MediaItem> items);
  Future<void> restoreAssetsFromTrash(List<MediaItem> items);
  Future<void> moveAssetsToAlbum(List<MediaItem> items, AlbumItem targetAlbum);
  Future<void> copyAssetsToAlbum(List<MediaItem> items, AlbumItem targetAlbum);
  Future<void> shareItems(List<MediaItem> items);
  Future<void> clearCache();
}

class PhotoManagerMediaService implements DeviceMediaService {
  static const MethodChannel _channel = MethodChannel(
    'solarium/device_storage',
  );

  static const List<String> _monthNames = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];

  static String formatMonthYear(DateTime dt) {
    if (dt.millisecondsSinceEpoch <= 0) return '';
    return '${_monthNames[dt.month - 1]} ${dt.year}';
  }

  static String formatFullDate(DateTime dt) {
    if (dt.millisecondsSinceEpoch <= 0) return '';
    return '${dt.day} ${_monthNames[dt.month - 1]} ${dt.year}';
  }

  static String formatBytes(double bytes) {
    if (bytes <= 0) return '';
    const kb = 1024.0;
    const mb = kb * 1024.0;
    const gb = mb * 1024.0;
    if (bytes >= gb) {
      return '${(bytes / gb).toStringAsFixed(1)} GB';
    }
    if (bytes >= mb) {
      final val = bytes / mb;
      return val >= 100 ? '${val.round()} MB' : '${val.toStringAsFixed(1)} MB';
    }
    return '${(bytes / kb).round()} KB';
  }

  static String? formatDuration(int seconds) {
    if (seconds <= 0) return null;
    final mins = seconds ~/ 60;
    final secs = seconds % 60;
    return '$mins:${secs.toString().padLeft(2, '0')}';
  }

  @override
  Future<DevicePermissionSnapshot> checkCachedPermissions() async {
    bool fullStorage = false;
    bool manageMedia = false;
    bool notifications = false;
    try {
      final map = await _channel.invokeMapMethod<String, bool>(
        'checkPermissions',
      );
      if (map != null) {
        fullStorage = map['fullStorageAccess'] ?? false;
        manageMedia = map['manageMedia'] ?? false;
        notifications = map['notifications'] ?? false;
      }
    } catch (_) {
      // Non-Android / unsupported platform
    }

    PermissionState mediaState = PermissionState.notDetermined;
    try {
      mediaState = await PhotoManager.getPermissionState(
        requestOption: const PermissionRequestOption(
          androidPermission: AndroidPermission(
            type: RequestType.common,
            mediaLocation: false,
          ),
        ),
      );
    } catch (_) {}

    return DevicePermissionSnapshot(
      mediaPermission: mediaState,
      fullStorageAccess: fullStorage,
      manageMediaGranted: manageMedia,
      notificationsGranted: notifications,
      checkedAtStartup: true,
    );
  }

  @override
  Future<PermissionState> requestPermission() async {
    return PhotoManager.requestPermissionExtend(
      requestOption: const PermissionRequestOption(
        androidPermission: AndroidPermission(
          type: RequestType.common,
          mediaLocation: false,
        ),
      ),
    );
  }

  @override
  Future<bool> requestNotificationPermission() async {
    try {
      final granted = await _channel.invokeMethod<bool>(
        'requestNotificationPermission',
      );
      return granted ?? false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> canManageMedia() async {
    try {
      return await _channel.invokeMethod<bool>('canManageMedia') ?? false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<void> requestManageMediaPermission() async {
    try {
      await _channel.invokeMethod<void>('requestManageMedia');
    } catch (_) {
      await openAllFilesAccessSettings();
    }
  }

  @override
  Future<void> openAllFilesAccessSettings() async {
    try {
      await _channel.invokeMethod<void>('openAllFilesAccessSettings');
    } catch (_) {
      await openSettings();
    }
  }

  @override
  Future<void> openSettings() async {
    await PhotoManager.openSetting();
  }

  @override
  Future<void> presentLimited() async {
    await PhotoManager.presentLimited(type: RequestType.common);
  }

  @override
  Future<void> clearCache() async {
    DeviceThumbnailCache.clear();
    try {
      await _channel.invokeMethod<void>('clearThumbCacheDir');
    } catch (_) {}
    await PhotoManager.clearFileCache();
  }

  @override
  Future<List<AlbumItem>> fetchAlbums() async {
    if (Platform.isAndroid) {
      // Wait briefly for MediaScanner to index freshly downloaded image/gif
      // files across Download/Pictures/DCIM (up to depth 2) before querying.
      try {
        final stats = await _channel
            .invokeMethod<dynamic>('rescanGifFolders')
            .timeout(const Duration(milliseconds: 1500));
        if (kDebugMode && stats != null) {
          debugPrint('[SolariumGIF] rescanGifFolders => $stats');
        }
      } catch (_) {}
    }
    final filter = FilterOptionGroup(
      imageOption: const FilterOption(
        needTitle: true,
        sizeConstraint: SizeConstraint(ignoreSize: true),
      ),
      videoOption: const FilterOption(
        needTitle: true,
        sizeConstraint: SizeConstraint(ignoreSize: true),
      ),
      orders: [
        const OrderOption(type: OrderOptionType.updateDate, asc: false),
        const OrderOption(type: OrderOptionType.createDate, asc: false),
      ],
    );

    final results = await Future.wait([
      PhotoManager.getAssetPathList(
        hasAll: false,
        type: RequestType.image,
        filterOption: filter,
      ),
      PhotoManager.getAssetPathList(
        hasAll: false,
        type: RequestType.video,
        filterOption: filter,
      ),
      PhotoManager.getAssetPathList(
        hasAll: false,
        type: RequestType.common,
        filterOption: filter,
      ),
    ]);

    final imagePaths = results[0];
    final videoPaths = results[1];
    final imagePathById = <String, AssetPathEntity>{
      for (final p in imagePaths) p.id: p,
    };
    final videoPathById = <String, AssetPathEntity>{
      for (final p in videoPaths) p.id: p,
    };

    final pathById = <String, AssetPathEntity>{};
    for (final p in results[2]) {
      pathById[p.id] = p;
    }
    for (final p in imagePaths) {
      pathById.putIfAbsent(p.id, () => p);
    }
    for (final p in videoPaths) {
      pathById.putIfAbsent(p.id, () => p);
    }

    var commonPaths = pathById.values.toList();

    if (commonPaths.isEmpty) {
      commonPaths = await PhotoManager.getAssetPathList(
        hasAll: true,
        onlyAll: true,
        type: RequestType.common,
        filterOption: filter,
      );
    }

    final albumFutures = commonPaths.asMap().entries.map((entry) async {
      final index = entry.key;
      final path = entry.value;
      final count = await path.assetCountAsync;
      if (count <= 0) return null;

      final imagePath = imagePathById[path.id];
      final videoPath = videoPathById[path.id];
      final imageCount = imagePath != null
          ? await imagePath.assetCountAsync
          : 0;
      final videoCount = videoPath != null
          ? await videoPath.assetCountAsync
          : 0;

      final firstPage = await path.getAssetListPaged(
        page: 0,
        size: videoCount > 0 ? 24 : 1,
      );
      final coverAsset = firstPage.isEmpty
          ? null
          : (videoCount > 0 && imageCount == 0
                ? firstPage.firstWhere(
                    (asset) => asset.type == AssetType.video,
                    orElse: () => firstPage.first,
                  )
                : firstPage.first);

      AssetEntity? oldestAsset;
      if (count > 1) {
        final lastRange = await path.getAssetListRange(
          start: count - 1,
          end: count,
        );
        if (lastRange.isNotEmpty) {
          oldestAsset = lastRange.first;
        }
      } else {
        oldestAsset = coverAsset;
      }

      final latestDt = coverAsset?.createDateTime ?? path.lastModified;
      final oldestDt = oldestAsset?.createDateTime ?? latestDt;
      final latestLabel = latestDt != null ? formatMonthYear(latestDt) : '';
      final oldestLabel = oldestDt != null ? formatMonthYear(oldestDt) : '';
      final dateRange = latestLabel.isEmpty
          ? ''
          : (oldestLabel.isEmpty || oldestLabel == latestLabel
                ? latestLabel
                : '$oldestLabel – $latestLabel');

      double sizeMb = 0;
      String sizeLabel = '';
      if (coverAsset != null) {
        final sampleSize = count <= 20
            ? await path.getAssetListRange(start: 0, end: count)
            : await path.getAssetListRange(
                start: 0,
                end: count < 6 ? count : 6,
              );
        var sampleBytes = 0;
        for (final asset in sampleSize) {
          sampleBytes += await asset.fileSize;
        }
        if (sampleSize.isNotEmpty && sampleBytes > 0) {
          final estimatedTotalBytes = count <= 20
              ? sampleBytes.toDouble()
              : (sampleBytes / sampleSize.length) * count;
          sizeMb = estimatedTotalBytes / (1024 * 1024);
          sizeLabel = formatBytes(estimatedTotalBytes);
        }
      }

      final hasPhotos =
          imageCount > 0 ||
          (imageCount == 0 &&
              videoCount == 0 &&
              coverAsset?.type == AssetType.image);
      final hasVideos =
          videoCount > 0 ||
          (imageCount == 0 &&
              videoCount == 0 &&
              coverAsset?.type == AssetType.video);

      AssetEntity? photoCoverAsset;
      AssetEntity? videoCoverAsset;
      if (hasPhotos && hasVideos) {
        if (imagePath != null) {
          final imgPage = await imagePath.getAssetListPaged(page: 0, size: 1);
          if (imgPage.isNotEmpty) photoCoverAsset = imgPage.first;
        }
        if (videoPath != null) {
          final vidPage = await videoPath.getAssetListPaged(page: 0, size: 1);
          if (vidPage.isNotEmpty) videoCoverAsset = vidPage.first;
        }
      }

      var relPath = (await path.relativePathAsync)?.trim();
      if (relPath == null || relPath.isEmpty) {
        relPath = coverAsset?.relativePath?.trim();
      }
      if ((relPath == null || relPath.isEmpty) && coverAsset != null) {
        try {
          final file = await coverAsset.file;
          if (file != null) relPath = file.parent.path;
        } catch (_) {}
      }

      return AlbumItem(
        id: path.id,
        title: path.name.isEmpty ? 'Recent' : path.name,
        displayItemCount: count,
        displaySize: sizeLabel,
        sizeBytesMb: sizeMb,
        dateRange: dateRange,
        latestDate: latestLabel,
        coverStyle: index % 11,
        coverPalette: const [
          Color(0xFF28203E),
          Color(0xFF100C1A),
          Color(0xFF9C85FF),
        ],
        items: const [],
        hasPhotos: hasPhotos,
        hasVideos: hasVideos,
        isVideoAlbum: hasVideos && !hasPhotos,
        photoCount: imageCount > 0 ? imageCount : (hasPhotos ? count : 0),
        videoCount: videoCount > 0 ? videoCount : (hasVideos ? count : 0),
        photoCoverAsset: photoCoverAsset ?? (hasPhotos ? coverAsset : null),
        videoCoverAsset: videoCoverAsset ?? (hasVideos ? coverAsset : null),
        pathEntity: path,
        relativePath: (relPath == null || relPath.isEmpty) ? null : relPath,
        coverAsset: coverAsset,
        hasLoadedAllItems: false,
        nextPageToLoad: 0,
      );
    });

    final resolved = await Future.wait(albumFutures);
    final albums = resolved.whereType<AlbumItem>().toList();
    albums.sort((a, b) => b.displayItemCount.compareTo(a.displayItemCount));
    return albums;
  }

  @override
  Future<List<MediaItem>> fetchAlbumMedia(
    AlbumItem album, {
    required int page,
    int pageSize = 200,
  }) async {
    final path = album.pathEntity;
    if (path == null) return const [];
    final total = await path.assetCountAsync;
    final start = page * pageSize;
    if (total <= 0 || start >= total) return const [];
    final end = (start + pageSize) > total ? total : (start + pageSize);
    final assets = await path.getAssetListRange(start: start, end: end);
    return assets.asMap().entries.map((entry) {
      final idx = start + entry.key;
      final asset = entry.value;
      final dt = asset.createDateTime;
      final mime = (asset.mimeType ?? '').toLowerCase();
      final title = asset.title ?? 'IMG_${asset.id}';
      final rel = (asset.relativePath ?? '').toLowerCase();
      final isGif =
          mime.contains('gif') ||
          mime.contains('apng') ||
          title.toLowerCase().endsWith('.gif') ||
          title.toLowerCase().endsWith('.apng') ||
          (asset.type == AssetType.image &&
              (rel.endsWith('/gifs/') || rel == 'gifs/'));
      final isVideo = asset.type == AssetType.video;
      final w = asset.orientatedWidth;
      final h = asset.orientatedHeight;

      return MediaItem(
        id: asset.id,
        title: title,
        dateLabel: formatFullDate(dt),
        monthYear: formatMonthYear(dt),
        palette: album.coverPalette,
        artVariant: idx % 9,
        isVideo: isVideo,
        isGif: isGif,
        durationLabel: isVideo ? formatDuration(asset.duration) : null,
        aspectRatio: (w > 0 && h > 0) ? w / h : 1.0,
        assetEntity: asset,
        sourceAlbumId: album.id,
      );
    }).toList();
  }

  /// Renames the underlying file and updates MediaStore DISPLAY_NAME +
  /// MediaScannerConnection (both old & new paths) so no stale ghost stays.
  Future<bool> renameAssetFile(MediaItem item, String newTitle) async {
    final entity = item.assetEntity;
    if (entity == null) return true;
    String? existingPath;
    try {
      final file = await entity.file;
      if (file != null && await file.exists()) {
        existingPath = file.path;
      }
    } catch (_) {}

    if (Platform.isAndroid) {
      try {
        final nativeOk = await _channel.invokeMethod<bool>('renameMediaFile', {
          'id': entity.id,
          'isVideo': entity.type == AssetType.video,
          'oldPath': ?existingPath,
          'newFileName': newTitle,
        });
        if (nativeOk == true) return true;
      } catch (_) {}
    }

    if (existingPath == null) return false;
    try {
      final file = File(existingPath);
      final targetPath = '${file.parent.path}/$newTitle';
      if (file.path == targetPath) return true;
      if (await File(targetPath).exists()) return false;
      await file.rename(targetPath);
      return true;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<List<DiscoveredDirectory>> discoverDirectories() async {
    final results = <DiscoveredDirectory>[];
    try {
      final raw = await _channel.invokeListMethod<dynamic>(
        'discoverDirectories',
      );
      if (raw != null) {
        for (final entry in raw) {
          if (entry is Map) {
            results.add(
              DiscoveredDirectory(
                name: (entry['name'] ?? '').toString(),
                path: (entry['path'] ?? '').toString(),
                mediaCount: (entry['mediaCount'] as num?)?.toInt() ?? 0,
              ),
            );
          }
        }
      }
    } catch (_) {}

    if (results.isEmpty) {
      try {
        final paths = await PhotoManager.getAssetPathList(
          hasAll: false,
          type: RequestType.common,
        );
        for (final p in paths) {
          final count = await p.assetCountAsync;
          final rel = await p.relativePathAsync;
          if (count > 0) {
            results.add(
              DiscoveredDirectory(
                name: p.name,
                path: rel ?? '/${p.name}',
                mediaCount: count,
              ),
            );
          }
        }
      } catch (_) {}
    }
    return results;
  }

  @override
  Future<void> deleteAssetsPermanently(List<MediaItem> items) async {
    final filePaths = <String>[];
    final directItems = <Map<String, Object?>>[];
    final ids = <String>[];
    for (final m in items) {
      final entity = m.assetEntity;
      if (entity == null) continue;
      ids.add(entity.id);
      String? filePath;
      try {
        final f = await entity.file;
        if (f != null) {
          filePath = f.path;
          filePaths.add(filePath);
        }
      } catch (_) {}
      directItems.add({
        'id': entity.id,
        'isVideo': entity.type == AssetType.video,
        if (filePath != null && filePath.isNotEmpty) 'path': filePath,
      });
    }

    if (ids.isEmpty) return;

    var nativeDeleted = 0;
    if (filePaths.isNotEmpty || directItems.isNotEmpty) {
      try {
        nativeDeleted =
            await _channel.invokeMethod<int>('deletePathsDirectly', {
              'paths': filePaths,
              'items': directItems,
            }) ??
            0;
        for (final id in ids) {
          DeviceThumbnailCache.invalidateAsset(id);
        }
        if (nativeDeleted >= ids.length) return;
      } catch (_) {}
    }

    final deletedIds = await PhotoManager.editor.deleteWithIds(ids);
    for (final id in deletedIds) {
      DeviceThumbnailCache.invalidateAsset(id);
    }
    if (nativeDeleted == 0 && deletedIds.isEmpty) {
      throw StateError('Could not delete media items');
    }
  }

  @override
  Future<bool> deleteDirectory(String directoryPath) async {
    if (directoryPath.isEmpty) return false;
    try {
      final deleted =
          await _channel.invokeMethod<int>('deletePathsDirectly', {
            'paths': [directoryPath],
          }) ??
          0;
      if (deleted > 0) return true;
      final dir = Directory(directoryPath);
      if (await dir.exists()) {
        await dir.delete(recursive: true);
        return true;
      }
    } catch (_) {}
    return false;
  }

  @override
  Future<void> moveAssetsToTrash(List<MediaItem> items) async {
    final assets = items
        .where((m) => m.assetEntity != null)
        .map((m) => m.assetEntity!)
        .toList();
    if (assets.isEmpty || !Platform.isAndroid) return;
    if (await canManageMedia()) {
      try {
        final updated =
            await _channel.invokeMethod<int>('setMediaTrashedDirectly', {
              'items': [
                for (final asset in assets)
                  {'id': asset.id, 'isVideo': asset.type == AssetType.video},
              ],
              'trashed': true,
            }) ??
            0;
        if (updated >= assets.length) return;
      } catch (_) {}
    }
    const chunkSize = 100;
    final movedIds = <String>[];
    for (var i = 0; i < assets.length; i += chunkSize) {
      final end = (i + chunkSize < assets.length)
          ? i + chunkSize
          : assets.length;
      final chunk = assets.sublist(i, end);
      try {
        final ids = await PhotoManager.editor.android.moveToTrash(chunk);
        movedIds.addAll(ids);
      } catch (e) {
        if (movedIds.isEmpty && end >= assets.length) {
          throw StateError('Could not move items to Trash: $e');
        }
      }
    }
    if (movedIds.isEmpty) {
      throw StateError('Could not move items to Trash');
    }
  }

  @override
  Future<void> restoreAssetsFromTrash(List<MediaItem> items) async {
    final assets = items
        .where((m) => m.assetEntity != null)
        .map((m) => m.assetEntity!)
        .toList();
    if (assets.isEmpty || !Platform.isAndroid) return;
    if (await canManageMedia()) {
      try {
        final updated =
            await _channel.invokeMethod<int>('setMediaTrashedDirectly', {
              'items': [
                for (final asset in assets)
                  {'id': asset.id, 'isVideo': asset.type == AssetType.video},
              ],
              'trashed': false,
            }) ??
            0;
        if (updated >= assets.length) return;
      } catch (_) {}
    }
    const chunkSize = 100;
    final restoredIds = <String>[];
    for (var i = 0; i < assets.length; i += chunkSize) {
      final end = (i + chunkSize < assets.length)
          ? i + chunkSize
          : assets.length;
      final chunk = assets.sublist(i, end);
      try {
        final ids = await PhotoManager.editor.android.restoreFromTrash(chunk);
        restoredIds.addAll(ids);
      } catch (e) {
        if (restoredIds.isEmpty && end >= assets.length) {
          throw StateError('Could not restore items from Trash: $e');
        }
      }
    }
    if (restoredIds.isEmpty) {
      throw StateError('Could not restore items from Trash');
    }
  }

  @override
  Future<void> moveAssetsToAlbum(
    List<MediaItem> items,
    AlbumItem targetAlbum,
  ) async {
    final targetPath = targetAlbum.pathEntity;
    final assets = items
        .where((m) => m.assetEntity != null)
        .map((m) => m.assetEntity!)
        .toList();
    if (assets.isEmpty || !Platform.isAndroid) return;

    String? rel;
    if (targetPath != null) {
      try {
        rel = await targetPath.relativePathAsync;
      } catch (_) {}
    }
    final directTargetDir = (rel != null && rel.isNotEmpty)
        ? rel
        : (targetAlbum.relativePath != null &&
              targetAlbum.relativePath!.isNotEmpty)
        ? targetAlbum.relativePath!
        : 'Pictures/${targetAlbum.title}';

    final directItems = <Map<String, Object?>>[];
    for (final asset in assets) {
      String? filePath;
      try {
        filePath = (await asset.file)?.path;
      } catch (_) {}
      directItems.add({
        'id': asset.id,
        'isVideo': asset.type == AssetType.video,
        if (filePath != null && filePath.isNotEmpty) 'path': filePath,
      });
    }

    // Skip MediaStore.createWriteRequest() whenever MANAGE_MEDIA (Android 12+)
    // or MANAGE_EXTERNAL_STORAGE is granted by handling the move natively.
    try {
      final moved =
          await _channel.invokeMethod<int>('movePathsDirectly', {
            'items': directItems,
            'targetDir': directTargetDir,
          }) ??
          0;
      if (moved >= assets.length) return;
    } catch (_) {}

    final alreadyPermitted = await canManageMedia();
    if (alreadyPermitted && targetPath != null) {
      for (final asset in assets) {
        try {
          await PhotoManager.editor.android.moveAssetToAnother(
            entity: asset,
            target: targetPath,
          );
        } catch (_) {}
      }
      return;
    }

    // Fallback for Scoped Storage: try moveAssetToAnother first (works without
    // prompting for app-owned assets) before falling back to batch write request.
    if (targetPath != null) {
      var movedAllDirect = true;
      for (final asset in assets) {
        try {
          final ok = await PhotoManager.editor.android.moveAssetToAnother(
            entity: asset,
            target: targetPath,
          );
          if (!ok) {
            movedAllDirect = false;
            break;
          }
        } catch (_) {
          movedAllDirect = false;
          break;
        }
      }
      if (movedAllDirect) return;

      if (rel != null && rel.isNotEmpty) {
        try {
          await PhotoManager.editor.android.moveAssetsToPath(
            entities: assets,
            targetPath: rel,
          );
        } catch (_) {}
      }
    } else if (targetAlbum.id.startsWith('folder:')) {
      try {
        await PhotoManager.editor.android.moveAssetsToPath(
          entities: assets,
          targetPath: 'Pictures/${targetAlbum.title}',
        );
      } catch (_) {}
    }
  }

  @override
  Future<void> copyAssetsToAlbum(
    List<MediaItem> items,
    AlbumItem targetAlbum,
  ) async {
    final targetPath = targetAlbum.pathEntity;
    final assets = items
        .where((m) => m.assetEntity != null)
        .map((m) => m.assetEntity!)
        .toList();
    if (assets.isEmpty) return;

    if (Platform.isAndroid) {
      String? rel;
      if (targetPath != null) {
        try {
          rel = await targetPath.relativePathAsync;
        } catch (_) {}
      }
      final directTargetDir = (rel != null && rel.isNotEmpty)
          ? rel
          : (targetAlbum.relativePath != null &&
                targetAlbum.relativePath!.isNotEmpty)
          ? targetAlbum.relativePath!
          : 'Pictures/${targetAlbum.title}';

      final directItems = <Map<String, Object?>>[];
      for (final item in items) {
        final asset = item.assetEntity;
        if (asset == null) continue;
        String? filePath;
        try {
          filePath = (await asset.file)?.path;
        } catch (_) {}
        directItems.add({
          'id': asset.id,
          'isVideo': asset.type == AssetType.video,
          'title': item.title,
          if (filePath != null && filePath.isNotEmpty) 'path': filePath,
        });
      }

      try {
        final copied =
            await _channel.invokeMethod<List<dynamic>>('copyPathsDirectly', {
              'items': directItems,
              'targetDir': directTargetDir,
            }) ??
            const <dynamic>[];
        for (final path in copied) {
          if (path is String && path.isNotEmpty) {
            PaintingBinding.instance.imageCache.evict(FileImage(File(path)));
          }
        }
        for (final asset in assets) {
          DeviceThumbnailCache.invalidateAsset(asset.id);
        }
        if (copied.length >= assets.length) return;
      } catch (_) {}
    }

    if (targetPath == null) {
      if (Platform.isAndroid && targetAlbum.id.startsWith('folder:')) {
        final rel = 'Pictures/${targetAlbum.title}';
        for (final asset in assets) {
          try {
            final file = await asset.file;
            if (file == null || !await file.exists()) continue;
            final title =
                asset.title ?? file.uri.pathSegments.lastOrNull ?? 'media';
            if (asset.type == AssetType.video) {
              await PhotoManager.editor.saveVideo(
                file,
                title: title,
                relativePath: rel,
              );
            } else {
              await PhotoManager.editor.saveImageWithPath(
                file.path,
                title: title,
                relativePath: rel,
              );
            }
            DeviceThumbnailCache.invalidateAsset(asset.id);
          } catch (_) {}
        }
      }
      return;
    }
    try {
      for (final asset in assets) {
        await PhotoManager.editor.copyAssetToPath(
          asset: asset,
          pathEntity: targetPath,
        );
        DeviceThumbnailCache.invalidateAsset(asset.id);
      }
    } catch (_) {}
  }

  @override
  Future<void> shareItems(List<MediaItem> items) async {
    final paths = <String>[];
    for (final item in items) {
      final f = await item.assetEntity?.file;
      if (f != null) {
        paths.add(f.path);
      } else {
        paths.add(item.title);
      }
    }
    try {
      await _channel.invokeMethod<void>('shareFiles', {'paths': paths});
    } catch (_) {}
  }
}

class DeviceThumbnailCache {
  static const int _maxEntries = 5000;
  static const int _maxBytes = 128 << 20;
  static bool _flutterCacheConfigured = false;

  static void ensureFlutterCacheCapacity() {
    if (_flutterCacheConfigured) return;
    _flutterCacheConfigured = true;
    final cache = PaintingBinding.instance.imageCache;
    if (cache.maximumSize < 3500) cache.maximumSize = 3500;
    if (cache.maximumSizeBytes < (180 << 20)) {
      cache.maximumSizeBytes = 180 << 20;
    }
  }

  static final LinkedHashMap<String, Uint8List> _cache =
      LinkedHashMap<String, Uint8List>();
  static final Map<String, Future<Uint8List?>> _inFlight =
      <String, Future<Uint8List?>>{};
  static final ThumbnailDecodeQueue _decodeQueue = ThumbnailDecodeQueue();
  static int _cacheBytes = 0;

  static Uint8List? get(String key) {
    final value = _cache.remove(key);
    if (value != null) {
      _cache[key] = value;
    }
    return value;
  }

  static void put(String key, Uint8List bytes) {
    if (_cache.containsKey(key)) {
      _cacheBytes -= _cache.remove(key)!.length;
    }
    _cache[key] = bytes;
    _cacheBytes += bytes.length;
    while (_cache.length > _maxEntries || _cacheBytes > _maxBytes) {
      final oldest = _cache.keys.first;
      _cacheBytes -= _cache.remove(oldest)!.length;
    }
  }

  static Future<Uint8List?> warm(
    AssetEntity asset, {
    int width = 96,
    int? height,
    int quality = 88,
  }) async {
    final requestedHeight = height ?? width;
    final key = '${asset.id}_${width}x$requestedHeight';
    final cached = get(key);
    if (cached != null) return cached;
    final existing = _inFlight[key];
    if (existing != null) return existing;
    final future = _decodeQueue.enqueue(key, () async {
      final data = await asset.thumbnailDataWithSize(
        ThumbnailSize(width, requestedHeight),
        quality: quality,
        format: ThumbnailFormat.jpeg,
      );
      if (data != null) put(key, data);
      return data;
    });
    _inFlight[key] = future;
    unawaited(
      future.whenComplete(() {
        if (identical(_inFlight[key], future)) _inFlight.remove(key);
      }),
    );
    return future;
  }

  static Future<void> warmDiskBridge() => _NativeThumbDiskBridge.initDir();

  static void clear() {
    _cache.clear();
    _cacheBytes = 0;
    _decodeQueue.clear();
    _inFlight.clear();
  }

  static void invalidateAsset(String assetId) {
    if (assetId.isEmpty) return;
    final prefix = '${assetId}_';
    final cacheKeys = _cache.keys.where((k) => k.startsWith(prefix)).toList();
    for (final k in cacheKeys) {
      _cacheBytes -= _cache.remove(k)!.length;
    }
    final inFlightKeys = _inFlight.keys
        .where((k) => k.startsWith(prefix))
        .toList();
    for (final k in inFlightKeys) {
      _decodeQueue.cancel(k);
      _inFlight.remove(k);
    }
    _NativeThumbDiskBridge.knownPaths.removeWhere(
      (k, _) => k.startsWith(prefix),
    );
    _NativeThumbDiskBridge.anyThumbByAssetId.remove(assetId);
    _NativeThumbDiskBridge._anyThumbDimByAssetId.remove(assetId);
    _NativeThumbDiskBridge.assetFilePaths.remove(assetId);
  }

  static void cancel(String key) {
    _decodeQueue.cancel(key);
    _inFlight.remove(key);
  }
}

class _NativeThumbDiskBridge {
  static const MethodChannel _channel = MethodChannel(
    'solarium/device_storage',
  );
  static String? cacheDir;
  static final Map<String, String> knownPaths = <String, String>{};
  static final Map<String, String> anyThumbByAssetId = <String, String>{};
  static final Map<String, int> _anyThumbDimByAssetId = <String, int>{};
  static final Map<String, String> assetFilePaths = <String, String>{};
  static final Map<String, Future<String?>> inFlight =
      <String, Future<String?>>{};
  static final Map<String, Future<String?>> pathInFlight =
      <String, Future<String?>>{};
  static bool _dirRequested = false;

  static int _parseKeyDim(String key, int sep) {
    final xIdx = key.indexOf('x', sep + 1);
    if (xIdx <= sep + 1) return 0;
    return int.tryParse(key.substring(sep + 1, xIdx)) ?? 0;
  }

  static Future<void> initDir() async {
    if (cacheDir != null || _dirRequested) return;
    _dirRequested = true;
    try {
      final dirPath = await _channel.invokeMethod<String>('getThumbCacheDir');
      cacheDir = dirPath;
      if (dirPath != null) {
        final dir = Directory(dirPath);
        if (await dir.exists()) {
          await for (final entity in dir.list(followLinks: false)) {
            if (entity is File && entity.path.endsWith('.jpg')) {
              final name = entity.uri.pathSegments.last;
              final key = name.substring(0, name.length - 4);
              knownPaths[key] = entity.path;
              final sep = key.indexOf('_');
              if (sep > 0) {
                final assetId = key.substring(0, sep);
                final dim = _parseKeyDim(key, sep);
                final prevDim = _anyThumbDimByAssetId[assetId] ?? -1;
                if (dim >= prevDim) {
                  _anyThumbDimByAssetId[assetId] = dim;
                  anyThumbByAssetId[assetId] = entity.path;
                }
              }
            }
          }
        }
      }
    } catch (_) {
      _dirRequested = false;
    }
  }

  static void _recordPath(String key, String path) {
    knownPaths[key] = path;
    final sep = key.indexOf('_');
    if (sep > 0) {
      final assetId = key.substring(0, sep);
      final dim = _parseKeyDim(key, sep);
      final prevDim = _anyThumbDimByAssetId[assetId] ?? -1;
      if (dim >= prevDim) {
        _anyThumbDimByAssetId[assetId] = dim;
        anyThumbByAssetId[assetId] = path;
      }
    }
  }

  static String? lookupSync(String key) => knownPaths[key];

  static String? lookupAnyForAsset(String assetId) =>
      anyThumbByAssetId[assetId];

  static String? lookupFilePathSync(String assetId) => assetFilePaths[assetId];

  static Future<String?> resolveFilePath(AssetEntity asset) {
    final cached = assetFilePaths[asset.id];
    if (cached != null) return SynchronousFuture<String?>(cached);
    final existing = pathInFlight[asset.id];
    if (existing != null) return existing;
    final future = () async {
      try {
        final nativePath = await _channel.invokeMethod<String>(
          'resolveAssetPath',
          {'id': asset.id, 'isVideo': asset.type == AssetType.video},
        );
        if (nativePath != null && nativePath.isNotEmpty) {
          assetFilePaths[asset.id] = nativePath;
          return nativePath;
        }
        final file = await asset.file;
        if (file != null && file.path.isNotEmpty) {
          assetFilePaths[asset.id] = file.path;
          return file.path;
        }
        return null;
      } catch (_) {
        return null;
      } finally {
        pathInFlight.remove(asset.id);
      }
    }();
    pathInFlight[asset.id] = future;
    return future;
  }

  static Future<void> resolveFilePathsBatch(List<AssetEntity> assets) async {
    final payload = <Map<String, dynamic>>[];
    for (final asset in assets) {
      if (assetFilePaths.containsKey(asset.id)) continue;
      payload.add({'id': asset.id, 'isVideo': asset.type == AssetType.video});
    }
    if (payload.isEmpty) return;
    try {
      final result = await _channel.invokeMapMethod<String, String>(
        'resolveAssetPathsBatch',
        {'items': payload},
      );
      if (result != null) {
        assetFilePaths.addAll(result);
      }
    } catch (_) {}
  }

  static void warmBatch(List<AssetEntity> assets, int dim) {
    final clamped = dim.clamp(96, 360);
    final payload = <Map<String, dynamic>>[];
    for (final asset in assets) {
      final key = '${asset.id}_${clamped}x$clamped';
      if (knownPaths.containsKey(key)) continue;
      payload.add({
        'id': asset.id,
        'isVideo': asset.type == AssetType.video,
        'width': clamped,
        'key': key,
      });
    }
    if (payload.isEmpty) return;
    _channel
        .invokeMethod<void>('warmFastThumbnails', {'items': payload})
        .catchError((_) {});
  }

  static Future<String?> loadOrCreate(AssetEntity asset, int dim, String key) {
    final syncPath = lookupSync(key);
    if (syncPath != null) return SynchronousFuture<String?>(syncPath);
    final existing = inFlight[key];
    if (existing != null) return existing;

    final future = () async {
      try {
        final path = await _channel.invokeMethod<String>('getFastThumbnail', {
          'id': asset.id,
          'isVideo': asset.type == AssetType.video,
          'width': dim,
          'height': dim,
          'key': key,
        });
        if (path != null && path.isNotEmpty) {
          _recordPath(key, path);
        }
        return path;
      } catch (_) {
        return null;
      } finally {
        inFlight.remove(key);
      }
    }();
    inFlight[key] = future;
    return future;
  }

  static void cancel(String key) {
    if (!inFlight.containsKey(key)) return;
    inFlight.remove(key);
    _channel
        .invokeMethod<void>('cancelFastThumbnail', {'key': key})
        .catchError((_) {});
  }
}

class DeviceAssetThumbnail extends StatefulWidget {
  const DeviceAssetThumbnail({
    super.key,
    required this.asset,
    this.size = 240,
    this.fit = BoxFit.cover,
    this.placeholder,
    this.animated = false,
    this.pinInCache = false,
  });

  final AssetEntity asset;
  final int size;
  final BoxFit fit;
  final Widget? placeholder;
  final bool animated;
  final bool pinInCache;

  @override
  State<DeviceAssetThumbnail> createState() => _DeviceAssetThumbnailState();
}

class _DeviceAssetThumbnailState extends State<DeviceAssetThumbnail> {
  static final Map<String, ImageProvider> _thumbProviders =
      <String, ImageProvider>{};
  static final Map<String, ImageProvider> _pinnedThumbProviders =
      <String, ImageProvider>{};

  static ImageProvider _thumbProviderFor(
    String path,
    int dim, {
    bool pin = false,
  }) {
    final key = '$path@$dim';
    final pinned = _pinnedThumbProviders[key];
    if (pinned != null) return pinned;
    final existing = _thumbProviders[key];
    if (existing != null) {
      if (pin) {
        _pinnedThumbProviders[key] = existing;
      }
      return existing;
    }
    final provider = ResizeImage(FileImage(File(path)), width: dim);
    if (pin) {
      if (_pinnedThumbProviders.length > 200) {
        _pinnedThumbProviders.remove(_pinnedThumbProviders.keys.first);
      }
      return _pinnedThumbProviders[key] = provider;
    }
    if (_thumbProviders.length > 400) {
      _thumbProviders.remove(_thumbProviders.keys.first);
    }
    return _thumbProviders[key] = provider;
  }

  static final Set<String> _failedAnimatedPaths = <String>{};
  static final Map<String, ImageProvider> _gifGridProviders =
      <String, ImageProvider>{};
  static final Set<String> _activeAnimatedGridKeys = <String>{};
  static const int _maxConcurrentGridGifs = 12;
  static const int _maxGridGifBytes = 16 * 1024 * 1024;

  static ImageProvider _gifProviderFor(String path) {
    final existing = _gifGridProviders[path];
    if (existing != null) return existing;
    if (_gifGridProviders.length >= 36) {
      final oldestKey = _gifGridProviders.keys.first;
      final oldest = _gifGridProviders.remove(oldestKey);
      unawaited(oldest?.evict() ?? Future<void>.value());
    }
    return _gifGridProviders[path] = FileImage(File(path));
  }

  String? _filePath;
  String? _previewPath;
  String? _staleFilePath;
  int _staleDim = 240;
  String? _animatedGifPath;
  bool _animatedFailed = false;
  bool _holdsAnimatedSlot = false;
  bool _fallbackToProvider = false;
  Timer? _debounceTimer;

  int get _dim => widget.size.clamp(96, 540);
  String get _cacheKey => '${widget.asset.id}_${_dim}x$_dim';

  void _releaseAnimatedSlot() {
    if (_holdsAnimatedSlot) {
      _activeAnimatedGridKeys.remove(widget.asset.id);
      _holdsAnimatedSlot = false;
    }
  }

  bool _tryAcquireAnimatedSlot(String gifPath) {
    if (_holdsAnimatedSlot) return true;
    // Allow large cover previews regardless; cap dense grid cells to prevent
    // starving Skia/Impeller raster threads across 10k-item albums.
    final isDenseCell = _dim <= 280;
    if (isDenseCell && _activeAnimatedGridKeys.length >= _maxConcurrentGridGifs) {
      return false;
    }
    if (isDenseCell) {
      try {
        final f = File(gifPath);
        if (f.existsSync() && f.lengthSync() > _maxGridGifBytes) {
          _failedAnimatedPaths.add(gifPath);
          debugPrint(
            '[SolariumGIF] grid fallback (size cap) id=${widget.asset.id} '
            'dim=${widget.asset.orientatedWidth}x${widget.asset.orientatedHeight} '
            'bytes=${f.lengthSync()} decoder=static-thumb',
          );
          return false;
        }
      } catch (_) {}
    }
    _activeAnimatedGridKeys.add(widget.asset.id);
    _holdsAnimatedSlot = true;
    return true;
  }

  @override
  void initState() {
    super.initState();
    DeviceThumbnailCache.ensureFlutterCacheCapacity();
    unawaited(_NativeThumbDiskBridge.initDir());
    _resolveFast();
  }

  @override
  void didUpdateWidget(covariant DeviceAssetThumbnail oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldDim = oldWidget.size.clamp(96, 540);
    if (oldWidget.asset.id != widget.asset.id ||
        oldDim != _dim ||
        oldWidget.animated != widget.animated) {
      _debounceTimer?.cancel();
      _releaseAnimatedSlot();
      final oldKey = '${oldWidget.asset.id}_${oldDim}x$oldDim';
      _NativeThumbDiskBridge.cancel(oldKey);
      DeviceThumbnailCache.cancel(oldKey);
      _staleFilePath = _filePath ?? _previewPath ?? _staleFilePath;
      if (_filePath != null || _previewPath != null) {
        _staleDim = oldDim;
      }
      _filePath = null;
      _previewPath = null;
      _animatedGifPath = null;
      _animatedFailed = false;
      _fallbackToProvider = false;
      _resolveFast();
    }
  }

  void _resolveFast() {
    final key = _cacheKey;
    final instant = _NativeThumbDiskBridge.lookupSync(key);
    if (instant != null) {
      _filePath = instant;
    } else {
      _previewPath = _NativeThumbDiskBridge.lookupAnyForAsset(widget.asset.id);
    }
    if (widget.animated) {
      final cachedGif = _NativeThumbDiskBridge.lookupFilePathSync(
        widget.asset.id,
      );
      if (cachedGif != null && !_failedAnimatedPaths.contains(cachedGif)) {
        _animatedGifPath = cachedGif;
      } else if (cachedGif == null) {
        _NativeThumbDiskBridge.resolveFilePath(widget.asset).then((gifPath) {
          if (!mounted || _cacheKey != key) return;
          if (gifPath != null &&
              gifPath.isNotEmpty &&
              !_failedAnimatedPaths.contains(gifPath)) {
            setState(() => _animatedGifPath = gifPath);
          }
        });
      }
    }
    if (_filePath != null) return;
    final defer = Scrollable.recommendDeferredLoadingForContext(context);
    if (!defer) {
      _startLoad(key);
    } else {
      _debounceTimer = Timer(const Duration(milliseconds: 16), () {
        if (!mounted || _cacheKey != key) return;
        _startLoad(key);
      });
    }
  }

  void _startLoad(String key) {
    _NativeThumbDiskBridge.loadOrCreate(widget.asset, _dim, key).then((path) {
      if (!mounted || _cacheKey != key) return;
      if (path != null && path.isNotEmpty) {
        setState(() => _filePath = path);
      } else {
        setState(() => _fallbackToProvider = true);
      }
    });
  }

  @override
  void dispose() {
    _debounceTimer?.cancel();
    _releaseAnimatedSlot();
    final key = _cacheKey;
    _NativeThumbDiskBridge.cancel(key);
    DeviceThumbnailCache.cancel(key);
    super.dispose();
  }

  Widget _buildImageWithPlaceholder(ImageProvider provider, Widget fallback) {
    return Image(
      image: provider,
      fit: widget.fit,
      width: double.infinity,
      height: double.infinity,
      gaplessPlayback: true,
      filterQuality: FilterQuality.medium,
      frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
        if (wasSynchronouslyLoaded || frame != null) return child;
        return fallback;
      },
      errorBuilder: (_, _, _) => fallback,
    );
  }

  @override
  Widget build(BuildContext context) {
    final fallback =
        (_staleFilePath != null && File(_staleFilePath!).existsSync())
        ? Image(
            image: _thumbProviderFor(
              _staleFilePath!,
              _staleDim,
              pin: widget.pinInCache,
            ),
            fit: widget.fit,
            width: double.infinity,
            height: double.infinity,
            gaplessPlayback: true,
            filterQuality: FilterQuality.medium,
          )
        : (widget.placeholder ?? const ColoredBox(color: Color(0xFF141416)));
    final path = _filePath ?? _previewPath;
    final staticFallback = path != null
        ? _buildImageWithPlaceholder(
            _thumbProviderFor(path, _dim, pin: widget.pinInCache),
            fallback,
          )
        : (_fallbackToProvider
              ? _buildImageWithPlaceholder(
                  _AssetThumbnailProvider(widget.asset, _dim),
                  fallback,
                )
              : fallback);

    if (widget.animated &&
        !_animatedFailed &&
        _animatedGifPath != null &&
        !_failedAnimatedPaths.contains(_animatedGifPath!) &&
        TickerMode.of(context) &&
        _tryAcquireAnimatedSlot(_animatedGifPath!)) {
      final animPath = _animatedGifPath!;
      return Image(
        key: ValueKey('gif_${widget.asset.id}'),
        image: _gifProviderFor(animPath),
        fit: widget.fit,
        width: double.infinity,
        height: double.infinity,
        gaplessPlayback: false,
        filterQuality: FilterQuality.low,
        frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
          if (wasSynchronouslyLoaded || frame != null) return child;
          return staticFallback;
        },
        errorBuilder: (_, error, _) {
          _releaseAnimatedSlot();
          if (_failedAnimatedPaths.add(animPath)) {
            int? byteLen;
            try {
              final f = File(animPath);
              if (f.existsSync()) byteLen = f.lengthSync();
            } catch (_) {}
            debugPrint(
              '[SolariumGIF] grid fallback (decode error) id=${widget.asset.id} '
              'dim=${widget.asset.orientatedWidth}x${widget.asset.orientatedHeight} '
              'mime=${widget.asset.mimeType} bytes=$byteLen '
              'decoder=static-thumb err=$error',
            );
          }
          if (!_animatedFailed) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!mounted) return;
              setState(() => _animatedFailed = true);
            });
          }
          return staticFallback;
        },
      );
    }
    if (path != null) {
      return _buildImageWithPlaceholder(
        _thumbProviderFor(path, _dim, pin: widget.pinInCache),
        fallback,
      );
    }
    if (_fallbackToProvider) {
      return _buildImageWithPlaceholder(
        _AssetThumbnailProvider(widget.asset, _dim),
        fallback,
      );
    }
    return fallback;
  }
}

class _AssetThumbnailProvider extends ImageProvider<_AssetThumbnailProvider> {
  const _AssetThumbnailProvider(this.asset, this.size);

  final AssetEntity asset;
  final int size;

  @override
  Future<_AssetThumbnailProvider> obtainKey(ImageConfiguration configuration) {
    return SynchronousFuture<_AssetThumbnailProvider>(this);
  }

  @override
  ImageStreamCompleter loadImage(
    _AssetThumbnailProvider key,
    ImageDecoderCallback decode,
  ) {
    return MultiFrameImageStreamCompleter(
      codec: _loadAsync(key, decode),
      scale: 1.0,
    );
  }

  Future<ui.Codec> _loadAsync(
    _AssetThumbnailProvider key,
    ImageDecoderCallback decode,
  ) async {
    final bytes = await DeviceThumbnailCache.warm(key.asset, width: key.size);
    if (bytes == null || bytes.isEmpty) {
      throw StateError('Empty thumbnail bytes for ${key.asset.id}');
    }
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    return decode(buffer);
  }

  @override
  bool operator ==(Object other) =>
      other is _AssetThumbnailProvider &&
      other.asset.id == asset.id &&
      other.size == size;

  @override
  int get hashCode => Object.hash(asset.id, size);
}

class DeviceFullImage extends StatefulWidget {
  const DeviceFullImage({
    super.key,
    required this.asset,
    this.fit = BoxFit.contain,
    this.cacheWidth = 1440,
  });

  final AssetEntity asset;
  final BoxFit fit;
  final int cacheWidth;

  static final ValueNotifier<bool> scrubbingNotifier = ValueNotifier<bool>(
    false,
  );
  static bool get isScrubbing => scrubbingNotifier.value;
  static set isScrubbing(bool value) {
    if (scrubbingNotifier.value != value) {
      scrubbingNotifier.value = value;
    }
  }

  static void warmPaths(List<AssetEntity> assets) {
    unawaited(_NativeThumbDiskBridge.resolveFilePathsBatch(assets));
  }

  static bool isAnimatedAsset(AssetEntity asset, [String? path]) {
    final mime = (asset.mimeType ?? '').toLowerCase();
    if (mime.contains('gif') || mime.contains('apng')) return true;
    final title = (asset.title ?? '').toLowerCase();
    if (title.endsWith('.gif') || title.endsWith('.apng')) return true;
    if (path != null) {
      final lower = path.toLowerCase();
      if (lower.endsWith('.gif') || lower.endsWith('.apng')) return true;
    }
    return false;
  }

  static final Map<String, ImageProvider> _prov = <String, ImageProvider>{};
  static final Map<String, ImageProvider> _gifProv = <String, ImageProvider>{};

  static ImageProvider _providerFor(
    String path,
    int w, {
    bool isAnimated = false,
  }) {
    final gif = isAnimated ||
        path.toLowerCase().endsWith('.gif') ||
        path.toLowerCase().endsWith('.apng');
    if (gif) {
      final k = 'g:$path';
      final existing = _gifProv[k];
      if (existing != null) return existing;
      if (_gifProv.length >= 8) {
        final oldestKey = _gifProv.keys.first;
        final oldest = _gifProv.remove(oldestKey);
        unawaited(oldest?.evict() ?? Future<void>.value());
      }
      debugPrint('[SolariumGIF] viewer decoder=FileImage path=$path');
      return _gifProv[k] = FileImage(File(path));
    }
    final k = '$path@$w';
    final existing = _prov[k];
    if (existing != null) return existing;
    if (_prov.length > 64) _prov.remove(_prov.keys.first);
    return _prov[k] = ResizeImage(FileImage(File(path)), width: w);
  }

  static Future<void> prepareForOpen(
    BuildContext ctx,
    AssetEntity a, {
    int cacheWidth = 1440,
  }) async {
    try {
      // Never double-precache animated GIFs/APNGs; let DeviceFullImage own
      // the single decoder instance cleanly to avoid frame tearing/stuttering.
      if (isAnimatedAsset(a)) {
        unawaited(_NativeThumbDiskBridge.resolveFilePath(a));
        return;
      }
      final p = await _NativeThumbDiskBridge.resolveFilePath(
        a,
      ).timeout(const Duration(milliseconds: 90), onTimeout: () => null);
      if (p != null && ctx.mounted) {
        if (isAnimatedAsset(a, p)) return;
        await precacheImage(
          _providerFor(p, cacheWidth),
          ctx,
        ).timeout(const Duration(milliseconds: 120), onTimeout: () {});
      }
    } catch (_) {}
  }

  static void warmPath(AssetEntity asset) {
    unawaited(_NativeThumbDiskBridge.resolveFilePath(asset));
  }

  static void warmGridBatch(List<AssetEntity> assets, int dim) {
    _NativeThumbDiskBridge.warmBatch(assets, dim);
  }

  static Future<void> preload(
    BuildContext context,
    AssetEntity asset, {
    int cacheWidth = 1440,
    int height = 1920,
  }) async {
    final directPath = await _NativeThumbDiskBridge.resolveFilePath(asset);
    if (!context.mounted) return;
    if (directPath != null) {
      await precacheImage(_providerFor(directPath, cacheWidth), context);
      return;
    }
    final bytes = await DeviceThumbnailCache.warm(
      asset,
      width: cacheWidth,
      height: height,
      quality: 85,
    );
    if (bytes != null && context.mounted) {
      await precacheImage(MemoryImage(bytes), context);
    }
  }

  @override
  State<DeviceFullImage> createState() => _DeviceFullImageState();
}

class _DeviceFullImageState extends State<DeviceFullImage> {
  String? _directFilePath;
  Uint8List? _bytes;
  String? _instantDiskThumbPath;
  int _loadGeneration = 0;
  bool _fullFrameReady = false;

  @override
  void initState() {
    super.initState();
    DeviceFullImage.scrubbingNotifier.addListener(_onScrubStateChanged);
    _syncInstantState();
    _load();
  }

  void _syncInstantState() {
    _directFilePath = _NativeThumbDiskBridge.lookupFilePathSync(
      widget.asset.id,
    );
    _instantDiskThumbPath = _NativeThumbDiskBridge.lookupAnyForAsset(
      widget.asset.id,
    );
    _bytes = null;
    _fullFrameReady = false;
  }

  void _onScrubStateChanged() {
    if (!DeviceFullImage.isScrubbing &&
        _directFilePath == null &&
        _bytes == null &&
        mounted) {
      _load();
    }
  }

  @override
  void didUpdateWidget(covariant DeviceFullImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.asset.id != widget.asset.id) {
      _syncInstantState();
      _load();
    }
  }

  @override
  void dispose() {
    DeviceFullImage.scrubbingNotifier.removeListener(_onScrubStateChanged);
    super.dispose();
  }

  Future<void> _load() async {
    final generation = ++_loadGeneration;
    // Start full-resolution path discovery immediately on frame 0 in parallel
    // with any fallback preview lookup so crisp decode never waits behind
    // generating a low-res thumbnail.
    final pathFuture = _directFilePath == null
        ? _NativeThumbDiskBridge.resolveFilePath(widget.asset)
        : SynchronousFuture<String?>(_directFilePath);

    if (_instantDiskThumbPath == null && _directFilePath == null) {
      unawaited(
        _NativeThumbDiskBridge.loadOrCreate(
          widget.asset,
          320,
          '${widget.asset.id}_320x320',
        ).then((quickThumb) {
          if (mounted &&
              generation == _loadGeneration &&
              _directFilePath == null &&
              quickThumb != null) {
            setState(() => _instantDiskThumbPath = quickThumb);
          }
        }),
      );
    }

    if (_directFilePath != null || DeviceFullImage.isScrubbing) {
      if (DeviceFullImage.isScrubbing) {
        // Warm path lookup while scrubbing without starting full-res decode.
        unawaited(pathFuture);
      }
      return;
    }

    final resolvedPath = await pathFuture;
    if (mounted && generation == _loadGeneration && resolvedPath != null) {
      setState(() => _directFilePath = resolvedPath);
      return;
    }

    if (!mounted ||
        generation != _loadGeneration ||
        DeviceFullImage.isScrubbing) {
      return;
    }
    final size = MediaQuery.sizeOf(context);
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final height = (size.height * dpr).round().clamp(720, 2560);
    final display = await DeviceThumbnailCache.warm(
      widget.asset,
      width: widget.cacheWidth,
      height: height,
      quality: 85,
    );
    if (mounted && generation == _loadGeneration && display != null) {
      setState(() => _bytes = display);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isAnimated = DeviceFullImage.isAnimatedAsset(
      widget.asset,
      _directFilePath,
    );
    final thumbLayer = _instantDiskThumbPath != null
        ? Image.file(
            File(_instantDiskThumbPath!),
            key: ValueKey('thumb_${widget.asset.id}'),
            fit: widget.fit,
            width: double.infinity,
            height: double.infinity,
            gaplessPlayback: true,
            filterQuality: FilterQuality.low,
          )
        : const ColoredBox(color: Colors.black);

    return Stack(
      fit: StackFit.expand,
      children: [
        if (!(_fullFrameReady && isAnimated)) thumbLayer,
        if (_directFilePath != null)
          Image(
            key: ValueKey('full_${widget.asset.id}'),
            image: DeviceFullImage._providerFor(
              _directFilePath!,
              widget.cacheWidth,
              isAnimated: isAnimated,
            ),
            fit: widget.fit,
            width: double.infinity,
            height: double.infinity,
            gaplessPlayback: !isAnimated,
            filterQuality: isAnimated
                ? FilterQuality.low
                : FilterQuality.medium,
            frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
              if (wasSynchronouslyLoaded || frame != null) {
                if (!_fullFrameReady && isAnimated) {
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (mounted && !_fullFrameReady) {
                      setState(() => _fullFrameReady = true);
                    }
                  });
                }
                return child;
              }
              return const SizedBox.shrink();
            },
            errorBuilder: (context, error, stackTrace) {
              if (isAnimated) {
                debugPrint(
                  '[SolariumGIF] viewer fallback=static-thumb id=${widget.asset.id} '
                  'dim=${widget.asset.orientatedWidth}x${widget.asset.orientatedHeight} '
                  'err=$error',
                );
              }
              return thumbLayer;
            },
          )
        else if (_bytes != null)
          Image(
            key: ValueKey('bytes_${widget.asset.id}'),
            image: MemoryImage(_bytes!),
            fit: widget.fit,
            width: double.infinity,
            height: double.infinity,
            gaplessPlayback: true,
          ),
      ],
    );
  }
}
