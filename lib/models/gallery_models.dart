import 'package:material_ui/material_ui.dart';
import 'package:photo_manager/photo_manager.dart';

enum AlbumFilter { all, photoAlbums, videoAlbums }

enum AlbumSortMode { custom, name, itemCount, size }

enum AppThemeOption { system, light, dark }

enum TrashAutoDeleteOption { days7, days15, days30, off }

enum MainNavTab { trash, highlights, explore, albums, favourites, vault }

enum SlideshowTransition { fade, slide, zoom, none }

enum MediaLoadStatus { initial, loading, loaded, permissionDenied, error }

enum UniversalSearchType { all, folders, images, gifs, videos }

class DevicePermissionSnapshot {
  const DevicePermissionSnapshot({
    this.mediaPermission = PermissionState.notDetermined,
    this.fullStorageAccess = false,
    this.notificationsGranted = false,
    this.checkedAtStartup = false,
  });

  final PermissionState mediaPermission;
  final bool fullStorageAccess;
  final bool notificationsGranted;
  final bool checkedAtStartup;

  bool get hasMediaAccess => mediaPermission.hasAccess;
  bool get isLimited => mediaPermission == PermissionState.limited;

  DevicePermissionSnapshot copyWith({
    PermissionState? mediaPermission,
    bool? fullStorageAccess,
    bool? notificationsGranted,
    bool? checkedAtStartup,
  }) {
    return DevicePermissionSnapshot(
      mediaPermission: mediaPermission ?? this.mediaPermission,
      fullStorageAccess: fullStorageAccess ?? this.fullStorageAccess,
      notificationsGranted: notificationsGranted ?? this.notificationsGranted,
      checkedAtStartup: checkedAtStartup ?? this.checkedAtStartup,
    );
  }
}

class DiscoveredDirectory {
  const DiscoveredDirectory({
    required this.name,
    required this.path,
    required this.mediaCount,
    this.isExcluded = false,
  });

  final String name;
  final String path;
  final int mediaCount;
  final bool isExcluded;

  DiscoveredDirectory copyWith({bool? isExcluded}) {
    return DiscoveredDirectory(
      name: name,
      path: path,
      mediaCount: mediaCount,
      isExcluded: isExcluded ?? this.isExcluded,
    );
  }
}

class MediaItem {
  const MediaItem({
    required this.id,
    required this.title,
    required this.dateLabel,
    required this.monthYear,
    required this.palette,
    required this.artVariant,
    this.isVideo = false,
    this.isGif = false,
    this.durationLabel,
    this.isFavorite = false,
    this.isHidden = false,
    this.aspectRatio = 1.0,
    this.assetEntity,
    this.sourceAlbumId,
    this.sizeLabel = '1.2 MB',
  });

  final String id;
  final String title;
  final String dateLabel;
  final String monthYear;
  final List<Color> palette;
  final int artVariant;
  final bool isVideo;
  final bool isGif;
  final String? durationLabel;
  final bool isFavorite;
  final bool isHidden;
  final double aspectRatio;
  final AssetEntity? assetEntity;
  final String? sourceAlbumId;
  final String sizeLabel;

  MediaItem copyWith({
    String? title,
    bool? isFavorite,
    bool? isHidden,
    String? sourceAlbumId,
    int? artVariant,
    List<Color>? palette,
  }) {
    return MediaItem(
      id: id,
      title: title ?? this.title,
      dateLabel: dateLabel,
      monthYear: monthYear,
      palette: palette ?? this.palette,
      artVariant: artVariant ?? this.artVariant,
      isVideo: isVideo,
      isGif: isGif,
      durationLabel: durationLabel,
      isFavorite: isFavorite ?? this.isFavorite,
      isHidden: isHidden ?? this.isHidden,
      aspectRatio: aspectRatio,
      assetEntity: assetEntity,
      sourceAlbumId: sourceAlbumId ?? this.sourceAlbumId,
      sizeLabel: sizeLabel,
    );
  }
}

