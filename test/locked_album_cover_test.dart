import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:solarium_gallery_flutter/models/gallery_models.dart';
import 'package:solarium_gallery_flutter/services/device_media_service.dart';
import 'package:solarium_gallery_flutter/state/gallery_controller.dart';

class _TestMediaService implements DeviceMediaService {
  _TestMediaService({required this.albums});

  List<AlbumItem> albums;

  @override
  Future<DevicePermissionSnapshot> checkCachedPermissions() async =>
      const DevicePermissionSnapshot(
        mediaPermission: PermissionState.authorized,
        fullStorageAccess: true,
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

AssetEntity _dummyAsset(String id, {AssetType type = AssetType.image}) {
  return AssetEntity(
    id: id,
    typeInt: type == AssetType.video ? 2 : 1,
    width: 1200,
    height: 900,
  );
}

MediaItem _dummyMedia(String id, String albumId, AssetEntity entity) {
  return MediaItem(
    id: id,
    title: 'IMG_$id.jpg',
    dateLabel: 'Dec 18',
    monthYear: 'December 2026',
    palette: const [Color(0xFF3A6EA5), Color(0xFF141821)],
    artVariant: 0,
    assetEntity: entity,
    sourceAlbumId: albumId,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('com.fluttercandies/photo_manager'),
          (call) async {
            if (call.method == 'fetchEntityProperties') {
              final args = call.arguments as Map?;
              final id = args?['id']?.toString() ?? '102';
              return <String, dynamic>{
                'id': id,
                'type': 1,
                'width': 1200,
                'height': 900,
                'title': 'IMG_$id.jpg',
              };
            }
            if (call.method == 'assetExists') return true;
            return null;
          },
        );
  });

  test('AlbumItem.copyWith and forFilter protect locked custom cover', () {
    final lockedEntity = _dummyAsset('locked_asset');
    final photoEntity = _dummyAsset('auto_photo_asset');
    final videoEntity = _dummyAsset(
      'auto_video_asset',
      type: AssetType.video,
    );
    final lockedItem = _dummyMedia('locked_asset', 'alb_1', lockedEntity);

    final album = AlbumItem(
      id: 'alb_1',
      title: 'Camera',
      displayItemCount: 10,
      displaySize: '25 MB',
      sizeBytesMb: 25,
      dateRange: '2026',
      latestDate: 'Dec 18',
      coverStyle: 0,
      coverPalette: const [Color(0xFF3A6EA5)],
      items: [lockedItem],
      hasPhotos: true,
      hasVideos: true,
      photoCoverAsset: photoEntity,
      videoCoverAsset: videoEntity,
      coverAsset: lockedEntity,
      customCover: lockedItem,
      customCoverAssetId: lockedItem.id,
      coverOverridePath: '/tmp/custom_covers/alb_1_locked.jpg',
      cachedCoverPath: '/tmp/custom_covers/alb_1_locked.jpg',
      isCustomCoverLocked: true,
    );

    final silentOverwrite = album.copyWith(coverAsset: photoEntity);
    expect(silentOverwrite.coverAsset?.id, 'locked_asset');
    expect(silentOverwrite.isCustomCoverLocked, isTrue);

    final photoFiltered = album.forFilter(AlbumFilter.photoAlbums);
    expect(photoFiltered.coverAsset?.id, 'locked_asset');
    expect(photoFiltered.isCustomCoverLocked, isTrue);

    final videoFiltered = album.forFilter(AlbumFilter.videoAlbums);
    expect(videoFiltered.coverAsset?.id, 'locked_asset');
    expect(videoFiltered.isCustomCoverLocked, isTrue);

    final unlocked = album.copyWith(
      isCustomCoverLocked: false,
      clearCustomCover: true,
      clearCustomCoverAssetId: true,
      clearCoverOverridePath: true,
      coverAsset: photoEntity,
    );
    expect(unlocked.isCustomCoverLocked, isFalse);
    expect(unlocked.coverAsset?.id, 'auto_photo_asset');
  });

