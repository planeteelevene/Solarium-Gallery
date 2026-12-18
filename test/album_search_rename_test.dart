import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:solarium_gallery_flutter/models/gallery_models.dart';
import 'package:solarium_gallery_flutter/services/device_media_service.dart';
import 'package:solarium_gallery_flutter/state/gallery_controller.dart';
import 'package:solarium_gallery_flutter/utils/search_matcher.dart';

class _SearchTestMediaService implements DeviceMediaService {
  _SearchTestMediaService({required this.albums});

  final List<AlbumItem> albums;

  @override
  Future<DevicePermissionSnapshot> checkCachedPermissions() async =>
      const DevicePermissionSnapshot(
        mediaPermission: PermissionState.authorized,
        fullStorageAccess: true,
        manageMediaGranted: true,
        notificationsGranted: true,
        checkedAtStartup: true,
      );

  @override
  Future<void> clearCache() async {}

  @override
  Future<void> copyAssetsToAlbum(
    List<MediaItem> items,
    AlbumItem targetAlbum,
  ) async {}

  @override
  Future<void> deleteAssetsPermanently(List<MediaItem> items) async {}

  @override
  Future<bool> deleteDirectory(String directoryPath) async => true;

  @override
  Future<List<DiscoveredDirectory>> discoverDirectories() async => const [];

  @override
  Future<List<MediaItem>> fetchAlbumMedia(
    AlbumItem album, {
    required int page,
    int pageSize = 90,
  }) async => album.items;

  @override
  Future<List<AlbumItem>> fetchAlbums() async => albums;

  @override
  Future<void> moveAssetsToAlbum(
    List<MediaItem> items,
    AlbumItem targetAlbum,
  ) async {}

  @override
  Future<void> moveAssetsToTrash(List<MediaItem> items) async {}

  @override
  Future<void> openAllFilesAccessSettings() async {}

  @override
  Future<bool> canManageMedia() async => true;

  @override
  Future<void> requestManageMediaPermission() async {}

  @override
  Future<void> openSettings() async {}

  @override
  Future<void> presentLimited() async {}

  @override
  Future<bool> requestNotificationPermission() async => true;

  @override
  Future<PermissionState> requestPermission() async =>
      PermissionState.authorized;

  @override
  Future<void> restoreAssetsFromTrash(List<MediaItem> items) async {}