class AlbumItem {
  const AlbumItem({
    required this.id,
    required this.title,
    required this.displayItemCount,
    required this.displaySize,
    required this.sizeBytesMb,
    required this.dateRange,
    required this.latestDate,
    required this.coverStyle,
    required this.coverPalette,
    required this.items,
    this.hasPhotos = true,
    this.hasVideos = false,
    this.isVideoAlbum = false,
    this.isPinned = false,
    this.isHidden = false,
    this.isExcluded = false,
    this.pathEntity,
    this.coverAsset,
    this.cachedCoverPath,
    this.customCoverAssetId,
    this.customCover,
    this.groupedAlbums = const [],
    this.hasLoadedAllItems = false,
    this.nextPageToLoad = 0,
  });

  final String id;
  final String title;
  final int displayItemCount;
  final String displaySize;
  final double sizeBytesMb;
  final String dateRange;
  final String latestDate;
  final int coverStyle;
  final List<Color> coverPalette;
  final List<MediaItem> items;
  final bool hasPhotos;
  final bool hasVideos;
  final bool isVideoAlbum;
  final bool isPinned;
  final bool isHidden;
  final bool isExcluded;
  final AssetPathEntity? pathEntity;
  final AssetEntity? coverAsset;
  final String? cachedCoverPath;
  final String? customCoverAssetId;
  final MediaItem? customCover;
  final List<AlbumItem> groupedAlbums;
  final bool hasLoadedAllItems;
  final int nextPageToLoad;

  bool get isGroup => groupedAlbums.isNotEmpty;

  AlbumItem copyWith({
    String? title,
    int? displayItemCount,
    String? displaySize,
    double? sizeBytesMb,
    List<MediaItem>? items,
    bool? hasPhotos,
    bool? hasVideos,
    bool? isVideoAlbum,
    bool? isPinned,
    bool? isHidden,
    bool? isExcluded,
    AssetEntity? coverAsset,
    bool clearCoverAsset = false,
    String? cachedCoverPath,
    bool clearCachedCoverPath = false,
    String? customCoverAssetId,
    bool clearCustomCoverAssetId = false,
    MediaItem? customCover,
    bool clearCustomCover = false,
    List<AlbumItem>? groupedAlbums,
    bool? hasLoadedAllItems,
    int? nextPageToLoad,
  }) {
    return AlbumItem(
      id: id,
      title: title ?? this.title,
      displayItemCount: displayItemCount ?? this.displayItemCount,
      displaySize: displaySize ?? this.displaySize,
      sizeBytesMb: sizeBytesMb ?? this.sizeBytesMb,
      dateRange: dateRange,
      latestDate: latestDate,
      coverStyle: coverStyle,
      coverPalette: coverPalette,
      items: items ?? this.items,
      hasPhotos: hasPhotos ?? this.hasPhotos,
      hasVideos: hasVideos ?? this.hasVideos,
      isVideoAlbum: isVideoAlbum ?? this.isVideoAlbum,
      isPinned: isPinned ?? this.isPinned,
      isHidden: isHidden ?? this.isHidden,
      isExcluded: isExcluded ?? this.isExcluded,
      pathEntity: pathEntity,
      coverAsset: coverAsset ?? (clearCoverAsset ? null : this.coverAsset),
      cachedCoverPath: clearCachedCoverPath
          ? null
          : cachedCoverPath ?? this.cachedCoverPath,
      customCoverAssetId: clearCustomCoverAssetId
          ? null
          : customCoverAssetId ?? this.customCoverAssetId,
      customCover: clearCustomCover ? null : customCover ?? this.customCover,
      groupedAlbums: groupedAlbums ?? this.groupedAlbums,
      hasLoadedAllItems: hasLoadedAllItems ?? this.hasLoadedAllItems,
      nextPageToLoad: nextPageToLoad ?? this.nextPageToLoad,
    );
  }

  String get formattedCount {
    final s = displayItemCount.toString();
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

  String get shortBadgeCount {
    if (displayItemCount >= 1000) {
      return '${displayItemCount ~/ 1000}k';
    }
    return '$displayItemCount';
  }

  String get tileSubtitle {
    if (isGroup) {
      return '${groupedAlbums.length} folders · $formattedCount';
    }
    if (displaySize.isNotEmpty) {
      return '$formattedCount · $displaySize';
    }
    if (latestDate.isNotEmpty) {
      return '$formattedCount · $latestDate';
    }
    return '$formattedCount items';
  }

  String get detailSubtitle {
    final countLabel = displayItemCount == 1
        ? '1 item'
        : '$formattedCount items';
    final parts = <String>[countLabel];
    if (displaySize.isNotEmpty) parts.add(displaySize);
    if (dateRange.isNotEmpty) parts.add(dateRange);
    return parts.join(' · ');
  }
}

class UniversalSearchResults {
  const UniversalSearchResults({
    required this.albums,
    required this.mediaItems,
  });

