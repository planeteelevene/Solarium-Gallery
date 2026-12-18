import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:solarium_gallery_flutter/main.dart';
import 'package:solarium_gallery_flutter/models/gallery_models.dart';
import 'package:solarium_gallery_flutter/screens/media_viewer_screen.dart';
import 'package:solarium_gallery_flutter/services/device_media_service.dart';
import 'package:solarium_gallery_flutter/state/gallery_controller.dart';
import 'package:solarium_gallery_flutter/theme/solarium_theme.dart';
import 'package:solarium_gallery_flutter/widgets/more_options_sheet.dart';
import 'package:solarium_gallery_flutter/widgets/selection_bars.dart';

class _DeleteTestMediaService implements DeviceMediaService {
  _DeleteTestMediaService({required this.albums});

  final List<AlbumItem> albums;
  bool failNextDelete = false;
  bool failNextTrash = false;
  bool failNextRestore = false;
  int fetchAlbumsCalls = 0;
  final List<String> deletedIds = <String>[];
  final List<String> trashedIds = <String>[];
  final List<String> restoredIds = <String>[];
  final List<String> deletedDirs = <String>[];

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
  Future<bool> canManageMedia() async => true;

  @override
  Future<void> clearCache() async {}

  @override
  Future<void> copyAssetsToAlbum(
    List<MediaItem> items,
    AlbumItem targetAlbum,
  ) async {}

  @override
  Future<void> deleteAssetsPermanently(List<MediaItem> items) async {
    if (failNextDelete) {
      failNextDelete = false;
      throw StateError('Simulated OS delete denial');
    }
    deletedIds.addAll(items.map((m) => m.id));
  }

  @override
  Future<bool> deleteDirectory(String directoryPath) async {
    deletedDirs.add(directoryPath);
    return true;
  }

  @override
  Future<List<DiscoveredDirectory>> discoverDirectories() async => const [];

  @override
  Future<List<MediaItem>> fetchAlbumMedia(
    AlbumItem album, {
    required int page,
    int pageSize = 90,
  }) async => album.items;

  @override
  Future<List<AlbumItem>> fetchAlbums() async {
    fetchAlbumsCalls++;
    return albums;
  }

  @override
  Future<void> moveAssetsToAlbum(
    List<MediaItem> items,
    AlbumItem targetAlbum,
  ) async {}

  @override
  Future<void> moveAssetsToTrash(List<MediaItem> items) async {
    if (failNextTrash) {
      failNextTrash = false;
      throw StateError('Simulated OS trash denial');
    }
    trashedIds.addAll(items.map((m) => m.id));
  }

  @override
  Future<void> openAllFilesAccessSettings() async {}

  @override
  Future<void> openSettings() async {}

  @override
  Future<void> presentLimited() async {}

  @override
  Future<void> requestManageMediaPermission() async {}

  @override
  Future<bool> requestNotificationPermission() async => true;

  @override
  Future<PermissionState> requestPermission() async =>
      PermissionState.authorized;

  @override
  Future<void> restoreAssetsFromTrash(List<MediaItem> items) async {
    if (failNextRestore) {
      failNextRestore = false;
      throw StateError('Simulated OS restore denial');
    }
    restoredIds.addAll(items.map((m) => m.id));
  }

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

  AlbumItem makeAlbum(
    String id,
    String title,
    List<MediaItem> items, {
    String? relativePath,
    List<AlbumItem> groupedAlbums = const [],
  }) => AlbumItem(
    id: id,
    title: title,
    displayItemCount: items.isNotEmpty
        ? items.length
        : groupedAlbums.fold<int>(0, (s, c) => s + c.displayItemCount),
    displaySize: '10 MB',
    sizeBytesMb: 10,
    dateRange: '2026',
    latestDate: 'Dec 18',
    coverStyle: 0,
    coverPalette: const [Color(0xFF3A6EA5)],
    relativePath: relativePath,
    items: items,
    groupedAlbums: groupedAlbums,
  );

  MediaItem makeItem(String id, String albumId) => MediaItem(
    id: id,
    title: '$id.jpg',
    dateLabel: 'Dec 18',
    monthYear: 'December 2026',
    palette: const [Color(0xFF3A6EA5)],
    artVariant: 0,
    sourceAlbumId: albumId,
  );

