import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:photo_manager/photo_manager.dart';

import 'package:solarium_gallery_flutter/data/sample_gallery_data.dart';
import 'package:solarium_gallery_flutter/main.dart';
import 'package:solarium_gallery_flutter/models/gallery_models.dart';
import 'package:solarium_gallery_flutter/services/device_media_service.dart';
import 'package:solarium_gallery_flutter/state/gallery_controller.dart';
import 'package:solarium_gallery_flutter/widgets/media_carousel_strip.dart';
import 'package:solarium_gallery_flutter/widgets/selection_bars.dart';

class _FakeDeviceMediaService implements DeviceMediaService {
  _FakeDeviceMediaService({
    required this.permissionState,
    required this.albums,
  });

  PermissionState permissionState;
  final List<AlbumItem> albums;
  bool fullStorageAccess = true;
  bool notificationsGranted = true;
  bool clearedCache = false;
  int requestPermissionCalls = 0;
  int checkCachedCalls = 0;
  final List<List<MediaItem>> deletedPermanently = [];
  final List<List<MediaItem>> movedToTrash = [];
  final List<List<MediaItem>> restoredFromTrash = [];
  final List<String> deletedDirectories = [];

  @override
  Future<DevicePermissionSnapshot> checkCachedPermissions() async {
    checkCachedCalls++;
    return DevicePermissionSnapshot(
      mediaPermission: permissionState,
      fullStorageAccess: fullStorageAccess,
      notificationsGranted: notificationsGranted,
      checkedAtStartup: true,
    );
  }

  @override
  Future<void> clearCache() async {
    clearedCache = true;
  }

  @override
  Future<void> copyAssetsToAlbum(
      List<MediaItem> items, AlbumItem targetAlbum) async {}

  @override
  Future<void> deleteAssetsPermanently(List<MediaItem> items) async {
    deletedPermanently.add(items);
  }

  @override
  Future<bool> deleteDirectory(String directoryPath) async {
    deletedDirectories.add(directoryPath);
    return true;
  }

  @override
  Future<List<DiscoveredDirectory>> discoverDirectories() async {
    return const [
      DiscoveredDirectory(
        name: 'DCIM',
        path: '/storage/emulated/0/DCIM',
        mediaCount: 420,
      ),
      DiscoveredDirectory(
        name: 'Screenshots',
        path: '/storage/emulated/0/Pictures/Screenshots',
        mediaCount: 86,
      ),
    ];
  }

  @override
  Future<List<MediaItem>> fetchAlbumMedia(
    AlbumItem album, {
    required int page,
    int pageSize = 90,
  }) async {
    return album.items;
  }

  @override
  Future<List<AlbumItem>> fetchAlbums() async => albums;

  @override
  Future<void> moveAssetsToAlbum(
      List<MediaItem> items, AlbumItem targetAlbum) async {}

  @override
  Future<void> moveAssetsToTrash(List<MediaItem> items) async {
    movedToTrash.add(items);
  }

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
  Future<bool> requestNotificationPermission() async {
    notificationsGranted = true;
    return true;
  }

  @override
  Future<PermissionState> requestPermission() async {
    requestPermissionCalls++;
    return permissionState;
  }

  @override
  Future<void> restoreAssetsFromTrash(List<MediaItem> items) async {
    restoredFromTrash.add(items);
  }

  @override
  Future<void> shareItems(List<MediaItem> items) async {}
}

