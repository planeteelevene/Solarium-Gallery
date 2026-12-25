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

import '../l10n/solarium_strings.dart';
import '../models/gallery_models.dart';
import '../services/device_media_service.dart';
import '../services/file_activity_notifications.dart';
import '../theme/solarium_theme.dart';
import '../utils/search_matcher.dart';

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
      relativePath: entry['relativePath'] as String?,
      cachedCoverPath:
          entry['resolvedCoverFilePath'] as String? ??
          entry['coverPath'] as String? ??
          entry['coverOverridePath'] as String?,
      coverOverridePath: entry['coverOverridePath'] as String?,
      customCoverAssetId: entry['customCoverAssetId'] as String?,
      isCustomCoverLocked:
          entry['isCustomCoverLocked'] as bool? ??
          (((entry['customCoverAssetId'] as String?)?.isNotEmpty ?? false) ||
              ((entry['coverOverridePath'] as String?)?.isNotEmpty ?? false)),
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
  final List<TrashAlbumGroup> _trashAlbumGroups = [];
  final List<MediaItem> _vaultItems;
  final List<VaultAlbumGroup> _vaultAlbumGroups = [];
  final List<DiscoveredDirectory> _discoveredDirectories = [];
  final Set<String> _loadingAlbumIds = <String>{};
  final Set<String> _excludedDirectoryPaths = <String>{};
  final Set<String> _hiddenAlbumIds = <String>{};
  final Set<String> _hiddenAlbumPaths = <String>{};
  final Set<String> _excludedAlbumIds = <String>{};
  final Set<String> _excludedAlbumPaths = <String>{};
  final Map<String, ({String name, String path, int mediaCount})>
  _excludedFolderMeta =
      <String, ({String name, String path, int mediaCount})>{};

  AppSettings _settings = const AppSettings();
  AlbumFilter _albumFilter = AlbumFilter.photoAlbums;
  AlbumSortMode _albumSortMode = AlbumSortMode.name;
  bool _sortAscending = true;
  List<String> _customAlbumOrderIds = <String>[];
  static const defaultVideoButtonOrder = <String>[
    'back',
    'prev',
    'rewind',
    'play',
    'forward',
    'next',
    'more',
  ];
  static const defaultVideoUtilityOrder = <String>[
    'speed',
    'loop',
    'bgplay',
    'pip',
    'rotate',
    'lock',
  ];
  List<String> _videoButtonOrder = defaultVideoButtonOrder;
  List<String> _videoUtilityOrder = defaultVideoUtilityOrder;
  static const maxViewerShortcuts = 2;
  List<String> _viewerShortcuts = const <String>[];
  List<String> get viewerShortcuts => _viewerShortcuts;

  void toggleViewerShortcut(String id) {
    final next = [..._viewerShortcuts];
    if (!next.remove(id)) {
      next.add(id);
      while (next.length > maxViewerShortcuts) {
        next.removeAt(0);
      }
    }
    _viewerShortcuts = next;
    _preferences?.setStringList('settings.viewerShortcuts', next);
    notifyListeners();
  }

  void resetViewerShortcuts() {
    _viewerShortcuts = const <String>[];
    _preferences?.remove('settings.viewerShortcuts');
    notifyListeners();
  }

  List<String> get videoButtonOrder => _videoButtonOrder;
  List<String> get videoUtilityOrder => _videoUtilityOrder;

  static List<String> _sanitizeOrder(List<String>? saved, List<String> base) {
    final result = (saved ?? const <String>[]).where(base.contains);
    final unique = <String>[];
    for (final id in result) {
      if (!unique.contains(id)) unique.add(id);
    }
    for (final id in base) {
      if (!unique.contains(id)) unique.add(id);
    }
    return unique;
  }

  void setVideoButtonOrder(List<String> order) {
    _videoButtonOrder = _sanitizeOrder(order, defaultVideoButtonOrder);
    _preferences?.setStringList('settings.videoButtonOrder', _videoButtonOrder);
    notifyListeners();
  }

  void setVideoUtilityOrder(List<String> order) {
    _videoUtilityOrder = _sanitizeOrder(order, defaultVideoUtilityOrder);
    _preferences?.setStringList(
      'settings.videoUtilityOrder',
      _videoUtilityOrder,
    );
    notifyListeners();
  }

  void resetVideoButtonLayout() {
    setVideoButtonOrder(defaultVideoButtonOrder);
    setVideoUtilityOrder(defaultVideoUtilityOrder);
  }

  List<String> _customAlbumOrderPaths = <String>[];
  int _albumGridColumns = 3;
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
  final List<AlbumItem> _userCreatedFolders = <AlbumItem>[];
  final Map<String, String> _customAlbumTitles = <String, String>{};
  final Map<String, String> _customMediaTitles = <String, String>{};
  final Map<String, Set<String>> _albumTitleAliases = <String, Set<String>>{};
  final Map<String, Set<String>> _mediaTitleAliases = <String, Set<String>>{};
  final Map<String, AssetEntity> _lockedCoverAssets = <String, AssetEntity>{};
  final Map<String, MediaItem> _lockedCoverItems = <String, MediaItem>{};
  final Map<String, String> _pendingMissingLockedCovers = <String, String>{};
  bool _isDisposed = false;
  bool _verifyingLockedCovers = false;
  bool _showNavigationHint = true;
  bool _mediaObserverStarted = false;
  Timer? _mediaChangeDebounce;
  bool _isRefreshingMedia = false;
  DateTime? _suppressMediaRefreshUntil;
  SharedPreferences? _preferences;
  Future<void>? _persistenceLoad;
  final List<Map<String, String>> _importedFonts = <Map<String, String>>[];
  final Set<String> _loadedFontFamilies = <String>{};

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
  int _activeVideoGeneration = 0;
  bool _isSwitchingVideo = false;
  bool _isBackgroundPlayEnabled = false;
  Timer? _mediaSessionSyncTimer;
  VoidCallback? _activeViewerOpener;
  String? _cachedMediaSessionArtworkId;
  Uint8List? _cachedMediaSessionArtwork;

  VideoPlayerController? get activeVideoController => _activeVideoController;
  List<MediaItem> get activeVideoItems =>
      List<MediaItem>.unmodifiable(_activeVideoItems);
  int get activeVideoIndex => _activeVideoIndex;
  bool get isSwitchingVideo => _isSwitchingVideo;
  bool get hasPreviousActiveVideo =>
      _activeVideoItems.length > 1 && _activeVideoIndex > 0;
  bool get hasNextActiveVideo =>
      _activeVideoItems.length > 1 &&
      _activeVideoIndex < _activeVideoItems.length - 1;
  String get activeVideoAlbumTitle => _activeVideoAlbumTitle;
  MediaItem? get activeVideoItem =>
      _activeVideoItems.isEmpty ? null : _activeVideoItems[_activeVideoIndex];
  bool get isBackgroundPlayEnabled => _isBackgroundPlayEnabled;

  @visibleForTesting
  void setActiveVideoForTest(
    VideoPlayerController? player,
    List<MediaItem> items, {
    int index = 0,
    String albumTitle = 'Videos',
  }) {
    _activeVideoController = player;
    _activeVideoItems = items;
    _activeVideoIndex = index;
    _activeVideoAlbumTitle = albumTitle;
  }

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
    final generation = ++_activeVideoGeneration;
    // Update active queue metadata immediately so the mini bar stays visible
    // showing the target video while the old surface detaches cleanly.
    _activeVideoItems = playable;
    _activeVideoAlbumTitle = albumTitle;
    _activeVideoIndex = safeIndex;
    _isSwitchingVideo = true;

    // Detach, pause, and dispose the previous controller BEFORE initializing
    // the new decoder so limited hardware MediaCodec instances never deadlock
    // or leave stale/grey frames stuck on screen.
    final old = _activeVideoController;
    _activeVideoController = null;
    notifyListeners();
    if (old != null) {
      try {
        await old.pause();
      } catch (_) {}
      try {
        await old.dispose();
      } catch (_) {}
    }

    if (generation != _activeVideoGeneration) return null;
    final assetFile = await playable[safeIndex].assetEntity!.file;
    if (assetFile == null || generation != _activeVideoGeneration) {
      if (generation == _activeVideoGeneration) {
        _isSwitchingVideo = false;
        notifyListeners();
      }
      return null;
    }

    final lowerPath = assetFile.path.toLowerCase();
    // VP9/WebM software decoders hand the texture path padded buffers, which
    // shows up as a green strip; a native surface view renders them correctly.
    final preferPlatformView =
        lowerPath.endsWith('.webm') || lowerPath.endsWith('.mkv');

    VideoPlayerController? player;
    Future<VideoPlayerController?> createAndInit(VideoViewType viewType) async {
      final ctrl = VideoPlayerController.file(
        assetFile,
        viewType: viewType,
        videoPlayerOptions: VideoPlayerOptions(
          allowBackgroundPlayback: true,
          mixWithOthers: false,
        ),
      );
      try {
        await ctrl.initialize();
        return ctrl;
      } catch (_) {
        try {
          await ctrl.dispose();
        } catch (_) {}
        return null;
      }
    }

    player = await createAndInit(
      preferPlatformView ? VideoViewType.platformView : VideoViewType.textureView,
    );
    // Fallback to native platformView if hardware textureView initialization
    // glitches during rapid switching.
    if (player == null &&
        !preferPlatformView &&
        generation == _activeVideoGeneration) {
      player = await createAndInit(VideoViewType.platformView);
    }

    if (player == null) {
      if (generation == _activeVideoGeneration) {
        _isSwitchingVideo = false;
        notifyListeners();
      }
      return null;
    }
    if (generation != _activeVideoGeneration) {
      try {
        await player.dispose();
      } catch (_) {}
      return null;
    }
    final activePlayer = player;
    final attachedSmartEnhance = await _attachNativeSmartEnhance(
      activePlayer.playerId,
      _settings.videoSmartEnhance,
    );
    if (attachedSmartEnhance) {
      _nativeSmartEnhancePlayerId = activePlayer.playerId;
    }

    try {
      var loopRestartInFlight = false;
      var lastObservedPos = Duration.zero;
      var stallTicks = 0;
      Future<void> checkLoopBoundary() async {
        final value = activePlayer.value;
        if (!value.isInitialized || !value.isLooping || loopRestartInFlight) {
          return;
        }
        final duration = value.duration;
        if (duration <= Duration.zero) return;
        // Avoid hammering Pigeon/AudioTrack IPC 4x/sec in the middle of movies.
        final remaining = duration - value.position;
        if (!value.isCompleted && remaining > const Duration(seconds: 3)) {
          return;
        }
        final pos = await activePlayer.position ?? value.position;
        final nearEnd =
            value.isCompleted ||
            pos >= duration - const Duration(milliseconds: 350);
        final stalledNearEnd =
            !value.isPlaying &&
            pos > Duration.zero &&
            pos >= duration - const Duration(milliseconds: 800);
        if (pos == lastObservedPos &&
            pos > Duration.zero &&
            pos >= duration - const Duration(milliseconds: 800)) {
          stallTicks++;
        } else {
          stallTicks = 0;
        }
        lastObservedPos = pos;
        if (nearEnd || stalledNearEnd || stallTicks >= 2) {
          loopRestartInFlight = true;
          stallTicks = 0;
          try {
            await activePlayer.seekTo(Duration.zero);
            if (activePlayer.value.isLooping) await activePlayer.play();
          } finally {
            loopRestartInFlight = false;
          }
        }
      }

      final loopWatchdog = Timer.periodic(const Duration(milliseconds: 250), (
        _,
      ) {
        if (_activeVideoController != activePlayer) return;
        unawaited(checkLoopBoundary());
      });
      activePlayer.addListener(() {
        if (_activeVideoController != activePlayer) {
          loopWatchdog.cancel();
          return;
        }
        if (!activePlayer.value.isLooping && activePlayer.value.isCompleted) {
          unawaited(_syncMediaSession());
        }
        unawaited(checkLoopBoundary());
      });
      await activePlayer.seekTo(Duration.zero);
      await activePlayer.setLooping(true);
      await activePlayer.play();
    } catch (_) {
      await activePlayer.dispose();
      if (generation == _activeVideoGeneration) {
        _isSwitchingVideo = false;
        notifyListeners();
      }
      return null;
    }

    if (generation != _activeVideoGeneration) {
      await activePlayer.dispose();
      return null;
    }
    _activeVideoController = activePlayer;
    _isSwitchingVideo = false;
    _startMediaSessionSync();
    await _syncMediaSession();
    notifyListeners();
    return activePlayer;
  }

  Future<void> stopActiveVideoPlayback() async {
    _activeVideoGeneration++;
    _isSwitchingVideo = false;
    _mediaSessionSyncTimer?.cancel();
    _mediaSessionSyncTimer = null;
    final player = _activeVideoController;
    final detachedPlayerId = player?.playerId;
    _activeVideoController = null;
    if (_nativeSmartEnhancePlayerId == detachedPlayerId) {
      _nativeSmartEnhancePlayerId = null;
    }
    _activeVideoItems = const <MediaItem>[];
    _activeVideoIndex = 0;
    _cachedMediaSessionArtworkId = null;
    _cachedMediaSessionArtwork = null;
    notifyListeners();
    if (detachedPlayerId != null) {
      unawaited(
        const MethodChannel('solarium/device_storage')
            .invokeMethod<bool>('detachVideoSmartEnhance', {
              'playerId': detachedPlayerId,
            })
            .catchError((_) => false),
      );
    }
    await player?.pause();
    await player?.dispose();
    await const MethodChannel('solarium/device_storage')
        .invokeMethod<void>('setBackgroundPlayback', {'enabled': false});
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
    if (!_isBackgroundPlayEnabled) return;
    if (player == null ||
        item == null ||
        item.assetEntity?.type != AssetType.video ||
        !player.value.isInitialized) {
      return;
    }
    final value = player.value;
    final concluded =
        !value.isLooping &&
        (value.isCompleted ||
            (value.duration > Duration.zero &&
                value.position >= value.duration &&
                !value.isPlaying));
    if (concluded) {
      await const MethodChannel('solarium/device_storage')
          .invokeMethod<void>('setBackgroundPlayback', {'enabled': false});
      return;
    }
    Uint8List? artwork;
    if (_cachedMediaSessionArtworkId == item.id) {
      artwork = _cachedMediaSessionArtwork;
    } else {
      try {
        artwork = await item.assetEntity?.thumbnailDataWithSize(
          const ThumbnailSize.square(512),
          quality: 88,
        );
      } catch (_) {}
      if (_activeVideoController != player || !player.value.isInitialized) {
        return;
      }
      _cachedMediaSessionArtworkId = item.id;
      _cachedMediaSessionArtwork = artwork;
    }
    if (_activeVideoController != player || !player.value.isInitialized) {
      return;
    }
    final liveValue = player.value;
    await _mediaSessionChannel.invokeMethod<void>('updatePlaybackState', {
      'title': item.title,
      'artist': _activeVideoAlbumTitle,
      'durationMs': liveValue.duration.inMilliseconds,
      'positionMs': liveValue.position.inMilliseconds,
      'playing': liveValue.isPlaying,
      'speed': liveValue.isPlaying ? liveValue.playbackSpeed : 0.0,
      'artwork': artwork,
    });
  }

  Future<void> toggleActiveVideoPlayPause() async {
    final player = _activeVideoController;
    if (player == null || !player.value.isInitialized) return;
    final val = player.value;
    final atEnd =
        val.isCompleted ||
        (val.duration > Duration.zero &&
            val.position >= val.duration - const Duration(milliseconds: 150));
    if (val.isPlaying && !atEnd) {
      await player.pause();
    } else {
      await _playPlayerHandlingEnd(player);
    }
    await _syncMediaSession();
    _safeNotify();
  }

  Future<void> _playPlayerHandlingEnd(VideoPlayerController? player) async {
    if (player == null || !player.value.isInitialized) return;
    final val = player.value;
    final atEnd =
        val.isCompleted ||
        (val.duration > Duration.zero &&
            val.position >= val.duration - const Duration(milliseconds: 150));
    if (atEnd && _activeVideoItems.isNotEmpty) {
      await switchActiveVideo(0);
      return;
    }
    await player.play();
  }

  Future<void> _handleMediaSessionCall(MethodCall call) async {
    final player = _activeVideoController;
    switch (call.method) {
      case 'onPlayPause':
        final val = player?.value;
        final atEnd =
            val != null &&
            (val.isCompleted ||
                (val.duration > Duration.zero &&
                    val.position >=
                        val.duration - const Duration(milliseconds: 150)));
        if (val?.isPlaying == true && !atEnd) {
          await player?.pause();
        } else {
          await _playPlayerHandlingEnd(player);
        }
        await _syncMediaSession();
        notifyListeners();
        break;
      case 'onPlay':
        await _playPlayerHandlingEnd(player);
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

  Future<bool> switchActiveVideo(int delta) async {
    if (_activeVideoItems.isEmpty) return false;
    final next = _activeVideoIndex + delta;
    if (next < 0 || next >= _activeVideoItems.length) return false;
    final items = _activeVideoItems;
    final title = _activeVideoAlbumTitle;
    await startActiveVideoPlayback(
      items: items,
      index: next,
      albumTitle: title,
    );
    return true;
  }

  Future<void> _switchActiveVideo(int delta) => switchActiveVideo(delta);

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
  int _typographyRevision = 0;
  int get typographyRevision => _typographyRevision;
  List<MediaItem> get trashItems => List.unmodifiable(_trashItems);
  List<TrashAlbumGroup> get trashAlbumGroups =>
      List.unmodifiable(_trashAlbumGroups);

  List<MediaItem> trashItemsForGroup(String trashBatchId) {
    TrashAlbumGroup? group;
    for (final g in _trashAlbumGroups) {
      if (g.trashBatchId == trashBatchId) {
        group = g;
        break;
      }
    }
    final idSet = group?.itemIds.toSet() ?? const <String>{};
    return _trashItems
        .where(
          (m) => m.trashBatchId == trashBatchId || idSet.contains(m.id),
        )
        .toList();
  }

  List<MediaItem> get looseTrashItems {
    if (_trashAlbumGroups.isEmpty) return List.unmodifiable(_trashItems);
    final groupedBatches = _trashAlbumGroups
        .map((g) => g.trashBatchId)
        .toSet();
    final groupedIds = <String>{};
    for (final g in _trashAlbumGroups) {
      groupedIds.addAll(g.itemIds);
    }
    return _trashItems
        .where(
          (m) =>
              (m.trashBatchId == null ||
                  !groupedBatches.contains(m.trashBatchId)) &&
              !groupedIds.contains(m.id),
        )
        .toList();
  }

  void _persistTrashAlbumGroups() {
    final prefs = _preferences;
    if (prefs == null) return;
    try {
      final encoded = jsonEncode(
        _trashAlbumGroups.map((g) => g.toJson()).toList(),
      );
      prefs.setString('gallery.trashAlbumGroups', encoded);
    } catch (_) {}
  }

  void _loadTrashAlbumGroups(SharedPreferences prefs) {
    final raw = prefs.getString('gallery.trashAlbumGroups');
    if (raw == null || raw.isEmpty) return;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        _trashAlbumGroups
          ..clear()
          ..addAll(
            decoded
                .whereType<Map>()
                .map(
                  (m) => TrashAlbumGroup.fromJson(
                    Map<String, dynamic>.from(m),
                  ),
                )
                .where((g) => g.trashBatchId.isNotEmpty),
          );
      }
    } catch (_) {}
  }

  void _pruneTrashAlbumGroups({Set<String>? removedItemIds}) {
    if (_trashAlbumGroups.isEmpty) return;
    var changed = false;
    final currentTrashIds = _trashItems.map((m) => m.id).toSet();
    for (var i = _trashAlbumGroups.length - 1; i >= 0; i--) {
      final g = _trashAlbumGroups[i];
      final nextIds = g.itemIds
          .where(
            (id) =>
                !(removedItemIds?.contains(id) ?? false) &&
                currentTrashIds.contains(id),
          )
          .toList();
      final hasBatchItems = _trashItems.any(
        (m) => m.trashBatchId == g.trashBatchId,
      );
      if (nextIds.isEmpty && !hasBatchItems) {
        _trashAlbumGroups.removeAt(i);
        changed = true;
      } else if (nextIds.length != g.itemIds.length) {
        _trashAlbumGroups[i] = g.copyWith(
          itemIds: nextIds,
          itemCount: nextIds.isNotEmpty ? nextIds.length : g.itemCount,
        );
        changed = true;
      }
    }
    if (changed) _persistTrashAlbumGroups();
  }

  List<MediaItem> get vaultItems => List.unmodifiable(_vaultItems);
  List<VaultAlbumGroup> get vaultAlbumGroups =>
      List.unmodifiable(_vaultAlbumGroups);

  List<MediaItem> vaultItemsForGroup(String vaultBatchId) {
    VaultAlbumGroup? group;
    for (final g in _vaultAlbumGroups) {
      if (g.vaultBatchId == vaultBatchId) {
        group = g;
        break;
      }
    }
    final idSet = group?.itemIds.toSet() ?? const <String>{};
    return _vaultItems
        .where(
          (m) => m.vaultBatchId == vaultBatchId || idSet.contains(m.id),
        )
        .toList();
  }

  List<MediaItem> get looseVaultItems {
    if (_vaultAlbumGroups.isEmpty) return List.unmodifiable(_vaultItems);
    final groupedBatches = _vaultAlbumGroups
        .map((g) => g.vaultBatchId)
        .toSet();
    final groupedIds = <String>{};
    for (final g in _vaultAlbumGroups) {
      groupedIds.addAll(g.itemIds);
    }
    return _vaultItems
        .where(
          (m) =>
              (m.vaultBatchId == null ||
                  !groupedBatches.contains(m.vaultBatchId)) &&
              !groupedIds.contains(m.id),
        )
        .toList();
  }

  void _persistVaultAlbumGroups() {
    final prefs = _preferences;
    if (prefs == null) return;
    try {
      final encoded = jsonEncode(
        _vaultAlbumGroups.map((g) => g.toJson()).toList(),
      );
      prefs.setString('gallery.vaultAlbumGroups', encoded);
    } catch (_) {}
  }

  void _loadVaultAlbumGroups(SharedPreferences prefs) {
    final raw = prefs.getString('gallery.vaultAlbumGroups');
    if (raw == null || raw.isEmpty) return;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        _vaultAlbumGroups
          ..clear()
          ..addAll(
            decoded
                .whereType<Map>()
                .map(
                  (m) => VaultAlbumGroup.fromJson(
                    Map<String, dynamic>.from(m),
                  ),
                )
                .where((g) => g.vaultBatchId.isNotEmpty),
          );
      }
    } catch (_) {}
    migrateLegacyVaultItems();
  }

  /// Automatically groups any legacy Vault items that carry `sourceAlbumId`
  /// metadata into a matching `VaultAlbumGroup` without wiping ungrouped items.
  void migrateLegacyVaultItems() {
    if (_vaultItems.isEmpty) return;
    final groupedBatches = _vaultAlbumGroups
        .map((g) => g.vaultBatchId)
        .toSet();
    final groupedIds = <String>{};
    for (final g in _vaultAlbumGroups) {
      groupedIds.addAll(g.itemIds);
    }
    final bySource = <String, List<MediaItem>>{};
    for (final item in _vaultItems) {
      final alreadyGrouped =
          (item.vaultBatchId != null &&
              groupedBatches.contains(item.vaultBatchId)) ||
          groupedIds.contains(item.id);
      if (alreadyGrouped) continue;
      final src = item.sourceAlbumId?.trim();
      if (src != null && src.isNotEmpty) {
        bySource.putIfAbsent(src, () => []).add(item);
      }
    }
    if (bySource.isEmpty) return;
    var changed = false;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    for (final entry in bySource.entries) {
      final srcId = entry.key;
      final items = entry.value;
      final album = findAlbumById(srcId);
      final title = album?.title ??
          srcId
              .replaceFirst(RegExp(r'^(folder:|custom_album_|custom_)'), '')
              .split('/')
              .where((s) => s.trim().isNotEmpty)
              .lastOrNull ??
          'Locked folder';
      final batchId = 'vault_legacy_${srcId.hashCode.abs()}';
      final existingIdx = _vaultAlbumGroups.indexWhere(
        (g) => g.vaultBatchId == batchId || g.originalAlbumId == srcId,
      );
      if (existingIdx != -1) {
        final g = _vaultAlbumGroups[existingIdx];
        final mergedIds = <String>{
          ...g.itemIds,
          ...items.map((m) => m.id),
        }.toList();
        _vaultAlbumGroups[existingIdx] = g.copyWith(
          itemIds: mergedIds,
          itemCount: mergedIds.length,
        );
      } else {
        _vaultAlbumGroups.add(
          VaultAlbumGroup(
            vaultBatchId: batchId,
            originalAlbumId: srcId,
            title: title,
            relativePath: album?.relativePath,
            coverPath: album?.coverOverridePath ?? album?.cachedCoverPath,
            coverAssetId: items.first.assetEntity?.id,
            itemCount: items.length,
            displaySize: '${items.length} items',
            sizeBytesMb: 0.0,
            lockedAtMs: nowMs,
            itemIds: items.map((m) => m.id).toList(),
          ),
        );
      }
      changed = true;
    }
    if (changed) {
      _persistVaultAlbumGroups();
      notifyListeners();
    }
  }

  void _pruneVaultAlbumGroups({Set<String>? removedItemIds}) {
    if (_vaultAlbumGroups.isEmpty) return;
    var changed = false;
    final currentVaultIds = _vaultItems.map((m) => m.id).toSet();
    for (var i = _vaultAlbumGroups.length - 1; i >= 0; i--) {
      final g = _vaultAlbumGroups[i];
      final nextIds = g.itemIds
          .where(
            (id) =>
                !(removedItemIds?.contains(id) ?? false) &&
                currentVaultIds.contains(id),
          )
          .toList();
      final hasBatchItems = _vaultItems.any(
        (m) => m.vaultBatchId == g.vaultBatchId,
      );
      if (nextIds.isEmpty && !hasBatchItems) {
        _vaultAlbumGroups.removeAt(i);
        changed = true;
      } else if (nextIds.length != g.itemIds.length) {
        _vaultAlbumGroups[i] = g.copyWith(
          itemIds: nextIds,
          itemCount: nextIds.isNotEmpty ? nextIds.length : g.itemCount,
        );
        changed = true;
      }
    }
    if (changed) _persistVaultAlbumGroups();
  }
  List<DiscoveredDirectory> get discoveredDirectories =>
      List.unmodifiable(_discoveredDirectories);
  List<DiscoveredDirectory> get excludedDirectories {
    final byNorm = <String, DiscoveredDirectory>{};
    for (final d in _discoveredDirectories) {
      final norm = _normalizeAlbumPath(d.path);
      if (norm.isEmpty) continue;
      if (d.isExcluded || _isPathExcluded(d.path)) {
        byNorm[norm] = d.isExcluded ? d : d.copyWith(isExcluded: true);
      }
    }
    void collectAlbumIfExcluded(AlbumItem album) {
      final rawPath = album.relativePath;
      final isExcl =
          album.isExcluded ||
          _excludedAlbumIds.contains(album.id) ||
          _isPathExcluded(rawPath);
      if (isExcl) {
        final fallbackPath = (rawPath != null && rawPath.trim().isNotEmpty)
            ? rawPath.trim()
            : album.title;
        final norm = _normalizeAlbumPath(fallbackPath);
        if (norm.isNotEmpty) {
          byNorm.putIfAbsent(
            norm,
            () => DiscoveredDirectory(
              name: album.title,
              path: fallbackPath,
              mediaCount: album.displayItemCount,
              isExcluded: true,
            ),
          );
        }
      }
      for (final child in album.groupedAlbums) {
        collectAlbumIfExcluded(child);
      }
    }

    for (final album in _albums) {
      collectAlbumIfExcluded(album);
    }
    for (final norm in <String>{
      ..._excludedDirectoryPaths,
      ..._excludedAlbumPaths,
    }) {
      if (norm.isEmpty || byNorm.containsKey(norm)) continue;
      final meta = _excludedFolderMeta[norm];
      final fallbackName =
          norm.split('/').where((s) => s.isNotEmpty).lastOrNull ?? 'Folder';
      byNorm[norm] = DiscoveredDirectory(
        name: meta?.name.isNotEmpty == true ? meta!.name : fallbackName,
        path: meta?.path.isNotEmpty == true ? meta!.path : norm,
        mediaCount: meta?.mediaCount ?? 0,
        isExcluded: true,
      );
    }
    final list = byNorm.values.toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return List.unmodifiable(list);
  }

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

  AlbumItem? findAlbumById(String albumId) {
    final direct = _albums.where((a) => a.id == albumId).firstOrNull;
    if (direct != null) return direct;
    AlbumItem? search(List<AlbumItem> list) {
      for (final item in list) {
        if (item.id == albumId) return item;
        if (item.groupedAlbums.isNotEmpty) {
          final nested = search(item.groupedAlbums);
          if (nested != null) return nested;
        }
      }
      return null;
    }

    return search(_albums) ?? search(visibleAlbums);
  }

  List<AlbumItem> get visibleAlbums => _visibleAlbumProjection(_albums);

  List<AlbumItem> get ignoredAlbums =>
      _albums.where((a) => a.isHidden || a.isExcluded).toList();

  List<MediaItem> get exploreMediaItems =>
      List.unmodifiable(_exploreMediaItems.take(_exploreVisibleCount));

  bool get isExploreConsolidating => _isConsolidatingExplore;

  bool get hasMoreExploreItems =>
      _exploreVisibleCount < _exploreMediaItems.length;

  static const Set<String> _standardRootDirs = <String>{
    'dcim',
    'pictures',
    'movies',
    'download',
    'downloads',
    'documents',
    'music',
    'podcasts',
    'audiobooks',
    'recordings',
    'alarms',
    'notifications',
    'ringtones',
    'android',
  };

  static String _normalizeAlbumPath(String path) {
    var norm = path
        .trim()
        .replaceAll('\\', '/')
        .replaceAll(RegExp(r'/+'), '/')
        .replaceFirst(RegExp(r'^/+'), '')
        .replaceFirst(RegExp(r'/+$'), '')
        .toLowerCase();
    norm = norm.replaceFirst(RegExp(r'^storage/emulated/\d+/'), '');
    norm = norm.replaceFirst(RegExp(r'^sdcard/'), '');
    return norm;
  }

  static String _cleanDisplayRelativePath(String path) {
    return path
        .trim()
        .replaceAll('\\', '/')
        .replaceAll(RegExp(r'/+'), '/')
        .replaceFirst(RegExp(r'^/+'), '')
        .replaceFirst(RegExp(r'/+$'), '')
        .replaceFirst(
          RegExp(r'^storage/emulated/\d+/', caseSensitive: false),
          '',
        )
        .replaceFirst(RegExp(r'^sdcard/', caseSensitive: false), '');
  }

  static ({String key, String title, String displayPath})? _nestedParentInfo(
    String? relativePath,
  ) {
    if (relativePath == null || relativePath.trim().isEmpty) return null;
    final cleaned = _cleanDisplayRelativePath(relativePath);
    final parts = cleaned.split('/').where((s) => s.isNotEmpty).toList();
    if (parts.length < 2) return null;
    final parentParts = parts.sublist(0, parts.length - 1);
    final parentLower = parentParts.map((p) => p.toLowerCase()).join('/');
    if (parentParts.length == 1 && _standardRootDirs.contains(parentLower)) {
      return null;
    }
    return (
      key: parentLower,
      title: parentParts.last,
      displayPath: parentParts.join('/'),
    );
  }

  bool _isPathExcluded(String? rawPath) {
    if (rawPath == null || rawPath.trim().isEmpty) return false;
    final norm = _normalizeAlbumPath(rawPath);
    if (norm.isEmpty) return false;
    for (final excluded in _excludedDirectoryPaths) {
      if (norm == excluded || norm.startsWith('$excluded/')) return true;
    }
    for (final excluded in _excludedAlbumPaths) {
      if (norm == excluded || norm.startsWith('$excluded/')) return true;
    }
    return false;
  }

  Future<String?> _albumPath(AlbumItem album) async {
    try {
      final path =
          (await album.pathEntity?.relativePathAsync)?.trim().isNotEmpty == true
          ? await album.pathEntity?.relativePathAsync
          : album.relativePath;
      if (path == null || path.trim().isEmpty) return null;
      return _normalizeAlbumPath(path);
    } catch (_) {
      if (album.relativePath != null && album.relativePath!.trim().isNotEmpty) {
        return _normalizeAlbumPath(album.relativePath!);
      }
      return null;
    }
  }

  bool _isPersistentlyHiddenOrExcluded(AlbumItem album) {
    return _hiddenAlbumIds.contains(album.id) ||
        _excludedAlbumIds.contains(album.id) ||
        album.isHidden ||
        album.isExcluded ||
        _isPathExcluded(album.relativePath);
  }

  static int _naturalCompare(String a, String b) {
    final re = RegExp(r'(\d+|\D+)');
    final ma = re.allMatches(a.toLowerCase()).map((m) => m.group(0)!).toList();
    final mb = re.allMatches(b.toLowerCase()).map((m) => m.group(0)!).toList();
    final len = math.min(ma.length, mb.length);
    for (var i = 0; i < len; i++) {
      final na = int.tryParse(ma[i]);
      final nb = int.tryParse(mb[i]);
      final cmp = (na != null && nb != null)
          ? na.compareTo(nb)
          : ma[i].compareTo(mb[i]);
      if (cmp != 0) return cmp;
    }
    return ma.length.compareTo(mb.length);
  }

  List<AlbumItem> _visibleAlbumProjection(Iterable<AlbumItem> source) {
    final flatOrManual = <AlbumItem>[];
    for (final album in source) {
      if (_isPersistentlyHiddenOrExcluded(album)) continue;
      if (!album.isGroup) {
        flatOrManual.add(album);
        continue;
      }
      final children = _visibleAlbumProjection(album.groupedAlbums);
      if (children.isEmpty) continue;
      flatOrManual.add(
        album.copyWith(
          groupedAlbums: children,
          displayItemCount: children.fold<int>(
            0,
            (total, child) => total + child.displayItemCount,
          ),
        ),
      );
    }

    // Group leaf subfolders that share a nested non-root parent directory
    // (for example, Show/Season 1, Show/Season 2, Show/Season 3) into a
    // hierarchical parent album group.
    final byNestedParent = <String, List<AlbumItem>>{};
    final parentMeta = <String, ({String title, String displayPath})>{};
    final pathToAlbum = <String, AlbumItem>{};
    for (final item in flatOrManual) {
      if (item.isGroup) continue;
      final rel = item.relativePath;
      if (rel != null && rel.trim().isNotEmpty) {
        pathToAlbum[_normalizeAlbumPath(rel)] = item;
      }
      final info = _nestedParentInfo(rel);
      if (info != null) {
        byNestedParent.putIfAbsent(info.key, () => <AlbumItem>[]).add(item);
        parentMeta[info.key] = (
          title: info.title,
          displayPath: info.displayPath,
        );
      }
    }

    final groupedParentKeys = <String>{
      for (final entry in byNestedParent.entries)
        if (entry.value.length >= 2 || pathToAlbum.containsKey(entry.key))
          entry.key,
    };
    if (groupedParentKeys.isEmpty) return flatOrManual;

    final emittedGroupKeys = <String>{};
    final groupedResult = <AlbumItem>[];
    for (final item in flatOrManual) {
      if (item.isGroup) {
        groupedResult.add(item);
        continue;
      }
      final itemNorm = item.relativePath != null
          ? _normalizeAlbumPath(item.relativePath!)
          : null;
      final info = _nestedParentInfo(item.relativePath);
      final targetParentKey =
          (itemNorm != null && groupedParentKeys.contains(itemNorm))
          ? itemNorm
          : (info != null && groupedParentKeys.contains(info.key))
          ? info.key
          : null;
      if (targetParentKey == null) {
        groupedResult.add(item);
        continue;
      }
      if (!emittedGroupKeys.add(targetParentKey)) continue;

      final groupId = 'dirgroup:$targetParentKey';
      if (_excludedAlbumIds.contains(groupId) ||
          _hiddenAlbumIds.contains(groupId) ||
          _isPathExcluded(targetParentKey)) {
        continue;
      }

      final members = <AlbumItem>[
        if (pathToAlbum[targetParentKey] != null) pathToAlbum[targetParentKey]!,
        ...byNestedParent[targetParentKey] ?? const <AlbumItem>[],
      ]..sort((a, b) => _naturalCompare(a.title, b.title));
      if (members.isEmpty) continue;

      final meta = parentMeta[targetParentKey];
      final customTitle = _customAlbumTitles[groupId];
      final groupTitle = (customTitle != null && customTitle.isNotEmpty)
          ? customTitle
          : (meta?.title ??
                pathToAlbum[targetParentKey]?.title ??
                members.first.title);
      final totalCount = members.fold<int>(
        0,
        (sum, m) => sum + m.displayItemCount,
      );
      final totalSizeMb = members.fold<double>(
        0,
        (sum, m) => sum + m.sizeBytesMb,
      );
      final firstLead = members.first;
      final groupLockedState = _readLockedCoverForId(groupId);
      final useGroupLock = groupLockedState.isLocked;
      final lockedAsset = useGroupLock && groupLockedState.coverId != null
          ? _lockedCoverAssets[groupLockedState.coverId!]
          : null;
      final lockedItem = useGroupLock && groupLockedState.coverId != null
          ? _lockedCoverItems[groupLockedState.coverId!]
          : null;
      groupedResult.add(
        AlbumItem(
          id: groupId,
          title: groupTitle,
          displayItemCount: totalCount,
          displaySize: totalSizeMb >= 1024
              ? '${(totalSizeMb / 1024).toStringAsFixed(1)} GB'
              : (totalSizeMb > 0 ? '${totalSizeMb.round()} MB' : ''),
          sizeBytesMb: totalSizeMb,
          dateRange: firstLead.dateRange,
          latestDate: firstLead.latestDate,
          coverStyle: firstLead.coverStyle,
          coverPalette: firstLead.coverPalette,
          items: const [],
          relativePath: meta?.displayPath ?? targetParentKey,
          hasPhotos: members.any((m) => m.hasPhotos),
          hasVideos: members.any((m) => m.hasVideos || m.isVideoAlbum),
          isVideoAlbum: members.every((m) => m.isVideoAlbum),
          isPinned: members.any((m) => m.isPinned),
          coverAsset: useGroupLock
              ? (lockedAsset ?? lockedItem?.assetEntity)
              : firstLead.coverAsset,
          photoCoverAsset: firstLead.photoCoverAsset,
          videoCoverAsset: firstLead.videoCoverAsset,
          cachedCoverPath: useGroupLock
              ? groupLockedState.overridePath
              : (firstLead.coverOverridePath ?? firstLead.cachedCoverPath),
          coverOverridePath: useGroupLock
              ? groupLockedState.overridePath
              : firstLead.coverOverridePath,
          customCoverAssetId: useGroupLock ? groupLockedState.coverId : null,
          customCover: useGroupLock ? lockedItem : null,
          isCustomCoverLocked: useGroupLock,
          groupedAlbums: members,
          hasLoadedAllItems: true,
        ),
      );
    }
    return groupedResult;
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
          final customTitle = _customMediaTitles[item.id];
          final effectiveTitle = (customTitle != null && customTitle.isNotEmpty)
              ? customTitle
              : null;
          final normalized = item.copyWith(
            sourceAlbumId: album.id,
            title: effectiveTitle,
          );
          byId[item.id] = normalized;
          records.add({
            'id': item.id,
            'date': item.assetEntity?.createDateTime.millisecondsSinceEpoch,
            'month': item.monthYear,
          });
          processed++;
          if (processed % 500 == 0) {
            await Future<void>.delayed(const Duration(milliseconds: 16));
            if (_isDisposed || generation != _exploreGeneration) return;
          }
        }
      }
      final sortedIds = await compute(_sortExploreRecordIds, records);
      if (_isDisposed || generation != _exploreGeneration) return;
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

  static const Duration _minLoadingDisplayDuration = Duration(
    milliseconds: 1400,
  );

  /// Checks cached permissions at startup and requests media permission once
  /// only if not yet authorized, avoiding repeated permission popups.
  Future<void> initializeOnStartup() async {
    final loadingWatch = Stopwatch()..start();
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

      _ensureMediaChangeObserver();
      await _fetchAlbumsInternal(loadingWatch: loadingWatch);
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
    unawaited(DeviceThumbnailCache.warmDiskBridge());
    await _loadPersistedState();
    unawaited(applyAppOrientation());
  }

  Future<void> loadDeviceMedia({bool forcePermissionPrompt = false}) async {
    final loadingWatch = Stopwatch()..start();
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

      _ensureMediaChangeObserver();
      await _fetchAlbumsInternal(loadingWatch: loadingWatch);
    } catch (e) {
      _loadStatus = MediaLoadStatus.error;
      _loadError = e.toString();
      notifyListeners();
    }
  }

  Future<void> _fetchAlbumsInternal({Stopwatch? loadingWatch}) async {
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
      final lockState = _readLockedCoverForId(album.id, fallback: cached);
      final savedCoverId = lockState.coverId;
      final isLocked = lockState.isLocked;
      final overridePath = lockState.overridePath;
      final path = await _albumPath(album);
      pathsById[album.id] = path;
      final hidden =
          _hiddenAlbumIds.contains(album.id) ||
          (path != null && _hiddenAlbumPaths.contains(path));
      final excluded =
          _excludedAlbumIds.contains(album.id) ||
          (path != null && _isPathExcluded(path));
      final customTitle = _customAlbumTitles[album.id];
      _recordAlbumAliases(album.id, [
        album.title,
        customTitle,
        path,
        album.relativePath,
        cached?.title,
      ], persist: false);
      // Never wipe already-loaded in-memory album items back to [] just
      // because the album count changed by 1+ items during a background refresh.
      // Instead keep cached items visible and mark pagination dirty so page 0
      // reconciles silently without an empty flash.
      final countUnchanged =
          cached != null && cached.displayItemCount == album.displayItemCount;
      final preserveItems = cached != null && cached.items.isNotEmpty;
      final savedCover = isLocked && savedCoverId != null
          ? (cached?.customCover ??
                _lockedCoverItems[savedCoverId] ??
                cached?.items.where((m) => m.id == savedCoverId).firstOrNull)
          : null;
      final resolvedLockedAsset = isLocked
          ? (savedCover?.assetEntity ??
                (savedCoverId != null
                    ? _lockedCoverAssets[savedCoverId]
                    : null) ??
                (cached?.isCustomCoverLocked == true
                    ? cached?.coverAsset
                    : null))
          : null;
      final baseItems = preserveItems ? cached.items : album.items;
      final effectiveItems = _customMediaTitles.isEmpty
          ? (preserveItems ? cached.items : null)
          : baseItems.map((item) {
              final overrideTitle = _customMediaTitles[item.id];
              if (overrideTitle == null ||
                  overrideTitle.isEmpty ||
                  overrideTitle == item.title) {
                return item;
              }
              return item.copyWith(title: overrideTitle);
            }).toList();
      syncedAlbums.add(
        album.copyWith(
          title: (customTitle != null && customTitle.isNotEmpty)
              ? customTitle
              : null,
          items: effectiveItems,
          hasLoadedAllItems: (preserveItems && countUnchanged)
              ? cached.hasLoadedAllItems
              : false,
          nextPageToLoad: (preserveItems && countUnchanged)
              ? cached.nextPageToLoad
              : 0,
          isHidden: hidden,
          isExcluded: excluded,
          isPinned: pinnedIds.contains(album.id),
          isCustomCoverLocked: isLocked,
          coverAsset: isLocked ? resolvedLockedAsset : null,
          clearCoverAsset: isLocked && resolvedLockedAsset == null,
          customCover: isLocked ? savedCover : null,
          clearCustomCover: isLocked && savedCover == null,
          relativePath: album.relativePath ?? cached?.relativePath,
          coverOverridePath: isLocked ? overridePath : null,
          cachedCoverPath: isLocked
              ? overridePath
              : cached?.cachedCoverPath,
          customCoverAssetId: isLocked ? savedCoverId : null,
        ),
      );
    }
    _mergeUserCreatedFolders(syncedAlbums, pinnedIds);
    _persistTitleAliases();
    final nextAlbums = _applyPersistedAlbumOrder(syncedAlbums, pathsById);
    final albumMetadataChanged = _albumMetadataChanged(
      previousAlbums,
      nextAlbums,
    );
    if (loadingWatch != null) {
      final remaining = _minLoadingDisplayDuration - loadingWatch.elapsed;
      if (remaining > Duration.zero) {
        await Future<void>.delayed(remaining);
      }
    }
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
    if (_focusedAlbumId != null) {
      // If the user opened an album during cold start before pathEntity
      // arrived from MediaStore, wake its load immediately (no scroll needed).
      unawaited(ensureAlbumItemsLoaded(_focusedAlbumId!, loadAllPages: true));
    }
    if (fetchedAlbums.isNotEmpty && _permissions.hasMediaAccess) {
      unawaited(_hydrateAndVerifyLockedCovers());
    }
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
          before.photoCount != after.photoCount ||
          before.videoCount != after.videoCount ||
          before.sizeBytesMb != after.sizeBytesMb ||
          before.customCoverAssetId != after.customCoverAssetId ||
          before.coverOverridePath != after.coverOverridePath ||
          before.isCustomCoverLocked != after.isCustomCoverLocked ||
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

  String? _focusedAlbumId;

  void setFocusedAlbum(String? albumId) {
    _focusedAlbumId = albumId;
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
        while (_focusedAlbumId != null) {
          await Future<void>.delayed(const Duration(milliseconds: 250));
        }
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
    if (_permissions.hasMediaAccess ||
        _permissions.fullStorageAccess ||
        _permissions.manageMediaGranted) {
      return true;
    }
    if (await _mediaService.canManageMedia()) {
      _permissions = _permissions.copyWith(manageMediaGranted: true);
      notifyListeners();
      return true;
    }
    final refreshed = await _mediaService.checkCachedPermissions();
    _permissions = refreshed;
    if (refreshed.hasMediaAccess ||
        refreshed.fullStorageAccess ||
        refreshed.manageMediaGranted) {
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

  Future<void> openManageMediaSettings() async {
    await _mediaService.requestManageMediaPermission();
    final snapshot = await _mediaService.checkCachedPermissions();
    _permissions = snapshot;
    notifyListeners();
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
      if (created == true) {
        final folderAlbum = AlbumItem(
          id: 'folder:$normalized',
          title: normalized,
          displayItemCount: 0,
          displaySize: '0 MB',
          sizeBytesMb: 0,
          dateRange: '',
          latestDate: 'Just created',
          coverStyle: _albums.length % 11,
          coverPalette: const [Color(0xFF4C8DFF), Color(0xFF1E1E28)],
          items: const [],
          hasPhotos: true,
          hasVideos: false,
          hasLoadedAllItems: true,
        );
        _registerUserCreatedFolder(folderAlbum);
      }
      return created == true;
    } on PlatformException {
      return false;
    }
  }

  bool _replaceAlbumById(
    List<AlbumItem> list,
    String targetId,
    AlbumItem Function(AlbumItem) transform,
  ) {
    for (var i = 0; i < list.length; i++) {
      final current = list[i];
      if (current.id == targetId) {
        list[i] = transform(current);
        return true;
      }
      if (current.isGroup && current.groupedAlbums.isNotEmpty) {
        final children = List<AlbumItem>.from(current.groupedAlbums);
        if (_replaceAlbumById(children, targetId, transform)) {
          list[i] = current.copyWith(groupedAlbums: children);
          return true;
        }
      }
    }
    return false;
  }

  Future<void> ensureAlbumItemsLoaded(
    String albumId, {
    bool loadMore = false,
    bool loadAllPages = false,
  }) async {
    final album = findAlbumById(albumId);
    if (album == null) return;

    if (album.isGroup) return;
    if (album.pathEntity == null || album.hasLoadedAllItems) return;

    if (_loadingAlbumIds.contains(albumId)) return;

    _loadingAlbumIds.add(albumId);
    notifyListeners();

    try {
      while (true) {
        final current = findAlbumById(albumId);
        if (current == null || current.hasLoadedAllItems || current.pathEntity == null) {
          break;
        }

        if (current.items.isNotEmpty) {
          await Future<void>.delayed(const Duration(milliseconds: 16));
        }
        final page = current.nextPageToLoad;
        // Always load a fast viewport-sized first page so the album paints
        // immediately, then stream remaining pages in the background.
        final pageSize = page == 0 ? 60 : 120;
        final fetched = await _mediaService.fetchAlbumMedia(
          current,
          page: page,
          pageSize: pageSize,
        );

        final latest = findAlbumById(albumId);
        if (latest == null) break;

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
        final withHiddenState = uniqueNew.map((item) {
          var updated = item;
          final customTitle = _customMediaTitles[item.id];
          if (customTitle != null &&
              customTitle.isNotEmpty &&
              customTitle != updated.title) {
            _recordMediaAliases(item.id, [
              updated.title,
              customTitle,
            ], persist: false);
            updated = updated.copyWith(title: customTitle);
          }
          if (hiddenIds.contains(updated.id)) {
            updated = updated.copyWith(isHidden: true);
          }
          return updated;
        }).toList();
        final fetchedIds = <String>{for (final m in withHiddenState) m.id};
        final merged = page == 0 && latest.items.isEmpty
            ? withHiddenState
            : (page == 0
                  ? [
                      ...withHiddenState,
                      ...latest.items.where((m) => !fetchedIds.contains(m.id)),
                    ]
                  : [...latest.items, ...withHiddenState]);
        final isDone =
            fetched.isEmpty ||
            (page > 0 && uniqueNew.isEmpty) ||
            merged.length >= latest.displayItemCount;
        final lockState = _readLockedCoverForId(albumId, fallback: latest);
        final savedCoverId = lockState.coverId;
        final savedCover = savedCoverId == null
            ? null
            : (latest.customCover ??
                  _lockedCoverItems[savedCoverId] ??
                  merged.where((item) => item.id == savedCoverId).firstOrNull);
        final resolvedAsset = lockState.isLocked
            ? (savedCover?.assetEntity ??
                  (savedCoverId != null
                      ? _lockedCoverAssets[savedCoverId]
                      : null) ??
                  latest.coverAsset)
            : latest.coverAsset;

        if (kDebugMode) {
          debugPrint(
            '[ensureAlbumItemsLoaded] id=$albumId title="${latest.title}" '
            'rel="${latest.relativePath}" page=$page fetched=${fetched.length} '
            'merged=${merged.length} expected=${latest.displayItemCount}',
          );
        }

        _replaceAlbumById(
          _albums,
          albumId,
          (a) => a.copyWith(
            items: merged,
            isCustomCoverLocked: lockState.isLocked,
            customCover: savedCover ?? a.customCover,
            coverAsset: resolvedAsset,
            coverOverridePath: lockState.isLocked
                ? lockState.overridePath
                : a.coverOverridePath,
            customCoverAssetId: lockState.isLocked
                ? savedCoverId
                : a.customCoverAssetId,
            nextPageToLoad: page + 1,
            hasLoadedAllItems: isDone,
          ),
        );
        notifyListeners();
        if (_activeTab == MainNavTab.explore) {
          ensureExploreIndex(force: true);
        }

        if (isDone) break;
        if (!loadAllPages) {
          break;
        }
        await Future<void>.delayed(const Duration(milliseconds: 16));
      }
    } finally {
      _loadingAlbumIds.remove(albumId);
      if (_focusedAlbumId == albumId) {
        notifyListeners();
      }
    }
  }

  List<AlbumItem> get filteredAlbums {
    Iterable<AlbumItem> list = visibleAlbums;

    switch (_albumFilter) {
      case AlbumFilter.all:
        break;
      case AlbumFilter.photoAlbums:
        list = list
            .where((a) => a.hasPhotos)
            .map((a) => a.forFilter(AlbumFilter.photoAlbums));
        break;
      case AlbumFilter.videoAlbums:
        list = list
            .where((a) => a.hasVideos || a.isVideoAlbum)
            .map((a) => a.forFilter(AlbumFilter.videoAlbums));
        break;
    }

    if (_searchQuery.trim().isNotEmpty) {
      list = list.where(
        (a) => SolariumSearchMatcher.matches(_searchQuery, [
          a.title,
          ...albumSearchAliasesFor(a.id),
          a.relativePath,
          if (a.isGroup) ...[
            for (final child in a.groupedAlbums) ...[
              child.title,
              ...albumSearchAliasesFor(child.id),
              child.relativePath,
            ],
          ],
        ]),
      );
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

  List<String> albumSearchAliasesFor(String albumId) {
    final aliases = _albumTitleAliases[albumId];
    if (aliases == null || aliases.isEmpty) return const <String>[];
    return List<String>.unmodifiable(aliases);
  }

  String? customMediaTitleFor(String mediaId) => _customMediaTitles[mediaId];

  List<String> mediaSearchAliasesFor(String mediaId) {
    final aliases = _mediaTitleAliases[mediaId];
    if (aliases == null || aliases.isEmpty) return const <String>[];
    return List<String>.unmodifiable(aliases);
  }

  bool _recordAlbumAliases(
    String albumId,
    Iterable<String?> candidates, {
    bool persist = true,
  }) {
    if (albumId.isEmpty) return false;
    var changed = false;
    final set = _albumTitleAliases.putIfAbsent(albumId, () => <String>{});
    for (final raw in candidates) {
      final trimmed = raw?.trim();
      if (trimmed == null || trimmed.isEmpty) continue;
      if (set.add(trimmed)) changed = true;
    }
    if (changed && persist) _persistTitleAliases();
    return changed;
  }

  bool _recordMediaAliases(
    String mediaId,
    Iterable<String?> candidates, {
    bool persist = true,
  }) {
    if (mediaId.isEmpty) return false;
    var changed = false;
    final set = _mediaTitleAliases.putIfAbsent(mediaId, () => <String>{});
    for (final raw in candidates) {
      final trimmed = raw?.trim();
      if (trimmed == null || trimmed.isEmpty) continue;
      if (set.add(trimmed)) changed = true;
      final base = stripFilenameExtension(trimmed).trim();
      if (base.isNotEmpty && set.add(base)) changed = true;
    }
    if (changed && persist) _persistTitleAliases();
    return changed;
  }

  void _persistTitleAliases() {
    final prefs = _preferences;
    if (prefs == null) return;
    if (_albumTitleAliases.isNotEmpty) {
      unawaited(
        prefs.setString(
          'albums.titleAliases',
          jsonEncode({
            for (final entry in _albumTitleAliases.entries)
              entry.key: entry.value.toList(growable: false),
          }),
        ),
      );
    }
    if (_mediaTitleAliases.isNotEmpty) {
      unawaited(
        prefs.setString(
          'media.titleAliases',
          jsonEncode({
            for (final entry in _mediaTitleAliases.entries)
              entry.key: entry.value.toList(growable: false),
          }),
        ),
      );
    }
  }

  List<({AlbumItem album, List<String> contextTitles})>
  _collectSearchableAlbums(
    Iterable<AlbumItem> source, [
    List<String> parentTitles = const <String>[],
  ]) {
    final result = <({AlbumItem album, List<String> contextTitles})>[];
    for (final album in source) {
      final selfTitles = <String>[
        ...parentTitles,
        album.title,
        ...albumSearchAliasesFor(album.id),
        if (album.relativePath != null) album.relativePath!,
      ];
      if (album.isGroup) {
        result.addAll(
          _collectSearchableAlbums(album.groupedAlbums, selfTitles),
        );
      } else {
        result.add((album: album, contextTitles: selfTitles));
      }
    }
    return result;
  }

  UniversalSearchResults? _searchCache;

  bool _forceNotify = false;
  Timer? _preloadNotifyTimer;

  void _notifyImmediately() {
    _forceNotify = true;
    try {
      notifyListeners();
    } finally {
      _forceNotify = false;
    }
  }

  // Background search preloading fires many notifications; coalesce them so
  // typing and keyboard animation aren't interrupted by full-screen rebuilds.
  @override
  void notifyListeners() {
    if (_isPreloadingSearch && !_forceNotify) {
      _preloadNotifyTimer ??= Timer(const Duration(milliseconds: 700), () {
        _preloadNotifyTimer = null;
        _searchCache = null;
        super.notifyListeners();
      });
      return;
    }
    _searchCache = null;
    super.notifyListeners();
  }

  static bool _looksLikeScreenshotText(String? raw) {
    if (raw == null || raw.isEmpty) return false;
    final lower = raw.toLowerCase();
    return lower.contains('screenshot') ||
        lower.contains('screen shot') ||
        lower.contains('screen_shot') ||
        lower.contains('screen-shot') ||
        lower.contains('screencap');
  }

  static bool _isScreenshotItem(
    MediaItem item,
    AlbumItem album,
    List<String> contextTitles,
  ) {
    if (_looksLikeScreenshotText(album.title) ||
        _looksLikeScreenshotText(album.relativePath) ||
        _looksLikeScreenshotText(item.assetEntity?.relativePath)) {
      return true;
    }
    for (final title in contextTitles) {
      if (_looksLikeScreenshotText(title)) return true;
    }
    return _looksLikeScreenshotText(item.title) ||
        _looksLikeScreenshotText(item.assetEntity?.title);
  }

  // Cached between notifications so keyboard/inset rebuilds don't re-scan the library.
  UniversalSearchResults performUniversalSearch() =>
      _searchCache ??= _computeUniversalSearch();

  UniversalSearchResults _computeUniversalSearch() {
    final q = _searchQuery.trim();
    final matchedAlbums = <AlbumItem>[];
    final matchedMedia = <MediaItem>[];
    final hasQuery = q.isNotEmpty;
    const mediaLimit = 96;
    var truncated = false;

    if (_searchType == UniversalSearchType.all ||
        _searchType == UniversalSearchType.folders) {
      final seenAlbumIds = <String>{};
      void collectMatchingFolders(
        Iterable<AlbumItem> source,
        List<String> ancestorNames,
      ) {
        for (final album in source) {
          final candidates = <String?>[
            album.title,
            ...albumSearchAliasesFor(album.id),
            album.relativePath,
            ...ancestorNames,
            if (album.isGroup)
              for (final child in album.groupedAlbums) ...[
                child.title,
                ...albumSearchAliasesFor(child.id),
                child.relativePath,
              ],
          ];
          if ((!hasQuery || SolariumSearchMatcher.matches(q, candidates)) &&
              seenAlbumIds.add(album.id)) {
            matchedAlbums.add(album);
          }
          if (album.isGroup) {
            collectMatchingFolders(album.groupedAlbums, [
              ...ancestorNames,
              album.title,
              ...albumSearchAliasesFor(album.id),
            ]);
          }
        }
      }

      collectMatchingFolders(visibleAlbums, const <String>[]);
    }

    if (_searchType != UniversalSearchType.folders &&
        (hasQuery || _searchType != UniversalSearchType.all)) {
      final seenIds = <String>{};
      final leafAlbums = _collectSearchableAlbums(visibleAlbums);
      outer:
      for (final entry in leafAlbums) {
        final album = entry.album;
        for (final item in album.items) {
          if (matchedMedia.length >= mediaLimit) {
            truncated = true;
            break outer;
          }
          if (!seenIds.add(item.id)) continue;
          final matchesType = switch (_searchType) {
            UniversalSearchType.all => true,
            UniversalSearchType.folders => false,
            UniversalSearchType.images => !item.isVideo && !item.isGif,
            UniversalSearchType.videos => item.isVideo,
            UniversalSearchType.gifs => item.isGif,
            UniversalSearchType.screenshots => _isScreenshotItem(
              item,
              album,
              entry.contextTitles,
            ),
          };
          if (!matchesType) continue;
          if (!hasQuery ||
              SolariumSearchMatcher.matches(q, [
                _customMediaTitles[item.id],
                item.title,
                extractMediaBaseTitle(item),
                ...mediaSearchAliasesFor(item.id),
                item.assetEntity?.title,
                item.dateLabel,
                item.monthYear,
                ...entry.contextTitles,
              ])) {
            final overrideTitle = _customMediaTitles[item.id];
            matchedMedia.add(
              item.copyWith(
                title: (overrideTitle != null && overrideTitle.isNotEmpty)
                    ? overrideTitle
                    : item.title,
                sourceAlbumId: album.id,
              ),
            );
          }
        }
      }
    }

    return UniversalSearchResults(
      albums: matchedAlbums,
      mediaItems: matchedMedia,
      mediaTruncated: truncated,
    );
  }

  Future<void> preloadSearchableAlbums() async {
    if (_isPreloadingSearch) return;
    _isPreloadingSearch = true;
    try {
      final seen = <String>{};
      final toLoad = [
        for (final entry in _collectSearchableAlbums(visibleAlbums))
          if (entry.album.items.isEmpty &&
              entry.album.pathEntity != null &&
              seen.add(entry.album.id))
            entry.album,
      ];
      for (final album in toLoad) {
        await ensureAlbumItemsLoaded(album.id);
      }
    } finally {
      _isPreloadingSearch = false;
    }
  }

  // Drag-and-drop reordering and folder grouping
  void reorderAlbumById(
    String draggedId,
    String targetId, {
    bool insertAfter = false,
    bool insertAtRowStart = false,
    String? edge,
    int? gridColumns,
  }) {
    if (draggedId == targetId) return;
    final oldIdx = _albums.indexWhere((a) => a.id == draggedId);
    final targetIdx = _albums.indexWhere((a) => a.id == targetId);
    if (oldIdx == -1 || targetIdx == -1) return;

    final moved = _albums.removeAt(oldIdx);
    final adjustedTargetIdx = _albums.indexWhere((a) => a.id == targetId);
    final int insertIdx;
    switch (edge) {
      case 'left':
        insertIdx = adjustedTargetIdx;
      case 'right':
        insertIdx = adjustedTargetIdx + 1;
      case 'top':
        insertIdx = oldIdx < targetIdx ? adjustedTargetIdx : adjustedTargetIdx;
      case 'bottom':
        insertIdx = adjustedTargetIdx + 1;
      default:
        if (insertAtRowStart) {
          final targetRowStart = gridColumns != null && gridColumns > 1
              ? (targetIdx ~/ gridColumns) * gridColumns
              : targetIdx;
          insertIdx = oldIdx < targetRowStart
              ? targetRowStart - 1
              : targetRowStart;
        } else if (insertAfter) {
          insertIdx = adjustedTargetIdx + 1;
        } else {
          insertIdx = adjustedTargetIdx;
        }
    }
    _albums.insert(insertIdx.clamp(0, _albums.length), moved);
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
      coverAsset: target.isCustomCoverLocked
          ? target.coverAsset
          : (target.coverAsset ?? dragged.coverAsset),
      cachedCoverPath: target.isCustomCoverLocked
          ? (target.coverOverridePath ?? target.cachedCoverPath)
          : target.cachedCoverPath,
      coverOverridePath: target.isCustomCoverLocked
          ? target.coverOverridePath
          : null,
      customCoverAssetId: target.isCustomCoverLocked
          ? target.customCoverAssetId
          : null,
      customCover: target.isCustomCoverLocked ? target.customCover : null,
      isCustomCoverLocked: target.isCustomCoverLocked,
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
      Future<void>.delayed(const Duration(milliseconds: 900), () {
        if (_isSearching) preloadSearchableAlbums();
      });
    }
    _notifyImmediately();
  }

  void updateSearchQuery(String query) {
    if (_searchQuery == query) return;
    _searchQuery = query;
    _notifyImmediately();
  }

  void setSearchType(UniversalSearchType type) {
    _searchType = type;
    _notifyImmediately();
  }

  void createAlbum(String name, {bool isVideo = false}) {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return;
    final id = 'custom_${DateTime.now().millisecondsSinceEpoch}';
    final album = AlbumItem(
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
    );
    _registerUserCreatedFolder(album);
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

  bool _updateAlbumTitleInList(
    List<AlbumItem> list,
    String albumId,
    String newTitle,
  ) {
    var updated = false;
    for (var i = 0; i < list.length; i++) {
      final album = list[i];
      if (album.id == albumId) {
        list[i] = album.copyWith(title: newTitle);
        updated = true;
      } else if (album.isGroup) {
        final members = List<AlbumItem>.from(album.groupedAlbums);
        if (_updateAlbumTitleInList(members, albumId, newTitle)) {
          list[i] = album.copyWith(groupedAlbums: members);
          updated = true;
        }
      }
    }
    return updated;
  }

  void renameAlbum(String albumId, String newTitle) {
    final trimmed = newTitle.trim();
    if (trimmed.isEmpty) return;
    final existing = findAlbumById(albumId);
    if (_albums.indexWhere((a) => a.id == albumId) == -1 && existing == null) {
      return;
    }
    _recordAlbumAliases(albumId, [
      existing?.title,
      existing?.relativePath,
      _customAlbumTitles[albumId],
      trimmed,
    ]);
    _updateAlbumTitleInList(_albums, albumId, trimmed);
    _customAlbumTitles[albumId] = trimmed;
    _preferences?.setString(
      'albums.customTitles',
      jsonEncode(_customAlbumTitles),
    );
    final folderIdx = _userCreatedFolders.indexWhere((f) => f.id == albumId);
    if (folderIdx != -1) {
      _userCreatedFolders[folderIdx] = _userCreatedFolders[folderIdx].copyWith(
        title: trimmed,
      );
      _persistUserCreatedFolders();
    }
    _persistAlbumSnapshot();
    notifyListeners();
  }

  bool _removeAlbumFromList(List<AlbumItem> list, String albumId) {
    final before = list.length;
    list.removeWhere((a) => a.id == albumId);
    if (list.length != before) return true;
    for (var i = 0; i < list.length; i++) {
      final album = list[i];
      if (album.isGroup && album.groupedAlbums.isNotEmpty) {
        final members = List<AlbumItem>.from(album.groupedAlbums);
        if (_removeAlbumFromList(members, albumId)) {
          list[i] = album.copyWith(
            groupedAlbums: members,
            displayItemCount: members.fold<int>(
              0,
              (sum, c) => sum + c.displayItemCount,
            ),
          );
          return true;
        }
      }
    }
    return false;
  }

  Future<bool> deleteAlbum(String albumId) async {
    final initial = findAlbumById(albumId);
    if (initial == null) return false;
    if (initial.isGroup) {
      var deletedAny = false;
      for (final child in List<AlbumItem>.from(initial.groupedAlbums)) {
        if (await deleteAlbum(child.id)) deletedAny = true;
      }
      _albums.removeWhere((a) => a.id == albumId);
      _persistAlbumSnapshot();
      notifyListeners();
      return deletedAny;
    }

    if (!initial.hasLoadedAllItems && initial.pathEntity != null) {
      await ensureAlbumItemsLoaded(albumId, loadAllPages: true);
    }
    final album = findAlbumById(albumId) ?? initial;
    final isLocalOnly =
        albumId.startsWith('folder:') || albumId.startsWith('custom_');
    if (!isLocalOnly) {
      await verifyStoragePermissionForAction();
    }
    String? dirToDelete;
    if (album.pathEntity != null) {
      try {
        final rel = await album.pathEntity!.relativePathAsync;
        if (rel != null && rel.trim().isNotEmpty) {
          dirToDelete = rel.trim();
        }
      } catch (_) {}
    }
    dirToDelete ??=
        (album.relativePath != null && album.relativePath!.trim().isNotEmpty)
        ? album.relativePath!.trim()
        : (albumId.startsWith('folder:')
              ? '/storage/emulated/0/Pictures/${album.title}'
              : null);
    if (album.items.isNotEmpty) {
      try {
        await _mediaService.moveAssetsToTrash(album.items);
      } catch (_) {
        return false;
      }
      final trashBatchId =
          'trash_${DateTime.now().microsecondsSinceEpoch}_${albumId.hashCode.abs()}';
      final existingTrashIds = _trashItems.map((m) => m.id).toSet();
      final added = album.items
          .where((m) => !existingTrashIds.contains(m.id))
          .map(
            (m) => m.copyWith(
              sourceAlbumId: albumId,
              trashBatchId: trashBatchId,
            ),
          )
          .toList();
      _trashItems.insertAll(0, added);
      final coverAssetId =
          album.customCoverAssetId ??
          album.coverAsset?.id ??
          (added.isNotEmpty ? added.first.assetEntity?.id : null);
      _trashAlbumGroups.removeWhere((g) => g.trashBatchId == trashBatchId);
      _trashAlbumGroups.insert(
        0,
        TrashAlbumGroup(
          trashBatchId: trashBatchId,
          originalAlbumId: albumId,
          title: album.title,
          relativePath: dirToDelete ?? album.relativePath,
          coverPath: album.coverOverridePath ?? album.cachedCoverPath,
          coverAssetId: coverAssetId,
          itemCount: added.isNotEmpty ? added.length : album.displayItemCount,
          displaySize: album.displaySize,
          sizeBytesMb: album.sizeBytesMb,
          deletedAtMs: DateTime.now().millisecondsSinceEpoch,
          itemIds: added.map((m) => m.id).toList(),
        ),
      );
      _persistTrashAlbumGroups();
    }
    if (album.items.isEmpty && dirToDelete != null) {
      await _mediaService.deleteDirectory(dirToDelete);
    }
    final itemIds = album.items.map((m) => m.id).toSet();
    if (itemIds.isNotEmpty) {
      _exploreMediaItems.removeWhere((m) => itemIds.contains(m.id));
    }
    _removeAlbumFromList(_albums, albumId);
    final removedFolder = _userCreatedFolders.any((f) => f.id == albumId);
    if (removedFolder) {
      _userCreatedFolders.removeWhere((f) => f.id == albumId);
      _persistUserCreatedFolders();
    }
    _pruneEmptyContainers();
    _persistAlbumSnapshot();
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
    if (idx != -1) {
      _albums[idx] = _albums[idx].copyWith(isPinned: !_albums[idx].isPinned);
      _persistPinnedAlbums();
      notifyListeners();
      return;
    }
    final group = findAlbumById(albumId);
    if (group == null || !group.isGroup) return;
    final targetPinned = !group.isPinned;
    for (final child in group.groupedAlbums) {
      final ci = _albums.indexWhere((a) => a.id == child.id);
      if (ci != -1) {
        _albums[ci] = _albums[ci].copyWith(isPinned: targetPinned);
      }
    }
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
    final target = findAlbumById(albumId);
    if (target == null) return;
    Future<void> markHidden(AlbumItem album) async {
      _hiddenAlbumIds.add(album.id);
      final path = await _albumPath(album);
      if (path != null) _hiddenAlbumPaths.add(path);
      final idx = _albums.indexWhere((a) => a.id == album.id);
      if (idx != -1) {
        _albums[idx] = _albums[idx].copyWith(isHidden: true);
      }
    }

    await markHidden(target);
    if (target.isGroup) {
      for (final child in target.groupedAlbums) {
        await markHidden(child);
      }
    }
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
    _excludedDirectoryPaths.removeWhere(
      (p) => p == normalized || p.startsWith('$normalized/'),
    );
    _excludedAlbumPaths.removeWhere(
      (p) => p == normalized || p.startsWith('$normalized/'),
    );
    _excludedFolderMeta.removeWhere(
      (p, _) => p == normalized || p.startsWith('$normalized/'),
    );
    _excludedAlbumIds.remove('dirgroup:$normalized');
    for (var i = 0; i < _albums.length; i++) {
      final album = _albums[i];
      final albumPath = await _albumPath(album);
      if (albumPath != null &&
          (albumPath == normalized || albumPath.startsWith('$normalized/'))) {
        _excludedAlbumIds.remove(album.id);
        _albums[i] = album.copyWith(isExcluded: false);
      } else if (_normalizeAlbumPath(album.title) == normalized &&
          _excludedAlbumIds.contains(album.id)) {
        _excludedAlbumIds.remove(album.id);
        _albums[i] = album.copyWith(isExcluded: false);
      }
    }
    for (var i = 0; i < _discoveredDirectories.length; i++) {
      final d = _discoveredDirectories[i];
      final dn = _normalizeAlbumPath(d.path);
      if (dn == normalized || dn.startsWith('$normalized/')) {
        _discoveredDirectories[i] = d.copyWith(isExcluded: false);
      }
    }
    _persistVisibilitySets();
    notifyListeners();
    await loadDeviceMedia();
    if (_discoveredDirectories.isNotEmpty) {
      await discoverDeviceDirectories();
    }
  }

  Future<void> excludeAlbum(String albumId) async {
    final target = findAlbumById(albumId);
    if (target == null) return;

    Future<void> markExcluded(AlbumItem item) async {
      _excludedAlbumIds.add(item.id);
      final resolved = await _albumPath(item);
      final fallbackRaw = (item.relativePath?.trim().isNotEmpty == true)
          ? item.relativePath!.trim()
          : item.title;
      final norm = resolved ?? _normalizeAlbumPath(fallbackRaw);
      if (norm.isNotEmpty) {
        _excludedAlbumPaths.add(norm);
        _excludedDirectoryPaths.add(norm);
        _excludedFolderMeta[norm] = (
          name: item.title,
          path: item.relativePath?.trim().isNotEmpty == true
              ? _cleanDisplayRelativePath(item.relativePath!)
              : fallbackRaw,
          mediaCount: item.displayItemCount,
        );
      }
      final idx = _albums.indexWhere((a) => a.id == item.id);
      if (idx != -1) {
        _albums[idx] = _albums[idx].copyWith(isExcluded: true);
      }
      for (var i = 0; i < _discoveredDirectories.length; i++) {
        final d = _discoveredDirectories[i];
        final dn = _normalizeAlbumPath(d.path);
        if (norm.isNotEmpty && (dn == norm || dn.startsWith('$norm/'))) {
          _discoveredDirectories[i] = d.copyWith(isExcluded: true);
        }
      }
    }

    await markExcluded(target);
    if (target.isGroup) {
      for (final child in target.groupedAlbums) {
        await markExcluded(child);
      }
    }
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
    _preferences?.setString(
      'excludedFolderMeta',
      jsonEncode({
        for (final entry in _excludedFolderMeta.entries)
          entry.key: {
            'name': entry.value.name,
            'path': entry.value.path,
            'mediaCount': entry.value.mediaCount,
          },
      }),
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
        if (album.id.startsWith('folder:') ||
            album.displayItemCount > 0 ||
            album.items.any((item) => !item.isHidden)) {
          next.add(album);
        }
        continue;
      }
      final children = album.groupedAlbums
          .where(
            (child) =>
                child.id.startsWith('folder:') ||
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

  void _evictCoverImageCache(String? coverPath) {
    if (coverPath == null || coverPath.isEmpty) return;
    final fileImage = FileImage(File(coverPath));
    fileImage.evict();
    PaintingBinding.instance.imageCache.evict(
      ResizeImage(fileImage, width: 200),
    );
    PaintingBinding.instance.imageCache.evict(
      ResizeImage(fileImage, width: 360),
    );
    PaintingBinding.instance.imageCache.evict(
      ResizeImage(fileImage, width: 500),
    );
  }

  void _deleteCachedCoverFile(String albumId, String? cachedPath) {
    _evictCoverImageCache(cachedPath);
    if (cachedPath != null && cachedPath.isNotEmpty) {
      try {
        final f = File(cachedPath);
        if (f.existsSync()) f.deleteSync();
      } catch (_) {}
    }
  }

  int _snapshotWriteEpoch = 0;
  final Map<String, int> _coverWriteTokens = <String, int>{};

  int _nextCoverToken(String albumId) =>
      _coverWriteTokens[albumId] = ++_snapshotWriteEpoch;

  bool _coverWriteStale(String albumId, int token) =>
      _coverWriteTokens[albumId] != token;
  String _safeCoverFileKey(String raw) =>
      raw.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');

  ({bool isLocked, String? coverId, String? overridePath})
  _readLockedCoverForId(String albumId, {AlbumItem? fallback}) {
    final prefs = _preferences;
    final prefId = prefs?.getString('cover.$albumId');
    final prefPath = prefs?.getString('cover.path.$albumId');
    final prefVerified = prefs?.getString('cover.verified.$albumId');
    final prefLocked = prefs?.getBool('cover.lock.$albumId');
    final coverId = (prefId != null && prefId.isNotEmpty)
        ? prefId
        : (fallback?.customCoverAssetId?.isNotEmpty == true
              ? fallback!.customCoverAssetId
              : null);
    final overridePath = (prefPath != null && prefPath.isNotEmpty)
        ? prefPath
        : fallback?.coverOverridePath;
    // A saved cover file is only trusted once it was written from the real
    // chosen photo; older builds could save the album's default photo here.
    final trustedOverridePath = prefs == null || prefVerified == coverId
        ? overridePath
        : null;
    final isLocked =
        prefLocked ??
        (fallback?.isCustomCoverLocked ?? false) ||
            (coverId != null && coverId.isNotEmpty) ||
            (overridePath != null && overridePath.isNotEmpty);
    if (isLocked && prefLocked == null && coverId != null && prefs != null) {
      unawaited(prefs.setBool('cover.lock.$albumId', true));
    }
    return (
      isLocked: isLocked,
      coverId: isLocked ? coverId : null,
      overridePath: isLocked ? trustedOverridePath : null,
    );
  }

  Future<void> _prewarmCoverFileProvider(String path) async {
    try {
      final completer = Completer<void>();
      final provider = ResizeImage(FileImage(File(path)), width: 360);
      final stream = provider.resolve(ImageConfiguration.empty);
      late final ImageStreamListener listener;
      listener = ImageStreamListener(
        (image, synchronousCall) {
          stream.removeListener(listener);
          if (!completer.isCompleted) completer.complete();
        },
        onError: (error, stackTrace) {
          stream.removeListener(listener);
          if (!completer.isCompleted) completer.complete();
        },
      );
      stream.addListener(listener);
      await completer.future.timeout(
        const Duration(milliseconds: 500),
        onTimeout: () {
          stream.removeListener(listener);
        },
      );
    } catch (_) {}
  }

  void _cleanupOldCustomCoverFiles(
    Directory customDir,
    String safeAlbumKey,
    String keepPath,
  ) {
    try {
      if (!customDir.existsSync()) return;
      final prefix = '${safeAlbumKey}_';
      for (final entity in customDir.listSync()) {
        if (entity is File &&
            entity.path != keepPath &&
            entity.uri.pathSegments.last.startsWith(prefix)) {
          try {
            entity.deleteSync();
          } catch (_) {}
        }
      }
    } catch (_) {}
  }

  void changeAlbumCover(String albumId, MediaItem cover) {
    final epoch = _nextCoverToken(albumId);
    _pendingMissingLockedCovers.remove(albumId);
    _lockedCoverItems[cover.id] = cover;
    if (cover.assetEntity != null) {
      _lockedCoverAssets[cover.id] = cover.assetEntity!;
    }
    _preferences?.setString('cover.$albumId', cover.id);
    _preferences?.setBool('cover.lock.$albumId', true);

    final idx = _albums.indexWhere((a) => a.id == albumId);
    if (idx != -1) {
      final existing = _albums[idx];
      _albums[idx] = existing.copyWith(
        customCover: cover,
        coverAsset: cover.assetEntity,
        customCoverAssetId: cover.id,
        isCustomCoverLocked: true,
        cachedCoverPath: existing.coverOverridePath ?? existing.cachedCoverPath,
      );
    }
    final userFolderIdx = _userCreatedFolders.indexWhere(
      (a) => a.id == albumId,
    );
    if (userFolderIdx != -1) {
      _userCreatedFolders[userFolderIdx] = _userCreatedFolders[userFolderIdx]
          .copyWith(
            customCover: cover,
            coverAsset: cover.assetEntity,
            customCoverAssetId: cover.id,
            isCustomCoverLocked: true,
          );
      _persistUserCreatedFolders();
    }
    notifyListeners();
    unawaited(_persistSingleAlbumCover(albumId, cover, epoch));
  }

  Future<void> _persistSingleAlbumCover(
    String albumId,
    MediaItem cover,
    int epoch,
  ) async {
    try {
      final support = await getApplicationSupportDirectory();
      if (_coverWriteStale(albumId, epoch)) return;
      final customDir = Directory('${support.path}/custom_covers');
      await customDir.create(recursive: true);
      final asset = cover.assetEntity ?? _lockedCoverAssets[cover.id];
      String? coverPath;
      if (asset != null) {
        final bytes = await asset.thumbnailDataWithSize(
          const ThumbnailSize.square(360),
          quality: 90,
        );
        if (_coverWriteStale(albumId, epoch)) return;
        if (bytes != null) {
          final safeAlbumKey = _safeCoverFileKey(albumId);
          final safeCoverKey = _safeCoverFileKey(cover.id);
          coverPath =
              '${customDir.path}/${safeAlbumKey}_${safeCoverKey}_$epoch.jpg';
          await File(coverPath).writeAsBytes(bytes, flush: true);
          await _prewarmCoverFileProvider(coverPath);
          _cleanupOldCustomCoverFiles(customDir, safeAlbumKey, coverPath);
        }
      }
      if (_coverWriteStale(albumId, epoch)) return;
      if (coverPath != null) {
        await _preferences?.setString('cover.path.$albumId', coverPath);
        await _preferences?.setString('cover.verified.$albumId', cover.id);
        final idx = _albums.indexWhere((a) => a.id == albumId);
        if (idx != -1 && _albums[idx].customCoverAssetId == cover.id) {
          final previousCached = _albums[idx].cachedCoverPath;
          _albums[idx] = _albums[idx].copyWith(
            coverOverridePath: coverPath,
            cachedCoverPath: coverPath,
            isCustomCoverLocked: true,
          );
          if (previousCached != null &&
              previousCached.isNotEmpty &&
              previousCached != coverPath) {
            _evictCoverImageCache(previousCached);
          }
        }
        final userFolderIdx = _userCreatedFolders.indexWhere(
          (a) => a.id == albumId,
        );
        if (userFolderIdx != -1) {
          _userCreatedFolders[userFolderIdx] =
              _userCreatedFolders[userFolderIdx].copyWith(
                coverOverridePath: coverPath,
                cachedCoverPath: coverPath,
                isCustomCoverLocked: true,
              );
          _persistUserCreatedFolders();
        }
      }
      final cacheFile = File('${support.path}/albums_cache.json');
      if (await cacheFile.exists()) {
        final decoded = (jsonDecode(await cacheFile.readAsString()) as List)
            .whereType<Map>()
            .map((e) => Map<String, Object?>.from(e))
            .toList();
        for (var i = 0; i < decoded.length; i++) {
          if (decoded[i]['id'] == albumId) {
            decoded[i]['customCoverAssetId'] = cover.id;
            decoded[i]['isCustomCoverLocked'] = true;
            if (coverPath != null) {
              decoded[i]['coverOverridePath'] = coverPath;
              decoded[i]['resolvedCoverFilePath'] = coverPath;
            }
            break;
          }
        }
        if (_coverWriteStale(albumId, epoch)) return;
        await cacheFile.writeAsString(jsonEncode(decoded), flush: true);
      }
      _safeNotify();
    } catch (_) {}
  }

  void _safeNotify() {
    if (!_isDisposed) notifyListeners();
  }

  void resetAlbumCover(String albumId) {
    _nextCoverToken(albumId);
    _pendingMissingLockedCovers.remove(albumId);
    final previousPath = _preferences?.getString('cover.path.$albumId');
    _preferences?.remove('cover.verified.$albumId');
    _preferences?.remove('cover.$albumId');
    _preferences?.remove('cover.lock.$albumId');
    _preferences?.remove('cover.path.$albumId');
    _deleteCachedCoverFile(albumId, previousPath);

    final idx = _albums.indexWhere((a) => a.id == albumId);
    if (idx != -1) {
      final album = _albums[idx];
      _deleteCachedCoverFile(albumId, album.coverOverridePath);
      _deleteCachedCoverFile(albumId, album.cachedCoverPath);
      final autoFallback =
          album.items.firstOrNull?.assetEntity ??
          album.photoCoverAsset ??
          album.videoCoverAsset;
      _albums[idx] = album.copyWith(
        isCustomCoverLocked: false,
        clearCustomCover: true,
        clearCoverAsset: true,
        clearCustomCoverAssetId: true,
        clearCoverOverridePath: true,
        clearCachedCoverPath: true,
        coverAsset: autoFallback,
      );
    }
    final userFolderIdx = _userCreatedFolders.indexWhere(
      (a) => a.id == albumId,
    );
    if (userFolderIdx != -1) {
      _userCreatedFolders[userFolderIdx] = _userCreatedFolders[userFolderIdx]
          .copyWith(
            isCustomCoverLocked: false,
            clearCustomCover: true,
            clearCoverAsset: true,
            clearCustomCoverAssetId: true,
            clearCoverOverridePath: true,
            clearCachedCoverPath: true,
          );
      _persistUserCreatedFolders();
    }
    _persistAlbumSnapshot();
    notifyListeners();
  }

  Future<void> _hydrateAndVerifyLockedCovers() async {
    if (_verifyingLockedCovers || !_permissions.hasMediaAccess) return;
    if (!_albums.any((a) => !a.isGroup && a.pathEntity != null)) return;
    _verifyingLockedCovers = true;
    try {
      final lockedSnapshots = [
        for (final album in _albums)
          if (album.isCustomCoverLocked) album,
      ];
      var changed = false;
      final candidatesForRecheck = <({String albumId, String coverId})>[];
      for (final album in lockedSnapshots) {
        final coverId = album.customCoverAssetId;
        if (coverId == null || coverId.isEmpty) continue;
        final cachedEntity =
            album.customCover?.assetEntity ??
            album.coverAsset ??
            _lockedCoverAssets[coverId];
        AssetEntity? entity = cachedEntity;
        bool existsOnDevice = false;
        if (entity != null) {
          try {
            existsOnDevice = await entity.exists;
          } catch (_) {
            existsOnDevice = true;
          }
        }
        if (entity == null || !existsOnDevice) {
          final fetched = await AssetEntity.fromId(coverId);
          if (fetched != null) {
            entity = fetched;
            try {
              existsOnDevice = await fetched.exists;
            } catch (_) {
              existsOnDevice = true;
            }
          } else {
            existsOnDevice = false;
          }
        }
        if (entity != null && existsOnDevice) {
          _lockedCoverAssets[coverId] = entity;
          _pendingMissingLockedCovers.remove(album.id);
          final idx = _albums.indexWhere((a) => a.id == album.id);
          if (idx != -1 && _albums[idx].customCoverAssetId == coverId) {
            final current = _albums[idx];
            if (current.coverAsset?.id != entity.id) {
              _albums[idx] = current.copyWith(coverAsset: entity);
              changed = true;
            }
            final overridePath = current.coverOverridePath;
            if (overridePath == null ||
                !File(overridePath).existsSync() ||
                _preferences?.getString('cover.verified.${album.id}') !=
                    coverId) {
              final mediaItem =
                  current.customCover ??
                  _lockedCoverItems[coverId] ??
                  MediaItem(
                    id: entity.id,
                    title: entity.title ?? 'Cover',
                    dateLabel: '',
                    monthYear: '',
                    palette: current.coverPalette,
                    artVariant: 0,
                    isVideo: entity.type == AssetType.video,
                    assetEntity: entity,
                  );
              _lockedCoverItems[coverId] = mediaItem;
              unawaited(
                _persistSingleAlbumCover(
                  album.id,
                  mediaItem,
                  _nextCoverToken(album.id),
                ),
              );
            }
          }
        } else {
          final overridePath = album.coverOverridePath;
          final localReadable =
              overridePath != null && File(overridePath).existsSync();
          if (!localReadable || !existsOnDevice) {
            candidatesForRecheck.add((albumId: album.id, coverId: coverId));
          }
        }
      }
      if (changed) _safeNotify();
      if (candidatesForRecheck.isNotEmpty) {
        unawaited(_confirmAndClearMissingLockedCovers(candidatesForRecheck));
      }
    } finally {
      _verifyingLockedCovers = false;
    }
  }

  Future<void> _confirmAndClearMissingLockedCovers(
    List<({String albumId, String coverId})> candidates,
  ) async {
    for (final entry in candidates) {
      _pendingMissingLockedCovers[entry.albumId] = entry.coverId;
    }
    await Future<void>.delayed(const Duration(seconds: 2));
    if (_isDisposed || !_permissions.hasMediaAccess) return;
    if (!_albums.any((a) => !a.isGroup && a.pathEntity != null)) return;
    for (final entry in candidates) {
      if (_isDisposed) return;
      if (_pendingMissingLockedCovers[entry.albumId] != entry.coverId) {
        continue;
      }
      final currentIdx = _albums.indexWhere((a) => a.id == entry.albumId);
      if (currentIdx == -1) continue;
      final current = _albums[currentIdx];
      if (!current.isCustomCoverLocked ||
          current.customCoverAssetId != entry.coverId) {
        continue;
      }
      final recheck = await AssetEntity.fromId(entry.coverId);
      if (_isDisposed) return;
      var recheckExists = false;
      if (recheck != null) {
        try {
          recheckExists = await recheck.exists;
        } catch (_) {
          recheckExists = true;
        }
      }
      if (_isDisposed) return;
      if (recheck != null && recheckExists) {
        _lockedCoverAssets[entry.coverId] = recheck;
        _pendingMissingLockedCovers.remove(entry.albumId);
        _albums[currentIdx] = current.copyWith(coverAsset: recheck);
        _safeNotify();
        continue;
      }
      final overridePath = current.coverOverridePath ?? current.cachedCoverPath;
      final overrideReadable =
          overridePath != null &&
          File(overridePath).existsSync() &&
          File(overridePath).lengthSync() > 0;
      if (!recheckExists && !overrideReadable) {
        _pendingMissingLockedCovers.remove(entry.albumId);
        resetAlbumCover(entry.albumId);
      } else if (!recheckExists && _albums.any((a) => a.items.isNotEmpty)) {
        // Source asset confirmed deleted twice while MediaStore & device folders are active.
        _pendingMissingLockedCovers.remove(entry.albumId);
        resetAlbumCover(entry.albumId);
      }
    }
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

  bool _updateAlbumItemsInList(
    List<AlbumItem> list,
    String albumId,
    List<MediaItem> updatedItems,
  ) {
    for (var i = 0; i < list.length; i++) {
      final album = list[i];
      if (album.id == albumId) {
        list[i] = album.copyWith(items: updatedItems);
        return true;
      }
      if (album.isGroup) {
        final members = List<AlbumItem>.from(album.groupedAlbums);
        if (_updateAlbumItemsInList(members, albumId, updatedItems)) {
          list[i] = album.copyWith(groupedAlbums: members);
          return true;
        }
      }
    }
    return false;
  }

  // Updates every copy of the item (e.g. in "All" and grouped albums), not just one.
  void _retitleMediaInAlbums(
    List<AlbumItem> list,
    String mediaId,
    String title,
  ) {
    for (var i = 0; i < list.length; i++) {
      var album = list[i];
      if (album.items.any((m) => m.id == mediaId)) {
        album = album.copyWith(
          items: album.items
              .map((m) => m.id == mediaId ? m.copyWith(title: title) : m)
              .toList(),
        );
      }
      if (album.isGroup) {
        final members = List<AlbumItem>.from(album.groupedAlbums);
        _retitleMediaInAlbums(members, mediaId, title);
        album = album.copyWith(groupedAlbums: members);
      }
      list[i] = album;
    }
  }

  void _scheduleMediaResync() {
    _suppressMediaRefreshUntil = null;
    _mediaChangeDebounce?.cancel();
    _mediaChangeDebounce = Timer(const Duration(milliseconds: 900), () {
      unawaited(refreshMediaIfPermitted());
    });
  }

  Future<bool> renameMediaItem(
    String albumId,
    String mediaId,
    String newTitle,
  ) async {
    final trimmed = newTitle.trim();
    if (trimmed.isEmpty) return false;
    AlbumItem? album = findAlbumById(albumId);
    MediaItem? target = album?.items.where((m) => m.id == mediaId).firstOrNull;
    if (target == null) {
      for (final entry in _collectSearchableAlbums(_albums)) {
        final found = entry.album.items
            .where((m) => m.id == mediaId)
            .firstOrNull;
        if (found != null) {
          album = entry.album;
          target = found;
          break;
        }
      }
    }
    if (album == null || target == null) return false;

    final existingExt = extractMediaExtension(target);
    final sanitized = sanitizeFilenameBase(trimmed);
    if (sanitized.isEmpty) return false;
    final safeBase = stripFilenameExtension(
      sanitized,
      expectedExtension: existingExt,
    );
    final finalName = existingExt.isNotEmpty
        ? '$safeBase$existingExt'
        : safeBase;

    void showTitle(String title) {
      _retitleMediaInAlbums(_albums, mediaId, title);
      for (var i = 0; i < _exploreMediaItems.length; i++) {
        if (_exploreMediaItems[i].id == mediaId) {
          _exploreMediaItems[i] = _exploreMediaItems[i].copyWith(title: title);
        }
      }
      notifyListeners();
    }

    final realFiles = _mediaService is PhotoManagerMediaService;
    if (realFiles) {
      final previousTitle = target.title;
      showTitle(finalName);
      final ok = await _mediaService.renameAssetFile(target, finalName);
      if (!ok) {
        showTitle(previousTitle);
        unawaited(
          FileActivityNotifications.instance.notify(
            'Rename failed',
            'Could not rename "${target.title}". Check All files access in Settings.',
          ),
        );
        return false;
      }
      _scheduleMediaResync();
    } else {
      _customMediaTitles[mediaId] = finalName;
      _preferences?.setString(
        'media.customTitles',
        jsonEncode(_customMediaTitles),
      );
    }
    _recordMediaAliases(mediaId, [
      target.title,
      target.assetEntity?.title,
      trimmed,
      finalName,
    ]);

    showTitle(finalName);
    unawaited(
      FileActivityNotifications.instance.notify(
        'File renamed',
        'Renamed "${target.title}" to "$finalName"',
      ),
    );
    return true;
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

  static const Set<String> _knownMediaExtensions = {
    '.png',
    '.jpg',
    '.jpeg',
    '.webp',
    '.gif',
    '.heic',
    '.heif',
    '.avif',
    '.bmp',
    '.dng',
    '.raw',
    '.tiff',
    '.tif',
    '.mp4',
    '.mov',
    '.mkv',
    '.avi',
    '.webm',
    '.m4v',
    '.3gp',
    '.ts',
    '.flv',
  };

  static String sanitizeFilenameBase(String raw) => raw
      .replaceAll(RegExp(r'[/\\:*?"<>|\x00-\x1F]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim()
      .replaceAll(RegExp(r'[. ]+$'), '');

  static String stripFilenameExtension(
    String title, {
    String? expectedExtension,
  }) {
    final trimmed = title.trim();
    if (expectedExtension != null &&
        expectedExtension.isNotEmpty &&
        trimmed.toLowerCase().endsWith(expectedExtension.toLowerCase())) {
      return trimmed.substring(0, trimmed.length - expectedExtension.length);
    }
    final dot = trimmed.lastIndexOf('.');
    if (dot > 0 && dot < trimmed.length - 1) {
      final ext = trimmed.substring(dot).toLowerCase();
      if (_knownMediaExtensions.contains(ext)) {
        return trimmed.substring(0, dot);
      }
    }
    return trimmed;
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
    final cleanBase = sanitizeFilenameBase(baseName);
    if (cleanBase.isEmpty || orderedMediaIds.isEmpty) {
      return BatchRenameResult(
        renamedCount: 0,
        skippedCount: 0,
        firstPreview: '',
        lastPreview: '',
      );
    }

    final album = findAlbumById(albumId);
    if (album == null) {
      return BatchRenameResult(
        renamedCount: 0,
        skippedCount: orderedMediaIds.length,
        firstPreview: '',
        lastPreview: '',
      );
    }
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
      _retitleMediaInAlbums(_albums, id, candidate);
      notifyListeners();
      firstPreview ??= candidate;
      lastPreview = candidate;
      renamedCount++;
      seq++;
    }

    if (newNames.isNotEmpty) {
      for (final entry in newNames.entries) {
        final orig = itemsById[entry.key];
        if (_mediaService is! PhotoManagerMediaService) {
          _customMediaTitles[entry.key] = entry.value;
        }
        _recordMediaAliases(entry.key, [
          orig?.title,
          orig?.assetEntity?.title,
          entry.value,
        ], persist: false);
      }
      if (_mediaService is! PhotoManagerMediaService) {
        _preferences?.setString(
          'media.customTitles',
          jsonEncode(_customMediaTitles),
        );
      }
      _persistTitleAliases();
      final current = findAlbumById(albumId);
      if (current != null) {
        final updatedItems = current.items.map((item) {
          final updatedTitle = newNames[item.id];
          return updatedTitle != null
              ? item.copyWith(title: updatedTitle)
              : item;
        }).toList();
        _updateAlbumItemsInList(_albums, albumId, updatedItems);
      }
      for (var i = 0; i < _exploreMediaItems.length; i++) {
        final updatedTitle = newNames[_exploreMediaItems[i].id];
        if (updatedTitle != null) {
          _exploreMediaItems[i] = _exploreMediaItems[i].copyWith(
            title: updatedTitle,
          );
        }
      }
      notifyListeners();
      if (_mediaService is PhotoManagerMediaService) _scheduleMediaResync();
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
    _suppressMediaRefreshUntil = DateTime.now().add(const Duration(seconds: 2));
    final transferTitle = 'Moving to "${dst.title}"';
    transferProgress.value = TransferProgress(transferTitle, 0, moving.length);
    unawaited(
      FileActivityNotifications.instance.showProgress(
        progress: 0,
        total: moving.length,
      ),
    );
    var completed = false;
    try {
      for (var index = 0; index < moving.length; index++) {
        await _mediaService.moveAssetsToAlbum([moving[index]], dst);
        _updateTransferProgress(transferTitle, index + 1, moving.length);
      }

      final remaining = src.items
          .where((m) => !mediaIds.contains(m.id))
          .toList();
      _albums[srcIdx] = src.copyWith(
        items: remaining,
        displayItemCount: (src.displayItemCount - moving.length).clamp(
          0,
          999999,
        ),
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
      completed = true;
      unawaited(
        FileActivityNotifications.instance.finishProgress(
          'Moved ${moving.length} items to "${dst.title}"',
        ),
      );
    } finally {
      if (!completed) {
        transferProgress.value = null;
        transferMinimized = false;
        notifyListeners();
        unawaited(
          FileActivityNotifications.instance.cancelProgress(
            failureMessage: 'Could not finish moving items to "${dst.title}".',
          ),
        );
      }
    }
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
    _suppressMediaRefreshUntil = DateTime.now().add(const Duration(seconds: 2));
    final transferTitle = 'Copying to "${dst.title}"';
    transferProgress.value = TransferProgress(transferTitle, 0, copying.length);
    unawaited(
      FileActivityNotifications.instance.showProgress(
        progress: 0,
        total: copying.length,
        icon: FileActivityNotifications.copyIcon,
      ),
    );
    var completed = false;
    try {
      for (var index = 0; index < copying.length; index++) {
        await _mediaService.copyAssetsToAlbum([copying[index]], dst);
        _updateTransferProgress(
          transferTitle,
          index + 1,
          copying.length,
          icon: FileActivityNotifications.copyIcon,
        );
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
      completed = true;
      unawaited(
        FileActivityNotifications.instance.finishProgress(
          'Copied ${copying.length} items to "${dst.title}"',
          icon: FileActivityNotifications.copyIcon,
        ),
      );
    } finally {
      if (!completed) {
        transferProgress.value = null;
        transferMinimized = false;
        notifyListeners();
        unawaited(
          FileActivityNotifications.instance.cancelProgress(
            failureMessage: 'Could not finish copying items to "${dst.title}".',
            icon: FileActivityNotifications.copyIcon,
          ),
        );
      }
    }
  }

  Future<bool> lockAlbumInVault(String albumId) async {
    final initial = findAlbumById(albumId);
    if (initial == null) return false;
    if (initial.isGroup) {
      var lockedAny = false;
      for (final child in List<AlbumItem>.from(initial.groupedAlbums)) {
        if (await lockAlbumInVault(child.id)) lockedAny = true;
      }
      _albums.removeWhere((a) => a.id == albumId);
      _persistAlbumSnapshot();
      notifyListeners();
      return lockedAny;
    }

    if (!initial.hasLoadedAllItems && initial.pathEntity != null) {
      await ensureAlbumItemsLoaded(albumId, loadAllPages: true);
    }
    final album = findAlbumById(albumId) ?? initial;
    final vaultBatchId =
        'vault_${DateTime.now().microsecondsSinceEpoch}_${albumId.hashCode.abs()}';
    final existingVaultIds = _vaultItems.map((m) => m.id).toSet();
    final added = album.items
        .where((m) => !existingVaultIds.contains(m.id))
        .map(
          (m) => m.copyWith(
            sourceAlbumId: albumId,
            vaultBatchId: vaultBatchId,
          ),
        )
        .toList();
    _vaultItems.insertAll(0, added);
    final coverAssetId =
        album.customCoverAssetId ??
        album.coverAsset?.id ??
        (added.isNotEmpty ? added.first.assetEntity?.id : null);
    _vaultAlbumGroups.removeWhere((g) => g.vaultBatchId == vaultBatchId);
    _vaultAlbumGroups.insert(
      0,
      VaultAlbumGroup(
        vaultBatchId: vaultBatchId,
        originalAlbumId: albumId,
        title: album.title,
        relativePath: album.relativePath,
        coverPath: album.coverOverridePath ?? album.cachedCoverPath,
        coverAssetId: coverAssetId,
        itemCount: added.isNotEmpty ? added.length : album.displayItemCount,
        displaySize: album.displaySize,
        sizeBytesMb: album.sizeBytesMb,
        lockedAtMs: DateTime.now().millisecondsSinceEpoch,
        itemIds: added.map((m) => m.id).toList(),
      ),
    );
    _removeAlbumFromList(_albums, albumId);
    _pruneEmptyContainers();
    _persistVaultAlbumGroups();
    _persistAlbumSnapshot();
    notifyListeners();
    return true;
  }

  void restoreVaultAlbumGroup(String vaultBatchId) {
    final idx = _vaultAlbumGroups.indexWhere(
      (g) => g.vaultBatchId == vaultBatchId,
    );
    if (idx == -1) return;
    final group = _vaultAlbumGroups[idx];
    final items = vaultItemsForGroup(vaultBatchId);
    if (items.isNotEmpty) {
      final ids = items.map((m) => m.id).toSet();
      _vaultItems.removeWhere((m) => ids.contains(m.id));
      final existing = findAlbumById(group.originalAlbumId);
      if (existing != null) {
        for (final item in items) {
          _restoreMediaItemToAlbumList(_albums, group.originalAlbumId, item);
        }
      } else {
        _albums.insert(
          0,
          AlbumItem(
            id: group.originalAlbumId,
            title: group.title,
            displayItemCount: items.length,
            displaySize: group.displaySize,
            sizeBytesMb: group.sizeBytesMb,
            dateRange: 'Restored',
            latestDate: '',
            coverStyle: 0,
            coverPalette: const [Color(0xFF2B2F36), Color(0xFF1A1D22)],
            items: items,
            relativePath: group.relativePath,
            cachedCoverPath: group.coverPath,
            hasLoadedAllItems: true,
          ),
        );
      }
    }
    _vaultAlbumGroups.removeWhere((g) => g.vaultBatchId == vaultBatchId);
    _persistVaultAlbumGroups();
    _persistAlbumSnapshot();
    notifyListeners();
  }

  Future<bool> permanentlyDeleteVaultAlbumGroup(String vaultBatchId) async {
    final items = vaultItemsForGroup(vaultBatchId);
    if (items.isNotEmpty) {
      final ok = await permanentlyDeleteVaultItems(
        items.map((m) => m.id).toSet(),
      );
      if (!ok) return false;
    }
    _vaultAlbumGroups.removeWhere((g) => g.vaultBatchId == vaultBatchId);
    _persistVaultAlbumGroups();
    notifyListeners();
    return true;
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
    _pruneVaultAlbumGroups(removedItemIds: mediaIds);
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
    final targets = _vaultItems
        .where((item) => mediaIds.contains(item.id))
        .toList();
    if (targets.isEmpty) return false;
    try {
      await _mediaService.deleteAssetsPermanently(targets);
    } catch (_) {
      return false;
    }
    _vaultItems.removeWhere((item) => mediaIds.contains(item.id));
    _pruneVaultAlbumGroups(removedItemIds: mediaIds);
    notifyListeners();
    return true;
  }

  List<MediaItem> _collectMediaItemsByIds(
    String preferredAlbumId,
    Set<String> mediaIds,
  ) {
    final collected = <String, MediaItem>{};
    final preferred = findAlbumById(preferredAlbumId);
    if (preferred != null) {
      for (final m in preferred.items) {
        if (mediaIds.contains(m.id)) {
          collected.putIfAbsent(
            m.id,
            () => m.copyWith(sourceAlbumId: m.sourceAlbumId ?? preferred.id),
          );
        }
      }
    }
    if (collected.length < mediaIds.length) {
      for (final entry in _collectSearchableAlbums(_albums)) {
        for (final m in entry.album.items) {
          if (mediaIds.contains(m.id)) {
            collected.putIfAbsent(
              m.id,
              () =>
                  m.copyWith(sourceAlbumId: m.sourceAlbumId ?? entry.album.id),
            );
          }
        }
      }
    }
    if (collected.length < mediaIds.length) {
      for (final m in _exploreMediaItems) {
        if (mediaIds.contains(m.id)) {
          collected.putIfAbsent(m.id, () => m);
        }
      }
    }
    return collected.values.toList();
  }

  bool _removeMediaIdsFromAlbumList(
    List<AlbumItem> list,
    Set<String> mediaIds,
  ) {
    var changed = false;
    for (var i = 0; i < list.length; i++) {
      final album = list[i];
      if (album.isGroup && album.groupedAlbums.isNotEmpty) {
        final members = List<AlbumItem>.from(album.groupedAlbums);
        if (_removeMediaIdsFromAlbumList(members, mediaIds)) {
          changed = true;
          list[i] = album.copyWith(
            groupedAlbums: members,
            displayItemCount: members.fold<int>(
              0,
              (sum, c) => sum + c.displayItemCount,
            ),
          );
        }
        continue;
      }
      final beforeCount = album.items.length;
      final remaining = album.items
          .where((m) => !mediaIds.contains(m.id))
          .toList();
      final removedHere = beforeCount - remaining.length;
      if (removedHere > 0) {
        changed = true;
        list[i] = album.copyWith(
          items: remaining,
          displayItemCount: (album.displayItemCount - removedHere).clamp(
            0,
            999999,
          ),
        );
      }
    }
    return changed;
  }

  void _removeMediaIdsFromState(
    Set<String> mediaIds, {
    bool removeFromTrash = false,
  }) {
    if (mediaIds.isEmpty) return;
    _removeMediaIdsFromAlbumList(_albums, mediaIds);
    _exploreMediaItems.removeWhere((m) => mediaIds.contains(m.id));
    _vaultItems.removeWhere((m) => mediaIds.contains(m.id));
    if (removeFromTrash) {
      _trashItems.removeWhere((m) => mediaIds.contains(m.id));
    }
    if (activeVideoItem != null && mediaIds.contains(activeVideoItem!.id)) {
      unawaited(stopActiveVideoPlayback());
    }
    _pruneEmptyContainers();
  }

  bool _restoreMediaItemToAlbumList(
    List<AlbumItem> list,
    String targetId,
    MediaItem item,
  ) {
    for (var i = 0; i < list.length; i++) {
      final album = list[i];
      if (album.id == targetId && !album.isGroup) {
        if (!album.items.any((m) => m.id == item.id)) {
          list[i] = album.copyWith(
            items: [item, ...album.items],
            displayItemCount: album.displayItemCount + 1,
          );
        }
        return true;
      }
      if (album.isGroup && album.groupedAlbums.isNotEmpty) {
        final members = List<AlbumItem>.from(album.groupedAlbums);
        if (_restoreMediaItemToAlbumList(members, targetId, item)) {
          list[i] = album.copyWith(
            groupedAlbums: members,
            displayItemCount: members.fold<int>(
              0,
              (sum, c) => sum + c.displayItemCount,
            ),
          );
          return true;
        }
      }
    }
    return false;
  }

  Future<bool> permanentlyDeleteMediaItem(
    String albumId,
    MediaItem item,
  ) async {
    _suppressMediaRefreshUntil = DateTime.now().add(const Duration(seconds: 2));
    try {
      await _mediaService.deleteAssetsPermanently([item]);
    } catch (_) {
      return false;
    }

    _removeMediaIdsFromState({item.id}, removeFromTrash: true);
    _persistAlbumSnapshot();
    notifyListeners();
    if (_albums.any(
      (a) => a.isCustomCoverLocked && a.customCoverAssetId == item.id,
    )) {
      unawaited(_hydrateAndVerifyLockedCovers());
    }
    unawaited(
      FileActivityNotifications.instance.notify(
        'File deleted',
        'Deleted "${item.title}" permanently',
      ),
    );
    return true;
  }

  Future<bool> moveItemsToTrash(String albumId, Set<String> mediaIds) async {
    if (mediaIds.isEmpty) return false;
    _suppressMediaRefreshUntil = DateTime.now().add(const Duration(seconds: 2));

    final alreadyTrashedIds = _trashItems
        .where((m) => mediaIds.contains(m.id))
        .map((m) => m.id)
        .toSet();
    if (alreadyTrashedIds.length == mediaIds.length) {
      return permanentlyDeleteTrashItems(mediaIds);
    }

    final moving = _collectMediaItemsByIds(albumId, mediaIds);
    if (moving.isEmpty) return false;

    try {
      await _mediaService.moveAssetsToTrash(moving);
    } catch (_) {
      return false;
    }
    final movedIds = moving.map((m) => m.id).toSet();
    _removeMediaIdsFromState(movedIds);
    final existingTrashIds = _trashItems.map((m) => m.id).toSet();
    _trashItems.insertAll(
      0,
      moving.where((m) => !existingTrashIds.contains(m.id)),
    );
    _persistAlbumSnapshot();
    notifyListeners();
    unawaited(
      FileActivityNotifications.instance.notify(
        'Moved to Trash',
        moving.length == 1
            ? 'Moved "${moving.first.title}" to Trash'
            : 'Moved ${moving.length} items to Trash',
      ),
    );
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

    try {
      await _mediaService.restoreAssetsFromTrash(restoring);
    } catch (_) {
      return;
    }
    _trashItems.removeWhere((m) => mediaIds.contains(m.id));
    _pruneTrashAlbumGroups(removedItemIds: mediaIds);
    for (final item in restoring) {
      final targetId = item.sourceAlbumId;
      if (targetId != null &&
          _restoreMediaItemToAlbumList(_albums, targetId, item)) {
        continue;
      }
      final fallbackIdx = _albums.indexWhere((a) => !a.isGroup);
      if (fallbackIdx != -1) {
        final album = _albums[fallbackIdx];
        if (!album.items.any((m) => m.id == item.id)) {
          _albums[fallbackIdx] = album.copyWith(
            items: [item, ...album.items],
            displayItemCount: album.displayItemCount + 1,
          );
        }
      }
    }
    _exploreIndexComplete = false;
    _persistAlbumSnapshot();
    notifyListeners();
  }

  Future<bool> permanentlyDeleteTrashItems(Set<String> mediaIds) async {
    final targets = _trashItems.where((m) => mediaIds.contains(m.id)).toList();
    if (targets.isEmpty) return false;
    try {
      await _mediaService.deleteAssetsPermanently(targets);
    } catch (_) {
      return false;
    }
    _removeMediaIdsFromState(mediaIds, removeFromTrash: true);
    _pruneTrashAlbumGroups(removedItemIds: mediaIds);
    _persistAlbumSnapshot();
    notifyListeners();
    if (targets.any(
      (item) => _albums.any(
        (a) => a.isCustomCoverLocked && a.customCoverAssetId == item.id,
      ),
    )) {
      unawaited(_hydrateAndVerifyLockedCovers());
    }
    return true;
  }

  Future<bool> restoreTrashAlbumGroup(String trashBatchId) async {
    final idx = _trashAlbumGroups.indexWhere(
      (g) => g.trashBatchId == trashBatchId,
    );
    if (idx == -1) return false;
    final group = _trashAlbumGroups[idx];
    final items = trashItemsForGroup(trashBatchId);
    if (items.isNotEmpty) {
      try {
        await _mediaService.restoreAssetsFromTrash(items);
      } catch (_) {
        return false;
      }
      final ids = items.map((m) => m.id).toSet();
      _trashItems.removeWhere((m) => ids.contains(m.id));
      final existing = findAlbumById(group.originalAlbumId);
      if (existing != null) {
        for (final item in items) {
          _restoreMediaItemToAlbumList(_albums, group.originalAlbumId, item);
        }
      } else {
        _albums.insert(
          0,
          AlbumItem(
            id: group.originalAlbumId,
            title: group.title,
            displayItemCount: items.length,
            displaySize: group.displaySize,
            sizeBytesMb: group.sizeBytesMb,
            dateRange: 'Restored',
            latestDate: '',
            coverStyle: 0,
            coverPalette: const [Color(0xFF2B2F36), Color(0xFF1A1D22)],
            items: items,
            relativePath: group.relativePath,
            cachedCoverPath: group.coverPath,
            hasLoadedAllItems: true,
          ),
        );
      }
    }
    _trashAlbumGroups.removeWhere((g) => g.trashBatchId == trashBatchId);
    _persistTrashAlbumGroups();
    _exploreIndexComplete = false;
    _persistAlbumSnapshot();
    notifyListeners();
    return true;
  }

  Future<bool> permanentlyDeleteTrashAlbumGroup(String trashBatchId) async {
    final items = trashItemsForGroup(trashBatchId);
    if (items.isNotEmpty) {
      final ok = await permanentlyDeleteTrashItems(
        items.map((m) => m.id).toSet(),
      );
      if (!ok) return false;
    }
    _trashAlbumGroups.removeWhere((g) => g.trashBatchId == trashBatchId);
    _persistTrashAlbumGroups();
    notifyListeners();
    return true;
  }

  Future<bool> emptyTrash() async {
    if (_trashItems.isEmpty && _trashAlbumGroups.isEmpty) return true;
    final targets = List<MediaItem>.from(_trashItems);
    if (targets.isNotEmpty) {
      try {
        await _mediaService.deleteAssetsPermanently(targets);
      } catch (_) {
        return false;
      }
      _removeMediaIdsFromState(
        targets.map((m) => m.id).toSet(),
        removeFromTrash: true,
      );
    }
    _trashAlbumGroups.clear();
    _persistTrashAlbumGroups();
    _persistAlbumSnapshot();
    notifyListeners();
    unawaited(_hydrateAndVerifyLockedCovers());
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
    Future<void>.delayed(const Duration(milliseconds: 500), () {
      if (transferProgress.value?.total == total &&
          transferProgress.value?.title == title) {
        transferProgress.value = null;
        transferMinimized = false;
        notifyListeners();
      }
    });
  }

  void _updateTransferProgress(
    String title,
    int completed,
    int total, {
    String icon = FileActivityNotifications.defaultIcon,
  }) {
    transferProgress.value = TransferProgress(title, completed, total);
    unawaited(
      FileActivityNotifications.instance.showProgress(
        progress: completed,
        total: total,
        icon: icon,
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
    final isAmoled = option == AppThemeOption.amoled;
    _settings = _settings.copyWith(
      themeOption: option,
      amoledPitchBlack: isAmoled,
    );
    if (_preferences != null) {
      unawaited(
        _preferences!.setString('settings.theme', option.name).then((_) {}),
      );
      unawaited(
        _preferences!.setBool('settings.amoledPitchBlack', isAmoled).then((_) {}),
      );
    }
    notifyListeners();
  }

  void setAccentColor(Color color) {
    _settings = _settings.copyWith(
      paletteSource: AppPaletteSource.preset,
      materialYouDynamic: false,
      accentColor: color,
      clearCustomSpectrumColor: true,
    );
    _preferences?.setString('settings.paletteSource', AppPaletteSource.preset.name);
    _preferences?.setBool('settings.materialYouDynamic', false);
    _preferences?.setInt('settings.accentColor', color.toARGB32());
    _preferences?.remove('settings.customSpectrumColor');
    notifyListeners();
  }

  void setCustomSpectrumColor(Color color) {
    final argb = color.toARGB32();
    final updatedSaved = <int>[
      argb,
      ..._settings.savedCustomPalettes.where((c) => c != argb),
    ].take(6).toList();
    _settings = _settings.copyWith(
      paletteSource: AppPaletteSource.customHex,
      materialYouDynamic: false,
      accentColor: color,
      customSpectrumColor: color,
      savedCustomPalettes: updatedSaved,
    );
    _preferences?.setString(
      'settings.paletteSource',
      AppPaletteSource.customHex.name,
    );
    _preferences?.setBool('settings.materialYouDynamic', false);
    _preferences?.setInt('settings.accentColor', argb);
    _preferences?.setInt('settings.customSpectrumColor', argb);
    _preferences?.setStringList(
      'settings.savedCustomPalettes',
      updatedSaved.map((c) => c.toString()).toList(),
    );
    notifyListeners();
  }

  void deleteCustomSpectrumColor(int argb) {
    final updatedSaved = _settings.savedCustomPalettes
        .where((c) => c != argb)
        .toList();
    final wasActive = _settings.customSpectrumColor?.toARGB32() == argb;
    if (wasActive) {
      const fallback = Color(0xFFFFFFFF);
      _settings = _settings.copyWith(
        paletteSource: AppPaletteSource.preset,
        materialYouDynamic: false,
        accentColor: fallback,
        clearCustomSpectrumColor: true,
        savedCustomPalettes: updatedSaved,
      );
      _preferences?.setString(
        'settings.paletteSource',
        AppPaletteSource.preset.name,
      );
      _preferences?.setBool('settings.materialYouDynamic', false);
      _preferences?.setInt('settings.accentColor', fallback.toARGB32());
      _preferences?.remove('settings.customSpectrumColor');
    } else {
      _settings = _settings.copyWith(savedCustomPalettes: updatedSaved);
    }
    _preferences?.setStringList(
      'settings.savedCustomPalettes',
      updatedSaved.map((c) => c.toString()).toList(),
    );
    notifyListeners();
  }

  void setColorFidelity(AppColorFidelity fidelity) {
    _settings = _settings.copyWith(colorFidelity: fidelity);
    _preferences?.setString('settings.colorFidelity', fidelity.name);
    notifyListeners();
  }

  void setContrastOption(AppContrastOption option) {
    _settings = _settings.copyWith(contrastOption: option);
    _preferences?.setString('settings.contrastOption', option.name);
    notifyListeners();
  }

  void setTypographyStyle(AppTypographyStyle style) {
    _settings = _settings.copyWith(typographyStyle: style);
    _preferences?.setString('settings.typographyStyle', style.name);
    notifyListeners();
  }

  void setAmoledPitchBlack(bool enabled) {
    // Only toggles pure-black outer canvas; never alters paletteSource,
    // Material You, or customHex.
    _settings = _settings.copyWith(amoledPitchBlack: enabled);
    _preferences?.setBool('settings.amoledPitchBlack', enabled);
    notifyListeners();
  }

  void setMaterialYouDynamic(bool enabled) {
    final nextSource = enabled
        ? AppPaletteSource.materialYou
        : (_settings.customSpectrumColor != null
              ? AppPaletteSource.customHex
              : AppPaletteSource.preset);
    _settings = _settings.copyWith(
      materialYouDynamic: enabled,
      paletteSource: nextSource,
    );
    _preferences?.setBool('settings.materialYouDynamic', enabled);
    _preferences?.setString('settings.paletteSource', nextSource.name);
    notifyListeners();
    if (enabled) {
      unawaited(refreshDynamicPalette());
    }
  }

  void setMaterialYouVariant(String variant) {
    _settings = _settings.copyWith(
      materialYouDynamic: true,
      paletteSource: AppPaletteSource.materialYou,
      materialYouVariant: variant,
    );
    _preferences?.setBool('settings.materialYouDynamic', true);
    _preferences?.setString(
      'settings.paletteSource',
      AppPaletteSource.materialYou.name,
    );
    _preferences?.setString('settings.materialYouVariant', variant);
    notifyListeners();
    if (variant == 'wallpaper') {
      unawaited(refreshDynamicPalette());
    }
  }

  void setMaterialYouCustomSeed(Color color) {
    final argb = color.toARGB32();
    _settings = _settings.copyWith(
      materialYouDynamic: true,
      paletteSource: AppPaletteSource.materialYou,
      materialYouVariant: 'custom_hex',
      materialYouCustomSeed: color,
    );
    _preferences?.setBool('settings.materialYouDynamic', true);
    _preferences?.setString(
      'settings.paletteSource',
      AppPaletteSource.materialYou.name,
    );
    _preferences?.setString('settings.materialYouVariant', 'custom_hex');
    _preferences?.setInt('settings.materialYouCustomSeed', argb);
    notifyListeners();
  }

  Future<void> refreshDynamicPalette() async {
    try {
      final raw = await const MethodChannel(
        'solarium/device_storage',
      ).invokeMethod<dynamic>('getDynamicPaletteColors');
      if (raw is Map && raw['available'] == true) {
        final accentInt = (raw['accent'] as num?)?.toInt();
        if (accentInt != null) {
          _settings = _settings.copyWith(dynamicSeedColor: Color(accentInt));
          _preferences?.setInt('settings.dynamicSeedColor', accentInt);
          notifyListeners();
        }
      }
    } catch (_) {}
  }

  void setSurfaceGreyColor(Color? color) {
    if (color == null) {
      _settings = _settings.copyWith(clearSurfaceGreyColor: true);
      _preferences?.remove('settings.surfaceGreyColor');
    } else {
      _settings = _settings.copyWith(surfaceGreyColor: color);
      _preferences?.setInt('settings.surfaceGreyColor', color.toARGB32());
    }
    notifyListeners();
  }

  Future<bool> _ensureCustomFontLoaded(String name, String path) async {
    final family = SolariumTheme.fontFamilyFor('Custom: $name');
    if (family == null) return false;
    if (_loadedFontFamilies.contains(family)) return true;
    final file = File(path);
    if (!await file.exists()) return false;
    try {
      final bytes = await file.readAsBytes();
      final data = ByteData.sublistView(Uint8List.fromList(bytes));
      final loader = FontLoader(family)..addFont(Future.value(data));
      await loader.load();
      _loadedFontFamilies.add(family);
      return true;
    } catch (_) {
      return false;
    }
  }

  void setDisplayFont(String font) {
    if (font.startsWith('Custom:')) {
      final name = font.substring('Custom:'.length).trim();
      final imported = _importedFonts.firstWhere(
        (entry) => entry['name'] == name,
        orElse: () => const <String, String>{},
      );
      final path = imported['path'] ?? _settings.displayFontPath;
      if (path == null) return;
      _settings = _settings.copyWith(displayFont: font, displayFontPath: path);
      _preferences?.setString('settings.displayFont', font);
      _preferences?.setString('settings.displayFontPath', path);
      _typographyRevision++;
      notifyListeners();
      unawaited(
        _ensureCustomFontLoaded(name, path).then((loaded) {
          if (loaded) {
            _typographyRevision++;
            notifyListeners();
          }
        }),
      );
      return;
    }
    _settings = _settings.copyWith(
      displayFont: font,
      displayFontPath: null,
      clearDisplayFont: font == 'System Default',
    );
    if (font == 'System Default') {
      _preferences?.remove('settings.displayFont');
      _preferences?.remove('settings.displayFontPath');
    } else {
      _preferences?.setString('settings.displayFont', font);
      _preferences?.remove('settings.displayFontPath');
    }
    _typographyRevision++;
    notifyListeners();
  }

  void setBodyFont(String font) {
    if (font.startsWith('Custom:')) {
      final name = font.substring('Custom:'.length).trim();
      final imported = _importedFonts.firstWhere(
        (entry) => entry['name'] == name,
        orElse: () => const <String, String>{},
      );
      final path = imported['path'] ?? _settings.bodyFontPath;
      if (path == null) return;
      _settings = _settings.copyWith(bodyFont: font, bodyFontPath: path);
      _preferences?.setString('settings.bodyFont', font);
      _preferences?.setString('settings.bodyFontPath', path);
      _typographyRevision++;
      notifyListeners();
      unawaited(
        _ensureCustomFontLoaded(name, path).then((loaded) {
          if (loaded) {
            _typographyRevision++;
            notifyListeners();
          }
        }),
      );
      return;
    }
    _settings = _settings.copyWith(
      bodyFont: font,
      bodyFontPath: null,
      clearBodyFont: font == 'System Default',
    );
    if (font == 'System Default') {
      _preferences?.remove('settings.bodyFont');
      _preferences?.remove('settings.bodyFontPath');
    } else {
      _preferences?.setString('settings.bodyFont', font);
      _preferences?.remove('settings.bodyFontPath');
    }
    _typographyRevision++;
    notifyListeners();
  }

  Future<bool> pickAndApplyCustomFontForSlot({required bool isDisplay}) async {
    try {
      final result = await _fontChannel.invokeMapMethod<String, dynamic>(
        'pickFontFile',
      );
      final pickedPath = result?['path'] as String?;
      final name = result?['name'] as String?;
      if (pickedPath == null || name == null) return false;
      final normalizedName = name.trim();
      final bytes = await File(pickedPath).readAsBytes();
      final supportDir = await getApplicationSupportDirectory();
      final fontsDir = Directory('${supportDir.path}/fonts');
      if (!await fontsDir.exists()) {
        await fontsDir.create(recursive: true);
      }
      final persistedPath = '${fontsDir.path}/$normalizedName';
      if (!await File(persistedPath).exists()) {
        await File(persistedPath).writeAsBytes(bytes, flush: true);
      }
      final label = 'Custom: $normalizedName';
      final family = SolariumTheme.fontFamilyFor(label);
      if (family == null) return false;
      final data = ByteData.sublistView(Uint8List.fromList(bytes));
      final loader = FontLoader(family)..addFont(Future.value(data));
      await loader.load();
      _loadedFontFamilies.add(family);

      final exists = _importedFonts.any(
        (entry) => (entry['name'] ?? '').toLowerCase() ==
            normalizedName.toLowerCase(),
      );
      if (!exists) {
        _importedFonts.add({'name': normalizedName, 'path': persistedPath});
        await _preferences?.setStringList(
          'settings.importedFonts',
          _importedFonts
              .map((entry) => '${entry['name']}\t${entry['path']}')
              .toList(),
        );
      }
      if (isDisplay) {
        _settings = _settings.copyWith(
          displayFont: label,
          displayFontPath: persistedPath,
        );
        await _preferences?.setString('settings.displayFont', label);
        await _preferences?.setString('settings.displayFontPath', persistedPath);
      } else {
        _settings = _settings.copyWith(
          bodyFont: label,
          bodyFontPath: persistedPath,
        );
        await _preferences?.setString('settings.bodyFont', label);
        await _preferences?.setString('settings.bodyFontPath', persistedPath);
      }
      _typographyRevision++;
      notifyListeners();
      return true;
    } catch (_) {
      return false;
    }
  }

  void setAppFont(String font) {
    if (font.startsWith('Custom:')) {
      final name = font.substring('Custom:'.length).trim();
      final imported = _importedFonts.firstWhere(
        (entry) => entry['name'] == name,
        orElse: () => const <String, String>{},
      );
      final path = imported['path'] ?? _settings.customFontPath;
      if (path == null) return;
      _settings = _settings.copyWith(
        appFont: font,
        customFontName: name,
        customFontPath: path,
      );
      _preferences?.setString('settings.appFont', font);
      _preferences?.setString('settings.customFontName', name);
      _preferences?.setString('settings.customFontPath', path);
      notifyListeners();
      unawaited(
        _ensureCustomFontLoaded(name, path).then((loaded) {
          if (loaded) notifyListeners();
        }),
      );
      return;
    }
    _settings = _settings.copyWith(appFont: font, clearCustomFont: true);
    _preferences?.setString('settings.appFont', font);
    _preferences?.remove('settings.customFontName');
    _preferences?.remove('settings.customFontPath');
    notifyListeners();
  }

  Future<bool> pickAndApplyCustomFont() async {
    try {
      final result = await _fontChannel.invokeMapMethod<String, dynamic>(
        'pickFontFile',
      );
      final pickedPath = result?['path'] as String?;
      final name = result?['name'] as String?;
      if (pickedPath == null || name == null) return false;
      final normalizedName = name.trim();
      final bytes = await File(pickedPath).readAsBytes();
      final supportDir = await getApplicationSupportDirectory();
      final fontsDir = Directory('${supportDir.path}/fonts');
      if (!await fontsDir.exists()) {
        await fontsDir.create(recursive: true);
      }

      // Check if the exact same font is already stored (by name, path, or bytes).
      Map<String, String>? existingMatch;
      for (final entry in _importedFonts) {
        final entryName = (entry['name'] ?? '').trim();
        final entryPath = entry['path'] ?? '';
        if (entryName.toLowerCase() == normalizedName.toLowerCase() ||
            entryPath == '${fontsDir.path}/$normalizedName') {
          existingMatch = entry;
          break;
        }
        if (entryPath.isNotEmpty) {
          final existingFile = File(entryPath);
          if (await existingFile.exists() &&
              await existingFile.length() == bytes.length) {
            final existingBytes = await existingFile.readAsBytes();
            if (listEquals(existingBytes, bytes)) {
              existingMatch = entry;
              break;
            }
          }
        }
      }

      final effectiveName = existingMatch != null
          ? (existingMatch['name'] ?? normalizedName)
          : normalizedName;
      final persistedPath = existingMatch != null
          ? (existingMatch['path'] ?? '${fontsDir.path}/$effectiveName')
          : '${fontsDir.path}/$effectiveName';
      if (existingMatch == null) {
        await File(persistedPath).writeAsBytes(bytes, flush: true);
      }

      final family = SolariumTheme.fontFamilyFor('Custom: $effectiveName');
      if (family == null) return false;
      final data = ByteData.sublistView(Uint8List.fromList(bytes));
      final loader = FontLoader(family)..addFont(Future.value(data));
      await loader.load();
      _loadedFontFamilies.add(family);

      _settings = _settings.copyWith(
        appFont: 'Custom: $effectiveName',
        customFontName: effectiveName,
        customFontPath: persistedPath,
      );
      await _preferences?.setString(
        'settings.appFont',
        'Custom: $effectiveName',
      );
      await _preferences?.setString('settings.customFontName', effectiveName);
      await _preferences?.setString('settings.customFontPath', persistedPath);
      if (existingMatch == null) {
        _importedFonts.add({'name': effectiveName, 'path': persistedPath});
        await _preferences?.setStringList(
          'settings.importedFonts',
          _importedFonts
              .map((entry) => '${entry['name']}\t${entry['path']}')
              .toList(),
        );
      }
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

  Future<bool> deleteImportedFont(String name) async {
    final index = _importedFonts.indexWhere((entry) => entry['name'] == name);
    if (index == -1) return false;
    final removed = _importedFonts.removeAt(index);
    final path = removed['path'];
    if (path != null && path.isNotEmpty) {
      try {
        final file = File(path);
        if (await file.exists()) {
          await file.delete();
        }
      } catch (_) {
        // Still remove the font entry even if the backing file is already gone.
      }
    }
    final family = SolariumTheme.fontFamilyFor('Custom: $name');
    if (family != null) {
      _loadedFontFamilies.remove(family);
    }
    await _preferences?.setStringList(
      'settings.importedFonts',
      _importedFonts
          .map((entry) => '${entry['name']}\t${entry['path']}')
          .toList(),
    );
    if (_settings.customFontName == name ||
        _settings.appFont == 'Custom: $name') {
      _settings = _settings.copyWith(
        appFont: 'System Default',
        clearCustomFont: true,
      );
      await _preferences?.setString('settings.appFont', 'System Default');
      await _preferences?.remove('settings.customFontName');
      await _preferences?.remove('settings.customFontPath');
    }
    notifyListeners();
    return true;
  }

  String get uploadedFontFamily => _uploadedFontFamily;

  void setRememberScrollPosition(bool enabled) {
    _settings = _settings.copyWith(rememberScrollPosition: true);
    _preferences?.setBool('settings.rememberScrollPosition', true);
    notifyListeners();
  }

  void setAlbumMosaicMode(bool isMosaic) {
    if (_settings.albumMosaicMode == isMosaic) return;
    _settings = _settings.copyWith(albumMosaicMode: isMosaic);
    _preferences?.setBool('settings.albumMosaicMode', isMosaic);
    notifyListeners();
  }

  void setGridColumns(int columns) {
    final clamped = columns.clamp(1, 32);
    if (_settings.gridColumns == clamped) return;
    _settings = _settings.copyWith(gridColumns: clamped);
    _preferences?.setInt('settings.gridColumns', clamped);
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

  Future<void> applyAppOrientation() async {
    // Keep the app strictly locked to portrait unless the user triggers an
    // explicit opt-in rotate action inside a media player.
    await SystemChrome.setPreferredOrientations(const [
      DeviceOrientation.portraitUp,
    ]);
    try {
      await const MethodChannel('solarium/device_storage').invokeMethod<bool>(
        'setScreenOrientation',
        {'mode': 'portrait'},
      );
    } on PlatformException {
      // Ignore on unsupported hosts.
    } on MissingPluginException {
      // Ignore in widget tests.
    }
  }

  void setPortraitModeLock(bool enabled) {
    if (_settings.portraitModeLock == enabled) return;
    _settings = _settings.copyWith(portraitModeLock: enabled);
    _preferences?.setBool('settings.portraitModeLock', enabled);
    unawaited(applyAppOrientation());
    notifyListeners();
  }

  void setVaultUseBiometric(bool enabled) {
    if (_settings.vaultUseBiometric == enabled) return;
    _settings = _settings.copyWith(vaultUseBiometric: enabled);
    _preferences?.setBool('settings.vaultUseBiometric', enabled);
    notifyListeners();
  }

  void setDeleteInstantly(bool enabled) {
    if (_settings.deleteInstantly == enabled) return;
    _settings = _settings.copyWith(deleteInstantly: enabled);
    _preferences?.setBool('settings.deleteInstantly', enabled);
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

  int? _nativeSmartEnhancePlayerId;

  bool get isNativeSmartEnhanceActive =>
      _nativeSmartEnhancePlayerId != null &&
      _nativeSmartEnhancePlayerId == _activeVideoController?.playerId;

  Future<bool> _attachNativeSmartEnhance(int playerId, bool enabled) async {
    try {
      final result = await const MethodChannel('solarium/device_storage')
          .invokeMethod<bool>('attachVideoSmartEnhance', {
            'playerId': playerId,
            'enabled': enabled,
          });
      return result == true;
    } catch (_) {
      return false;
    }
  }

  Future<void> _setNativeSmartEnhance(bool enabled) async {
    try {
      await const MethodChannel('solarium/device_storage')
          .invokeMethod<bool>('setVideoSmartEnhance', {
            'enabled': enabled,
            if (_nativeSmartEnhancePlayerId != null)
              'playerId': _nativeSmartEnhancePlayerId,
          });
    } catch (_) {}
  }

  void setVideoSmartEnhance(bool enabled) {
    if (_settings.videoSmartEnhance == enabled) return;
    _settings = _settings.copyWith(videoSmartEnhance: enabled);
    _preferences?.setBool('settings.videoSmartEnhance', enabled);
    unawaited(_setNativeSmartEnhance(enabled));
    notifyListeners();
  }

  void setVideoSkipSeconds(int seconds) {
    final clamped = seconds.clamp(1, 10);
    if (_settings.videoSkipSeconds == clamped) return;
    _settings = _settings.copyWith(videoSkipSeconds: clamped);
    _preferences?.setInt('settings.videoSkipSeconds', clamped);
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

  String? _customLanguageName;
  Map<String, String> _customLanguageOverrides = const {};

  String? get customLanguageName => _customLanguageName;

  void setAppLanguage(String lang) {
    _settings = _settings.copyWith(appLanguage: lang);
    _preferences?.setString('settings.appLanguage', lang);
    SolariumStrings.setActive(lang, customOverrides: _customLanguageOverrides);
    notifyListeners();
  }

  Future<bool> importLanguagePackFile(File file) async {
    try {
      final raw = await file.readAsString();
      final decoded = jsonDecode(raw);
      final parsed = SolariumStrings.parseLanguageJson(raw);
      if (parsed.isEmpty) return false;
      final fileName =
          file.uri.pathSegments
              .where((s) => s.isNotEmpty)
              .lastOrNull
              ?.replaceAll('.json', '') ??
          'Uploaded';
      final packName =
          (decoded is Map &&
              decoded['name'] is String &&
              (decoded['name'] as String).trim().isNotEmpty)
          ? (decoded['name'] as String).trim()
          : fileName;
      _customLanguageName = packName;
      _customLanguageOverrides = parsed;
      final label = 'Custom: $packName';
      _preferences?.setString('settings.customLanguageName', packName);
      _preferences?.setString(
        'settings.customLanguageStrings',
        jsonEncode(parsed),
      );
      setAppLanguage(label);
      return true;
    } catch (_) {
      return false;
    }
  }

  void setAutoPlayVideos(bool autoPlay) {
    _settings = _settings.copyWith(autoPlayVideos: autoPlay);
    notifyListeners();
  }

  void setTrashAutoDelete(TrashAutoDeleteOption option) {
    _settings = _settings.copyWith(trashAutoDelete: option);
    notifyListeners();
  }

  Future<Directory> getDesignatedSolariumFolder() async {
    if (Platform.isAndroid) {
      try {
        final publicDir = Directory(
          '/storage/emulated/0/Documents/Solarium Gallery',
        );
        if (!await publicDir.exists()) {
          await publicDir.create(recursive: true);
        }
        // Verify we can actually list/write in this directory
        final probe = File('${publicDir.path}/.solarium_probe');
        await probe.writeAsString('ok', flush: true);
        await probe.delete();
        return publicDir;
      } catch (_) {}
    }
    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory('${docs.path}/Solarium Gallery');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<List<Directory>> getAvailableBackupRoots() async {
    final roots = <Directory>[];
    final seen = <String>{};
    if (Platform.isAndroid) {
      for (final path in const [
        '/storage/emulated/0/Documents/Solarium Gallery',
        '/storage/emulated/0/Documents',
        '/storage/emulated/0/Download',
        '/storage/emulated/0',
      ]) {
        try {
          final dir = Directory(path);
          if (await dir.exists() && seen.add(dir.path)) {
            roots.add(dir);
          }
        } catch (_) {}
      }
    }
    final appFolder = await getDesignatedSolariumFolder();
    if (seen.add(appFolder.path)) {
      roots.add(appFolder);
    }
    return roots;
  }

  Future<bool> enableAutoCopy(String folderPath) async {
    var resolved = folderPath.trim();
    if (resolved.isEmpty) {
      final dir = await getDesignatedSolariumFolder();
      resolved = dir.path;
    }
    _settings = _settings.copyWith(
      autoCopyFolder: resolved,
      autoCopyEnabled: true,
    );
    _preferences?.setBool('settings.autoCopyEnabled', true);
    _preferences?.setString('settings.autoCopyFolder', resolved);
    final saved = await saveSettingsBackupFile(folderPath: resolved);
    notifyListeners();
    return saved != null;
  }

  void disableAutoCopy() {
    _settings = _settings.copyWith(autoCopyEnabled: false);
    _preferences?.setBool('settings.autoCopyEnabled', false);
    notifyListeners();
  }

  Future<void> setBackupFolder(String folderPath) async {
    final trimmed = folderPath.trim();
    if (trimmed.isEmpty) return;
    final dir = Directory(trimmed);
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    _settings = _settings.copyWith(autoCopyFolder: dir.path);
    _preferences?.setString('settings.autoCopyFolder', dir.path);
    notifyListeners();
  }

  static const String _backupFileName = 'solarium_gallery_backup.json';
  static const String _legacyBackupFileName = 'solarium_settings_backup.json';

  /// Writes the single backup file, replacing any previous one (including
  /// older timestamped copies and the legacy settings-only file).
  Future<File> _writeSingleBackup(Directory dir, String payload) async {
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    final target = File('${dir.path}/$_backupFileName');
    final tmp = File('${dir.path}/$_backupFileName.tmp');
    await tmp.writeAsString(payload, flush: true);
    if (await target.exists()) await target.delete();
    await tmp.rename(target.path);
    try {
      await for (final entity in dir.list(followLinks: false)) {
        if (entity is! File) continue;
        final name = entity.uri.pathSegments.last;
        final isOldCopy =
            name == _legacyBackupFileName ||
            (name.startsWith('solarium_gallery_backup_') &&
                name.endsWith('.json'));
        if (isOldCopy) {
          try {
            await entity.delete();
          } catch (_) {}
        }
      }
    } catch (_) {}
    return target;
  }

  Future<String?> saveSettingsBackupFile({String? folderPath}) async {
    try {
      final custom = (folderPath ?? _settings.autoCopyFolder)?.trim();
      final dir = (custom != null && custom.isNotEmpty)
          ? Directory(custom)
          : await getDesignatedSolariumFolder();
      final file = await _writeSingleBackup(dir, exportSettingsJson());
      return file.path;
    } catch (_) {
      return null;
    }
  }

  Future<String?> exportBackupToDesignatedFolder({
    String? folderPath,
    String? fileName,
  }) async {
    try {
      final custom = (folderPath ?? _settings.autoCopyFolder)?.trim();
      final dir = (custom != null && custom.isNotEmpty)
          ? Directory(custom)
          : await getDesignatedSolariumFolder();
      final file = await _writeSingleBackup(dir, exportSettingsJson());
      return file.path;
    } catch (_) {
      return null;
    }
  }

  Future<List<File>> listJsonBackupsInDesignatedFolder({
    String? folderPath,
  }) async {
    try {
      final custom = (folderPath ?? _settings.autoCopyFolder)?.trim();
      final dir = (custom != null && custom.isNotEmpty)
          ? Directory(custom)
          : await getDesignatedSolariumFolder();
      if (!await dir.exists()) return const [];
      final files = <File>[];
      await for (final entity in dir.list(followLinks: false)) {
        if (entity is File && entity.path.toLowerCase().endsWith('.json')) {
          files.add(entity);
        }
      }
      files.sort((a, b) {
        final am = a.statSync().modified;
        final bm = b.statSync().modified;
        return bm.compareTo(am);
      });
      return files;
    } catch (_) {
      return const [];
    }
  }

  Future<bool> importBackupFromFile(File file) async {
    try {
      if (!await file.exists()) return false;
      final contents = await file.readAsString();
      return await importSettingsJson(contents);
    } catch (_) {
      return false;
    }
  }

  Future<bool> restoreFromSavedBackupFile() async {
    try {
      final custom = _settings.autoCopyFolder?.trim();
      final dir = (custom != null && custom.isNotEmpty)
          ? Directory(custom)
          : await getDesignatedSolariumFolder();
      final file = File('${dir.path}/$_backupFileName');
      if (!await file.exists()) {
        final legacy = File('${dir.path}/$_legacyBackupFileName');
        if (await legacy.exists()) return await importBackupFromFile(legacy);
        final backups = await listJsonBackupsInDesignatedFolder();
        if (backups.isEmpty) return false;
        return await importBackupFromFile(backups.first);
      }
      return await importBackupFromFile(file);
    } catch (_) {
      return false;
    }
  }

  Future<bool> importSettingsJson(String rawJson) async {
    try {
      final decoded = jsonDecode(rawJson.trim());
      if (decoded is! Map<String, dynamic>) return false;
      final map = decoded;

      final fullPrefs = map['prefs'];
      if (fullPrefs is Map) {
        final applied = await _applyBackupPrefs(fullPrefs);
        if (applied) {
          _persistenceLoad = null;
          await _loadPersistedState();
          notifyListeners();
          unawaited(refreshMediaIfPermitted());
          return true;
        }
      }

      AppThemeOption theme = _settings.themeOption;
      final themeName = map['theme'] as String?;
      if (themeName != null) {
        theme = AppThemeOption.values.firstWhere(
          (e) => e.name == themeName,
          orElse: () => theme,
        );
      }

      Color accent = _settings.accentColor;
      final accentHex = map['accent'] as String?;
      if (accentHex != null && accentHex.startsWith('#')) {
        final hex = accentHex.substring(1);
        final parsed = int.tryParse(
          hex.length == 6 ? 'FF$hex' : hex,
          radix: 16,
        );
        if (parsed != null) accent = Color(parsed);
      }

      SlideshowTransition transition = _settings.slideshowTransition;
      final transitionName = map['slideshowTransition'] as String?;
      if (transitionName != null) {
        transition = SlideshowTransition.values.firstWhere(
          (e) => e.name == transitionName,
          orElse: () => transition,
        );
      }

      TrashAutoDeleteOption trashAutoDelete = _settings.trashAutoDelete;
      final trashName = map['trashAutoDelete'] as String?;
      if (trashName != null) {
        trashAutoDelete = TrashAutoDeleteOption.values.firstWhere(
          (e) => e.name == trashName,
          orElse: () => trashAutoDelete,
        );
      }

      _settings = _settings.copyWith(
        themeOption: theme,
        accentColor: accent,
        amoledPitchBlack: map['amoledPitchBlack'] as bool?,
        materialYouDynamic: map['materialYouDynamic'] as bool?,
        appFont: map['appFont'] as String?,
        customFontName: map['customFontName'] as String?,
        rememberScrollPosition: true,
        showHiddenItems: map['showHiddenItems'] as bool?,
        gridColumns: (map['gridColumns'] as num?)?.toInt().clamp(1, 32),
        showMediaBadges: map['showMediaBadges'] as bool?,
        carouselEnabled: map['carouselEnabled'] as bool?,
        omnidirectionalSelection: map['omnidirectionalSelection'] as bool?,
        portraitModeLock: map['portraitModeLock'] as bool?,
        vaultUseBiometric: map['vaultUseBiometric'] as bool?,
        deleteInstantly: map['deleteInstantly'] as bool?,
        startVideosMuted: map['startVideosMuted'] as bool?,
        videoSmartEnhance: map['videoSmartEnhance'] as bool?,
        albumMosaicMode: map['albumMosaicMode'] as bool?,
        videoSkipSeconds: (map['videoSkipSeconds'] as num?)?.toInt().clamp(
          1,
          10,
        ),
        slideshowIntervalSeconds: (map['slideshowIntervalSeconds'] as num?)
            ?.toInt(),
        slideshowShuffle: map['slideshowShuffle'] as bool?,
        slideshowFade: map['slideshowFade'] as bool?,
        slideshowTransition: transition,
        slideshowLoop: map['slideshowLoop'] as bool?,
        appLanguage: map['language'] as String?,
        autoPlayVideos: map['autoPlayVideos'] as bool?,
        trashAutoDelete: trashAutoDelete,
      );

      final pinnedTitles = (map['pinnedAlbums'] as List?)
          ?.map((e) => e.toString())
          .toSet();
      if (pinnedTitles != null) {
        for (var i = 0; i < _albums.length; i++) {
          final album = _albums[i];
          final shouldPin = pinnedTitles.contains(album.title);
          if (album.isPinned != shouldPin) {
            _albums[i] = album.copyWith(isPinned: shouldPin);
          }
        }
        _persistPinnedAlbums();
      }

      final orderIds = (map['albumOrder'] as List?)
          ?.map((e) => e.toString())
          .toList();
      if (orderIds != null && orderIds.isNotEmpty) {
        _customAlbumOrderIds = orderIds;
        _albumSortMode = AlbumSortMode.custom;
        final ordered = _applyPersistedAlbumOrder(
          List<AlbumItem>.from(_albums),
          const {},
        );
        _albums
          ..clear()
          ..addAll(ordered);
      }

      final lockedCovers = map['lockedAlbumCovers'];
      if (lockedCovers is Map) {
        for (final entry in lockedCovers.entries) {
          final albumId = entry.key.toString();
          final value = entry.value;
          if (value is! Map) continue;
          final coverId = value['customCoverAssetId']?.toString();
          if (coverId == null || coverId.isEmpty) continue;
          final overridePath = value['coverOverridePath']?.toString();
          final validPath =
              overridePath != null &&
                  overridePath.isNotEmpty &&
                  File(overridePath).existsSync()
              ? overridePath
              : null;
          await _preferences?.setString('cover.$albumId', coverId);
          await _preferences?.setBool('cover.lock.$albumId', true);
          if (validPath != null) {
            await _preferences?.setString('cover.path.$albumId', validPath);
          }
          final idx = _albums.indexWhere((a) => a.id == albumId);
          if (idx != -1) {
            _albums[idx] = _albums[idx].copyWith(
              isCustomCoverLocked: true,
              customCoverAssetId: coverId,
              coverOverridePath: validPath,
              cachedCoverPath: validPath ?? _albums[idx].cachedCoverPath,
            );
          }
        }
      }

      _persistAlbumArrangement();
      _persistAlbumSnapshot();
      notifyListeners();
      unawaited(_hydrateAndVerifyLockedCovers());
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> clearCache() async {
    await _mediaService.clearCache();
    _settings = _settings.copyWith(cacheSizeMb: 0.0);
    notifyListeners();
  }

  static const Set<String> _backupSkippedPrefKeys = <String>{
    'albums.snapshot',
    'explore.snapshot.ids',
    'settings.vaultPin',
  };

  static bool _isBackupPrefKey(String key) =>
      !_backupSkippedPrefKeys.contains(key) &&
      !key.startsWith('scroll.') &&
      !key.startsWith('cover.path.') &&
      !key.startsWith('cover.verified.');

  Map<String, Object?> _exportAllPrefs() {
    final prefs = _preferences;
    if (prefs == null) return const {};
    final out = <String, Object?>{};
    for (final key in prefs.getKeys()) {
      if (!_isBackupPrefKey(key)) continue;
      final value = prefs.get(key);
      if (value is bool) {
        out[key] = {'t': 'bool', 'v': value};
      } else if (value is int) {
        out[key] = {'t': 'int', 'v': value};
      } else if (value is double) {
        out[key] = {'t': 'double', 'v': value};
      } else if (value is String) {
        out[key] = {'t': 'string', 'v': value};
      } else if (value is List) {
        out[key] = {'t': 'list', 'v': value.map((e) => e.toString()).toList()};
      }
    }
    return out;
  }

  Future<bool> _applyBackupPrefs(Map raw) async {
    final prefs = _preferences ?? await SharedPreferences.getInstance();
    _preferences = prefs;
    var wrote = false;
    for (final entry in raw.entries) {
      final key = entry.key.toString();
      final spec = entry.value;
      if (!_isBackupPrefKey(key) || spec is! Map) continue;
      final v = spec['v'];
      switch (spec['t']) {
        case 'bool' when v is bool:
          await prefs.setBool(key, v);
        case 'int' when v is num:
          await prefs.setInt(key, v.toInt());
        case 'double' when v is num:
          await prefs.setDouble(key, v.toDouble());
        case 'string' when v is String:
          await prefs.setString(key, v);
        case 'list' when v is List:
          await prefs.setStringList(key, v.map((e) => e.toString()).toList());
        default:
          continue;
      }
      wrote = true;
    }
    return wrote;
  }

  String exportSettingsJson() {
    final payload = {
      'app': 'Solarium Gallery',
      'version': '2.0.0',
      'prefs': _exportAllPrefs(),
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
      'portraitModeLock': _settings.portraitModeLock,
      'vaultUseBiometric': _settings.vaultUseBiometric,
      'deleteInstantly': _settings.deleteInstantly,
      'startVideosMuted': _settings.startVideosMuted,
      'videoSmartEnhance': _settings.videoSmartEnhance,
      'albumMosaicMode': _settings.albumMosaicMode,
      'videoSkipSeconds': _settings.videoSkipSeconds,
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
      'lockedAlbumCovers': {
        for (final a in _albums)
          if (a.isCustomCoverLocked && a.customCoverAssetId != null)
            a.id: {
              'customCoverAssetId': a.customCoverAssetId,
              if (a.coverOverridePath != null)
                'coverOverridePath': a.coverOverridePath,
            },
      },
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
    _viewerShortcuts =
        (prefs.getStringList('settings.viewerShortcuts') ?? const <String>[])
            .take(maxViewerShortcuts)
            .toList();
    _videoButtonOrder = _sanitizeOrder(
      prefs.getStringList('settings.videoButtonOrder'),
      defaultVideoButtonOrder,
    );
    _videoUtilityOrder = _sanitizeOrder(
      prefs.getStringList('settings.videoUtilityOrder'),
      defaultVideoUtilityOrder,
    );
    await _restoreDiskAlbumSnapshot();
    final savedSortMode = prefs.getString('albums.sortMode');
    _albumSortMode = AlbumSortMode.values.firstWhere(
      (mode) => mode.name == savedSortMode,
      orElse: () => AlbumSortMode.name,
    );
    _sortAscending = prefs.getBool('albums.sortAscending') ?? true;
    _customAlbumOrderIds =
        prefs.getStringList('albums.customOrderIds') ?? <String>[];
    _customAlbumOrderPaths =
        (prefs.getStringList('albums.customOrderPaths') ?? <String>[])
            .map(_normalizeAlbumPath)
            .toList();
    final rawTitles = prefs.getString('albums.customTitles');
    if (rawTitles != null && rawTitles.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawTitles);
        if (decoded is Map) {
          _customAlbumTitles
            ..clear()
            ..addAll(
              decoded.map(
                (k, v) => MapEntry(k.toString(), v?.toString() ?? ''),
              ),
            );
        }
      } catch (_) {}
    }
    final rawMediaTitles = prefs.getString('media.customTitles');
    if (rawMediaTitles != null && rawMediaTitles.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawMediaTitles);
        if (decoded is Map) {
          _customMediaTitles
            ..clear()
            ..addAll(
              decoded.map(
                (k, v) => MapEntry(k.toString(), v?.toString() ?? ''),
              ),
            );
        }
      } catch (_) {}
    }
    if (_mediaService is PhotoManagerMediaService &&
        _customMediaTitles.isNotEmpty) {
      // Real file names are authoritative; old overrides could show names that
      // never reached the file.
      _customMediaTitles.clear();
      prefs.remove('media.customTitles');
    }
    final rawAlbumAliases = prefs.getString('albums.titleAliases');
    if (rawAlbumAliases != null && rawAlbumAliases.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawAlbumAliases);
        if (decoded is Map) {
          _albumTitleAliases.clear();
          for (final entry in decoded.entries) {
            if (entry.value is List) {
              _recordAlbumAliases(
                entry.key.toString(),
                (entry.value as List).map((e) => e?.toString()),
                persist: false,
              );
            }
          }
        }
      } catch (_) {}
    }
    final rawMediaAliases = prefs.getString('media.titleAliases');
    if (rawMediaAliases != null && rawMediaAliases.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawMediaAliases);
        if (decoded is Map) {
          _mediaTitleAliases.clear();
          for (final entry in decoded.entries) {
            if (entry.value is List) {
              _recordMediaAliases(
                entry.key.toString(),
                (entry.value as List).map((e) => e?.toString()),
                persist: false,
              );
            }
          }
        }
      } catch (_) {}
    }
    _restoreAlbumSnapshot(prefs.getString('albums.snapshot'));
    _restoreUserCreatedFolders(prefs.getString('albums.userCreatedFolders'));
    for (var i = 0; i < _albums.length; i++) {
      final a = _albums[i];
      final lockState = _readLockedCoverForId(a.id, fallback: a);
      if (lockState.isLocked) {
        _albums[i] = a.copyWith(
          isCustomCoverLocked: true,
          customCoverAssetId: lockState.coverId ?? a.customCoverAssetId,
          coverOverridePath: lockState.overridePath,
          clearCoverOverridePath: lockState.overridePath == null,
          cachedCoverPath: lockState.overridePath,
        );
      }
    }
    if (_userCreatedFolders.isNotEmpty) {
      final pinnedIds =
          prefs.getStringList('albums.pinnedIds')?.toSet() ?? const <String>{};
      _mergeUserCreatedFolders(_albums, pinnedIds);
    }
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
    _excludedFolderMeta.clear();
    final rawExclMeta = prefs.getString('excludedFolderMeta');
    if (rawExclMeta != null && rawExclMeta.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawExclMeta);
        if (decoded is Map) {
          for (final entry in decoded.entries) {
            final v = entry.value;
            if (v is Map) {
              final norm = _normalizeAlbumPath(entry.key.toString());
              if (norm.isNotEmpty) {
                _excludedFolderMeta[norm] = (
                  name: (v['name'] ?? '').toString(),
                  path: (v['path'] ?? '').toString(),
                  mediaCount: (v['mediaCount'] as num?)?.toInt() ?? 0,
                );
              }
            }
          }
        }
      } catch (_) {}
    }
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
    final savedGreyInt = prefs.getInt('settings.surfaceGreyColor');
    final savedLang = prefs.getString('settings.appLanguage');
    _customLanguageName = prefs.getString('settings.customLanguageName');
    final savedCustomLangRaw = prefs.getString(
      'settings.customLanguageStrings',
    );
    if (savedCustomLangRaw != null && savedCustomLangRaw.isNotEmpty) {
      _customLanguageOverrides = SolariumStrings.parseLanguageJson(
        savedCustomLangRaw,
      );
    }
    _settings = _settings.copyWith(
      surfaceGreyColor: savedGreyInt != null ? Color(savedGreyInt) : null,
      appLanguage: savedLang,
      rememberScrollPosition: true,
      showHiddenItems: prefs.getBool('settings.showHiddenItems') ?? false,
      gridColumns: (prefs.getInt('settings.gridColumns') ?? 7).clamp(1, 32),
      accentColor: prefs.getInt('settings.accentColor') == null
          ? null
          : Color(prefs.getInt('settings.accentColor')!),
      appFont: prefs.getString('settings.appFont'),
      displayFont: prefs.getString('settings.displayFont'),
      displayFontPath: prefs.getString('settings.displayFontPath'),
      bodyFont: prefs.getString('settings.bodyFont'),
      bodyFontPath: prefs.getString('settings.bodyFontPath'),
      customFontName: prefs.getString('settings.customFontName'),
      customFontPath: prefs.getString('settings.customFontPath'),
      slideshowShuffle: prefs.getBool('settings.slideshowShuffle'),
      slideshowFade: prefs.getBool('settings.slideshowFade'),
      slideshowIntervalSeconds:
          prefs.getInt('settings.slideshowIntervalSeconds') ?? 2,
      slideshowTransition: SlideshowTransition.values.firstWhere(
        (value) =>
            value.name == prefs.getString('settings.slideshowTransition'),
        orElse: () => prefs.getBool('settings.slideshowFade') == false
            ? SlideshowTransition.none
            : SlideshowTransition.fade,
      ),
      slideshowLoop: prefs.getBool('settings.slideshowLoop'),
      themeOption: () {
        final saved = prefs.getString('settings.theme');
        final legacyAmoled = prefs.getBool('settings.amoledPitchBlack') ?? false;
        final parsed = AppThemeOption.values.firstWhere(
          (value) => value.name == saved,
          orElse: () => AppThemeOption.dark,
        );
        // Migrate legacy dark + amoledPitchBlack=true seamlessly into AppThemeOption.amoled.
        if (parsed == AppThemeOption.dark && legacyAmoled) {
          return AppThemeOption.amoled;
        }
        return parsed;
      }(),
      contrastOption: AppContrastOption.values.firstWhere(
        (value) => value.name == prefs.getString('settings.contrastOption'),
        orElse: () => AppContrastOption.normal,
      ),
      typographyStyle: AppTypographyStyle.values.firstWhere(
        (value) => value.name == prefs.getString('settings.typographyStyle'),
        orElse: () => AppTypographyStyle.expressive,
      ),
      paletteSource: AppPaletteSource.values.firstWhere(
        (value) => value.name == prefs.getString('settings.paletteSource'),
        orElse: () => (prefs.getBool('settings.materialYouDynamic') ?? false)
            ? AppPaletteSource.materialYou
            : (prefs.getInt('settings.customSpectrumColor') != null
                  ? AppPaletteSource.customHex
                  : AppPaletteSource.preset),
      ),
      colorFidelity: AppColorFidelity.values.firstWhere(
        (value) => value.name == prefs.getString('settings.colorFidelity'),
        orElse: () => AppColorFidelity.exact,
      ),
      dynamicSeedColor: prefs.getInt('settings.dynamicSeedColor') != null
          ? Color(prefs.getInt('settings.dynamicSeedColor')!)
          : null,
      customSpectrumColor: prefs.getInt('settings.customSpectrumColor') != null
          ? Color(prefs.getInt('settings.customSpectrumColor')!)
          : null,
      savedCustomPalettes:
          prefs
              .getStringList('settings.savedCustomPalettes')
              ?.map((s) => int.tryParse(s))
              .whereType<int>()
              .toList() ??
          const [],
      amoledPitchBlack: prefs.getBool('settings.amoledPitchBlack') ?? false,
      materialYouDynamic: prefs.getBool('settings.materialYouDynamic') ?? false,
      materialYouVariant:
          prefs.getString('settings.materialYouVariant') ?? 'gray_purple',
      materialYouCustomSeed:
          prefs.getInt('settings.materialYouCustomSeed') != null
          ? Color(prefs.getInt('settings.materialYouCustomSeed')!)
          : null,
      omnidirectionalSelection:
          prefs.getBool('settings.omnidirectionalSelection') ?? false,
      portraitModeLock: prefs.getBool('settings.portraitModeLock') ?? true,
      vaultUseBiometric: prefs.getBool('settings.vaultUseBiometric') ?? true,
      deleteInstantly: prefs.getBool('settings.deleteInstantly') ?? true,
      gestureZoneWidth: prefs.getDouble('settings.gestureZoneWidth') ?? 0.25,
      gestureZoneHeight: prefs.getDouble('settings.gestureZoneHeight') ?? 0.90,
      vaultProtectionEnabled:
          prefs.getBool('settings.vaultProtectionEnabled') ?? false,
      vaultPin: prefs.getString('settings.vaultPin'),
      autoCopyEnabled: prefs.getBool('settings.autoCopyEnabled') ?? false,
      autoCopyFolder: prefs.getString('settings.autoCopyFolder'),
      videoSkipSeconds: (prefs.getInt('settings.videoSkipSeconds') ?? 10).clamp(
        1,
        10,
      ),
      videoSmartEnhance: prefs.getBool('settings.videoSmartEnhance') ?? true,
      albumMosaicMode: prefs.getBool('settings.albumMosaicMode') ?? false,
      navigationOrder: navigationOrder,
    );
    SolariumStrings.setActive(
      _settings.appLanguage,
      customOverrides: _customLanguageOverrides,
    );
    final savedActiveTab = prefs.getString('settings.activeTab');
    _activeTab = MainNavTab.values.firstWhere(
      (value) => value.name == savedActiveTab,
      orElse: () => MainNavTab.albums,
    );
    _albumGridColumns = (prefs.getInt('layout.albumColumns') ?? 3).clamp(1, 10);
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
    _loadTrashAlbumGroups(prefs);
    _loadVaultAlbumGroups(prefs);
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

  void _registerUserCreatedFolder(AlbumItem folder) {
    final lower = folder.title.toLowerCase();
    final existingAlbum = _albums.any(
      (a) => a.id == folder.id || a.title.toLowerCase() == lower,
    );
    if (!existingAlbum) {
      _albums.insert(0, folder);
    }
    _userCreatedFolders.removeWhere(
      (f) => f.id == folder.id || f.title.toLowerCase() == lower,
    );
    _userCreatedFolders.insert(0, folder);
    _persistUserCreatedFolders();
    _persistAlbumArrangement();
    _persistAlbumSnapshot();
    notifyListeners();
  }

  void _mergeUserCreatedFolders(List<AlbumItem> target, Set<String> pinnedIds) {
    if (_userCreatedFolders.isEmpty) return;
    var pruned = false;
    final remaining = <AlbumItem>[];
    for (final folder in _userCreatedFolders) {
      final lower = folder.title.toLowerCase();
      final realIdx = target.indexWhere(
        (a) =>
            a.id != folder.id &&
            !a.id.startsWith('folder:') &&
            !a.id.startsWith('custom_') &&
            a.title.toLowerCase() == lower,
      );
      if (realIdx != -1 && folder.id.startsWith('folder:')) {
        final realAlbum = target[realIdx];
        final folderLock = _readLockedCoverForId(folder.id, fallback: folder);
        if (folderLock.isLocked && !realAlbum.isCustomCoverLocked) {
          if (folderLock.coverId != null) {
            _preferences?.setString(
              'cover.${realAlbum.id}',
              folderLock.coverId!,
            );
          }
          _preferences?.setBool('cover.lock.${realAlbum.id}', true);
          if (folderLock.overridePath != null) {
            _preferences?.setString(
              'cover.path.${realAlbum.id}',
              folderLock.overridePath!,
            );
          }
          target[realIdx] = realAlbum.copyWith(
            isCustomCoverLocked: true,
            customCoverAssetId: folderLock.coverId,
            coverOverridePath: folderLock.overridePath,
            cachedCoverPath:
                folderLock.overridePath ?? realAlbum.cachedCoverPath,
            customCover: folder.customCover,
            coverAsset: folder.coverAsset,
          );
        }
        pruned = true;
        continue;
      }
      remaining.add(folder);
      final alreadyPresent = target.any(
        (a) => a.id == folder.id || a.title.toLowerCase() == lower,
      );
      if (!alreadyPresent) {
        final folderLock = _readLockedCoverForId(folder.id, fallback: folder);
        target.insert(
          0,
          folder.copyWith(
            isPinned: pinnedIds.contains(folder.id),
            isHidden: _hiddenAlbumIds.contains(folder.id),
            isExcluded: _excludedAlbumIds.contains(folder.id),
            isCustomCoverLocked: folderLock.isLocked,
            customCoverAssetId: folderLock.coverId,
            coverOverridePath: folderLock.overridePath,
            cachedCoverPath: folderLock.overridePath ?? folder.cachedCoverPath,
          ),
        );
      }
    }
    if (pruned) {
      _userCreatedFolders
        ..clear()
        ..addAll(remaining);
      _persistUserCreatedFolders();
    }
  }

  void _persistUserCreatedFolders() {
    final prefs = _preferences;
    if (prefs == null) return;
    final encoded = jsonEncode([
      for (final folder in _userCreatedFolders)
        {
          'id': folder.id,
          'title': folder.title,
          'displaySize': folder.displaySize,
          'dateRange': folder.dateRange,
          'latestDate': folder.latestDate,
          'coverStyle': folder.coverStyle,
          'coverPalette': [for (final c in folder.coverPalette) c.toARGB32()],
          'hasPhotos': folder.hasPhotos,
          'hasVideos': folder.hasVideos,
          'isVideoAlbum': folder.isVideoAlbum,
          if (folder.customCoverAssetId != null)
            'customCoverAssetId': folder.customCoverAssetId,
          if (folder.coverOverridePath != null)
            'coverOverridePath': folder.coverOverridePath,
          if (folder.isCustomCoverLocked) 'isCustomCoverLocked': true,
        },
    ]);
    unawaited(prefs.setString('albums.userCreatedFolders', encoded));
  }

  void _restoreUserCreatedFolders(String? raw) {
    _userCreatedFolders.clear();
    if (raw == null || raw.isEmpty) return;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return;
      for (final entry in decoded) {
        if (entry is! Map) continue;
        final id = (entry['id'] ?? '').toString();
        final title = (entry['title'] ?? '').toString();
        if (id.isEmpty || title.isEmpty) continue;
        final paletteRaw = entry['coverPalette'];
        final palette = <Color>[
          if (paletteRaw is List)
            for (final v in paletteRaw)
              if (v is int) Color(v),
        ];
        final customCoverId = entry['customCoverAssetId'] as String?;
        final overridePath = entry['coverOverridePath'] as String?;
        final locked =
            (entry['isCustomCoverLocked'] as bool?) ??
            ((customCoverId?.isNotEmpty ?? false) ||
                (overridePath?.isNotEmpty ?? false));
        _userCreatedFolders.add(
          AlbumItem(
            id: id,
            title: title,
            displayItemCount: 0,
            displaySize: (entry['displaySize'] ?? '0 MB').toString(),
            sizeBytesMb: 0,
            dateRange: (entry['dateRange'] ?? '').toString(),
            latestDate: (entry['latestDate'] ?? 'Just created').toString(),
            coverStyle: (entry['coverStyle'] as int?) ?? 0,
            coverPalette: palette.isNotEmpty
                ? palette
                : const [Color(0xFF4C8DFF), Color(0xFF1E1E28)],
            items: const [],
            hasPhotos: (entry['hasPhotos'] as bool?) ?? true,
            hasVideos: (entry['hasVideos'] as bool?) ?? false,
            isVideoAlbum: (entry['isVideoAlbum'] as bool?) ?? false,
            customCoverAssetId: customCoverId,
            coverOverridePath: overridePath,
            cachedCoverPath: overridePath,
            isCustomCoverLocked: locked,
            hasLoadedAllItems: true,
          ),
        );
      }
    } catch (_) {}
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
            'relativePath': album.relativePath,
            'customCoverAssetId': album.customCoverAssetId,
            'coverOverridePath': album.coverOverridePath,
            'resolvedCoverFilePath':
                album.coverOverridePath ?? album.cachedCoverPath,
            'isCustomCoverLocked': album.isCustomCoverLocked,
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
    final epoch = ++_snapshotWriteEpoch;
    unawaited(_writeDiskAlbumSnapshot(snapshot, epoch));
  }

  Future<void> _writeDiskAlbumSnapshot(
    List<Map<String, Object?>> snapshot,
    int epoch,
  ) async {
    try {
      final support = await getApplicationSupportDirectory();
      if (_snapshotWriteEpoch != epoch) return;
      final directory = Directory('${support.path}/startup_covers');
      await directory.create(recursive: true);
      final enriched = <Map<String, Object?>>[];
      for (final album in _albums.where((album) => !album.isGroup)) {
        if (_snapshotWriteEpoch != epoch) return;
        final targetCoverId = album.customCoverAssetId;
        final isLocked = album.isCustomCoverLocked;
        final cover = isLocked
            ? (album.customCover?.assetEntity ??
                  (targetCoverId != null
                      ? _lockedCoverAssets[targetCoverId]
                      : null) ??
                  (album.coverAsset?.id == targetCoverId
                      ? album.coverAsset
                      : null))
            : album.coverAsset ??
                  album.items
                      .cast<MediaItem?>()
                      .firstWhere(
                        (item) => item?.assetEntity != null,
                        orElse: () => null,
                      )
                      ?.assetEntity;
        String? coverPath = isLocked
            ? album.coverOverridePath
            : album.cachedCoverPath;
        if (cover != null &&
            (coverPath == null || !File(coverPath).existsSync())) {
          final bytes = await cover.thumbnailDataWithSize(
            const ThumbnailSize.square(360),
            quality: 88,
          );
          if (_snapshotWriteEpoch != epoch) return;
          if (bytes != null) {
            if (isLocked) {
              final customDir = Directory('${support.path}/custom_covers');
              await customDir.create(recursive: true);
              final safeAlbumKey = _safeCoverFileKey(album.id);
              final safeCoverKey = _safeCoverFileKey(targetCoverId ?? 'locked');
              coverPath =
                  '${customDir.path}/${safeAlbumKey}_${safeCoverKey}_$epoch.jpg';
              await File(coverPath).writeAsBytes(bytes, flush: true);
              await _preferences?.setString(
                'cover.path.${album.id}',
                coverPath,
              );
              if (targetCoverId != null) {
                await _preferences?.setString(
                  'cover.verified.${album.id}',
                  targetCoverId,
                );
              }
            } else {
              coverPath = '${directory.path}/${album.id}.jpg';
              await File(coverPath).writeAsBytes(bytes, flush: true);
            }
          }
        }
        final albumIndex = _albums.indexWhere((item) => item.id == album.id);
        if (albumIndex != -1 &&
            _albums[albumIndex].customCoverAssetId == targetCoverId &&
            coverPath != null &&
            coverPath != _albums[albumIndex].cachedCoverPath) {
          _albums[albumIndex] = _albums[albumIndex].copyWith(
            coverOverridePath: isLocked ? coverPath : null,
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
          'coverOverridePath': isLocked
              ? (album.coverOverridePath ?? coverPath)
              : album.coverOverridePath,
          'isCustomCoverLocked': isLocked,
          'resolvedCoverFilePath': coverPath ?? album.coverOverridePath,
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
            relativePath: entry['relativePath'] as String?,
            cachedCoverPath:
                entry['resolvedCoverFilePath'] as String? ??
                entry['coverOverridePath'] as String?,
            coverOverridePath: entry['coverOverridePath'] as String?,
            customCoverAssetId: entry['customCoverAssetId'] as String?,
            isCustomCoverLocked:
                entry['isCustomCoverLocked'] as bool? ??
                (((entry['customCoverAssetId'] as String?)?.isNotEmpty ??
                        false) ||
                    ((entry['coverOverridePath'] as String?)?.isNotEmpty ??
                        false)),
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
    for (final entry in _importedFonts) {
      final name = entry['name'];
      final path = entry['path'];
      if (name != null && path != null) {
        await _ensureCustomFontLoaded(name, path);
      }
    }
    if (_settings.displayFontPath != null &&
        (_settings.displayFont?.startsWith('Custom:') ?? false)) {
      final dName = _settings.displayFont!.substring('Custom:'.length).trim();
      final ok = await _ensureCustomFontLoaded(
        dName,
        _settings.displayFontPath!,
      );
      if (!ok) {
        _settings = _settings.copyWith(clearDisplayFont: true);
        await _preferences?.remove('settings.displayFont');
        await _preferences?.remove('settings.displayFontPath');
      }
    }
    if (_settings.bodyFontPath != null &&
        (_settings.bodyFont?.startsWith('Custom:') ?? false)) {
      final bName = _settings.bodyFont!.substring('Custom:'.length).trim();
      final ok = await _ensureCustomFontLoaded(
        bName,
        _settings.bodyFontPath!,
      );
      if (!ok) {
        _settings = _settings.copyWith(clearBodyFont: true);
        await _preferences?.remove('settings.bodyFont');
        await _preferences?.remove('settings.bodyFontPath');
      }
    }
    final path = _settings.customFontPath;
    final name = _settings.customFontName;
    if (path == null || name == null) return;
    final ok = await _ensureCustomFontLoaded(name, path);
    if (!ok) {
      _settings = _settings.copyWith(
        appFont: 'System Default',
        clearCustomFont: true,
      );
      await _preferences?.remove('settings.appFont');
      await _preferences?.remove('settings.customFontName');
      await _preferences?.remove('settings.customFontPath');
    }
  }

  void _onDeviceMediaChanged(MethodCall call) {
    final suppressUntil = _suppressMediaRefreshUntil;
    if (suppressUntil != null && DateTime.now().isBefore(suppressUntil)) {
      return;
    }
    _mediaChangeDebounce?.cancel();
    _mediaChangeDebounce = Timer(const Duration(milliseconds: 450), () {
      unawaited(refreshMediaIfPermitted());
    });
  }

  void _ensureMediaChangeObserver() {
    if (_mediaObserverStarted) return;
    _mediaObserverStarted = true;
    try {
      PhotoManager.addChangeCallback(_onDeviceMediaChanged);
      PhotoManager.startChangeNotify();
    } catch (_) {}
  }

  Future<void> refreshMediaIfPermitted() async {
    if (_isRefreshingMedia || !_permissions.hasMediaAccess) return;
    _isRefreshingMedia = true;
    try {
      await _fetchAlbumsInternal();
    } catch (_) {
    } finally {
      _isRefreshingMedia = false;
    }
  }

  @override
  void dispose() {
    _isDisposed = true;
    _mediaChangeDebounce?.cancel();
    _preloadNotifyTimer?.cancel();
    if (_mediaObserverStarted) {
      try {
        PhotoManager.removeChangeCallback(_onDeviceMediaChanged);
        PhotoManager.stopChangeNotify();
      } catch (_) {}
    }
    _mediaSessionChannel.setMethodCallHandler(null);
    _mediaSessionSyncTimer?.cancel();
    unawaited(_activeVideoController?.dispose());
    transferProgress.dispose();
    super.dispose();
  }
}