  test('decodeAlbumCache restores manual cover lock and override path', () {
    final decoded = GalleryController.decodeAlbumCache('''
      [
        {
          "id": "alb_2",
          "name": "Travel",
          "assetCount": 42,
          "coverStyle": 1,
          "coverPalette": [4281974949],
          "customCoverAssetId": "cover_99",
          "coverOverridePath": "/data/app/custom_covers/alb_2_cover_99.jpg",
          "resolvedCoverFilePath": "/data/app/custom_covers/alb_2_cover_99.jpg",
          "isCustomCoverLocked": true
        }
      ]
    ''');

    expect(decoded, hasLength(1));
    expect(decoded.first.isCustomCoverLocked, isTrue);
    expect(decoded.first.customCoverAssetId, 'cover_99');
    expect(
      decoded.first.coverOverridePath,
      '/data/app/custom_covers/alb_2_cover_99.jpg',
    );
    expect(
      decoded.first.cachedCoverPath,
      '/data/app/custom_covers/alb_2_cover_99.jpg',
    );
  });

  test(
    'Locked album cover survives MediaStore refreshes and clears on reset',
    () async {
      final asset1 = _dummyAsset('101');
      final asset2 = _dummyAsset('102');
      final assetNew = _dummyAsset('999');

      final initialAlbum = AlbumItem(
        id: 'alb_camera',
        title: 'Camera',
        displayItemCount: 2,
        displaySize: '12 MB',
        sizeBytesMb: 12,
        dateRange: '2026',
        latestDate: 'Dec 18',
        coverStyle: 0,
        coverPalette: const [Color(0xFF3A6EA5)],
        items: [
          _dummyMedia('101', 'alb_camera', asset1),
          _dummyMedia('102', 'alb_camera', asset2),
        ],
        coverAsset: asset1,
        photoCoverAsset: asset1,
      );

      final service = _TestMediaService(albums: [initialAlbum]);
      final controller = GalleryController(
        mediaService: service,
        autoLoad: false,
      );
      addTearDown(controller.dispose);

      await controller.loadDeviceMedia();
      final selectedCover = controller.allAlbums.first.items.last;
      controller.changeAlbumCover('alb_camera', selectedCover);

      final locked = controller.allAlbums.first;
      expect(locked.isCustomCoverLocked, isTrue);
      expect(locked.customCoverAssetId, '102');
      expect(locked.coverAsset?.id, '102');

      // Simulate new photo arriving in MediaStore scan with a different latest cover
      service.albums = [
        AlbumItem(
          id: 'alb_camera',
          title: 'Camera',
          displayItemCount: 3,
          displaySize: '18 MB',
          sizeBytesMb: 18,
          dateRange: '2026',
          latestDate: 'Dec 18',
          coverStyle: 0,
          coverPalette: const [Color(0xFF3A6EA5)],
          items: [
            _dummyMedia('999', 'alb_camera', assetNew),
            _dummyMedia('101', 'alb_camera', asset1),
            _dummyMedia('102', 'alb_camera', asset2),
          ],
          coverAsset: assetNew,
          photoCoverAsset: assetNew,
        ),
      ];

      await controller.refreshMediaIfPermitted();
      final afterScan = controller.allAlbums.first;
      expect(afterScan.isCustomCoverLocked, isTrue);
      expect(afterScan.customCoverAssetId, '102');
      expect(afterScan.coverAsset?.id, '102');

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool('cover.lock.alb_camera'), isTrue);
      expect(prefs.getString('cover.alb_camera'), '102');

      // Explicit reset clears the lock and restores automatic cover
      controller.resetAlbumCover('alb_camera');
      final afterReset = controller.allAlbums.first;
      expect(afterReset.isCustomCoverLocked, isFalse);
      expect(afterReset.customCoverAssetId, isNull);
      expect(afterReset.coverAsset?.id, '999');
      expect(prefs.getBool('cover.lock.alb_camera'), isNull);
      expect(prefs.getString('cover.alb_camera'), isNull);
    },
  );
}
