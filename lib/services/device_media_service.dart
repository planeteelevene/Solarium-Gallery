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
    bool notifications = false;
    try {
      final map = await _channel.invokeMapMethod<String, bool>(
        'checkPermissions',
      );
      if (map != null) {
        fullStorage = map['fullStorageAccess'] ?? false;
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
    await PhotoManager.clearFileCache();
  }

  @override
  Future<List<AlbumItem>> fetchAlbums() async {
    final filter = FilterOptionGroup(
      orders: [const OrderOption(type: OrderOptionType.createDate, asc: false)],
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
    final imagePathIds = imagePaths.map((p) => p.id).toSet();
    final videoPathIds = videoPaths.map((p) => p.id).toSet();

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

      final firstPage = await path.getAssetListPaged(
        page: 0,
        size: videoPathIds.contains(path.id) ? 24 : 1,
      );
      final coverAsset = firstPage.isEmpty
          ? null
          : (videoPathIds.contains(path.id)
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
          imagePathIds.contains(path.id) ||
          (coverAsset?.type == AssetType.image);
      final hasVideos =
          videoPathIds.contains(path.id) ||
          (coverAsset?.type == AssetType.video);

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
        pathEntity: path,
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
      final isGif =
          mime.contains('gif') || title.toLowerCase().endsWith('.gif');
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

  /// Attempts to rename the underlying file on device when full storage access
  /// allows it; returns true if the disk rename succeeded or no disk file exists.
  Future<bool> renameAssetFile(MediaItem item, String newTitle) async {
    final entity = item.assetEntity;
    if (entity == null) return true;
    try {
      final file = await entity.file;
      if (file == null || !await file.exists()) return true;
      final parent = file.parent.path;
      final targetPath = '$parent/$newTitle';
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
    final ids = <String>[];
    for (final m in items) {
      final entity = m.assetEntity;
      if (entity == null) continue;
      ids.add(entity.id);
      try {
        final f = await entity.file;
        if (f != null) {
          filePaths.add(f.path);
        }
      } catch (_) {}
    }

    if (filePaths.isNotEmpty) {
      try {
        final deleted =
            await _channel.invokeMethod<int>('deletePathsDirectly', {
              'paths': filePaths,
            }) ??
            0;
        if (deleted >= filePaths.length) return;
      } catch (_) {}
    }

    if (ids.isEmpty) return;
    try {
      await PhotoManager.editor.deleteWithIds(ids);
    } catch (_) {}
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
    if (assets.isEmpty) return;
    try {
      if (Platform.isAndroid) {
        await PhotoManager.editor.android.moveToTrash(assets);
      }
    } catch (_) {}
  }

  @override
  Future<void> restoreAssetsFromTrash(List<MediaItem> items) async {
    final assets = items
        .where((m) => m.assetEntity != null)
        .map((m) => m.assetEntity!)
        .toList();
    if (assets.isEmpty) return;
    try {
      if (Platform.isAndroid) {
        await PhotoManager.editor.android.restoreFromTrash(assets);
      }
    } catch (_) {}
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
    if (targetPath == null || assets.isEmpty) return;
    try {
      if (Platform.isAndroid) {
        final rel = await targetPath.relativePathAsync;
        if (rel != null && rel.isNotEmpty) {
          await PhotoManager.editor.android.moveAssetsToPath(
            entities: assets,
            targetPath: rel,
          );
          return;
        }
        for (final asset in assets) {
          await PhotoManager.editor.android.moveAssetToAnother(
            entity: asset,
            target: targetPath,
          );
        }
      }
    } catch (_) {}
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
    if (targetPath == null || assets.isEmpty) return;
    try {
      for (final asset in assets) {
        await PhotoManager.editor.copyAssetToPath(
          asset: asset,
          pathEntity: targetPath,
        );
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
  static const int _maxEntries = 800;
  static const int _maxBytes = 40 << 20;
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

  static Future<Uint8List?> warm(AssetEntity asset, {int size = 96}) async {
    final key = '${asset.id}_$size';
    final cached = get(key);
    if (cached != null) return cached;
    final existing = _inFlight[key];
    if (existing != null) return existing;
    final future = _decodeQueue.enqueue(key, () async {
      final data = await asset.thumbnailDataWithSize(
        ThumbnailSize.square(size),
        quality: 82,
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

  static void clear() {
    _cache.clear();
    _cacheBytes = 0;
    _decodeQueue.clear();
    _inFlight.clear();
  }

  static void cancel(String key) {
    _decodeQueue.cancel(key);
    _inFlight.remove(key);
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
  });

  final AssetEntity asset;
  final int size;
  final BoxFit fit;
  final Widget? placeholder;
  final bool animated;

  @override
  State<DeviceAssetThumbnail> createState() => _DeviceAssetThumbnailState();
}

class _DeviceAssetThumbnailState extends State<DeviceAssetThumbnail> {
  Uint8List? _bytes;
  late String _cacheKey;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant DeviceAssetThumbnail oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.asset.id != widget.asset.id ||
        oldWidget.size != widget.size ||
        oldWidget.animated != widget.animated) {
      _load();
    }
  }

  Future<void> _load() async {
    _cacheKey = '${widget.asset.id}_${widget.size}';
    final cached = DeviceThumbnailCache.get(_cacheKey);
    if (cached != null) {
      if (mounted) {
        setState(() => _bytes = cached);
      }
      return;
    }

    final data = await DeviceThumbnailCache.warm(
      widget.asset,
      size: widget.size,
    );
    if (data != null) {
      DeviceThumbnailCache.put(_cacheKey, data);
      if (mounted && _cacheKey == '${widget.asset.id}_${widget.size}') {
        setState(() => _bytes = data);
      }
    }
  }

  @override
  void dispose() {
    DeviceThumbnailCache.cancel(_cacheKey);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_bytes != null) {
      return Image(
        image: ResizeImage(MemoryImage(_bytes!), width: 260, height: 260),
        fit: widget.fit,
        width: double.infinity,
        height: double.infinity,
        gaplessPlayback: true,
      );
    }
    return widget.placeholder ?? const ColoredBox(color: Colors.black);
  }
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

  @override
  State<DeviceFullImage> createState() => _DeviceFullImageState();
}

class _DeviceFullImageState extends State<DeviceFullImage> {
  File? _file;
  Uint8List? _fallbackBytes;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant DeviceFullImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.asset.id != widget.asset.id) {
      _file = null;
      _fallbackBytes = null;
      _load();
    }
  }

  Future<void> _load() async {
    final cachedThumb =
        DeviceThumbnailCache.get('${widget.asset.id}_240') ??
        DeviceThumbnailCache.get('${widget.asset.id}_140');
    if (cachedThumb != null && mounted) {
      setState(() => _fallbackBytes = cachedThumb);
    }

    if (widget.asset.type == AssetType.video) {
      final hiRes = await widget.asset.thumbnailDataWithSize(
        ThumbnailSize.square(widget.cacheWidth),
        quality: 90,
      );
      if (mounted && hiRes != null) {
        setState(() => _fallbackBytes = hiRes);
      }
      return;
    }

    final f = await widget.asset.file;
    if (mounted && f != null) {
      setState(() => _file = f);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_file != null) {
      return Image(
        image: ResizeImage(FileImage(_file!), width: widget.cacheWidth),
        fit: widget.fit,
        width: double.infinity,
        height: double.infinity,
        gaplessPlayback: true,
      );
    }
    if (_fallbackBytes != null) {
      return Image(
        image: ResizeImage(
          MemoryImage(_fallbackBytes!),
          width: widget.cacheWidth,
        ),
        fit: widget.fit,
        width: double.infinity,
        height: double.infinity,
        gaplessPlayback: true,
      );
    }
    return const ColoredBox(color: Colors.black);
  }
}