  final List<AlbumItem> albums;
  final List<MediaItem> mediaItems;
}

class AlbumViewMemory {
  const AlbumViewMemory({
    this.scrollOffset = 0.0,
    this.isMosaicMode = true,
    this.mediaFilterIndex = 0,
    this.sortOrderIndex = 0,
    this.isSearching = false,
    this.searchQuery = '',
    this.viewerIndex = 0,
    this.viewerUri,
  });

  final double scrollOffset;
  final bool isMosaicMode;
  final int mediaFilterIndex;
  final int sortOrderIndex;
  final bool isSearching;
  final String searchQuery;
  final int viewerIndex;
  final String? viewerUri;

  AlbumViewMemory copyWith({
    double? scrollOffset,
    bool? isMosaicMode,
    int? mediaFilterIndex,
    int? sortOrderIndex,
    bool? isSearching,
    String? searchQuery,
    int? viewerIndex,
    String? viewerUri,
  }) {
    return AlbumViewMemory(
      scrollOffset: scrollOffset ?? this.scrollOffset,
      isMosaicMode: isMosaicMode ?? this.isMosaicMode,
      mediaFilterIndex: mediaFilterIndex ?? this.mediaFilterIndex,
      sortOrderIndex: sortOrderIndex ?? this.sortOrderIndex,
      isSearching: isSearching ?? this.isSearching,
      searchQuery: searchQuery ?? this.searchQuery,
      viewerIndex: viewerIndex ?? this.viewerIndex,
      viewerUri: viewerUri ?? this.viewerUri,
    );
  }
}

class BatchRenameResult {
  const BatchRenameResult({
    required this.renamedCount,
    required this.skippedCount,
    required this.firstPreview,
    required this.lastPreview,
  });

  final int renamedCount;
  final int skippedCount;
  final String firstPreview;
  final String lastPreview;
}

class AppSettings {
  const AppSettings({
    this.themeOption = AppThemeOption.dark,
    this.accentColor = const Color(0xFF7B61FF),
    this.amoledPitchBlack = false,
    this.materialYouDynamic = false,
    this.appFont = 'Qilka Bold',
    this.customFontName,
    this.customFontPath,
    this.rememberScrollPosition = true,
    this.showHiddenItems = false,
    this.gridColumns = 9,
    this.showMediaBadges = true,
    this.appLanguage = 'English (UK)',
    this.autoPlayVideos = true,
    this.carouselEnabled = true,
    this.omnidirectionalSelection = false,
    this.gestureZoneWidth = 0.25,
    this.gestureZoneHeight = 0.90,
    this.startVideosMuted = false,
    this.slideshowIntervalSeconds = 3,
    this.slideshowShuffle = false,
    this.slideshowFade = false,
    this.slideshowTransition = SlideshowTransition.none,
    this.slideshowLoop = false,
    this.vaultProtectionEnabled = false,
    this.vaultPin,
    this.trashAutoDelete = TrashAutoDeleteOption.days7,
    this.autoCopyFolder,
    this.autoCopyEnabled = false,
    this.cacheSizeMb = 428.4,
    this.visibleNavTabs = const {
      MainNavTab.trash,
      MainNavTab.highlights,
      MainNavTab.explore,
      MainNavTab.albums,
    },
    this.navigationOrder = const [
      MainNavTab.trash,
      MainNavTab.highlights,
      MainNavTab.explore,
      MainNavTab.favourites,
      MainNavTab.vault,
      MainNavTab.albums,
    ],
  });

  final AppThemeOption themeOption;
  final Color accentColor;
  final bool amoledPitchBlack;
  final bool materialYouDynamic;
  final String appFont;
  final String? customFontName;
  final String? customFontPath;
  final bool rememberScrollPosition;
  final bool showHiddenItems;
  final int gridColumns;
  final bool showMediaBadges;
  final String appLanguage;
  final bool autoPlayVideos;
  final bool carouselEnabled;
  final bool omnidirectionalSelection;
  final double gestureZoneWidth;
  final double gestureZoneHeight;
  final bool startVideosMuted;
  final int slideshowIntervalSeconds;
  final bool slideshowShuffle;
  final bool slideshowFade;
  final SlideshowTransition slideshowTransition;
  final bool slideshowLoop;
  final bool vaultProtectionEnabled;
  final String? vaultPin;
  final TrashAutoDeleteOption trashAutoDelete;
  final String? autoCopyFolder;
  final bool autoCopyEnabled;
  final double cacheSizeMb;
  final Set<MainNavTab> visibleNavTabs;
  final List<MainNavTab> navigationOrder;

