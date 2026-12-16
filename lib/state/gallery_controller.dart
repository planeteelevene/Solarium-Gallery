import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:video_player/video_player.dart';

import '../models/gallery_models.dart';
import '../services/device_media_service.dart';
import '../services/file_activity_notifications.dart';

List<String> _sortExploreRecordIds(List<Map<String, Object?>> records) {
  records.sort((a, b) {
    final aDate = a['date'] as int? ?? 0;
    final bDate = b['date'] as int? ?? 0;
    if (aDate != bDate) return bDate.compareTo(aDate);
    final aMonth = a['month'] as String? ?? '';
    final bMonth = b['month'] as String? ?? '';
    return bMonth.compareTo(aMonth);
  });
  return records
      .map((record) => record['id'] as String)
      .toList(growable: false);
}

class TransferProgress {
  const TransferProgress(this.title, this.completed, this.total);
  final String title;
  final int completed;
  final int total;
}

class GalleryController extends ChangeNotifier {
  static const MethodChannel _fontChannel = MethodChannel(
    'solarium/device_storage',
  );
  static const String _uploadedFontFamily = 'SolariumUploadedFont';
  static const MethodChannel _mediaSessionChannel = MethodChannel(
    'solarium/media_session',
  );

  static List<AlbumItem> decodeAlbumCache(String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return <AlbumItem>[];
      return [
        for (final entry in decoded.whereType<Map>())
          _cachedAlbumFromMap(entry),
      ];
    } catch (_) {
      return <AlbumItem>[];
    }
  }

  static AlbumItem _cachedAlbumFromMap(Map entry) {
    final totalBytes = (entry['totalBytes'] as num?)?.toDouble();
    final sizeBytesMb = totalBytes == null
        ? (entry['sizeBytesMb'] as num?)?.toDouble() ?? 0
        : totalBytes / 1000000;
    return AlbumItem(
      id: entry['id'] as String? ?? '',
      title: (entry['name'] ?? entry['title']) as String? ?? 'Album',
      displayItemCount:
          (entry['assetCount'] as num?)?.toInt() ??
          (entry['count'] as num?)?.toInt() ??
          0,
      displaySize: entry['size'] as String? ?? '',
      sizeBytesMb: sizeBytesMb,
      dateRange: entry['dateRange'] as String? ?? '',
      latestDate: entry['latestDate'] as String? ?? '',
      coverStyle: (entry['coverStyle'] as num?)?.toInt() ?? 0,
      coverPalette:
          (entry['coverPalette'] as List?)
              ?.whereType<num>()
              .map((value) => Color(value.toInt()))
              .toList() ??
          const <Color>[],
      items: const <MediaItem>[],
      hasPhotos: entry['hasPhotos'] as bool? ?? true,
      hasVideos: entry['hasVideos'] as bool? ?? false,
      isVideoAlbum: entry['isVideoAlbum'] as bool? ?? false,
      isPinned: entry['isPinned'] as bool? ?? false,
      cachedCoverPath:
          entry['resolvedCoverFilePath'] as String? ??
          entry['coverPath'] as String?,
      customCoverAssetId: entry['customCoverAssetId'] as String?,
    );
  }

  GalleryController({
    DeviceMediaService? mediaService,
    List<AlbumItem>? initialAlbums,
    bool hydrateCachedAlbumsInBackground = false,
    bool autoLoad = true,
  }) : _mediaService = mediaService ?? PhotoManagerMediaService(),
       _albums = initialAlbums ?? [],
       _trashItems = [],
       _vaultItems = [] {
    _mediaSessionChannel.setMethodCallHandler(_handleMediaSessionCall);
    if (initialAlbums != null && !hydrateCachedAlbumsInBackground) {
      _loadStatus = MediaLoadStatus.loaded;
      _permissions = const DevicePermissionSnapshot(
        mediaPermission: PermissionState.authorized,
        fullStorageAccess: true,
        notificationsGranted: true,
        checkedAtStartup: true,
      );
    } else if (autoLoad) {
      // Let the first frame render before permission checks and MediaStore I/O.
      Future<void>.delayed(Duration.zero, initializeOnStartup);
    }
  }

  final DeviceMediaService _mediaService;
  final List<AlbumItem> _albums;
  final List<MediaItem> _trashItems;
  final List<MediaItem> _vaultItems;
  final List<DiscoveredDirectory> _discoveredDirectories = [];
  final Set<String> _loadingAlbumIds = <String>{};
  final Set<String> _excludedDirectoryPaths = <String>{};
  final Set<String> _hiddenAlbumIds = <String>{};
  final Set<String> _hiddenAlbumPaths = <String>{};
  final Set<String> _excludedAlbumIds = <String>{};
  final Set<String> _excludedAlbumPaths = <String>{};

  AppSettings _settings = const AppSettings();
  AlbumFilter _albumFilter = AlbumFilter.photoAlbums;
  AlbumSortMode _albumSortMode = AlbumSortMode.custom;
  bool _sortAscending = true;
  List<String> _customAlbumOrderIds = <String>[];
  List<String> _customAlbumOrderPaths = <String>[];
  int _albumGridColumns = 4;
  int _exploreGridColumns = 4;
  MainNavTab _activeTab = MainNavTab.albums;
  String _searchQuery = '';
  UniversalSearchType _searchType = UniversalSearchType.all;
  bool _isSearching = false;

  MediaLoadStatus _loadStatus = MediaLoadStatus.initial;
  DevicePermissionSnapshot _permissions = const DevicePermissionSnapshot();
  String? _loadError;
  bool _isDiscoveringDirectories = false;
  bool _hasPromptedMediaThisSession = false;
  bool _hasPromptedNotificationThisSession = false;
  bool _isPreloadingSearch = false;
  bool _isBackgroundLoadingAlbums = false;
  bool _isConsolidatingExplore = false;
  bool _exploreIndexComplete = false;
  int _exploreGeneration = 0;
  int _exploreVisibleCount = 90;
  final List<MediaItem> _exploreMediaItems = <MediaItem>[];
  List<String> _persistedExploreIds = <String>[];
  bool _showNavigationHint = true;
  SharedPreferences? _preferences;
  Future<void>? _persistenceLoad;
  final List<Map<String, String>> _importedFonts = <Map<String, String>>[];

  List<Map<String, String>> get importedFonts =>
      List<Map<String, String>>.unmodifiable(_importedFonts);

  // Universal Memory Position storage
  final Map<MainNavTab, double> _tabScrollOffsets = {};
  final Map<String, AlbumViewMemory> _albumViewMemories = {};
  double _settingsScrollOffset = 0.0;
  String _settingsSearchQuery = '';

  VideoPlayerController? _activeVideoController;
  List<MediaItem> _activeVideoItems = const <MediaItem>[];
  String _activeVideoAlbumTitle = 'Solarium Gallery';
  int _activeVideoIndex = 0;
  bool _isBackgroundPlayEnabled = false;
  Timer? _mediaSessionSyncTimer;
  VoidCallback? _activeViewerOpener;

  VideoPlayerController? get activeVideoController => _activeVideoController;
  List<MediaItem> get activeVideoItems =>
      List<MediaItem>.unmodifiable(_activeVideoItems);
  int get activeVideoIndex => _activeVideoIndex;
  String get activeVideoAlbumTitle => _activeVideoAlbumTitle;
  MediaItem? get activeVideoItem =>
      _activeVideoItems.isEmpty ? null : _activeVideoItems[_activeVideoIndex];
  bool get isBackgroundPlayEnabled => _isBackgroundPlayEnabled;

  set activeViewerOpener(VoidCallback? opener) => _activeViewerOpener = opener;

  Future<VideoPlayerController?> startActiveVideoPlayback({
    required List<MediaItem> items,
    required int index,
    required String albumTitle,
  }) async {
    final playable = items
        .where(
          (item) =>
              item.isVideo &&
              item.assetEntity != null &&
              item.assetEntity!.type == AssetType.video,
        )
        .toList(growable: false);
    if (playable.isEmpty) return null;
    final requestedId = index >= 0 && index < items.length
        ? items[index].id
        : null;
    final selectedIndex = requestedId == null
        ? -1
        : playable.indexWhere((item) => item.id == requestedId);
    final safeIndex = (selectedIndex >= 0 ? selectedIndex : index).clamp(
      0,
      playable.length - 1,
    );
    final assetFile = await playable[safeIndex].assetEntity!.file;
    if (assetFile == null) return null;
    final old = _activeVideoController;
    final player = VideoPlayerController.file(
      assetFile,
      videoPlayerOptions: VideoPlayerOptions(
        allowBackgroundPlayback: true,
        mixWithOthers: false,
      ),
    );
    try {
      await player.initialize();
      var loopRestartInFlight = false;
      player.addListener(() {
        final value = player.value;
        if (!value.isInitialized || !value.isLooping || loopRestartInFlight) {
          return;
        }
        final duration = value.duration;
        if (duration > Duration.zero &&
            value.position >= duration - const Duration(milliseconds: 150)) {
          loopRestartInFlight = true;
          unawaited(
            player.seekTo(Duration.zero).whenComplete(() {
              loopRestartInFlight = false;
            }),
          );
        }
      });
      await player.seekTo(Duration.zero);
      await player.setLooping(true);
      await player.play();
    } catch (_) {
      await player.dispose();
      return null;
    }
    _activeVideoController = player;
    _activeVideoItems = playable;
    _activeVideoAlbumTitle = albumTitle;
    _activeVideoIndex = safeIndex;
    await old?.dispose();
    _startMediaSessionSync();
    await _syncMediaSession();
    notifyListeners();
    return player;
  }

  Future<void> stopActiveVideoPlayback() async {
    final wasActiveVideo =
        _activeVideoController != null &&
        activeVideoItem?.assetEntity?.type == AssetType.video;
    _mediaSessionSyncTimer?.cancel();
    _mediaSessionSyncTimer = null;
    final player = _activeVideoController;
    _activeVideoController = null;
    _activeVideoItems = const <MediaItem>[];
    _activeVideoIndex = 0;
    await player?.pause();
    await player?.dispose();
    if (wasActiveVideo) {
      await const MethodChannel('solarium/device_storage')
          .invokeMethod<void>('setBackgroundPlayback', {'enabled': false});
    }
    notifyListeners();
  }

  Future<void> setBackgroundPlayEnabled(bool enabled) async {
    _isBackgroundPlayEnabled = enabled;
    if (!enabled) {
      await stopActiveVideoPlayback();
      return;
    }
    await _syncMediaSession();
  }

  Future<void> syncActiveMediaSession() => _syncMediaSession();

  void _startMediaSessionSync() {
    _mediaSessionSyncTimer ??= Timer.periodic(
      const Duration(milliseconds: 500),
      (_) => unawaited(_syncMediaSession()),
    );
  }

  Future<void> _syncMediaSession() async {
    final player = _activeVideoController;
    final item = activeVideoItem;
    if (player == null ||
        item == null ||
        item.assetEntity?.type != AssetType.video ||
        !player.value.isInitialized) {
      return;
    }
    Uint8List? artwork;
    try {
      artwork = await item.assetEntity?.thumbnailDataWithSize(
        const ThumbnailSize.square(512),
        quality: 88,
      );
    } catch (_) {}
    final value = player.value;
    await _mediaSessionChannel.invokeMethod<void>('updatePlaybackState', {
      'title': item.title,
      'artist': _activeVideoAlbumTitle,
      'durationMs': value.duration.inMilliseconds,
      'positionMs': value.position.inMilliseconds,
      'playing': value.isPlaying,
      'speed': value.isPlaying ? value.playbackSpeed : 0.0,
      'artwork': artwork,
    });
  }

  Future<void> _handleMediaSessionCall(MethodCall call) async {
    final player = _activeVideoController;
    switch (call.method) {
      case 'onPlayPause':
        if (player?.value.isPlaying == true) {
          await player?.pause();
        } else {
          await player?.play();
        }
        await _syncMediaSession();
        notifyListeners();
        break;
      case 'onPlay':
        await player?.play();
        await _syncMediaSession();
        notifyListeners();
        break;
      case 'onPause':
        await player?.pause();
        await _syncMediaSession();
        notifyListeners();
        break;
      case 'onNext':
        await _switchActiveVideo(1);
        break;
      case 'onPrevious':
        if (player != null &&
            player.value.position > const Duration(seconds: 3)) {
          await player.seekTo(Duration.zero);
          await _syncMediaSession();
          notifyListeners();
        } else {
          await _switchActiveVideo(-1);
        }
        break;
      case 'onSeek':
        final position = call.arguments is num
            ? (call.arguments as num).toInt()
            : ((call.arguments as Map?)?['positionMs'] as num?)?.toInt();
        if (position != null) {
          await player?.seekTo(Duration(milliseconds: position));
          await _syncMediaSession();
          notifyListeners();
        }
        break;
      case 'onOpenViewer':
        _activeViewerOpener?.call();
        break;
    }
  }

  Future<void> _switchActiveVideo(int delta) async {
    if (_activeVideoItems.isEmpty) return;
    final next = _activeVideoIndex + delta;
    if (next < 0 || next >= _activeVideoItems.length) return;
    final items = _activeVideoItems;
    final title = _activeVideoAlbumTitle;
    await startActiveVideoPlayback(
      items: items,
      index: next,
      albumTitle: title,
    );
  }

  double getTabScrollOffset(MainNavTab tab) => _tabScrollOffsets[tab] ?? 0.0;

  void saveTabScrollOffset(MainNavTab tab, double offset) {
    if (!_settings.rememberScrollPosition) return;
    final safe = offset < 0 ? 0.0 : offset;
    _tabScrollOffsets[tab] = safe;
    _preferences?.setDouble('scroll.tab.${tab.name}', safe);
  }

  AlbumViewMemory getAlbumViewMemory(String albumId) =>
      _albumViewMemories[albumId] ?? const AlbumViewMemory();

  void saveAlbumViewMemory(String albumId, AlbumViewMemory memory) {
    if (!_settings.rememberScrollPosition) return;
    _albumViewMemories[albumId] = memory;
    _persistAlbumMemory(albumId, memory);
  }

  double get settingsScrollOffset => _settingsScrollOffset;

  void saveSettingsScrollOffset(double offset) {
    _settingsScrollOffset = offset < 0 ? 0.0 : offset;
    _preferences?.setDouble('scroll.settings', _settingsScrollOffset);
  }

  String get settingsSearchQuery => _settingsSearchQuery;

  void saveSettingsSearchQuery(String query) {
    _settingsSearchQuery = query;
  }

  void dismissNavigationHint() {
    if (!_showNavigationHint) return;
    _showNavigationHint = false;
    _preferences?.setBool('settings.navigationHintDismissed', true);
    notifyListeners();
  }

  AppSettings get settings => _settings;
  List<MainNavTab> get navBarOrder => _settings.navigationOrder;
  AlbumFilter get albumFilter => _albumFilter;
  AlbumSortMode get albumSortMode => _albumSortMode;
  bool get sortAscending => _sortAscending;
  int get albumGridColumns => _albumGridColumns;
  int get exploreGridColumns => _exploreGridColumns;
  MainNavTab get activeTab => _activeTab;
  String get searchQuery => _searchQuery;
  UniversalSearchType get searchType => _searchType;
  bool get isSearching => _isSearching;

  Future<void> flushPersistence() async {
    final prefs = _preferences;
    if (prefs == null) return;
    await Future.wait([
      prefs.setString('albums.sortMode', _albumSortMode.name),
      prefs.setBool('albums.sortAscending', _sortAscending),
      prefs.setStringList('albums.customOrderIds', _customAlbumOrderIds),
      prefs.setInt('layout.albumColumns', _albumGridColumns),
      prefs.setInt('layout.exploreColumns', _exploreGridColumns),
      prefs.setString('settings.activeTab', _activeTab.name),
      prefs.setInt(
        'settings.slideshowIntervalSeconds',
        _settings.slideshowIntervalSeconds,
      ),
      prefs.setBool('settings.slideshowShuffle', _settings.slideshowShuffle),
      prefs.setBool('settings.slideshowLoop', _settings.slideshowLoop),
      prefs.setString(
        'settings.slideshowTransition',
        _settings.slideshowTransition.name,
      ),
      prefs.setBool('settings.slideshowFade', _settings.slideshowFade),
      prefs.setInt('settings.accentColor', _settings.accentColor.toARGB32()),
      prefs.setString('settings.theme', _settings.themeOption.name),
    ]);
    await _persistAlbumOrderPaths();
  }

  bool get showNavigationHint => _showNavigationHint;
  List<MediaItem> get trashItems => List.unmodifiable(_trashItems);
  List<MediaItem> get vaultItems => List.unmodifiable(_vaultItems);
  List<DiscoveredDirectory> get discoveredDirectories =>
      List.unmodifiable(_discoveredDirectories);
  List<DiscoveredDirectory> get excludedDirectories => List.unmodifiable(
    _discoveredDirectories.where((directory) => directory.isExcluded),
  );
  List<AlbumItem> get hiddenAlbums => List.unmodifiable(
    _albums.where((album) => album.isHidden && !album.isExcluded),
  );
  bool get isDiscoveringDirectories => _isDiscoveringDirectories;
  MediaLoadStatus get loadStatus => _loadStatus;
  DevicePermissionSnapshot get permissions => _permissions;
  PermissionState get permissionState => _permissions.mediaPermission;
  String? get loadError => _loadError;
  bool get isLimitedAccess => _permissions.isLimited;

  bool isAlbumLoading(String albumId) => _loadingAlbumIds.contains(albumId);

  List<AlbumItem> get allAlbums => List.unmodifiable(_albums);

  List<AlbumItem> get visibleAlbums => _visibleAlbumProjection(_albums);

  List<AlbumItem> get ignoredAlbums =>
      _albums.where((a) => a.isHidden || a.isExcluded).toList();

  List<MediaItem> get exploreMediaItems =>
      List.unmodifiable(_exploreMediaItems.take(_exploreVisibleCount));

  bool get isExploreConsolidating => _isConsolidatingExplore;

  bool get hasMoreExploreItems =>
      _exploreVisibleCount < _exploreMediaItems.length;

  static String _normalizeAlbumPath(String path) => path
      .trim()
      .replaceAll('\\', '/')
      .replaceAll(RegExp(r'/+'), '/')
      .replaceFirst(RegExp(r'^/'), '')
      .toLowerCase();

  Future<String?> _albumPath(AlbumItem album) async {
    try {
      final path = await album.pathEntity?.relativePathAsync;
      if (path == null || path.trim().isEmpty) return null;
      return _normalizeAlbumPath(path);
    } catch (_) {
      return null;
    }
  }

  bool _isPersistentlyHiddenOrExcluded(AlbumItem album) {
    return _hiddenAlbumIds.contains(album.id) ||
        _excludedAlbumIds.contains(album.id) ||
        album.isHidden ||
        album.isExcluded;
  }

  List<AlbumItem> _visibleAlbumProjection(Iterable<AlbumItem> source) {
    final result = <AlbumItem>[];
    for (final album in source) {
      if (_isPersistentlyHiddenOrExcluded(album)) continue;
      if (!album.isGroup) {
        result.add(album);
        continue;
      }
      final children = _visibleAlbumProjection(album.groupedAlbums);
      if (children.isEmpty) continue;
      result.add(
        album.copyWith(
          groupedAlbums: children,
          displayItemCount: children.fold<int>(
            0,
            (total, child) => total + child.displayItemCount,
          ),
        ),
      );
    }
    return result;
  }

  /// The windowed, cached device-wide stream used by Explore.
  List<MediaItem> get allDeviceMediaItems => exploreMediaItems;

  void ensureExploreIndex({bool force = false}) {
    if (_isConsolidatingExplore) return;
    if (_exploreIndexComplete && !force) return;
    if (force) _exploreIndexComplete = false;
    unawaited(_consolidateExploreInBackground());
  }

  void loadMoreExploreItems() {
    if (!hasMoreExploreItems) return;
    final next = math.min(_exploreVisibleCount + 90, _exploreMediaItems.length);
    if (next == _exploreVisibleCount) return;
    _exploreVisibleCount = next;
    notifyListeners();
  }

  void _seedExploreSnapshot() {
    final byId = <String, MediaItem>{};
    for (final album in _visibleAlbumProjection(_albums)) {
      for (final item in album.items) {
        if (item.isHidden) continue;
        byId[item.id] = item.copyWith(sourceAlbumId: album.id);
      }
    }
    final seeded = byId.values.toList();
    seeded.sort(_compareExploreMedia);
    _exploreMediaItems
      ..clear()
      ..addAll(_orderExploreSnapshot(seeded));
    _exploreIndexComplete = false;
    _exploreVisibleCount = math.min(90, _exploreMediaItems.length);
  }

  List<MediaItem> _orderExploreSnapshot(List<MediaItem> items) {
    if (_persistedExploreIds.isEmpty) return items;
    final byId = <String, MediaItem>{for (final item in items) item.id: item};
    final ordered = <MediaItem>[];
    for (final id in _persistedExploreIds) {
      final item = byId.remove(id);
      if (item != null) ordered.add(item);
    }
    ordered.addAll(byId.values);
    return ordered;
  }

  static int _compareExploreMedia(MediaItem a, MediaItem b) {
    final aDate = a.assetEntity?.createDateTime;
    final bDate = b.assetEntity?.createDateTime;
    if (aDate != null && bDate != null) return bDate.compareTo(aDate);
    return b.monthYear.compareTo(a.monthYear);
  }

  Future<void> _consolidateExploreInBackground() async {
    if (_isConsolidatingExplore) return;
    _isConsolidatingExplore = true;
    final generation = ++_exploreGeneration;
    try {
      final byId = <String, MediaItem>{};
      final records = <Map<String, Object?>>[];
      var processed = 0;
      for (final album in _visibleAlbumProjection(_albums)) {
        for (final item in album.items) {
          if (item.isHidden || byId.containsKey(item.id)) continue;
          final normalized = item.copyWith(sourceAlbumId: album.id);
          byId[item.id] = normalized;
          records.add({
            'id': item.id,
            'date': item.assetEntity?.createDateTime.millisecondsSinceEpoch,
            'month': item.monthYear,
          });
          processed++;
          if (processed % 500 == 0) {
            await Future<void>.delayed(Duration.zero);
          }
        }
      }
      final sortedIds = await compute(_sortExploreRecordIds, records);
      if (generation != _exploreGeneration) return;
      final sorted = <MediaItem>[];
      for (final id in sortedIds) {
        final item = byId[id];
        if (item != null) sorted.add(item);
      }
      _exploreMediaItems
        ..clear()
        ..addAll(sorted);
      _persistedExploreIds = _exploreMediaItems.map((item) => item.id).toList();
      _preferences?.setStringList('explore.snapshot.ids', _persistedExploreIds);
      _exploreVisibleCount = math.min(
        math.max(_exploreVisibleCount, 90),
        _exploreMediaItems.length,
      );
      _exploreIndexComplete = true;
      notifyListeners();
    } finally {
      if (generation == _exploreGeneration) {
        _isConsolidatingExplore = false;
      }
    }
  }

  List<MediaItem> get favoriteMediaItems {
    final result = <MediaItem>[];
    for (final album in visibleAlbums) {
      for (final item in album.items) {
        if (item.isFavorite) {
          result.add(item.copyWith(sourceAlbumId: album.id));
        }
      }
    }
    return result;
  }

  /// Checks cached permissions at startup and requests media permission once
  /// only if not yet authorized, avoiding repeated permission popups.
  Future<void> initializeOnStartup() async {
    _loadStatus = MediaLoadStatus.loading;
    _loadError = null;
    notifyListeners();

    try {
      await _loadPersistedState();
      final cached = await _mediaService.checkCachedPermissions();
      _permissions = cached;

      if (!cached.hasMediaAccess && !_hasPromptedMediaThisSession) {
        _hasPromptedMediaThisSession = true;
        final requested = await _mediaService.requestPermission();
        _permissions = _permissions.copyWith(mediaPermission: requested);
      }

      if (!_permissions.hasMediaAccess) {
        _loadStatus = MediaLoadStatus.permissionDenied;
        notifyListeners();
        return;
      }

      await _fetchAlbumsInternal();
      // Request notification access once after the first media load so the
      // Android 13+ prompt is runtime-driven without delaying the first frame.
      if (!_permissions.notificationsGranted) {
        await requestNotificationPermission(userInitiated: false);
      }
    } catch (e) {
      _loadStatus = MediaLoadStatus.error;
      _loadError = e.toString();
      notifyListeners();
    }
  }

  /// Loads only persisted preferences and the uploaded font. MediaStore,
  /// permissions, and album decoding remain deferred until after the first
  /// frame so the root theme is correct before any UI is painted.
  Future<void> prepareBeforeFirstFrame() async {
    await _loadPersistedState();
  }

  Future<void> loadDeviceMedia({bool forcePermissionPrompt = false}) async {
    _loadStatus = MediaLoadStatus.loading;
    _loadError = null;
    notifyListeners();

    try {
      if (!_permissions.checkedAtStartup) {
        _permissions = await _mediaService.checkCachedPermissions();
      }
      if (forcePermissionPrompt ||
          (!_permissions.hasMediaAccess && !_hasPromptedMediaThisSession)) {
        _hasPromptedMediaThisSession = true;
        final state = await _mediaService.requestPermission();
        _permissions = _permissions.copyWith(mediaPermission: state);
      }

      if (!_permissions.hasMediaAccess) {
        _loadStatus = MediaLoadStatus.permissionDenied;
        notifyListeners();
        return;
      }

      await _fetchAlbumsInternal();
    } catch (e) {
      _loadStatus = MediaLoadStatus.error;
      _loadError = e.toString();
      notifyListeners();
    }
  }

  Future<void> _fetchAlbumsInternal() async {
    await _loadPersistedState();
    final previousAlbums = List<AlbumItem>.from(_albums);
    final fetchedAlbums = await _mediaService.fetchAlbums();
    final pinnedIds =
        _preferences?.getStringList('albums.pinnedIds')?.toSet() ??
        const <String>{};
    final syncedAlbums = <AlbumItem>[];
    final pathsById = <String, String?>{};
    for (final album in fetchedAlbums) {
      final cached = _albums.where((item) => item.id == album.id).firstOrNull;
      final savedCoverId =
          _preferences?.getString('cover.${album.id}') ??
          cached?.customCoverAssetId;
      final hasCustomCover = savedCoverId != null && savedCoverId.isNotEmpty;
      final path = await _albumPath(album);
      pathsById[album.id] = path;
      final hidden =
          _hiddenAlbumIds.contains(album.id) ||
          (path != null && _hiddenAlbumPaths.contains(path));
      final excluded =
          _excludedAlbumIds.contains(album.id) ||
          (path != null &&
              (_excludedAlbumPaths.contains(path) ||
                  _excludedDirectoryPaths.contains(path)));
      syncedAlbums.add(
        album.copyWith(
          isHidden: hidden,
          isExcluded: excluded,
          isPinned: pinnedIds.contains(album.id),
          coverAsset: hasCustomCover ? cached?.coverAsset : null,
          clearCoverAsset: hasCustomCover && cached?.coverAsset == null,
          customCover: hasCustomCover ? cached?.customCover : null,
          clearCustomCover: hasCustomCover && cached?.customCover == null,
          cachedCoverPath: cached?.cachedCoverPath,
          customCoverAssetId: savedCoverId,
        ),
      );
    }
    final nextAlbums = _applyPersistedAlbumOrder(syncedAlbums, pathsById);
    final albumMetadataChanged = _albumMetadataChanged(
      previousAlbums,
      nextAlbums,
    );
    _albums
      ..clear()
      ..addAll(nextAlbums);
    _seedExploreSnapshot();
    _loadStatus = MediaLoadStatus.loaded;
    if (albumMetadataChanged) _persistAlbumSnapshot();

    if (_albumFilter == AlbumFilter.photoAlbums &&
        !_albums.any((a) => a.hasPhotos) &&
        _albums.isNotEmpty) {
      _albumFilter = AlbumFilter.all;
    }
    if (albumMetadataChanged) notifyListeners();
    Future.microtask(_loadAllAlbumsInBackground);
  }

  bool _albumMetadataChanged(List<AlbumItem> previous, List<AlbumItem> next) {
    if (previous.length != next.length) return true;
    for (var index = 0; index < next.length; index++) {
      final before = previous[index];
      final after = next[index];
      if (before.id != after.id ||
          before.title != after.title ||
          before.displayItemCount != after.displayItemCount ||
          before.sizeBytesMb != after.sizeBytesMb ||
          before.customCoverAssetId != after.customCoverAssetId ||
          before.cachedCoverPath != after.cachedCoverPath) {
        return true;
      }
      if (after.cachedCoverPath != null &&
          !File(after.cachedCoverPath!).existsSync()) {
        return true;
      }
    }
    return false;
  }

  List<AlbumItem> _applyPersistedAlbumOrder(
    List<AlbumItem> albums,
    Map<String, String?> pathsById,
  ) {
    if (_albumSortMode != AlbumSortMode.custom ||
        (_customAlbumOrderIds.isEmpty && _customAlbumOrderPaths.isEmpty)) {
      return albums;
    }
    final byId = {for (final album in albums) album.id: album};
    final byPath = <String, AlbumItem>{};
    for (final album in albums) {
      final path = pathsById[album.id];
      if (path != null) byPath[path] = album;
    }
    final ordered = <AlbumItem>[];
    final seen = <String>{};
    for (final id in _customAlbumOrderIds) {
      final album = byId[id];
      if (album != null && seen.add(album.id)) ordered.add(album);
    }
    for (final path in _customAlbumOrderPaths) {
      final album = byPath[path];
      if (album != null && seen.add(album.id)) ordered.add(album);
    }
    ordered.addAll(albums.where((album) => seen.add(album.id)));
    return ordered;
  }

  void _persistAlbumArrangement() {
    _customAlbumOrderIds = _albums.map((album) => album.id).toList();
    _preferences
      ?..setString('albums.sortMode', _albumSortMode.name)
      ..setBool('albums.sortAscending', _sortAscending)
      ..setStringList('albums.customOrderIds', _customAlbumOrderIds);
    unawaited(_persistAlbumOrderPaths());
  }

  Future<void> _persistAlbumOrderPaths() async {
    final paths = <String>[];
    for (final album in _albums) {
      final path = await _albumPath(album);
      if (path != null) paths.add(path);
    }
    _customAlbumOrderPaths = paths;
    await _preferences?.setStringList('albums.customOrderPaths', paths);
  }

  Future<void> _loadAllAlbumsInBackground() async {
    if (_isBackgroundLoadingAlbums) return;
    _isBackgroundLoadingAlbums = true;
    try {
      final albumIds = _albums
          .where(
            (a) => !a.isGroup && a.pathEntity != null && !a.hasLoadedAllItems,
          )
          .map((a) => a.id)
          .toList();
      for (final id in albumIds) {
        await ensureAlbumItemsLoaded(id, loadAllPages: true);
      }
      ensureExploreIndex(force: true);
    } finally {
      _isBackgroundLoadingAlbums = false;
    }
  }

  /// Verifies cached media/storage permission state right before destructive
  /// actions without triggering duplicate OS popups when already granted.
  Future<bool> verifyStoragePermissionForAction() async {
    if (_permissions.hasMediaAccess || _permissions.fullStorageAccess) {
      return true;
    }
    final refreshed = await _mediaService.checkCachedPermissions();
    _permissions = refreshed;
    if (refreshed.hasMediaAccess || refreshed.fullStorageAccess) {
      notifyListeners();
      return true;
    }
    if (_hasPromptedMediaThisSession) {
      return false;
    }
    _hasPromptedMediaThisSession = true;
    final state = await _mediaService.requestPermission();
    _permissions = _permissions.copyWith(mediaPermission: state);
    notifyListeners();
    return state.hasAccess;
  }

  Future<bool> requestNotificationPermission({
    bool userInitiated = true,
  }) async {
    if (_permissions.notificationsGranted) return true;
    if (!userInitiated && _hasPromptedNotificationThisSession) return false;
    _hasPromptedNotificationThisSession = true;
    final granted = await _mediaService.requestNotificationPermission();
    _permissions = _permissions.copyWith(notificationsGranted: granted);
    notifyListeners();
    return granted;
  }

  Future<void> openAllFilesAccessSettings() async {
    await _mediaService.openAllFilesAccessSettings();
    final snapshot = await _mediaService.checkCachedPermissions();
    _permissions = snapshot;
    notifyListeners();
  }

  Future<void> refreshPermissionSnapshot() async {
    _permissions = await _mediaService.checkCachedPermissions();
    notifyListeners();
  }

  Future<void> requestMoreLimitedPhotos() async {
    await _mediaService.presentLimited();
    await loadDeviceMedia();
  }

  Future<void> openPermissionSettings() async {
    await _mediaService.openSettings();
  }

  Future<bool> createStorageFolder(String name) async {
    final normalized = name.trim();
    if (normalized.isEmpty ||
        normalized.contains('/') ||
        normalized.contains('\\')) {
      return false;
    }
    try {
      final created = await _fontChannel.invokeMethod<bool>('createFolder', {
        'name': normalized,
      });
      if (created == true) await loadDeviceMedia();
      return created == true;
    } on PlatformException {
      return false;
    }
  }

  Future<void> ensureAlbumItemsLoaded(
    String albumId, {
    bool loadMore = false,
    bool loadAllPages = false,
  }) async {
    final idx = _albums.indexWhere((a) => a.id == albumId);
    if (idx == -1) return;
    final album = _albums[idx];

    if (album.isGroup) return;
    if (album.pathEntity == null || album.hasLoadedAllItems) return;
    if (!loadMore && !loadAllPages && album.items.isNotEmpty) return;
    if (_loadingAlbumIds.contains(albumId)) return;

    _loadingAlbumIds.add(albumId);
    notifyListeners();

    try {
      while (true) {
        final latestIdx = _albums.indexWhere((a) => a.id == albumId);
        if (latestIdx == -1) break;
        final current = _albums[latestIdx];
        if (current.hasLoadedAllItems || current.pathEntity == null) break;

        final page = current.nextPageToLoad;
        final fetched = await _mediaService.fetchAlbumMedia(
          current,
          page: page,
          pageSize: page == 0 ? 60 : 80,
        );

        final refreshedIdx = _albums.indexWhere((a) => a.id == albumId);
        if (refreshedIdx == -1) break;
        final latest = _albums[refreshedIdx];

        final seenIds = <String>{for (final m in latest.items) m.id};
        final uniqueNew = <MediaItem>[];
        for (final m in fetched) {
          if (seenIds.add(m.id)) {
            uniqueNew.add(m);
          }
        }

        final hiddenIds =
            _preferences?.getStringList('hidden.media.$albumId')?.toSet() ??
            const <String>{};
        final withHiddenState = fetched
            .map(
              (item) => hiddenIds.contains(item.id)
                  ? item.copyWith(isHidden: true)
                  : item,
            )
            .toList();
        final merged = page == 0 && latest.items.isEmpty
            ? withHiddenState
            : [...latest.items, ...withHiddenState];
        final isDone =
            fetched.isEmpty || merged.length >= latest.displayItemCount;
        final savedCoverId =
            _preferences?.getString('cover.$albumId') ??
            latest.customCoverAssetId;
        final savedCover = savedCoverId == null
            ? null
            : merged.where((item) => item.id == savedCoverId).firstOrNull;

        _albums[refreshedIdx] = latest.copyWith(
          items: merged,
          customCover: savedCover ?? latest.customCover,
          coverAsset: savedCover?.assetEntity ?? latest.coverAsset,
          customCoverAssetId: savedCoverId,
          nextPageToLoad: page + 1,
          hasLoadedAllItems: isDone,
        );
        notifyListeners();
        if (_activeTab == MainNavTab.explore) {
          ensureExploreIndex(force: true);
        }

        if (isDone || !loadAllPages) break;
        await Future<void>.delayed(Duration.zero);
      }
    } finally {
      _loadingAlbumIds.remove(albumId);
      notifyListeners();
    }
  }

  List<AlbumItem> get filteredAlbums {
    Iterable<AlbumItem> list = visibleAlbums;

    switch (_albumFilter) {
      case AlbumFilter.all:
        break;
      case AlbumFilter.photoAlbums:
        list = list.where((a) => a.hasPhotos);
        break;
      case AlbumFilter.videoAlbums:
        list = list.where((a) => a.isVideoAlbum);
        break;
    }

    if (_searchQuery.trim().isNotEmpty) {
      final q = _searchQuery.trim().toLowerCase();
      list = list.where((a) => a.title.toLowerCase().contains(q));
    }

    final result = list.toList();
    if (_albumSortMode != AlbumSortMode.custom) {
      result.sort((a, b) {
        if (a.isPinned != b.isPinned) {
          return a.isPinned ? -1 : 1;
        }
        final cmp = switch (_albumSortMode) {
          AlbumSortMode.custom => 0,
          AlbumSortMode.name => a.title.toLowerCase().compareTo(
            b.title.toLowerCase(),
          ),
          AlbumSortMode.itemCount => a.displayItemCount.compareTo(
            b.displayItemCount,
          ),
          AlbumSortMode.size => a.sizeBytesMb.compareTo(b.sizeBytesMb),
        };
        return _sortAscending ? cmp : -cmp;
      });
    } else {
      // Keep pinned albums first while respecting custom drag order
      final pinned = result.where((a) => a.isPinned).toList();
      final unpinned = result.where((a) => !a.isPinned).toList();
      final ordered = [...pinned, ...unpinned];
      return _sortAscending ? ordered : ordered.reversed.toList();
    }
    return result;
  }

  UniversalSearchResults performUniversalSearch() {
    final q = _searchQuery.trim().toLowerCase();
    final matchedAlbums = <AlbumItem>[];
    final matchedMedia = <MediaItem>[];

    if (_searchType == UniversalSearchType.all ||
        _searchType == UniversalSearchType.folders) {
      for (final album in visibleAlbums) {
        if (q.isEmpty || album.title.toLowerCase().contains(q)) {
          matchedAlbums.add(album);
        }
      }
    }

    if (_searchType != UniversalSearchType.folders) {
      final seenIds = <String>{};
      for (final album in visibleAlbums) {
        if (album.isGroup) continue;
        for (final item in album.items) {
          if (!seenIds.add(item.id)) continue;
          final matchesType = switch (_searchType) {
            UniversalSearchType.all => true,
            UniversalSearchType.folders => false,
            UniversalSearchType.images => !item.isVideo && !item.isGif,
            UniversalSearchType.gifs => item.isGif,
            UniversalSearchType.videos => item.isVideo,
          };
          if (!matchesType) continue;
          if (q.isEmpty ||
              item.title.toLowerCase().contains(q) ||
              item.dateLabel.toLowerCase().contains(q) ||
              album.title.toLowerCase().contains(q)) {
            matchedMedia.add(item.copyWith(sourceAlbumId: album.id));
          }
        }
      }
    }

    return UniversalSearchResults(
      albums: matchedAlbums,
      mediaItems: matchedMedia,
    );
  }

  Future<void> preloadSearchableAlbums() async {
    if (_isPreloadingSearch) return;
    _isPreloadingSearch = true;
    try {
      final toLoad = visibleAlbums
          .where((a) => !a.isGroup && a.items.isEmpty && a.pathEntity != null)
          .take(16)
          .toList();
      for (final album in toLoad) {
        await ensureAlbumItemsLoaded(album.id);
      }
    } finally {
      _isPreloadingSearch = false;
    }
  }

  // Drag-and-drop reordering and folder grouping
  void reorderAlbumById(String draggedId, String targetId) {
    if (draggedId == targetId) return;
    final oldIdx = _albums.indexWhere((a) => a.id == draggedId);
    final newIdx = _albums.indexWhere((a) => a.id == targetId);
    if (oldIdx == -1 || newIdx == -1) return;
    final moved = _albums.removeAt(oldIdx);
    _albums.insert(newIdx, moved);
    _albumSortMode = AlbumSortMode.custom;
    _persistAlbumArrangement();
    notifyListeners();
  }

  void groupAlbums(String draggedId, String targetId, {String? groupName}) {
    if (draggedId == targetId) return;
    final draggedIdx = _albums.indexWhere((a) => a.id == draggedId);
    final targetIdx = _albums.indexWhere((a) => a.id == targetId);
    if (draggedIdx == -1 || targetIdx == -1) return;

    final dragged = _albums[draggedIdx];
    final target = _albums[targetIdx];

    final members = <AlbumItem>[
      ...(target.isGroup ? target.groupedAlbums : [target]),
      // Preserve an existing group as a child so dropping a folder onto a
      // folder creates a real virtual subfolder instead of flattening it.
      dragged,
    ];

    final combinedItems = <MediaItem>[for (final m in members) ...m.items];
    final totalCount = members.fold<int>(
      0,
      (sum, m) => sum + m.displayItemCount,
    );
    final totalSizeMb = members.fold<double>(
      0,
      (sum, m) => sum + m.sizeBytesMb,
    );

    final grouped = AlbumItem(
      id: target.isGroup
          ? target.id
          : 'group_${DateTime.now().millisecondsSinceEpoch}',
      title:
          groupName ??
          (target.isGroup ? target.title : '${target.title} Group'),
      displayItemCount: totalCount,
      displaySize: totalSizeMb >= 1024
          ? '${(totalSizeMb / 1024).toStringAsFixed(1)} GB'
          : (totalSizeMb > 0 ? '${totalSizeMb.round()} MB' : ''),
      sizeBytesMb: totalSizeMb,
      dateRange: target.dateRange,
      latestDate: target.latestDate,
      coverStyle: target.coverStyle,
      coverPalette: target.coverPalette,
      items: combinedItems,
      hasPhotos: members.any((m) => m.hasPhotos),
      hasVideos: members.any((m) => m.hasVideos || m.isVideoAlbum),
      isVideoAlbum: members.every((m) => m.isVideoAlbum),
      isPinned: target.isPinned || dragged.isPinned,
      coverAsset: target.coverAsset ?? dragged.coverAsset,
      groupedAlbums: members,
      hasLoadedAllItems: true,
    );

    _albums[targetIdx] = grouped;
    _albums.removeAt(draggedIdx);
    notifyListeners();
    unawaited(
      FileActivityNotifications.instance.notify(
        target.isGroup ? 'Group updated' : 'Group created',
        target.isGroup
            ? 'Added ${members.length} albums to "${grouped.title}"'
            : 'Created group "${grouped.title}"',
      ),
    );
  }

  void ungroupAlbum(String groupId) {
    final idx = _albums.indexWhere((a) => a.id == groupId);
    if (idx == -1) return;
    final group = _albums[idx];
    if (!group.isGroup) return;
    _albums.removeAt(idx);
    _albums.insertAll(idx, group.groupedAlbums);
    notifyListeners();
  }

  void ungroupAlbums(Iterable<String> groupIds) {
    final ids = groupIds.toSet();
    if (ids.isEmpty) return;
    var changed = false;
    for (var index = _albums.length - 1; index >= 0; index--) {
      final album = _albums[index];
      if (!ids.contains(album.id) || !album.isGroup) continue;
      _albums
        ..removeAt(index)
        ..insertAll(index, album.groupedAlbums);
      changed = true;
    }
    if (changed) notifyListeners();
  }

  String get sortModeLabel => switch (_albumSortMode) {
    AlbumSortMode.custom => 'Custom',
    AlbumSortMode.name => 'Name',
    AlbumSortMode.itemCount => 'Items',
    AlbumSortMode.size => 'Size',
  };

  int get totalMediaCount =>
      visibleAlbums.fold<int>(0, (sum, a) => sum + a.displayItemCount);

  String get totalSizeLabel {
    final totalMb = visibleAlbums.fold<double>(0, (s, a) => s + a.sizeBytesMb);
    if (totalMb >= 1024) {
      return '${(totalMb / 1024).toStringAsFixed(1)} GB';
    }
    if (totalMb > 0) {
      return '${totalMb.round()} MB';
    }
    return '0 MB';
  }

  String get formattedTotalMediaCount {
    final s = totalMediaCount.toString();
    if (s.length <= 3) return s;
    final buffer = StringBuffer();
    for (var i = 0; i < s.length; i++) {
      final posFromEnd = s.length - i;
      buffer.write(s[i]);
      if (posFromEnd > 1 && posFromEnd % 3 == 1) {
        buffer.write(',');
      }
    }
    return buffer.toString();
  }

  void setAlbumFilter(AlbumFilter filter) {
    if (_albumFilter == filter) return;
    _albumFilter = filter;
    notifyListeners();
  }

  void cycleSortMode() {
    final values = AlbumSortMode.values;
    _albumSortMode = values[(_albumSortMode.index + 1) % values.length];
    _persistAlbumArrangement();
    notifyListeners();
  }

  void setSortMode(AlbumSortMode mode) {
    _albumSortMode = mode;
    _persistAlbumArrangement();
    notifyListeners();
  }

  void toggleSortDirection() {
    _sortAscending = !_sortAscending;
    _persistAlbumArrangement();
    notifyListeners();
  }

  void cycleAlbumGridColumns() {
    _albumGridColumns = _albumGridColumns >= 10 ? 1 : _albumGridColumns + 1;
    _preferences?.setInt('layout.albumColumns', _albumGridColumns);
    notifyListeners();
  }

  void setAlbumGridColumns(int columns) {
    final next = columns.clamp(1, 10);
    if (_albumGridColumns == next) return;
    _albumGridColumns = next;
    _preferences?.setInt('layout.albumColumns', next);
    notifyListeners();
  }

  void setExploreGridColumns(int columns) {
    final next = columns.clamp(1, 10);
    if (_exploreGridColumns == next) return;
    _exploreGridColumns = next;
    _preferences?.setInt('layout.exploreColumns', next);
    notifyListeners();
  }

  void setActiveTab(MainNavTab tab) {
    if (_activeTab == tab) return;
    _activeTab = tab;
    _preferences?.setString('settings.activeTab', tab.name);
    if (tab == MainNavTab.explore) ensureExploreIndex();
    notifyListeners();
  }

  void setNavigationOrder(List<MainNavTab> order) {
    final unique = <MainNavTab>[];
    for (final tab in order) {
      if (!unique.contains(tab)) unique.add(tab);
    }
    for (final tab in MainNavTab.values) {
      if (!unique.contains(tab)) unique.add(tab);
    }
    _settings = _settings.copyWith(navigationOrder: List.unmodifiable(unique));
    _preferences?.setStringList(
      'settings.navigationOrder',
      unique.map((tab) => tab.name).toList(),
    );
    notifyListeners();
  }

  void setVaultProtection(bool enabled) {
    _settings = _settings.copyWith(vaultProtectionEnabled: enabled);
    _preferences?.setBool('settings.vaultProtectionEnabled', enabled);
    notifyListeners();
  }

  void setVaultPin(String pin) {
    final normalized = pin.trim();
    if (normalized.isEmpty) return;
    _settings = _settings.copyWith(vaultPin: normalized);
    _preferences?.setString('settings.vaultPin', normalized);
    notifyListeners();
  }

  void clearVaultPin() {
    _settings = _settings.copyWith(clearVaultPin: true);
    _preferences?.remove('settings.vaultPin');
    notifyListeners();
  }

  void toggleSearch([bool? force]) {
    _isSearching = force ?? !_isSearching;
    if (!_isSearching) {
      _searchQuery = '';
      _searchType = UniversalSearchType.all;
    } else {
      preloadSearchableAlbums();
    }
    notifyListeners();
  }

  void updateSearchQuery(String query) {
    _searchQuery = query;
    notifyListeners();
  }

  void setSearchType(UniversalSearchType type) {
    _searchType = type;
    notifyListeners();
  }

  void createAlbum(String name, {bool isVideo = false}) {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return;
    final id = 'custom_${DateTime.now().millisecondsSinceEpoch}';
    _albums.insert(
      0,
      AlbumItem(
        id: id,
        title: trimmed,
        displayItemCount: 0,
        displaySize: '',
        sizeBytesMb: 0,
        dateRange: 'Dec 2026',
        latestDate: 'Dec 2026',
        coverStyle: _albums.length % 11,
        coverPalette: const [
          Color(0xFF6E56CF),
          Color(0xFF1A1030),
          Color(0xFFD6C8FF),
        ],
        items: const [],
        hasPhotos: !isVideo,
        hasVideos: isVideo,
        isVideoAlbum: isVideo,
        hasLoadedAllItems: true,
      ),
    );
    notifyListeners();
  }

  void createAlbumGroup(String name, List<String> albumIds) {
    final ids = albumIds.where((id) => _albums.any((a) => a.id == id)).toList();
    if (ids.length < 2 || name.trim().isEmpty) return;
    var targetId = ids.first;
    for (final draggedId in ids.skip(1)) {
      groupAlbums(draggedId, targetId, groupName: name.trim());
      targetId = _albums
          .firstWhere(
            (album) => album.title == name.trim(),
            orElse: () => _albums.firstWhere((album) => album.id == targetId),
          )
          .id;
    }
  }

  void renameAlbum(String albumId, String newTitle) {
    final trimmed = newTitle.trim();
    if (trimmed.isEmpty) return;
    final idx = _albums.indexWhere((a) => a.id == albumId);
    if (idx == -1) return;
    _albums[idx] = _albums[idx].copyWith(title: trimmed);
    notifyListeners();
  }

  Future<bool> deleteAlbum(String albumId) async {
    final allowed = await verifyStoragePermissionForAction();
    if (!allowed) return false;
    final idx = _albums.indexWhere((a) => a.id == albumId);
    if (idx == -1) return false;
    final album = _albums[idx];
    if (album.items.isNotEmpty) {
      await _mediaService.deleteAssetsPermanently(album.items);
    }
    if (album.pathEntity != null) {
      try {
        final rel = await album.pathEntity!.relativePathAsync;
        if (rel != null && rel.isNotEmpty && rel.startsWith('/')) {
          await _mediaService.deleteDirectory(rel);
        }
      } catch (_) {}
    }
    _albums.removeAt(idx);
    notifyListeners();
    return true;
  }

  Future<bool> deleteDirectoryPath(String directoryPath) async {
    final allowed = await verifyStoragePermissionForAction();
    if (!allowed) return false;
    final ok = await _mediaService.deleteDirectory(directoryPath);
    if (ok) {
      _discoveredDirectories.removeWhere((d) => d.path == directoryPath);
      _excludedDirectoryPaths.remove(_normalizeAlbumPath(directoryPath));
      _excludedAlbumPaths.remove(_normalizeAlbumPath(directoryPath));
      _persistVisibilitySets();
      notifyListeners();
    }
    return ok;
  }

  void togglePinAlbum(String albumId) {
    final idx = _albums.indexWhere((a) => a.id == albumId);
    if (idx == -1) return;
    _albums[idx] = _albums[idx].copyWith(isPinned: !_albums[idx].isPinned);
    _persistPinnedAlbums();
    notifyListeners();
  }

  void _persistPinnedAlbums() {
    _preferences?.setStringList(
      'albums.pinnedIds',
      _albums
          .where((album) => album.isPinned)
          .map((album) => album.id)
          .toList(),
    );
  }

  Future<void> hideAlbum(String albumId) async {
    final idx = _albums.indexWhere((a) => a.id == albumId);
    if (idx == -1) return;
    final album = _albums[idx];
    _hiddenAlbumIds.add(album.id);
    final path = await _albumPath(album);
    if (path != null) _hiddenAlbumPaths.add(path);
    _albums[idx] = album.copyWith(isHidden: true);
    _persistVisibilitySets();
    notifyListeners();
  }

  Future<void> unhideAlbum(String albumId) async {
    final idx = _albums.indexWhere((a) => a.id == albumId);
    final album = idx == -1 ? null : _albums[idx];
    _hiddenAlbumIds.remove(albumId);
    if (album != null) {
      final path = await _albumPath(album);
      if (path != null) _hiddenAlbumPaths.remove(path);
      _albums[idx] = album.copyWith(isHidden: false);
    }
    _persistVisibilitySets();
    notifyListeners();
  }

  Future<void> restoreExcludedDirectory(String path) async {
    final normalized = _normalizeAlbumPath(path);
    _excludedDirectoryPaths.remove(normalized);
    _excludedAlbumPaths.remove(normalized);
    for (final album in _albums) {
      final albumPath = await _albumPath(album);
      if (albumPath == normalized) {
        _excludedAlbumIds.remove(album.id);
      }
    }
    _persistVisibilitySets();
    await loadDeviceMedia();
    await discoverDeviceDirectories();
  }

  Future<void> excludeAlbum(String albumId) async {
    final idx = _albums.indexWhere((a) => a.id == albumId);
    if (idx == -1) return;
    final album = _albums[idx];
    _excludedAlbumIds.add(album.id);
    final path = await _albumPath(album);
    if (path != null) {
      _excludedAlbumPaths.add(path);
      _excludedDirectoryPaths.add(path);
    }
    _albums[idx] = album.copyWith(isExcluded: true);
    _persistVisibilitySets();
    notifyListeners();
  }

  void _persistVisibilitySets() {
    _preferences?.setStringList('hiddenAlbumIds', _hiddenAlbumIds.toList());
    _preferences?.setStringList('hiddenAlbumPaths', _hiddenAlbumPaths.toList());
    _preferences?.setStringList('excludedAlbumIds', _excludedAlbumIds.toList());
    _preferences?.setStringList(
      'excludedAlbumPaths',
      _excludedAlbumPaths.toList(),
    );
    _preferences?.setStringList(
      'directories.excluded',
      _excludedDirectoryPaths.toList(),
    );
  }

  void hideMediaItems(String albumId, Set<String> mediaIds) {
    final idx = _albums.indexWhere((a) => a.id == albumId);
    if (idx == -1) return;
    final album = _albums[idx];
    final updatedItems = album.items
        .map(
          (item) =>
              mediaIds.contains(item.id) ? item.copyWith(isHidden: true) : item,
        )
        .toList();
    _albums[idx] = album.copyWith(
      items: updatedItems,
      displayItemCount: updatedItems.where((item) => !item.isHidden).length,
    );
    final hidden = <String>{
      ...?_preferences?.getStringList('hidden.media.$albumId'),
      ...mediaIds,
    };
    _preferences?.setStringList('hidden.media.$albumId', hidden.toList());
    _pruneEmptyContainers();
    notifyListeners();
  }

  void _pruneEmptyContainers() {
    final next = <AlbumItem>[];
    for (final album in _albums) {
      if (!album.isGroup) {
        if (album.displayItemCount > 0 ||
            album.items.any((item) => !item.isHidden)) {
          next.add(album);
        }
        continue;
      }
      final children = album.groupedAlbums
          .where(
            (child) =>
                child.displayItemCount > 0 ||
                child.items.any((item) => !item.isHidden),
          )
          .toList();
      if (children.isEmpty) continue;
      next.add(
        album.copyWith(
          groupedAlbums: children,
          displayItemCount: children.fold<int>(
            0,
            (total, child) => total + child.displayItemCount,
          ),
        ),
      );
    }
    _albums
      ..clear()
      ..addAll(next);
  }

  void setShowHiddenItems(bool enabled) {
    _settings = _settings.copyWith(showHiddenItems: enabled);
    _preferences?.setBool('settings.showHiddenItems', enabled);
    notifyListeners();
  }

  void changeAlbumCover(String albumId, MediaItem cover) {
    final idx = _albums.indexWhere((a) => a.id == albumId);
    if (idx == -1) return;
    _albums[idx] = _albums[idx].copyWith(
      customCover: cover,
      coverAsset: cover.assetEntity,
      customCoverAssetId: cover.id,
      clearCachedCoverPath: true,
    );
    _preferences?.setString('cover.$albumId', cover.id);
    _persistAlbumSnapshot();
    notifyListeners();
  }

  void resetAlbumCover(String albumId) {
    final idx = _albums.indexWhere((a) => a.id == albumId);
    if (idx == -1) return;
    final album = _albums[idx];
    _albums[idx] = album.copyWith(
      clearCustomCover: true,
      clearCoverAsset: true,
      clearCustomCoverAssetId: true,
      clearCachedCoverPath: true,
      coverAsset: album.items.firstOrNull?.assetEntity,
    );
    _preferences?.remove('cover.$albumId');
    _persistAlbumSnapshot();
    notifyListeners();
  }

  void toggleMediaFavorite(String albumId, String mediaId) {
    final albumIdx = _albums.indexWhere((a) => a.id == albumId);
    if (albumIdx == -1) return;
    final album = _albums[albumIdx];
    final updatedItems = album.items.map((item) {
      if (item.id == mediaId) {
        return item.copyWith(isFavorite: !item.isFavorite);
      }
      return item;
    }).toList();

    _albums[albumIdx] = album.copyWith(items: updatedItems);
    notifyListeners();
  }

  void toggleFavoriteItems(String albumId, Set<String> mediaIds) {
    final albumIdx = _albums.indexWhere((a) => a.id == albumId);
    if (albumIdx == -1) return;
    final album = _albums[albumIdx];
    final targets = album.items.where((m) => mediaIds.contains(m.id)).toList();
    final allAlreadyFav =
        targets.isNotEmpty && targets.every((m) => m.isFavorite);

    final updatedItems = album.items.map((item) {
      if (mediaIds.contains(item.id)) {
        return item.copyWith(isFavorite: !allAlreadyFav);
      }
      return item;
    }).toList();

    _albums[albumIdx] = album.copyWith(items: updatedItems);
    notifyListeners();
  }

  void renameMediaItem(String albumId, String mediaId, String newTitle) {
    final trimmed = newTitle.trim();
    if (trimmed.isEmpty) return;
    final albumIdx = _albums.indexWhere((a) => a.id == albumId);
    if (albumIdx == -1) return;
    final album = _albums[albumIdx];
    final target = album.items.where((m) => m.id == mediaId).firstOrNull;
    if (target == null) return;

    final existingExt = extractMediaExtension(target);
    final safeBase = stripFilenameExtension(trimmed);
    final finalName = existingExt.isNotEmpty
        ? '$safeBase$existingExt'
        : safeBase;

    if (_mediaService is PhotoManagerMediaService) {
      _mediaService.renameAssetFile(target, finalName);
    }

    final updatedItems = album.items.map((item) {
      if (item.id == mediaId) {
        return item.copyWith(title: finalName);
      }
      return item;
    }).toList();
    _albums[albumIdx] = album.copyWith(items: updatedItems);
    notifyListeners();
    unawaited(
      FileActivityNotifications.instance.notify(
        'File renamed',
        'Renamed "${target.title}" to "$finalName"',
      ),
    );
  }

  static String extractMediaExtension(MediaItem item) {
    final title = item.title.trim();
    final dotIdx = title.lastIndexOf('.');
    if (dotIdx > 0 && dotIdx < title.length - 1) {
      final ext = title.substring(dotIdx);
      if (ext.length <= 6 && RegExp(r'^\.[a-zA-Z0-9]+$').hasMatch(ext)) {
        return ext;
      }
    }
    final assetTitle = item.assetEntity?.title?.trim() ?? '';
    final aDot = assetTitle.lastIndexOf('.');
    if (aDot > 0 && aDot < assetTitle.length - 1) {
      final ext = assetTitle.substring(aDot);
      if (ext.length <= 6 && RegExp(r'^\.[a-zA-Z0-9]+$').hasMatch(ext)) {
        return ext;
      }
    }
    final mime = (item.assetEntity?.mimeType ?? '').toLowerCase();
    if (mime.contains('png')) return '.png';
    if (mime.contains('webp')) return '.webp';
    if (mime.contains('gif') || item.isGif) return '.gif';
    if (mime.contains('heic')) return '.heic';
    if (mime.contains('mp4') || item.isVideo) return '.mp4';
    if (mime.contains('jpeg') || mime.contains('jpg')) return '.jpg';
    return '';
  }

  static String stripFilenameExtension(String title) {
    final dot = title.lastIndexOf('.');
    if (dot > 0 && dot < title.length - 1) return title.substring(0, dot);
    return title;
  }

  static String extractMediaBaseTitle(MediaItem item) =>
      stripFilenameExtension(item.title.trim());

  static String formatBatchIndex(int index, int totalCount, int startIndex) {
    final maxNum = startIndex + totalCount - 1;
    final padWidth = math.max(3, maxNum.toString().length);
    return index.toString().padLeft(padWidth, '0');
  }

  static String buildIndexedFilename(
    String baseName,
    int sequenceNumber,
    int totalCount,
    int startIndex,
    String extension,
  ) {
    final trimmedBase = baseName.trim();
    final padded = formatBatchIndex(sequenceNumber, totalCount, startIndex);
    final separator = (trimmedBase.endsWith('_') || trimmedBase.endsWith('-'))
        ? ''
        : '_';
    return '$trimmedBase$separator$padded$extension';
  }

  Future<BatchRenameResult> renameMediaItemsBatch(
    String albumId,
    List<String> orderedMediaIds,
    String baseName, {
    int startIndex = 1,
  }) async {
    final cleanBase = baseName.trim();
    if (cleanBase.isEmpty || orderedMediaIds.isEmpty) {
      return BatchRenameResult(
        renamedCount: 0,
        skippedCount: 0,
        firstPreview: '',
        lastPreview: '',
      );
    }

    final albumIdx = _albums.indexWhere((a) => a.id == albumId);
    if (albumIdx == -1) {
      return BatchRenameResult(
        renamedCount: 0,
        skippedCount: orderedMediaIds.length,
        firstPreview: '',
        lastPreview: '',
      );
    }

    final album = _albums[albumIdx];
    final selectedSet = orderedMediaIds.toSet();
    final usedNames = <String>{
      for (final item in album.items)
        if (!selectedSet.contains(item.id)) item.title.toLowerCase(),
    };

    final itemsById = <String, MediaItem>{
      for (final item in album.items) item.id: item,
    };

    final newNames = <String, String>{};
    int seq = startIndex;
    int renamedCount = 0;
    int skippedCount = 0;
    String? firstPreview;
    String? lastPreview;

    for (final id in orderedMediaIds) {
      final item = itemsById[id];
      if (item == null) {
        skippedCount++;
        continue;
      }
      final ext = extractMediaExtension(item);
      String candidate = buildIndexedFilename(
        cleanBase,
        seq,
        orderedMediaIds.length,
        startIndex,
        ext,
      );
      int collisionGuard = 0;
      while (usedNames.contains(candidate.toLowerCase()) &&
          collisionGuard < 500) {
        collisionGuard++;
        candidate = buildIndexedFilename(
          '${cleanBase}_$collisionGuard',
          seq,
          orderedMediaIds.length,
          startIndex,
          ext,
        );
      }

      if (usedNames.contains(candidate.toLowerCase())) {
        skippedCount++;
        seq++;
        continue;
      }

      if (_mediaService is PhotoManagerMediaService) {
        final ok = await _mediaService.renameAssetFile(item, candidate);
        if (!ok) {
          // Try a conflict-safe suffix if a file with that name exists on disk
          final alt = buildIndexedFilename(
            '${cleanBase}_dup',
            seq,
            orderedMediaIds.length,
            startIndex,
            ext,
          );
          final okAlt = await _mediaService.renameAssetFile(item, alt);
          if (!okAlt) {
            skippedCount++;
            seq++;
            continue;
          }
          candidate = alt;
        }
      }

      usedNames.add(candidate.toLowerCase());
      newNames[id] = candidate;
      firstPreview ??= candidate;
      lastPreview = candidate;
      renamedCount++;
      seq++;
    }

    if (newNames.isNotEmpty) {
      final latestIdx = _albums.indexWhere((a) => a.id == albumId);
      if (latestIdx != -1) {
        final current = _albums[latestIdx];
        final updatedItems = current.items.map((item) {
          final updatedTitle = newNames[item.id];
          return updatedTitle != null
              ? item.copyWith(title: updatedTitle)
              : item;
        }).toList();
        _albums[latestIdx] = current.copyWith(items: updatedItems);
        notifyListeners();
      }
    }

    return BatchRenameResult(
      renamedCount: renamedCount,
      skippedCount: skippedCount,
      firstPreview: firstPreview ?? '',
      lastPreview: lastPreview ?? '',
    );
  }

  Future<void> moveItemsToAlbum(
    String sourceAlbumId,
    Set<String> mediaIds,
    String targetAlbumId,
  ) async {
    if (sourceAlbumId == targetAlbumId) return;
    final srcIdx = _albums.indexWhere((a) => a.id == sourceAlbumId);
    final dstIdx = _albums.indexWhere((a) => a.id == targetAlbumId);
    if (srcIdx == -1 || dstIdx == -1) return;

    final src = _albums[srcIdx];
    final dst = _albums[dstIdx];
    final moving = src.items.where((m) => mediaIds.contains(m.id)).toList();
    if (moving.isEmpty) return;
    final transferTitle = 'Moving to "${dst.title}"';
    transferProgress.value = TransferProgress(transferTitle, 0, moving.length);
    unawaited(
      FileActivityNotifications.instance.showProgress(
        progress: 0,
        total: moving.length,
      ),
    );
    for (var index = 0; index < moving.length; index++) {
      await _mediaService.moveAssetsToAlbum([moving[index]], dst);
      _updateTransferProgress(transferTitle, index + 1, moving.length);
    }

    final remaining = src.items.where((m) => !mediaIds.contains(m.id)).toList();
    _albums[srcIdx] = src.copyWith(
      items: remaining,
      displayItemCount: (src.displayItemCount - moving.length).clamp(0, 999999),
    );
    _albums[dstIdx] = dst.copyWith(
      items: [
        ...moving.map((m) => m.copyWith(sourceAlbumId: targetAlbumId)),
        ...dst.items,
      ],
      displayItemCount: dst.displayItemCount + moving.length,
    );
    _pruneEmptyContainers();
    _finishTransferProgress(transferTitle, moving.length);
    notifyListeners();
    unawaited(
      FileActivityNotifications.instance.finishProgress(
        'Moved ${moving.length} items to "${dst.title}"',
      ),
    );
  }

  Future<void> copyItemsToAlbum(
    String sourceAlbumId,
    Set<String> mediaIds,
    String targetAlbumId,
  ) async {
    final srcIdx = _albums.indexWhere((a) => a.id == sourceAlbumId);
    final dstIdx = _albums.indexWhere((a) => a.id == targetAlbumId);
    if (srcIdx == -1 || dstIdx == -1) return;

    final src = _albums[srcIdx];
    final dst = _albums[dstIdx];
    final copying = src.items.where((m) => mediaIds.contains(m.id)).toList();
    if (copying.isEmpty) return;
    final transferTitle = 'Copying to "${dst.title}"';
    transferProgress.value = TransferProgress(transferTitle, 0, copying.length);
    unawaited(
      FileActivityNotifications.instance.showProgress(
        progress: 0,
        total: copying.length,
      ),
    );
    for (var index = 0; index < copying.length; index++) {
      await _mediaService.copyAssetsToAlbum([copying[index]], dst);
      _updateTransferProgress(transferTitle, index + 1, copying.length);
    }

    final copies = copying
        .map(
          (m) => MediaItem(
            id: '${m.id}_copy_${DateTime.now().microsecondsSinceEpoch}',
            title: m.title,
            dateLabel: m.dateLabel,
            monthYear: m.monthYear,
            palette: m.palette,
            artVariant: m.artVariant,
            isVideo: m.isVideo,
            isGif: m.isGif,
            durationLabel: m.durationLabel,
            isFavorite: m.isFavorite,
            aspectRatio: m.aspectRatio,
            assetEntity: m.assetEntity,
            sourceAlbumId: targetAlbumId,
            sizeLabel: m.sizeLabel,
          ),
        )
        .toList();

    _albums[dstIdx] = dst.copyWith(
      items: [...copies, ...dst.items],
      displayItemCount: dst.displayItemCount + copies.length,
    );
    _finishTransferProgress(transferTitle, copying.length);
    notifyListeners();
    unawaited(
      FileActivityNotifications.instance.finishProgress(
        'Copied ${copying.length} items to "${dst.title}"',
      ),
    );
  }

  void moveItemsToVault(String albumId, Set<String> mediaIds) {
    final idx = _albums.indexWhere((a) => a.id == albumId);
    if (idx == -1) return;
    final album = _albums[idx];
    final moving = album.items
        .where((m) => mediaIds.contains(m.id))
        .map((m) => m.copyWith(sourceAlbumId: albumId))
        .toList();
    if (moving.isEmpty) return;

    _vaultItems.insertAll(0, moving);
    final remaining = album.items
        .where((m) => !mediaIds.contains(m.id))
        .toList();
    _albums[idx] = album.copyWith(
      items: remaining,
      displayItemCount: (album.displayItemCount - moving.length).clamp(
        0,
        999999,
      ),
    );
    _pruneEmptyContainers();
    notifyListeners();
  }

  void restoreFromVault(Set<String> mediaIds) {
    final restoring = _vaultItems
        .where((m) => mediaIds.contains(m.id))
        .toList();
    if (restoring.isEmpty) return;
    _vaultItems.removeWhere((m) => mediaIds.contains(m.id));
    for (final item in restoring) {
      final targetId = item.sourceAlbumId;
      final idx = targetId == null
          ? (_albums.isNotEmpty ? 0 : -1)
          : _albums.indexWhere((a) => a.id == targetId);
      if (idx != -1) {
        final album = _albums[idx];
        _albums[idx] = album.copyWith(
          items: [item, ...album.items],
          displayItemCount: album.displayItemCount + 1,
        );
      }
    }
    notifyListeners();
  }

  Future<bool> permanentlyDeleteVaultItems(Set<String> mediaIds) async {
    final allowed = await verifyStoragePermissionForAction();
    if (!allowed) return false;
    final targets = _vaultItems
        .where((item) => mediaIds.contains(item.id))
        .toList();
    if (targets.isEmpty) return false;
    await _mediaService.deleteAssetsPermanently(targets);
    _vaultItems.removeWhere((item) => mediaIds.contains(item.id));
    notifyListeners();
    return true;
  }

  Future<bool> moveItemsToTrash(String albumId, Set<String> mediaIds) async {
    final allowed = await verifyStoragePermissionForAction();
    if (!allowed) return false;

    final idx = _albums.indexWhere((a) => a.id == albumId);
    if (idx == -1) return false;
    final album = _albums[idx];
    final moving = album.items
        .where((m) => mediaIds.contains(m.id))
        .map((m) => m.copyWith(sourceAlbumId: albumId))
        .toList();
    if (moving.isEmpty) return false;

    await _mediaService.moveAssetsToTrash(moving);
    _trashItems.insertAll(0, moving);
    final remaining = album.items
        .where((m) => !mediaIds.contains(m.id))
        .toList();
    _albums[idx] = album.copyWith(
      items: remaining,
      displayItemCount: (album.displayItemCount - moving.length).clamp(
        0,
        999999,
      ),
    );
    _pruneEmptyContainers();
    notifyListeners();
    return true;
  }

  Future<void> restoreTrashItem(String mediaId) async {
    await restoreTrashItems({mediaId});
  }

  Future<void> restoreTrashItems(Set<String> mediaIds) async {
    final restoring = _trashItems
        .where((m) => mediaIds.contains(m.id))
        .toList();
    if (restoring.isEmpty) return;

    await _mediaService.restoreAssetsFromTrash(restoring);
    _trashItems.removeWhere((m) => mediaIds.contains(m.id));
    for (final item in restoring) {
      final targetId = item.sourceAlbumId;
      final idx = targetId == null
          ? (_albums.isNotEmpty ? 0 : -1)
          : _albums.indexWhere((a) => a.id == targetId);
      if (idx != -1) {
        final album = _albums[idx];
        _albums[idx] = album.copyWith(
          items: [item, ...album.items],
          displayItemCount: album.displayItemCount + 1,
        );
      }
    }
    notifyListeners();
  }

  Future<bool> permanentlyDeleteTrashItems(Set<String> mediaIds) async {
    final allowed = await verifyStoragePermissionForAction();
    if (!allowed) return false;
    final targets = _trashItems.where((m) => mediaIds.contains(m.id)).toList();
    if (targets.isEmpty) return false;
    await _mediaService.deleteAssetsPermanently(targets);
    _trashItems.removeWhere((m) => mediaIds.contains(m.id));
    notifyListeners();
    return true;
  }

  Future<bool> emptyTrash() async {
    final allowed = await verifyStoragePermissionForAction();
    if (!allowed) return false;
    await _mediaService.deleteAssetsPermanently(_trashItems);
    _trashItems.clear();
    notifyListeners();
    return true;
  }

  Future<void> shareItems(List<MediaItem> items) async {
    await _mediaService.shareItems(items);
    if (items.isNotEmpty)
      unawaited(
        FileActivityNotifications.instance.notify(
          'File shared',
          items.length == 1
              ? 'Shared "${items.first.title}"'
              : 'Shared ${items.length} items',
        ),
      );
  }

  final ValueNotifier<TransferProgress?> transferProgress = ValueNotifier(null);
  bool transferMinimized = false;
  void minimizeTransfer() {
    transferMinimized = true;
    notifyListeners();
  }

  void expandTransfer() {
    transferMinimized = false;
    notifyListeners();
  }

  void _finishTransferProgress(String title, int total) {
    transferProgress.value = TransferProgress(title, total, total);
    unawaited(
      FileActivityNotifications.instance.showProgress(
        progress: total,
        total: total,
      ),
    );
    Future<void>.delayed(const Duration(milliseconds: 500), () {
      if (transferProgress.value?.total == total &&
          transferProgress.value?.title == title) {
        transferProgress.value = null;
        transferMinimized = false;
        notifyListeners();
      }
    });
  }

  void _updateTransferProgress(String title, int completed, int total) {
    transferProgress.value = TransferProgress(title, completed, total);
    unawaited(
      FileActivityNotifications.instance.showProgress(
        progress: completed,
        total: total,
      ),
    );
  }

  String mediaDescription(String mediaId) =>
      _preferences?.getString('media.description.$mediaId') ?? '';

  String mediaLocation(String mediaId) =>
      _preferences?.getString('media.location.$mediaId') ?? '';

  void setMediaLocation(String mediaId, String location) {
    final value = location.trim();
    if (value.isEmpty) {
      _preferences?.remove('media.location.$mediaId');
    } else {
      _preferences?.setString('media.location.$mediaId', value);
    }
    notifyListeners();
  }

  void setMediaDescription(String mediaId, String description) {
    final value = description.trim();
    if (value.isEmpty) {
      _preferences?.remove('media.description.$mediaId');
    } else {
      _preferences?.setString('media.description.$mediaId', value);
    }
    notifyListeners();
  }

  DateTime? mediaDateOverride(String mediaId) {
    final raw = _preferences?.getString('media.date.$mediaId');
    if (raw == null) return null;
    return DateTime.tryParse(raw);
  }

  Future<void> setMediaDateOverride(
    String mediaId,
    DateTime date, {
    String? path,
  }) async {
    _preferences?.setString('media.date.$mediaId', date.toIso8601String());
    if (path != null && path.isNotEmpty) {
      try {
        await _fontChannel.invokeMethod<void>('updateMediaDate', {
          'path': path,
          'timestamp': date.millisecondsSinceEpoch,
        });
      } catch (_) {}
    }
    notifyListeners();
  }

  Future<void> useMediaAs(MediaItem item) async {
    final file = await item.assetEntity?.file;
    if (file == null) return;
    try {
      await _fontChannel.invokeMethod<void>('useAs', {'path': file.path});
    } catch (_) {}
  }

  Future<void> discoverDeviceDirectories() async {
    _isDiscoveringDirectories = true;
    notifyListeners();
    try {
      final dirs = await _mediaService.discoverDirectories();
      _discoveredDirectories
        ..clear()
        ..addAll(
          dirs.map(
            (d) => d.copyWith(
              isExcluded: _excludedDirectoryPaths.contains(
                _normalizeAlbumPath(d.path),
              ),
            ),
          ),
        );
    } finally {
      _isDiscoveringDirectories = false;
      notifyListeners();
    }
  }

  Future<void> toggleDirectoryExcluded(String path) async {
    final normalized = _normalizeAlbumPath(path);
    final nowExcluded = !_excludedDirectoryPaths.contains(normalized);
    if (nowExcluded) {
      _excludedDirectoryPaths.add(normalized);
      _excludedAlbumPaths.add(normalized);
    } else {
      _excludedDirectoryPaths.remove(normalized);
      _excludedAlbumPaths.remove(normalized);
    }
    for (final album in _albums) {
      final albumPath = await _albumPath(album);
      if (albumPath != normalized) continue;
      if (nowExcluded) {
        _excludedAlbumIds.add(album.id);
      } else {
        _excludedAlbumIds.remove(album.id);
      }
    }
    String? dirName;
    for (var i = 0; i < _discoveredDirectories.length; i++) {
      final d = _discoveredDirectories[i];
      if (_normalizeAlbumPath(d.path) == normalized) {
        dirName = d.name.toLowerCase();
        _discoveredDirectories[i] = d.copyWith(isExcluded: nowExcluded);
      }
    }
    final pathSegment = path
        .split('/')
        .where((s) => s.isNotEmpty)
        .lastOrNull
        ?.toLowerCase();
    for (var i = 0; i < _albums.length; i++) {
      final album = _albums[i];
      final titleLower = album.title.toLowerCase();
      if ((dirName != null && titleLower == dirName) ||
          (pathSegment != null && titleLower == pathSegment)) {
        _albums[i] = album.copyWith(isExcluded: nowExcluded);
      }
    }
    _persistVisibilitySets();
    notifyListeners();
  }

  // Settings mutators
  void setThemeOption(AppThemeOption option) {
    _settings = _settings.copyWith(themeOption: option);
    if (_preferences != null) {
      unawaited(
        _preferences!.setString('settings.theme', option.name).then((_) {}),
      );
    }
    notifyListeners();
  }

  void setAccentColor(Color color) {
    _settings = _settings.copyWith(accentColor: color);
    _preferences?.setInt('settings.accentColor', color.toARGB32());
    notifyListeners();
  }

  void setAmoledPitchBlack(bool enabled) {
    _settings = _settings.copyWith(amoledPitchBlack: enabled);
    notifyListeners();
  }

  void setMaterialYouDynamic(bool enabled) {
    _settings = _settings.copyWith(materialYouDynamic: enabled);
    notifyListeners();
  }

  void setAppFont(String font) {
    if (font.startsWith('Custom:')) {
      final name = font.substring('Custom:'.length).trim();
      final imported = _importedFonts.firstWhere(
        (entry) => entry['name'] == name,
        orElse: () => const <String, String>{},
      );
      final path = imported['path'];
      if (path == null && _settings.customFontPath == null) return;
      _settings = _settings.copyWith(
        appFont: font,
        customFontName: name,
        customFontPath: path ?? _settings.customFontPath,
      );
    } else {
      _settings = _settings.copyWith(appFont: font);
    }
    _preferences?.setString('settings.appFont', font);
    notifyListeners();
  }

  Future<bool> pickAndApplyCustomFont() async {
    try {
      final result = await _fontChannel.invokeMapMethod<String, dynamic>(
        'pickFontFile',
      );
      final path = result?['path'] as String?;
      final name = result?['name'] as String?;
      if (path == null || name == null) return false;
      final bytes = await File(path).readAsBytes();
      final data = ByteData.sublistView(Uint8List.fromList(bytes));
      final loader = FontLoader(_uploadedFontFamily)
        ..addFont(Future.value(data));
      await loader.load();
      _settings = _settings.copyWith(
        appFont: 'Custom: $name',
        customFontName: name,
        customFontPath: path,
      );
      await _preferences?.setString('settings.appFont', 'Custom: $name');
      await _preferences?.setString('settings.customFontName', name);
      await _preferences?.setString('settings.customFontPath', path);
      _importedFonts.removeWhere((entry) => entry['path'] == path);
      _importedFonts.add({'name': name, 'path': path});
      await _preferences?.setStringList(
        'settings.importedFonts',
        _importedFonts
            .map((entry) => '${entry['name']}\t${entry['path']}')
            .toList(),
      );
      notifyListeners();
      return true;
    } catch (_) {
      return false;
    }
  }

  void resetToSystemFont() {
    _settings = _settings.copyWith(
      appFont: 'System Default',
      clearCustomFont: true,
    );
    _preferences?.setString('settings.appFont', 'System Default');
    _preferences?.remove('settings.customFontName');
    _preferences?.remove('settings.customFontPath');
    notifyListeners();
  }

  String get uploadedFontFamily => _uploadedFontFamily;

  void setRememberScrollPosition(bool enabled) {
    _settings = _settings.copyWith(rememberScrollPosition: enabled);
    _preferences?.setBool('settings.rememberScrollPosition', enabled);
    if (!enabled) {
      _tabScrollOffsets.clear();
      _albumViewMemories.clear();
      _preferences?.remove('scroll.settings');
    }
    notifyListeners();
  }

  void setGridColumns(int columns) {
    final clamped = columns < 1 ? 1 : columns;
    if (_settings.gridColumns == clamped) return;
    _settings = _settings.copyWith(gridColumns: clamped);
    notifyListeners();
  }

  void setShowMediaBadges(bool show) {
    _settings = _settings.copyWith(showMediaBadges: show);
    notifyListeners();
  }

  void setCarouselEnabled(bool enabled) {
    _settings = _settings.copyWith(carouselEnabled: enabled);
    notifyListeners();
  }

  void setOmnidirectionalSelection(bool enabled) {
    if (_settings.omnidirectionalSelection == enabled) return;
    _settings = _settings.copyWith(omnidirectionalSelection: enabled);
    _preferences?.setBool('settings.omnidirectionalSelection', enabled);
    notifyListeners();
  }

  void setGestureZoneWidth(double width) {
    final clamped = width.clamp(0.10, 0.40).toDouble();
    if ((_settings.gestureZoneWidth - clamped).abs() < 0.001) return;
    _settings = _settings.copyWith(gestureZoneWidth: clamped);
    _preferences?.setDouble('settings.gestureZoneWidth', clamped);
    notifyListeners();
  }

  void setGestureZoneHeight(double height) {
    final clamped = height.clamp(0.20, 0.90).toDouble();
    if ((_settings.gestureZoneHeight - clamped).abs() < 0.001) return;
    _settings = _settings.copyWith(gestureZoneHeight: clamped);
    _preferences?.setDouble('settings.gestureZoneHeight', clamped);
    notifyListeners();
  }

  void setStartVideosMuted(bool muted) {
    _settings = _settings.copyWith(startVideosMuted: muted);
    notifyListeners();
  }

  void setSlideshowIntervalSeconds(int seconds) {
    final clamped = seconds.clamp(1, 30);
    if (_settings.slideshowIntervalSeconds == clamped) return;
    _settings = _settings.copyWith(slideshowIntervalSeconds: clamped);
    _preferences?.setInt('settings.slideshowIntervalSeconds', clamped);
    notifyListeners();
  }

  void setSlideshowShuffle(bool shuffle) {
    if (_settings.slideshowShuffle == shuffle) return;
    _settings = _settings.copyWith(slideshowShuffle: shuffle);
    _preferences?.setBool('settings.slideshowShuffle', shuffle);
    notifyListeners();
  }

  void setSlideshowFade(bool fade) {
    if (_settings.slideshowFade == fade) return;
    _settings = _settings.copyWith(slideshowFade: fade);
    _preferences?.setBool('settings.slideshowFade', fade);
    notifyListeners();
  }

  void setSlideshowTransition(SlideshowTransition transition) {
    _settings = _settings.copyWith(
      slideshowTransition: transition,
      slideshowFade: transition == SlideshowTransition.fade,
    );
    _preferences?.setString('settings.slideshowTransition', transition.name);
    _preferences?.setBool(
      'settings.slideshowFade',
      transition == SlideshowTransition.fade,
    );
    notifyListeners();
  }

  void setSlideshowLoop(bool loop) {
    _settings = _settings.copyWith(slideshowLoop: loop);
    _preferences?.setBool('settings.slideshowLoop', loop);
    notifyListeners();
  }

  void toggleNavTabVisibility(MainNavTab tab) {
    if (tab == MainNavTab.albums) return; // Always keep Albums accessible
    final next = {..._settings.visibleNavTabs};
    if (next.contains(tab)) {
      if (next.length > 1) next.remove(tab);
    } else {
      next.add(tab);
    }
    _settings = _settings.copyWith(visibleNavTabs: next);
    notifyListeners();
  }

  void setAppLanguage(String lang) {
    _settings = _settings.copyWith(appLanguage: lang);
    notifyListeners();
  }

  void setAutoPlayVideos(bool autoPlay) {
    _settings = _settings.copyWith(autoPlayVideos: autoPlay);
    notifyListeners();
  }

  void setTrashAutoDelete(TrashAutoDeleteOption option) {
    _settings = _settings.copyWith(trashAutoDelete: option);
    notifyListeners();
  }

  void enableAutoCopy(String folderPath) {
    _settings = _settings.copyWith(
      autoCopyFolder: folderPath,
      autoCopyEnabled: true,
    );
    notifyListeners();
  }

  void disableAutoCopy() {
    _settings = _settings.copyWith(
      clearAutoCopyFolder: true,
      autoCopyEnabled: false,
    );
    notifyListeners();
  }

  Future<void> clearCache() async {
    await _mediaService.clearCache();
    _settings = _settings.copyWith(cacheSizeMb: 0.0);
    notifyListeners();
  }

  String exportSettingsJson() {
    final payload = {
      'app': 'Solarium Gallery',
      'version': '1.0.0',
      'theme': _settings.themeOption.name,
      'accent':
          '#${_settings.accentColor.toARGB32().toRadixString(16).substring(2).toUpperCase()}',
      'amoledPitchBlack': _settings.amoledPitchBlack,
      'materialYouDynamic': _settings.materialYouDynamic,
      'appFont': _settings.appFont,
      'customFontName': _settings.customFontName,
      'rememberScrollPosition': _settings.rememberScrollPosition,
      'showHiddenItems': _settings.showHiddenItems,
      'gridColumns': _settings.gridColumns,
      'showMediaBadges': _settings.showMediaBadges,
      'carouselEnabled': _settings.carouselEnabled,
      'omnidirectionalSelection': _settings.omnidirectionalSelection,
      'startVideosMuted': _settings.startVideosMuted,
      'slideshowIntervalSeconds': _settings.slideshowIntervalSeconds,
      'slideshowShuffle': _settings.slideshowShuffle,
      'slideshowFade': _settings.slideshowFade,
      'slideshowTransition': _settings.slideshowTransition.name,
      'slideshowLoop': _settings.slideshowLoop,
      'language': _settings.appLanguage,
      'autoPlayVideos': _settings.autoPlayVideos,
      'trashAutoDelete': _settings.trashAutoDelete.name,
      'pinnedAlbums': _albums
          .where((a) => a.isPinned)
          .map((a) => a.title)
          .toList(),
      'albumOrder': _albums.map((a) => a.id).toList(),
    };
    return const JsonEncoder.withIndent('  ').convert(payload);
  }

  void restoreDefaultLayout() {
    _settings = const AppSettings();
    _albumSortMode = AlbumSortMode.custom;
    _sortAscending = true;
    notifyListeners();
  }

  Future<void> _loadPersistedState() {
    return _persistenceLoad ??= _readPersistedState();
  }

  Future<void> _readPersistedState() async {
    _preferences = await SharedPreferences.getInstance();
    final prefs = _preferences!;
    await _restoreDiskAlbumSnapshot();
    final savedSortMode = prefs.getString('albums.sortMode');
    _albumSortMode = AlbumSortMode.values.firstWhere(
      (mode) => mode.name == savedSortMode,
      orElse: () => AlbumSortMode.custom,
    );
    _sortAscending = prefs.getBool('albums.sortAscending') ?? true;
    _customAlbumOrderIds =
        prefs.getStringList('albums.customOrderIds') ?? <String>[];
    _customAlbumOrderPaths =
        (prefs.getStringList('albums.customOrderPaths') ?? <String>[])
            .map(_normalizeAlbumPath)
            .toList();
    _restoreAlbumSnapshot(prefs.getString('albums.snapshot'));
    if (_albumSortMode == AlbumSortMode.custom && _albums.isNotEmpty) {
      final ordered = _applyPersistedAlbumOrder(_albums, const {});
      _albums
        ..clear()
        ..addAll(ordered);
    }
    final savedNavigationOrder = prefs.getStringList(
      'settings.navigationOrder',
    );
    final decodedNavigationOrder = savedNavigationOrder == null
        ? <MainNavTab>[]
        : [
            for (final name in savedNavigationOrder)
              for (final tab in MainNavTab.values)
                if (tab.name == name) tab,
          ];
    final navigationOrder = decodedNavigationOrder.isEmpty
        ? null
        : [
            ...decodedNavigationOrder,
            for (final tab in MainNavTab.values)
              if (!decodedNavigationOrder.contains(tab)) tab,
          ];
    _excludedDirectoryPaths
      ..clear()
      ..addAll(
        (prefs.getStringList('directories.excluded') ?? const <String>[]).map(
          _normalizeAlbumPath,
        ),
      );
    _hiddenAlbumIds
      ..clear()
      ..addAll(prefs.getStringList('hiddenAlbumIds') ?? const <String>[]);
    _hiddenAlbumPaths
      ..clear()
      ..addAll(
        (prefs.getStringList('hiddenAlbumPaths') ?? const <String>[]).map(
          _normalizeAlbumPath,
        ),
      );
    _excludedAlbumIds
      ..clear()
      ..addAll(prefs.getStringList('excludedAlbumIds') ?? const <String>[]);
    _excludedAlbumPaths
      ..clear()
      ..addAll(
        (prefs.getStringList('excludedAlbumPaths') ?? const <String>[]).map(
          _normalizeAlbumPath,
        ),
      );
    _persistedExploreIds =
        prefs.getStringList('explore.snapshot.ids') ?? <String>[];
    _importedFonts
      ..clear()
      ..addAll(
        (prefs.getStringList('settings.importedFonts') ?? const <String>[])
            .map((entry) {
              final separator = entry.indexOf('\t');
              if (separator <= 0 || separator >= entry.length - 1) {
                return <String, String>{};
              }
              return {
                'name': entry.substring(0, separator),
                'path': entry.substring(separator + 1),
              };
            })
            .where((entry) => entry.isNotEmpty),
      );
    _settings = _settings.copyWith(
      rememberScrollPosition:
          prefs.getBool('settings.rememberScrollPosition') ?? true,
      showHiddenItems: prefs.getBool('settings.showHiddenItems') ?? false,
      accentColor: prefs.getInt('settings.accentColor') == null
          ? null
          : Color(prefs.getInt('settings.accentColor')!),
      appFont: prefs.getString('settings.appFont'),
      customFontName: prefs.getString('settings.customFontName'),
      customFontPath: prefs.getString('settings.customFontPath'),
      slideshowShuffle: prefs.getBool('settings.slideshowShuffle'),
      slideshowFade: prefs.getBool('settings.slideshowFade'),
      slideshowIntervalSeconds: prefs.getInt(
        'settings.slideshowIntervalSeconds',
      ),
      slideshowTransition: SlideshowTransition.values.firstWhere(
        (value) =>
            value.name == prefs.getString('settings.slideshowTransition'),
        orElse: () => prefs.getBool('settings.slideshowFade') == true
            ? SlideshowTransition.fade
            : SlideshowTransition.none,
      ),
      slideshowLoop: prefs.getBool('settings.slideshowLoop'),
      themeOption: AppThemeOption.values.firstWhere(
        (value) => value.name == prefs.getString('settings.theme'),
        orElse: () => AppThemeOption.dark,
      ),
      omnidirectionalSelection:
          prefs.getBool('settings.omnidirectionalSelection') ?? false,
      gestureZoneWidth: prefs.getDouble('settings.gestureZoneWidth') ?? 0.25,
      gestureZoneHeight: prefs.getDouble('settings.gestureZoneHeight') ?? 0.90,
      vaultProtectionEnabled:
          prefs.getBool('settings.vaultProtectionEnabled') ?? false,
      vaultPin: prefs.getString('settings.vaultPin'),
      navigationOrder: navigationOrder,
    );
    final savedActiveTab = prefs.getString('settings.activeTab');
    _activeTab = MainNavTab.values.firstWhere(
      (value) => value.name == savedActiveTab,
      orElse: () => MainNavTab.albums,
    );
    _albumGridColumns = (prefs.getInt('layout.albumColumns') ?? 4).clamp(1, 10);
    _exploreGridColumns = (prefs.getInt('layout.exploreColumns') ?? 4).clamp(
      1,
      10,
    );
    await _loadPersistedCustomFont();
    for (final tab in MainNavTab.values) {
      final value = prefs.getDouble('scroll.tab.${tab.name}');
      if (value != null) _tabScrollOffsets[tab] = value;
    }
    _settingsScrollOffset = prefs.getDouble('scroll.settings') ?? 0.0;
    _showNavigationHint =
        !(prefs.getBool('settings.navigationHintDismissed') ?? false);
    _seedExploreSnapshot();
    if (!_settings.rememberScrollPosition) return;
    for (final key in prefs.getKeys().where(
      (key) => key.startsWith('scroll.album.') && key.endsWith('.json'),
    )) {
      final albumId = key.substring(13, key.length - 5);
      final raw = prefs.getString(key);
      if (raw == null) continue;
      try {
        final json = jsonDecode(raw) as Map<String, dynamic>;
        _albumViewMemories[albumId] = AlbumViewMemory(
          scrollOffset: (json['scrollOffset'] as num?)?.toDouble() ?? 0,
          isMosaicMode: json['isMosaicMode'] as bool? ?? true,
          viewerIndex: (json['viewerIndex'] as num?)?.toInt() ?? 0,
          viewerUri: json['viewerUri'] as String?,
        );
      } catch (_) {}
    }
  }

  void _persistAlbumSnapshot() {
    final snapshot = _albums
        .where((album) => !album.isGroup)
        .map(
          (album) => {
            'id': album.id,
            'name': album.title,
            'title': album.title,
            'assetCount': album.displayItemCount,
            'count': album.displayItemCount,
            'totalBytes': (album.sizeBytesMb * 1000000).round(),
            'size': album.displaySize,
            'sizeBytesMb': album.sizeBytesMb,
            'dateRange': album.dateRange,
            'latestDate': album.latestDate,
            'coverStyle': album.coverStyle,
            'coverPalette': album.coverPalette
                .map((color) => color.toARGB32())
                .toList(),
            'hasPhotos': album.hasPhotos,
            'hasVideos': album.hasVideos,
            'isVideoAlbum': album.isVideoAlbum,
            'isPinned': album.isPinned,
            'customCoverAssetId': album.customCoverAssetId,
          },
        )
        .toList();
    if (_preferences != null) {
      unawaited(
        _preferences!
            .setString('albums.snapshot', jsonEncode(snapshot))
            .then((_) {}),
      );
    }
    unawaited(_writeDiskAlbumSnapshot(snapshot));
  }

  Future<void> _writeDiskAlbumSnapshot(
    List<Map<String, Object?>> snapshot,
  ) async {
    try {
      final support = await getApplicationSupportDirectory();
      final directory = Directory('${support.path}/startup_covers');
      await directory.create(recursive: true);
      final enriched = <Map<String, Object?>>[];
      for (final album in _albums.where((album) => !album.isGroup)) {
        final cover = album.customCoverAssetId != null
            ? (album.customCover?.assetEntity ?? album.coverAsset)
            : album.coverAsset ??
                  album.items
                      .cast<MediaItem?>()
                      .firstWhere(
                        (item) => item?.assetEntity != null,
                        orElse: () => null,
                      )
                      ?.assetEntity;
        String? coverPath = album.cachedCoverPath;
        if (cover != null &&
            (coverPath == null || !File(coverPath).existsSync())) {
          final bytes = await cover.thumbnailDataWithSize(
            const ThumbnailSize.square(200),
            quality: 82,
          );
          if (bytes != null) {
            coverPath = '${directory.path}/${album.id}.jpg';
            await File(coverPath).writeAsBytes(bytes, flush: true);
          }
        }
        final albumIndex = _albums.indexWhere((item) => item.id == album.id);
        if (albumIndex != -1 &&
            coverPath != _albums[albumIndex].cachedCoverPath) {
          _albums[albumIndex] = _albums[albumIndex].copyWith(
            cachedCoverPath: coverPath,
          );
        }
        final base = snapshot.firstWhere(
          (entry) => entry['id'] == album.id,
          orElse: () => <String, Object?>{'id': album.id, 'title': album.title},
        );
        enriched.add({
          ...base,
          'customCoverAssetId': album.customCoverAssetId,
          'resolvedCoverFilePath': coverPath,
        });
      }
      await File('${support.path}/albums_cache.json')
          .writeAsString(jsonEncode(enriched), flush: true);
    } catch (_) {
      // Disk snapshots are an optimization; MediaStore remains authoritative.
    }
  }

  Future<void> _restoreDiskAlbumSnapshot() async {
    try {
      final support = await getApplicationSupportDirectory();
      final file = File('${support.path}/albums_cache.json');
      if (!await file.exists() || _albums.isNotEmpty) return;
      _albums.addAll(decodeAlbumCache(await file.readAsString()));
    } catch (_) {}
  }

  void _restoreAlbumSnapshot(String? raw) {
    if (raw == null || raw.isEmpty || _albums.isNotEmpty) return;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return;
      for (final entry in decoded) {
        if (entry is! Map) continue;
        final palette = (entry['coverPalette'] as List?)
            ?.whereType<num>()
            .map((value) => Color(value.toInt()))
            .toList();
        _albums.add(
          AlbumItem(
            id: entry['id'] as String? ?? '',
            title: entry['title'] as String? ?? 'Album',
            displayItemCount: (entry['count'] as num?)?.toInt() ?? 0,
            displaySize: entry['size'] as String? ?? '',
            sizeBytesMb: (entry['sizeBytesMb'] as num?)?.toDouble() ?? 0,
            dateRange: entry['dateRange'] as String? ?? '',
            latestDate: entry['latestDate'] as String? ?? '',
            coverStyle: (entry['coverStyle'] as num?)?.toInt() ?? 0,
            coverPalette: palette ?? const [Color(0xFF5E4A8A)],
            items: const [],
            hasPhotos: entry['hasPhotos'] as bool? ?? true,
            hasVideos: entry['hasVideos'] as bool? ?? false,
            isVideoAlbum: entry['isVideoAlbum'] as bool? ?? false,
            isPinned: entry['isPinned'] as bool? ?? false,
          ),
        );
      }
    } catch (_) {
      _albums.clear();
    }
  }

  void _persistAlbumMemory(String albumId, AlbumViewMemory memory) {
    _preferences?.setString(
      'scroll.album.$albumId.json',
      jsonEncode({
        'scrollOffset': memory.scrollOffset,
        'isMosaicMode': memory.isMosaicMode,
        'viewerIndex': memory.viewerIndex,
        'viewerUri': memory.viewerUri,
      }),
    );
  }

  Future<void> _loadPersistedCustomFont() async {
    final path = _settings.customFontPath;
    if (path == null) return;
    if (!await File(path).exists()) {
      _settings = _settings.copyWith(
        appFont: 'System Default',
        clearCustomFont: true,
      );
      await _preferences?.remove('settings.appFont');
      await _preferences?.remove('settings.customFontName');
      await _preferences?.remove('settings.customFontPath');
      return;
    }
    try {
      final bytes = await File(path).readAsBytes();
      final data = ByteData.sublistView(Uint8List.fromList(bytes));
      await (FontLoader(
        _uploadedFontFamily,
      )..addFont(Future.value(data))).load();
    } catch (_) {
      _settings = _settings.copyWith(
        appFont: 'System Default',
        clearCustomFont: true,
      );
      await _preferences?.remove('settings.appFont');
      await _preferences?.remove('settings.customFontName');
      await _preferences?.remove('settings.customFontPath');
    }
  }

  @override
  void dispose() {
    _mediaSessionChannel.setMethodCallHandler(null);
    _mediaSessionSyncTimer?.cancel();
    unawaited(_activeVideoController?.dispose());
    transferProgress.dispose();
    super.dispose();
  }
}
