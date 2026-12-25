import 'package:material_ui/material_ui.dart';
import 'package:photo_manager/photo_manager.dart';

enum AlbumFilter { all, photoAlbums, videoAlbums }

enum AlbumSortMode { custom, name, itemCount, size }

enum AppThemeOption { system, light, dark, amoled }

enum AppContrastOption { normal, medium, high }

enum AppTypographyStyle { condensed, expressive }

enum AppPaletteSource { preset, materialYou, customHex }

enum AppColorFidelity { exact, muted }

enum TrashAutoDeleteOption { days7, days15, days30, off }

enum MainNavTab { trash, highlights, explore, albums, favourites, vault }

enum SlideshowTransition { fade, slide, zoom, none }

enum MediaLoadStatus { initial, loading, loaded, permissionDenied, error }

enum UniversalSearchType { all, folders, images, videos, gifs, screenshots }

class DevicePermissionSnapshot {
  const DevicePermissionSnapshot({
    this.mediaPermission = PermissionState.notDetermined,
    this.fullStorageAccess = false,
    this.manageMediaGranted = false,
    this.notificationsGranted = false,
    this.checkedAtStartup = false,
  });

  final PermissionState mediaPermission;
  final bool fullStorageAccess;
  final bool manageMediaGranted;
  final bool notificationsGranted;
  final bool checkedAtStartup;

  bool get hasMediaAccess => mediaPermission.hasAccess;
  bool get isLimited => mediaPermission == PermissionState.limited;