  AppSettings copyWith({
    AppThemeOption? themeOption,
    Color? accentColor,
    bool? amoledPitchBlack,
    bool? materialYouDynamic,
    String? appFont,
    String? customFontName,
    String? customFontPath,
    bool clearCustomFont = false,
    bool? rememberScrollPosition,
    bool? showHiddenItems,
    int? gridColumns,
    bool? showMediaBadges,
    String? appLanguage,
    bool? autoPlayVideos,
    bool? carouselEnabled,
    bool? omnidirectionalSelection,
    double? gestureZoneWidth,
    double? gestureZoneHeight,
    bool? startVideosMuted,
    int? slideshowIntervalSeconds,
    bool? slideshowShuffle,
    bool? slideshowFade,
    SlideshowTransition? slideshowTransition,
    bool? slideshowLoop,
    bool? vaultProtectionEnabled,
    String? vaultPin,
    bool clearVaultPin = false,
    TrashAutoDeleteOption? trashAutoDelete,
    String? autoCopyFolder,
    bool clearAutoCopyFolder = false,
    bool? autoCopyEnabled,
    double? cacheSizeMb,
    Set<MainNavTab>? visibleNavTabs,
    List<MainNavTab>? navigationOrder,
  }) {
    return AppSettings(
      themeOption: themeOption ?? this.themeOption,
      accentColor: accentColor ?? this.accentColor,
      amoledPitchBlack: amoledPitchBlack ?? this.amoledPitchBlack,
      materialYouDynamic: materialYouDynamic ?? this.materialYouDynamic,
      appFont: appFont ?? this.appFont,
      customFontName: clearCustomFont
          ? null
          : (customFontName ?? this.customFontName),
      customFontPath: clearCustomFont
          ? null
          : (customFontPath ?? this.customFontPath),
      rememberScrollPosition:
          rememberScrollPosition ?? this.rememberScrollPosition,
      showHiddenItems: showHiddenItems ?? this.showHiddenItems,
      gridColumns: gridColumns ?? this.gridColumns,
      showMediaBadges: showMediaBadges ?? this.showMediaBadges,
      appLanguage: appLanguage ?? this.appLanguage,
      autoPlayVideos: autoPlayVideos ?? this.autoPlayVideos,
      carouselEnabled: carouselEnabled ?? this.carouselEnabled,
      omnidirectionalSelection:
          omnidirectionalSelection ?? this.omnidirectionalSelection,
      gestureZoneWidth: gestureZoneWidth ?? this.gestureZoneWidth,
      gestureZoneHeight: gestureZoneHeight ?? this.gestureZoneHeight,
      startVideosMuted: startVideosMuted ?? this.startVideosMuted,
      slideshowIntervalSeconds:
          slideshowIntervalSeconds ?? this.slideshowIntervalSeconds,
      slideshowShuffle: slideshowShuffle ?? this.slideshowShuffle,
      slideshowFade: slideshowFade ?? this.slideshowFade,
      slideshowTransition: slideshowTransition ?? this.slideshowTransition,
      slideshowLoop: slideshowLoop ?? this.slideshowLoop,
      vaultProtectionEnabled:
          vaultProtectionEnabled ?? this.vaultProtectionEnabled,
      vaultPin: clearVaultPin ? null : (vaultPin ?? this.vaultPin),
      trashAutoDelete: trashAutoDelete ?? this.trashAutoDelete,
      autoCopyFolder: clearAutoCopyFolder
          ? null
          : (autoCopyFolder ?? this.autoCopyFolder),
      autoCopyEnabled: autoCopyEnabled ?? this.autoCopyEnabled,
      cacheSizeMb: cacheSizeMb ?? this.cacheSizeMb,
      visibleNavTabs: visibleNavTabs ?? this.visibleNavTabs,
      navigationOrder: navigationOrder ?? this.navigationOrder,
    );
  }
}