void main() {
  testWidgets('Startup caches permissions without repeated prompts and verifies before delete',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(412 * 2, 915 * 2);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final service = _FakeDeviceMediaService(
      permissionState: PermissionState.denied,
      albums: SampleGalleryData.initialAlbums(),
    );
    final controller = GalleryController(mediaService: service);
    addTearDown(controller.dispose);

    await tester.pumpWidget(SolariumGalleryApp(controller: controller));
    await tester.pumpAndSettle();

    expect(find.text('Media access required'), findsOneWidget);
    expect(service.requestPermissionCalls, 1);

    // Calling loadDeviceMedia again without forcePermissionPrompt does not spam OS popup
    await controller.loadDeviceMedia();
    expect(service.requestPermissionCalls, 1);

    service.permissionState = PermissionState.authorized;
    await tester.tap(find.text('Grant access'));
    await tester.pumpAndSettle();

    expect(find.text('11'), findsOneWidget);
    expect(find.text('Tumblr Universe'), findsOneWidget);

    final allowed = await controller.verifyStoragePermissionForAction();
    expect(allowed, isTrue);
    // Still only 2 prompt calls total (initial + explicit Grant access)
    expect(service.requestPermissionCalls, 2);
  });

  testWidgets('Albums screen universal search, grouping, detail selection, trash, carousel, and settings work',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(412 * 2, 915 * 2);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final service = _FakeDeviceMediaService(
      permissionState: PermissionState.authorized,
      albums: SampleGalleryData.initialAlbums(),
    );
    final controller = GalleryController(mediaService: service);
    addTearDown(controller.dispose);

    await tester.pumpWidget(SolariumGalleryApp(controller: controller));
    await tester.pumpAndSettle();

    // Main Albums screen renders 11 photo albums by default
    expect(find.text('Albums'), findsOneWidget);
    expect(find.text('11'), findsOneWidget);
    expect(find.text('Photo albums'), findsOneWidget);
    expect(find.text('Video albums'), findsOneWidget);
    expect(find.text('Tumblr Universe'), findsOneWidget);

    // Filter pills update album count
    await tester.tap(find.text('Video albums'));
    await tester.pumpAndSettle();
    expect(find.text('3'), findsOneWidget);
    expect(find.text('Cinema Reels'), findsOneWidget);

    await tester.tap(find.text('All'));
    await tester.pumpAndSettle();
    expect(find.text('14'), findsOneWidget);

    await tester.tap(find.text('Photo albums'));
    await tester.pumpAndSettle();
    expect(find.text('11'), findsOneWidget);

    // Universal search across folders, images, GIFs, videos
    await tester.tap(find.byIcon(Icons.search_rounded));
    await tester.pumpAndSettle();
    expect(find.text('Folders'), findsOneWidget);
    expect(find.text('Images'), findsOneWidget);
    expect(find.text('GIFs'), findsOneWidget);
    expect(find.text('Videos'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'Canva');
    await tester.pumpAndSettle();
    expect(find.text('Folders (1)'), findsOneWidget);

    await tester.tap(find.text('GIFs'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Media ('), findsOneWidget);

    await tester.tap(find.byIcon(Icons.close_rounded));
    await tester.pumpAndSettle();
    expect(find.text('11'), findsOneWidget);

    // Drag-and-drop grouping via controller works cleanly
    controller.groupAlbums('canva', 'book_covers', groupName: 'Design Group');
    await tester.pumpAndSettle();
    expect(find.text('Design Group'), findsOneWidget);
    final groupAlbum =
        controller.allAlbums.firstWhere((a) => a.title == 'Design Group');
    controller.ungroupAlbum(groupAlbum.id);
    await tester.pumpAndSettle();

    // Navigate to Tumblr Universe Album Detail screen
    await tester.tap(find.text('Tumblr Universe'));
    await tester.pumpAndSettle();

    expect(find.text('5k'), findsOneWidget);
    expect(
      find.text('5,849 items · 2.4 GB · Jul 2018 – Dec 2026'),
      findsOneWidget,
    );
    expect(find.text('Slideshow'), findsOneWidget);
    expect(find.text('Sort & filter'), findsOneWidget);
    expect(find.text('9x · Mosaic'), findsOneWidget);

    // Folder context menu (Screenshot 5)
    await tester.tap(find.byIcon(Icons.more_vert_rounded));
    await tester.pumpAndSettle();
    expect(find.text('Samsung-style Carousel'), findsOneWidget);
    expect(find.text('Start videos muted'), findsOneWidget);
    expect(find.text('Change album cover'), findsOneWidget);
    expect(find.text('Exclude folder from gallery'), findsOneWidget);
    await tester.tapAt(const Offset(50, 50));
    await tester.pumpAndSettle();

    // Long-press on a grid tile enters multi-selection mode with pills & action bar
    final firstGridTile = find
        .descendant(
          of: find.byType(SliverGrid),
          matching: find.byType(GestureDetector),
        )
        .first;
    await tester.longPress(firstGridTile);
    await tester.pumpAndSettle();

    expect(find.byType(FloatingSelectionCountPill), findsOneWidget);
    expect(find.byType(AlbumSelectionActionBar), findsOneWidget);
    expect(find.text('1 selected'), findsOneWidget);

    // Delete from selection bar shows confirmation prompt before moving to Trash
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(find.text('Move to Trash?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(controller.trashItems.length, 1);

    // Open single media viewer and check carousel scrubber + overflow menu
    await tester.tap(firstGridTile);
    await tester.pumpAndSettle();
    expect(find.byType(MediaCarouselStrip), findsOneWidget);
    expect(find.textContaining('1/'), findsOneWidget);

    // Drag-scrubbing across the carousel moves forward smoothly
    await tester.drag(find.byType(MediaCarouselStrip), const Offset(-90, 0));
    await tester.pumpAndSettle();
    expect(find.textContaining('3/'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.more_vert_rounded).first);
    await tester.pumpAndSettle();
    expect(find.text('Start Slideshow'), findsOneWidget);
    expect(find.text('Carousel Scrubber'), findsOneWidget);
    expect(find.text('Details'), findsOneWidget);
    await tester.tapAt(const Offset(20, 20));
    await tester.pumpAndSettle();

    // Navigate back from Viewer -> AlbumDetail -> Albums
    await tester.tap(find.byIcon(Icons.arrow_back_rounded).first);
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.arrow_back_rounded).first);
    await tester.pumpAndSettle();

    // Open More options sheet (Screenshot 4) -> Trash
    await tester.tap(find.byIcon(Icons.more_vert_rounded));
    await tester.pumpAndSettle();
    expect(find.text('More options'), findsOneWidget);
    expect(find.text('Customise Navigation Bar'), findsOneWidget);
    await tester.tap(find.text('Trash (1)'));
    await tester.pumpAndSettle();

    // Trash view (Screenshot 2): Select all, Restore, Permanently Delete with confirmation
    expect(find.text('Trash'), findsOneWidget);
    expect(find.text('1 items · Hold & drag to select'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.more_vert_rounded));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Select all'));
    await tester.pumpAndSettle();
    expect(find.byType(TrashSelectionActionBar), findsOneWidget);
    expect(find.text('Deselect'), findsOneWidget);
    expect(find.text('Restore'), findsOneWidget);
    expect(find.text('Permanently Delete'), findsOneWidget);

    await tester.tap(find.text('Permanently Delete'));
    await tester.pumpAndSettle();
    expect(find.text('Delete permanently?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Permanently Delete'));
    await tester.pumpAndSettle();
    expect(controller.trashItems, isEmpty);

    // Let SnackBar dismiss, then tap bottom-right sidebar button -> Settings
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.menu_open_rounded));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();

    expect(find.text('Appearance & Grid'), findsOneWidget);
    expect(find.text('Grid Columns'), findsOneWidget);

    // Live search in Settings filters directly to Directory Discovery
    await tester.enterText(find.byType(TextField), 'Discover');
    await tester.pumpAndSettle();
    expect(find.text('Discover Device Directories'), findsOneWidget);
    expect(find.text('Grid Columns'), findsNothing);

    await tester.tap(find.text('Scan'));
    await tester.pumpAndSettle();
    expect(find.text('DCIM'), findsOneWidget);

    // Clear search and test Clear Cache
    await tester.tap(find.byIcon(Icons.clear_rounded));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Clear'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(find.text('Clear'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Clear'));
    await tester.pumpAndSettle();
    expect(service.clearedCache, isTrue);
    expect(find.text('Cache cleared · 0 MB temp files'), findsOneWidget);
  });
}