  DevicePermissionSnapshot copyWith({
    PermissionState? mediaPermission,
    bool? fullStorageAccess,
    bool? manageMediaGranted,
    bool? notificationsGranted,
    bool? checkedAtStartup,
  }) {
    return DevicePermissionSnapshot(
      mediaPermission: mediaPermission ?? this.mediaPermission,
      fullStorageAccess: fullStorageAccess ?? this.fullStorageAccess,
      manageMediaGranted: manageMediaGranted ?? this.manageMediaGranted,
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
    this.trashBatchId,
    this.vaultBatchId,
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
  final String? trashBatchId;
  final String? vaultBatchId;
  final String sizeLabel;

  MediaItem copyWith({
    String? title,
    bool? isFavorite,
    bool? isHidden,
    String? sourceAlbumId,
    String? trashBatchId,
    String? vaultBatchId,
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
      trashBatchId: trashBatchId ?? this.trashBatchId,
      vaultBatchId: vaultBatchId ?? this.vaultBatchId,
      sizeLabel: sizeLabel,
    );
  }
}

class VaultAlbumGroup {
  const VaultAlbumGroup({
    required this.vaultBatchId,
    required this.originalAlbumId,
    required this.title,
    this.relativePath,
    this.coverPath,
    this.coverAssetId,
    required this.itemCount,
    required this.displaySize,
    required this.sizeBytesMb,
    required this.lockedAtMs,
    this.itemIds = const [],
  });

  final String vaultBatchId;
  final String originalAlbumId;
  final String title;
  final String? relativePath;
  final String? coverPath;
  final String? coverAssetId;
  final int itemCount;
  final String displaySize;
  final double sizeBytesMb;
  final int lockedAtMs;
  final List<String> itemIds;

  VaultAlbumGroup copyWith({
    int? itemCount,
    String? displaySize,
    double? sizeBytesMb,
    List<String>? itemIds,
  }) {
    return VaultAlbumGroup(
      vaultBatchId: vaultBatchId,
      originalAlbumId: originalAlbumId,
      title: title,
      relativePath: relativePath,
      coverPath: coverPath,
      coverAssetId: coverAssetId,
      itemCount: itemCount ?? this.itemCount,
      displaySize: displaySize ?? this.displaySize,
      sizeBytesMb: sizeBytesMb ?? this.sizeBytesMb,
      lockedAtMs: lockedAtMs,
      itemIds: itemIds ?? this.itemIds,
    );
  }

  Map<String, dynamic> toJson() => {
    'vaultBatchId': vaultBatchId,
    'originalAlbumId': originalAlbumId,
    'title': title,
    if (relativePath != null) 'relativePath': relativePath,
    if (coverPath != null) 'coverPath': coverPath,
    if (coverAssetId != null) 'coverAssetId': coverAssetId,
    'itemCount': itemCount,
    'displaySize': displaySize,
    'sizeBytesMb': sizeBytesMb,
    'lockedAtMs': lockedAtMs,
    'itemIds': itemIds,
  };

  factory VaultAlbumGroup.fromJson(Map<String, dynamic> json) {
    final rawIds = json['itemIds'];
    return VaultAlbumGroup(
      vaultBatchId: (json['vaultBatchId'] ?? '').toString(),
      originalAlbumId: (json['originalAlbumId'] ?? '').toString(),
      title: (json['title'] ?? 'Locked album').toString(),
      relativePath: json['relativePath']?.toString(),
      coverPath: json['coverPath']?.toString(),
      coverAssetId: json['coverAssetId']?.toString(),
      itemCount: (json['itemCount'] as num?)?.toInt() ?? 0,
      displaySize: (json['displaySize'] ?? '0 MB').toString(),
      sizeBytesMb: (json['sizeBytesMb'] as num?)?.toDouble() ?? 0.0,
      lockedAtMs: (json['lockedAtMs'] as num?)?.toInt() ?? 0,
      itemIds: rawIds is List
          ? rawIds.map((e) => e.toString()).where((e) => e.isNotEmpty).toList()
          : const [],
    );
  }
}

class TrashAlbumGroup {
  const TrashAlbumGroup({
    required this.trashBatchId,
    required this.originalAlbumId,
    required this.title,
    this.relativePath,
    this.coverPath,
    this.coverAssetId,
    required this.itemCount,
    required this.displaySize,
    required this.sizeBytesMb,
    required this.deletedAtMs,
    this.itemIds = const [],
  });

  final String trashBatchId;
  final String originalAlbumId;
  final String title;
  final String? relativePath;
  final String? coverPath;
  final String? coverAssetId;
  final int itemCount;
  final String displaySize;
  final double sizeBytesMb;
  final int deletedAtMs;
  final List<String> itemIds;

  TrashAlbumGroup copyWith({
    int? itemCount,
    String? displaySize,
    double? sizeBytesMb,
    List<String>? itemIds,
  }) {
    return TrashAlbumGroup(
      trashBatchId: trashBatchId,
      originalAlbumId: originalAlbumId,
      title: title,
      relativePath: relativePath,
      coverPath: coverPath,
      coverAssetId: coverAssetId,
      itemCount: itemCount ?? this.itemCount,
      displaySize: displaySize ?? this.displaySize,
      sizeBytesMb: sizeBytesMb ?? this.sizeBytesMb,
      deletedAtMs: deletedAtMs,
      itemIds: itemIds ?? this.itemIds,
    );
  }

  Map<String, dynamic> toJson() => {
    'trashBatchId': trashBatchId,
    'originalAlbumId': originalAlbumId,
    'title': title,
    if (relativePath != null) 'relativePath': relativePath,
    if (coverPath != null) 'coverPath': coverPath,
    if (coverAssetId != null) 'coverAssetId': coverAssetId,
    'itemCount': itemCount,
    'displaySize': displaySize,
    'sizeBytesMb': sizeBytesMb,
    'deletedAtMs': deletedAtMs,
    'itemIds': itemIds,
  };

  factory TrashAlbumGroup.fromJson(Map<String, dynamic> json) {
    final rawIds = json['itemIds'];
    return TrashAlbumGroup(
      trashBatchId: (json['trashBatchId'] ?? '').toString(),
      originalAlbumId: (json['originalAlbumId'] ?? '').toString(),
      title: (json['title'] ?? 'Deleted album').toString(),
      relativePath: json['relativePath']?.toString(),
      coverPath: json['coverPath']?.toString(),
      coverAssetId: json['coverAssetId']?.toString(),
      itemCount: (json['itemCount'] as num?)?.toInt() ?? 0,
      displaySize: (json['displaySize'] ?? '0 MB').toString(),
      sizeBytesMb: (json['sizeBytesMb'] as num?)?.toDouble() ?? 0.0,
      deletedAtMs: (json['deletedAtMs'] as num?)?.toInt() ?? 0,
      itemIds: rawIds is List
          ? rawIds.map((e) => e.toString()).where((e) => e.isNotEmpty).toList()
          : const [],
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
    this.photoCount,
    this.videoCount,
    this.photoCoverAsset,
    this.videoCoverAsset,
    this.isPinned = false,
    this.isHidden = false,
    this.isExcluded = false,
    this.pathEntity,
    this.relativePath,
    this.coverAsset,
    this.cachedCoverPath,
    this.coverOverridePath,
    this.customCoverAssetId,
    this.customCover,
    this.isCustomCoverLocked = false,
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
  final int? photoCount;
  final int? videoCount;
  final AssetEntity? photoCoverAsset;
  final AssetEntity? videoCoverAsset;
  final bool isPinned;
  final bool isHidden;
  final bool isExcluded;
  final AssetPathEntity? pathEntity;
  final String? relativePath;
  final AssetEntity? coverAsset;
  final String? cachedCoverPath;
  final String? coverOverridePath;
  final String? customCoverAssetId;
  final MediaItem? customCover;
  final bool isCustomCoverLocked;
  final List<AlbumItem> groupedAlbums;
  final bool hasLoadedAllItems;
  final int nextPageToLoad;

  bool get isGroup => groupedAlbums.isNotEmpty;
  bool get hasLockedCustomCover =>
      isCustomCoverLocked &&
      ((customCoverAssetId != null && customCoverAssetId!.isNotEmpty) ||
          (coverOverridePath != null && coverOverridePath!.isNotEmpty) ||
          customCover != null);

  AlbumItem copyWith({
    String? title,
    int? displayItemCount,
    String? displaySize,
    double? sizeBytesMb,
    List<MediaItem>? items,
    bool? hasPhotos,
    bool? hasVideos,
    bool? isVideoAlbum,
    int? photoCount,
    int? videoCount,
    AssetEntity? photoCoverAsset,
    AssetEntity? videoCoverAsset,
    bool? isPinned,
    bool? isHidden,
    bool? isExcluded,
    String? relativePath,
    AssetEntity? coverAsset,
    bool clearCoverAsset = false,
    String? cachedCoverPath,
    bool clearCachedCoverPath = false,
    String? coverOverridePath,
    bool clearCoverOverridePath = false,
    String? customCoverAssetId,
    bool clearCustomCoverAssetId = false,
    MediaItem? customCover,
    bool clearCustomCover = false,
    bool? isCustomCoverLocked,
    List<AlbumItem>? groupedAlbums,
    bool? hasLoadedAllItems,
    int? nextPageToLoad,
  }) {
    final nextLocked = isCustomCoverLocked ?? this.isCustomCoverLocked;
    final unlocking =
        isCustomCoverLocked == false ||
        clearCustomCover ||
        clearCustomCoverAssetId;
    final updatingLockedCover =
        customCover != null ||
        (customCoverAssetId != null &&
            customCoverAssetId != this.customCoverAssetId);
    final preserveLockedCover = nextLocked && !unlocking;
    final resolvedCoverAsset = preserveLockedCover
        ? (clearCoverAsset
              ? coverAsset
              : updatingLockedCover
              ? (coverAsset ?? this.coverAsset)
              : (this.coverAsset ?? coverAsset))
        : (coverAsset ?? (clearCoverAsset ? null : this.coverAsset));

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
      photoCount: photoCount ?? this.photoCount,
      videoCount: videoCount ?? this.videoCount,
      photoCoverAsset: photoCoverAsset ?? this.photoCoverAsset,
      videoCoverAsset: videoCoverAsset ?? this.videoCoverAsset,
      isPinned: isPinned ?? this.isPinned,
      isHidden: isHidden ?? this.isHidden,
      isExcluded: isExcluded ?? this.isExcluded,
      pathEntity: pathEntity,
      relativePath: relativePath ?? this.relativePath,
      coverAsset: resolvedCoverAsset,
      cachedCoverPath: clearCachedCoverPath && !preserveLockedCover
          ? null
          : cachedCoverPath ?? this.cachedCoverPath,
      coverOverridePath: clearCoverOverridePath
          ? null
          : coverOverridePath ?? this.coverOverridePath,
      customCoverAssetId: clearCustomCoverAssetId
          ? null
          : customCoverAssetId ?? this.customCoverAssetId,
      customCover: clearCustomCover ? null : customCover ?? this.customCover,
      isCustomCoverLocked: nextLocked,
      groupedAlbums: groupedAlbums ?? this.groupedAlbums,
      hasLoadedAllItems: hasLoadedAllItems ?? this.hasLoadedAllItems,
      nextPageToLoad: nextPageToLoad ?? this.nextPageToLoad,
    );
  }

  AlbumItem forFilter(AlbumFilter filter) {
    if (filter == AlbumFilter.all) return this;
    if (isGroup) {
      final projectedMembers = [
        for (final member in groupedAlbums)
          if (filter == AlbumFilter.photoAlbums
              ? member.hasPhotos
              : (member.hasVideos || member.isVideoAlbum))
            member.forFilter(filter),
      ];
      if (projectedMembers.isEmpty) return this;
      final total = projectedMembers.fold<int>(
        0,
        (sum, m) => sum + m.displayItemCount,
      );
      return copyWith(
        groupedAlbums: projectedMembers,
        displayItemCount: total,
        coverAsset: isCustomCoverLocked
            ? coverAsset
            : projectedMembers.first.coverAsset,
        isVideoAlbum: filter == AlbumFilter.videoAlbums,
      );
    }
    if (filter == AlbumFilter.photoAlbums) {
      if (!hasPhotos) return this;
      final resolvedCount =
          photoCount ??
          (items.isNotEmpty
              ? items.where((m) => !m.isVideo).length
              : displayItemCount);
      return copyWith(
        displayItemCount: hasVideos ? resolvedCount : displayItemCount,
        coverAsset: isCustomCoverLocked
            ? coverAsset
            : (photoCoverAsset ?? coverAsset),
        isVideoAlbum: false,
      );
    }
    if (filter == AlbumFilter.videoAlbums) {
      if (!hasVideos && !isVideoAlbum) return this;
      final resolvedCount =
          videoCount ??
          (items.isNotEmpty
              ? items.where((m) => m.isVideo).length
              : displayItemCount);
      return copyWith(
        displayItemCount: hasPhotos ? resolvedCount : displayItemCount,
        coverAsset: isCustomCoverLocked
            ? coverAsset
            : (videoCoverAsset ?? coverAsset),
        isVideoAlbum: true,
      );
    }
    return this;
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
    this.mediaTruncated = false,
  });

  final List<AlbumItem> albums;
  final List<MediaItem> mediaItems;
  final bool mediaTruncated;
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
    this.contrastOption = AppContrastOption.normal,
    this.typographyStyle = AppTypographyStyle.expressive,
    this.paletteSource = AppPaletteSource.preset,
    this.colorFidelity = AppColorFidelity.exact,
    this.accentColor = const Color(0xFFFFFFFF),
    this.customSpectrumColor,
    this.dynamicSeedColor,
    this.savedCustomPalettes = const [],
    this.surfaceGreyColor,
    this.amoledPitchBlack = false,
    this.materialYouDynamic = false,
    this.materialYouVariant = 'gray_purple',
    this.materialYouCustomSeed,
    this.appFont = 'System Default',
    this.customFontName,
    this.customFontPath,
    this.displayFont,
    this.displayFontPath,
    this.bodyFont,
    this.bodyFontPath,
    this.rememberScrollPosition = true,
    this.showHiddenItems = false,
    this.gridColumns = 7,
    this.showMediaBadges = true,
    this.appLanguage = 'English (UK)',
    this.autoPlayVideos = true,
    this.carouselEnabled = true,
    this.omnidirectionalSelection = false,
    this.portraitModeLock = true,
    this.vaultUseBiometric = true,
    this.deleteInstantly = true,
    this.gestureZoneWidth = 0.25,
    this.gestureZoneHeight = 0.90,
    this.startVideosMuted = false,
    this.videoSmartEnhance = true,
    this.videoSkipSeconds = 10,
    this.albumMosaicMode = false,
    this.slideshowIntervalSeconds = 2,
    this.slideshowShuffle = false,
    this.slideshowFade = true,
    this.slideshowTransition = SlideshowTransition.fade,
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
  final AppContrastOption contrastOption;
  final AppTypographyStyle typographyStyle;
  final AppPaletteSource paletteSource;
  final AppColorFidelity colorFidelity;
  final Color accentColor;
  final Color? customSpectrumColor;
  final Color? dynamicSeedColor;
  final List<int> savedCustomPalettes;
  final Color? surfaceGreyColor;
  final bool amoledPitchBlack;
  final bool materialYouDynamic;
  final String materialYouVariant;
  final Color? materialYouCustomSeed;
  final String appFont;
  final String? customFontName;
  final String? customFontPath;
  final String? displayFont;
  final String? displayFontPath;
  final String? bodyFont;
  final String? bodyFontPath;
  final bool rememberScrollPosition;
  final bool showHiddenItems;
  final int gridColumns;
  final bool showMediaBadges;
  final String appLanguage;
  final bool autoPlayVideos;
  final bool carouselEnabled;
  final bool omnidirectionalSelection;
  final bool portraitModeLock;
  final bool vaultUseBiometric;
  final bool deleteInstantly;
  final double gestureZoneWidth;
  final double gestureZoneHeight;
  final bool startVideosMuted;
  final bool videoSmartEnhance;
  final int videoSkipSeconds;
  final bool albumMosaicMode;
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
    AppContrastOption? contrastOption,
    AppTypographyStyle? typographyStyle,
    AppPaletteSource? paletteSource,
    AppColorFidelity? colorFidelity,
    Color? accentColor,
    Color? customSpectrumColor,
    bool clearCustomSpectrumColor = false,
    Color? dynamicSeedColor,
    List<int>? savedCustomPalettes,
    Color? surfaceGreyColor,
    bool clearSurfaceGreyColor = false,
    bool? amoledPitchBlack,
    bool? materialYouDynamic,
    String? materialYouVariant,
    Color? materialYouCustomSeed,
    String? appFont,
    String? customFontName,
    String? customFontPath,
    bool clearCustomFont = false,
    String? displayFont,
    String? displayFontPath,
    bool clearDisplayFont = false,
    String? bodyFont,
    String? bodyFontPath,
    bool clearBodyFont = false,
    bool? rememberScrollPosition,
    bool? showHiddenItems,
    int? gridColumns,
    bool? showMediaBadges,
    String? appLanguage,
    bool? autoPlayVideos,
    bool? carouselEnabled,
    bool? omnidirectionalSelection,
    bool? portraitModeLock,
    bool? vaultUseBiometric,
    bool? deleteInstantly,
    double? gestureZoneWidth,
    double? gestureZoneHeight,
    bool? startVideosMuted,
    bool? videoSmartEnhance,
    int? videoSkipSeconds,
    bool? albumMosaicMode,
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
      contrastOption: contrastOption ?? this.contrastOption,
      typographyStyle: typographyStyle ?? this.typographyStyle,
      paletteSource: paletteSource ?? this.paletteSource,
      colorFidelity: colorFidelity ?? this.colorFidelity,
      accentColor: accentColor ?? this.accentColor,
      customSpectrumColor: clearCustomSpectrumColor
          ? null
          : (customSpectrumColor ?? this.customSpectrumColor),
      dynamicSeedColor: dynamicSeedColor ?? this.dynamicSeedColor,
      savedCustomPalettes: savedCustomPalettes ?? this.savedCustomPalettes,
      surfaceGreyColor: clearSurfaceGreyColor
          ? null
          : (surfaceGreyColor ?? this.surfaceGreyColor),
      amoledPitchBlack: amoledPitchBlack ?? this.amoledPitchBlack,
      materialYouDynamic: materialYouDynamic ?? this.materialYouDynamic,
      materialYouVariant: materialYouVariant ?? this.materialYouVariant,
      materialYouCustomSeed:
          materialYouCustomSeed ?? this.materialYouCustomSeed,
      appFont: appFont ?? this.appFont,
      customFontName: clearCustomFont
          ? null
          : (customFontName ?? this.customFontName),
      customFontPath: clearCustomFont
          ? null
          : (customFontPath ?? this.customFontPath),
      displayFont: clearDisplayFont
          ? null
          : (displayFont ?? this.displayFont),
      displayFontPath: clearDisplayFont
          ? null
          : (displayFontPath ?? this.displayFontPath),
      bodyFont: clearBodyFont ? null : (bodyFont ?? this.bodyFont),
      bodyFontPath: clearBodyFont
          ? null
          : (bodyFontPath ?? this.bodyFontPath),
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
      portraitModeLock: portraitModeLock ?? this.portraitModeLock,
      vaultUseBiometric: vaultUseBiometric ?? this.vaultUseBiometric,
      deleteInstantly: deleteInstantly ?? this.deleteInstantly,
      gestureZoneWidth: gestureZoneWidth ?? this.gestureZoneWidth,
      gestureZoneHeight: gestureZoneHeight ?? this.gestureZoneHeight,
      startVideosMuted: startVideosMuted ?? this.startVideosMuted,
      videoSmartEnhance: videoSmartEnhance ?? this.videoSmartEnhance,
      videoSkipSeconds: videoSkipSeconds ?? this.videoSkipSeconds,
      albumMosaicMode: albumMosaicMode ?? this.albumMosaicMode,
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