  @override
  Future<void> shareItems(List<MediaItem> items) async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    AndroidFlutterLocalNotificationsPlugin.registerWith();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('dexterous.com/flutter/local_notifications'),
          (call) async => true,
        );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('com.fluttercandies/photo_manager'),
          (_) async => null,
        );
  });

  test(
    'SolariumSearchMatcher normalizes casing, diacritics, punctuation, spacing, and token order',
    () {
      expect(
        SolariumSearchMatcher.matches('  sao paulo  ', ['São_Paulo-Beach.jpg']),
        isTrue,
      );
      expect(
        SolariumSearchMatcher.matches('BEACH paulo', ['São_Paulo-Beach.jpg']),
        isTrue,
      );
      expect(
        SolariumSearchMatcher.matches('img2026', ['IMG_2026_summer.png']),
        isTrue,
      );
      expect(
        SolariumSearchMatcher.matches('sum   caf', ['Café-Summer_Trip']),
        isTrue,
      );
      expect(
        SolariumSearchMatcher.matches('unrelated', ['São_Paulo-Beach.jpg']),
        isFalse,
      );
    },
  );

  test(
    'Renamed albums and items remain searchable by current and original aliases immediately and in grouped albums',
    () async {
      final flatAlbum = AlbumItem(
        id: 'alb_cam',
        title: 'Camera_Roll-2026',
        displayItemCount: 2,
        displaySize: '10 MB',
        sizeBytesMb: 10,
        dateRange: '2026',
        latestDate: 'Dec 18',
        coverStyle: 0,
        coverPalette: const [Color(0xFF3A6EA5)],
        relativePath: 'DCIM/Camera_Roll-2026',
        items: const [
          MediaItem(
            id: 'm1',
            title: 'IMG_001_Orig.jpg',
            dateLabel: 'Dec 18',
            monthYear: 'December 2026',
            palette: [Color(0xFF3A6EA5)],
            artVariant: 0,
            sourceAlbumId: 'alb_cam',
          ),
          MediaItem(
            id: 'm2',
            title: 'VID_002.mp4',
            dateLabel: 'Dec 18',
            monthYear: 'December 2026',
            palette: [Color(0xFF3A6EA5)],
            artVariant: 1,
            isVideo: true,
            sourceAlbumId: 'alb_cam',
          ),
        ],
      );

      final childSeason = AlbumItem(
        id: 'alb_season1',
        title: 'Season 1',
        displayItemCount: 1,
        displaySize: '50 MB',
        sizeBytesMb: 50,
        dateRange: '2026',
        latestDate: 'Dec 18',
        coverStyle: 1,
        coverPalette: const [Color(0xFF3A6EA5)],
        relativePath: 'Movies/Shows/Season 1',
        items: const [
          MediaItem(
            id: 's1_m1',
            title: 'Episode_Pilot.mp4',
            dateLabel: 'Dec 18',
            monthYear: 'December 2026',
            palette: [Color(0xFF3A6EA5)],
            artVariant: 0,
            isVideo: true,
            sourceAlbumId: 'alb_season1',
          ),
        ],
      );

      final nestedGroup = AlbumItem(
        id: 'group_shows',
        title: 'Shows Collection',
        displayItemCount: 1,
        displaySize: '50 MB',
        sizeBytesMb: 50,
        dateRange: '2026',
        latestDate: 'Dec 18',
        coverStyle: 1,
        coverPalette: const [Color(0xFF3A6EA5)],
        items: const [],
        hasPhotos: false,
        hasVideos: true,
        isVideoAlbum: true,
        groupedAlbums: [childSeason],
      );

      final controller = GalleryController(
        mediaService: _SearchTestMediaService(albums: [flatAlbum, nestedGroup]),
        autoLoad: false,
      );
      addTearDown(controller.dispose);
      await controller.loadDeviceMedia();

      // Nested group child item is searchable even inside groups
      controller.updateSearchQuery('pilot episode');
      var res = controller.performUniversalSearch();
      expect(res.mediaItems.map((m) => m.id), contains('s1_m1'));

      // Rename album and verify BOTH new title & original folder alias match
      controller.renameAlbum('alb_cam', 'CaféMemories');
      controller.updateSearchQuery('cafe memories');
      res = controller.performUniversalSearch();
      expect(res.albums.map((a) => a.id), contains('alb_cam'));

      controller.updateSearchQuery('roll camera');
      res = controller.performUniversalSearch();
      expect(res.albums.map((a) => a.id), contains('alb_cam'));

      // Rename single media item and verify immediate match by new & old names
      controller.renameMediaItem('alb_cam', 'm1', 'São_Paulo-Sunset');
      controller.updateSearchQuery('sunset paulo');
      res = controller.performUniversalSearch();
      expect(res.mediaItems.map((m) => m.id), contains('m1'));

      controller.updateSearchQuery('orig001'.replaceFirst('001', ' 001'));
      controller.updateSearchQuery('img_001');
      res = controller.performUniversalSearch();
      expect(res.mediaItems.map((m) => m.id), contains('m1'));

      // Batch rename inside nested child folder updates search aliases immediately
      await controller.renameMediaItemsBatch(
        'alb_season1',
        ['s1_m1'],
        'Finale_Cut',
      );
      controller.updateSearchQuery('cut finale');
      res = controller.performUniversalSearch();
      expect(res.mediaItems.map((m) => m.id), contains('s1_m1'));

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('albums.titleAliases'), contains('Camera_Roll-2026'));
      expect(prefs.getString('media.titleAliases'), contains('São_Paulo-Sunset'));
    },
  );

  test(
    'Persisted media.customTitles overrides stale MediaStore oldTitle on reload and preserves exact new-name search',
    () async {
      const staleOldTitle = 'IMG_20261218_OLD.jpg';
      const exactNewTitle = 'VacationParisSunset';

      final albumWithStaleMedia = AlbumItem(
        id: 'alb_stale',
        title: 'Trips',
        displayItemCount: 1,
        displaySize: '4 MB',
        sizeBytesMb: 4,
        dateRange: '2026',
        latestDate: 'Dec 18',
        coverStyle: 0,
        coverPalette: const [Color(0xFF3A6EA5)],
        relativePath: 'DCIM/Trips',
        items: const [
          MediaItem(
            id: 'm_stale',
            title: staleOldTitle,
            dateLabel: 'Dec 18',
            monthYear: 'December 2026',
            palette: [Color(0xFF3A6EA5)],
            artVariant: 0,
            sourceAlbumId: 'alb_stale',
          ),
        ],
      );

      final service = _SearchTestMediaService(albums: [albumWithStaleMedia]);
      final firstController = GalleryController(
        mediaService: service,
        autoLoad: false,
      );
      await firstController.loadDeviceMedia();

      firstController.renameMediaItem('alb_stale', 'm_stale', exactNewTitle);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('media.customTitles'), contains('$exactNewTitle.jpg'));
      firstController.dispose();

      // Recreate controller against the same service still returning staleOldTitle
      // from MediaStore, simulating an unrefreshed bucket/item reload.
      final reloadedController = GalleryController(
        mediaService: service,
        autoLoad: false,
      );
      addTearDown(reloadedController.dispose);
      await reloadedController.loadDeviceMedia();

      expect(
        reloadedController.findAlbumById('alb_stale')?.items.first.title,
        '$exactNewTitle.jpg',
      );
      reloadedController.updateSearchQuery('$exactNewTitle.jpg');
      final exactRes = reloadedController.performUniversalSearch();
      expect(exactRes.mediaItems.map((m) => m.id), contains('m_stale'));
      expect(
        exactRes.mediaItems.firstWhere((m) => m.id == 'm_stale').title,
        '$exactNewTitle.jpg',
      );
    },
  );
}