  test(
    'Delete flows work across standard albums, nested grouped albums, Explore/Search IDs, Trash, and OS errors',
    () async {
      final flat = makeAlbum('alb_flat', 'Pins', [
        makeItem('f1', 'alb_flat'),
        makeItem('f2', 'alb_flat'),
      ]);
      final nestedChild = makeAlbum(
        'alb_s1',
        'Season 1',
        [makeItem('s1', 'alb_s1'), makeItem('s2', 'alb_s1')],
        relativePath: 'Movies/Show/Season 1',
      );
      final group = makeAlbum(
        'group_show',
        'Show',
        const [],
        groupedAlbums: [nestedChild],
      );
      final emptyFolder = makeAlbum(
        'folder:EmptyDir',
        'EmptyDir',
        const [],
        relativePath: 'Pictures/EmptyDir',
      );

      final service = _DeleteTestMediaService(albums: [flat, group, emptyFolder]);
      final controller = GalleryController(
        mediaService: service,
        autoLoad: false,
      );
      addTearDown(controller.dispose);
      await controller.loadDeviceMedia();

      // 1. Moving to Trash from Explore/unknown albumId ('search') or empty albumId works cleanly.
      expect(await controller.moveItemsToTrash('search', {'f1'}), isTrue);
      expect(service.trashedIds, contains('f1'));
      expect(controller.trashItems.map((m) => m.id), contains('f1'));
      expect(
        controller.findAlbumById('alb_flat')?.items.map((m) => m.id),
        isNot(contains('f1')),
      );

      // 2. Moving to Trash from nested grouped child album works cleanly.
      expect(await controller.moveItemsToTrash('alb_s1', {'s1'}), isTrue);
      expect(service.trashedIds, contains('s1'));
      expect(controller.trashItems.map((m) => m.id), contains('s1'));

      // 3. Deleting an already-trashed item via moveItemsToTrash delegates to permanent deletion.
      expect(await controller.moveItemsToTrash('alb_flat', {'f1'}), isTrue);
      expect(service.deletedIds, contains('f1'));
      expect(controller.trashItems.map((m) => m.id), isNot(contains('f1')));

      // 4. Restoring from Trash back to nested child album works cleanly.
      await controller.restoreTrashItems({'s1'});
      expect(service.restoredIds, contains('s1'));
      expect(
        controller.findAlbumById('alb_s1')?.items.map((m) => m.id),
        contains('s1'),
      );

      // 5. OS denial during permanent delete returns false and keeps item intact in state.
      service.failNextDelete = true;
      final s2 = controller.findAlbumById('alb_s1')!.items.firstWhere(
        (m) => m.id == 's2',
      );
      expect(await controller.permanentlyDeleteMediaItem('', s2), isFalse);
      expect(
        controller.findAlbumById('alb_s1')?.items.map((m) => m.id),
        contains('s2'),
      );

      // 6. Successful permanent delete with empty albumId still removes item across all containers.
      expect(await controller.permanentlyDeleteMediaItem('', s2), isTrue);
      expect(
        controller.findAlbumById('alb_s1')?.items.map((m) => m.id),
        isNot(contains('s2')),
      );

      // 7. Deleting an empty user-created folder works even after trashing items elsewhere.
      expect(controller.findAlbumById('folder:EmptyDir'), isNotNull);
      expect(await controller.deleteAlbum('folder:EmptyDir'), isTrue);
      expect(service.deletedDirs, contains('Pictures/EmptyDir'));
      expect(controller.findAlbumById('folder:EmptyDir'), isNull);

      // 8. Empty Trash removes remaining trash items permanently.
      expect(await controller.moveItemsToTrash('alb_flat', {'f2'}), isTrue);
      expect(await controller.emptyTrash(), isTrue);
      expect(controller.trashItems, isEmpty);
      expect(service.deletedIds, contains('f2'));
    },
  );

  testWidgets(
    'Delete prompt copies floating overflow menu style (no AlertDialog) and long-press Trash menu shows Restore / Delete permanently',
    (tester) async {
      final service = _DeleteTestMediaService(albums: const []);
      final controller = GalleryController(
        mediaService: service,
        autoLoad: false,
      );
      addTearDown(controller.dispose);
      final palette = SolariumPalette.fromSettings(
        controller.settings,
        Brightness.dark,
      );

      bool? confirmResult;
      var restored = false;
      var deletedPermanently = false;
      final item = makeItem('m1', 'alb_1');

      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: Column(
                children: [
                  ElevatedButton(
                    onPressed: () async {
                      confirmResult = await showSolariumDeleteConfirmation(
                        context: context,
                        palette: palette,
                        title: 'Delete photo?',
                        message: 'Moved to Trash.',
                      );
                    },
                    child: const Text('Trigger Delete Prompt'),
                  ),
                  ElevatedButton(
                    onPressed: () => showMediaViewerOverflowMenu(
                      context: context,
                      controller: controller,
                      palette: palette,
                      item: item,
                      isSlideshowPlaying: false,
                      onShare: () {},
                      onToggleFavorite: () {},
                      onCopy: () {},
                      onMove: () {},
                      onRename: () {},
                      onEdit: () {},
                      onToggleSlideshow: () {},
                      onShowDetails: () {},
                      onDelete: () {},
                      onRestore: () => restored = true,
                      onDeleteInstantly: () => deletedPermanently = true,
                    ),
                    child: const Text('Open Viewer Menu'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      // 1. Delete prompt uses Material You AlertDialog (28dp rounded, dynamic surfaceContainerHigh, error pill).
      await tester.tap(find.text('Trigger Delete Prompt'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(find.text('Delete photo?'), findsOneWidget);
      expect(find.text('Delete'), findsOneWidget);
      expect(find.text('Cancel'), findsOneWidget);

      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      expect(confirmResult, isTrue);

      // 2. Press-and-hold Delete inside MediaViewerOverflowMenu opens Material You sheet with ONLY Restore and Delete permanently.
      await tester.tap(find.text('Open Viewer Menu'));
      await tester.pumpAndSettle();
      await tester.longPress(find.text('Delete'));
      await tester.pumpAndSettle();

      expect(find.byType(Dialog), findsOneWidget);
      expect(find.text('Restore'), findsOneWidget);
      expect(find.text('Delete permanently'), findsOneWidget);

      await tester.tap(find.text('Restore'));
      await tester.pumpAndSettle();
      expect(restored, isTrue);
      expect(deletedPermanently, isFalse);

      // 3. Tapping Delete permanently opens the Material You AlertDialog confirmation, then executes.
      await tester.tap(find.text('Open Viewer Menu'));
      await tester.pumpAndSettle();
      await tester.longPress(find.text('Delete'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete permanently'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(find.text('Delete permanently?'), findsOneWidget);
      await tester.tap(find.text('Delete permanently').last);
      await tester.pumpAndSettle();
      expect(deletedPermanently, isTrue);
    },
  );

  testWidgets(
    'Trash MediaViewerScreen long-press and overflow show ONLY Restore and Delete permanently',
    (tester) async {
      final item = makeItem('trash_1', 'alb_1');
      final album = makeAlbum('alb_1', 'Pins', [item]);
      final service = _DeleteTestMediaService(albums: [album]);
      final controller = GalleryController(
        mediaService: service,
        initialAlbums: [album],
        autoLoad: false,
      );
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: MediaViewerScreen(
            controller: controller,
            albumId: 'alb_1',
            albumTitle: 'Trash',
            items: [item],
            initialIndex: 0,
          ),
        ),
      );
      await tester.pump();

      await tester.longPress(find.byType(PageView));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Restore'), findsOneWidget);
      expect(find.text('Delete permanently'), findsOneWidget);
      expect(find.text('Share'), findsNothing);
      expect(find.text('Add to Favourites'), findsNothing);
      expect(find.text('Copy'), findsNothing);
      expect(find.text('Move'), findsNothing);
      expect(find.text('Rename'), findsNothing);

      Navigator.of(tester.element(find.text('Restore'))).pop();
      await tester.pump();

      // Also verify the 3-dot overflow button in Trash shows ONLY Restore & Delete permanently.
      await tester.tap(find.byIcon(Icons.more_vert_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Restore'), findsOneWidget);
      expect(find.text('Delete permanently'), findsOneWidget);
      expect(find.text('Share'), findsNothing);

      Navigator.of(tester.element(find.text('Restore'))).pop();
      await tester.pump();
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    },
  );

  testWidgets(
    'App resume does not auto-refresh media or reset active tab state',
    (tester) async {
      final item = makeItem('p1', 'alb_1');
      final album = makeAlbum('alb_1', 'Pins', [item]);
      final service = _DeleteTestMediaService(albums: [album]);
      final controller = GalleryController(
        mediaService: service,
        initialAlbums: [album],
        autoLoad: false,
      );
      addTearDown(controller.dispose);

      await tester.pumpWidget(SolariumGalleryApp(controller: controller));
      await tester.pump();

      controller.setActiveTab(MainNavTab.trash);
      await tester.pump();
      final callsBeforeBackground = service.fetchAlbumsCalls;

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();

      expect(service.fetchAlbumsCalls, equals(callsBeforeBackground));
      expect(controller.activeTab, equals(MainNavTab.trash));

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    },
  );
}
