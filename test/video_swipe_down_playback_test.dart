import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:solarium_gallery_flutter/models/gallery_models.dart';
import 'package:solarium_gallery_flutter/screens/video_player_screen.dart';
import 'package:solarium_gallery_flutter/services/device_media_service.dart';
import 'package:solarium_gallery_flutter/state/gallery_controller.dart';
import 'package:solarium_gallery_flutter/theme/solarium_theme.dart';
import 'package:solarium_gallery_flutter/widgets/active_video_mini_bar.dart';
import 'package:video_player/video_player.dart';
// ignore: depend_on_referenced_packages
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

class _FakeVideoPlayerPlatform extends VideoPlayerPlatform {
  @override
  Future<void> init() async {}

  @override
  Widget buildView(int playerId) => const SizedBox.expand();

  @override
  Widget buildViewWithOptions(VideoViewOptions options) =>
      const SizedBox.expand();

  @override
  Stream<VideoEvent> videoEventsFor(int playerId) => const Stream.empty();
}

class _TestDeviceMediaService implements DeviceMediaService {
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
  }) async => const [];

  @override
  Future<List<AlbumItem>> fetchAlbums() async => const [];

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

class _FakeVideoPlayerController extends ValueNotifier<VideoPlayerValue>
    implements VideoPlayerController {
  _FakeVideoPlayerController()
    : super(
        const VideoPlayerValue(
          duration: Duration(seconds: 30),
          position: Duration(seconds: 5),
          size: Size(1280, 720),
          isInitialized: true,
          isPlaying: true,
          isLooping: true,
        ),
      );

  int playCalls = 0;
  int pauseCalls = 0;
  int disposeCalls = 0;

  @override
  Future<void> play() async {
    playCalls++;
    value = value.copyWith(isPlaying: true);
  }

  @override
  Future<void> pause() async {
    pauseCalls++;
    value = value.copyWith(isPlaying: false);
  }

  @override
  Future<void> dispose() async {
    disposeCalls++;
    super.dispose();
  }

  @override
  Future<void> seekTo(Duration position) async {
    value = value.copyWith(position: position);
  }

  @override
  Future<void> setLooping(bool looping) async {
    value = value.copyWith(isLooping: looping);
  }

  @override
  Future<void> setPlaybackSpeed(double speed) async {
    value = value.copyWith(playbackSpeed: speed);
  }

  @override
  Future<void> setVolume(double volume) async {
    value = value.copyWith(volume: volume);
  }

  @override
  int get playerId => 1;

  @override
  Future<Duration?> get position async => value.position;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    VideoPlayerPlatform.instance = _FakeVideoPlayerPlatform();
    SharedPreferences.setMockInitialValues(<String, Object>{});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('solarium/media_session'),
          (_) async => null,
        );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('solarium/device_storage'),
          (_) async => null,
        );
  });

  testWidgets(
    'Swipe-down dismisses VideoPlayerScreen without pausing or stopping playback',
    (WidgetTester tester) async {
      final player = _FakeVideoPlayerController();
      const videoItem = MediaItem(
        id: 'vid_1',
        title: 'Clip.mp4',
        dateLabel: 'Dec 18',
        monthYear: 'December 2026',
        palette: [Color(0xFF3A6EA5), Color(0xFF141821)],
        artVariant: 0,
        isVideo: true,
        sourceAlbumId: 'alb_v',
      );
      final controller = GalleryController(
        mediaService: _TestDeviceMediaService(),
        autoLoad: false,
      );
      addTearDown(controller.dispose);
      await controller.setBackgroundPlayEnabled(true);
      controller.setActiveVideoForTest(player, const [videoItem]);

      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: Stack(
                children: [
                  Center(
                    child: ElevatedButton(
                      onPressed: () {
                        Navigator.of(context).push(
                          PageRouteBuilder<void>(
                            opaque: false,
                            pageBuilder: (_, _, _) => VideoPlayerScreen(
                              controller: controller,
                              albumTitle: 'Videos',
                              item: videoItem,
                              playlist: const [videoItem],
                            ),
                          ),
                        );
                      },
                      child: const Text('Open Video'),
                    ),
                  ),
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 16,
                    child: ListenableBuilder(
                      listenable: controller,
                      builder: (context, _) => ActiveVideoMiniBar(
                        controller: controller,
                        palette: SolariumPalette.fromSettings(
                          controller.settings,
                          Brightness.dark,
                        ),
                        onOpen: () {},
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Video'));
      await tester.pumpAndSettle();
      expect(find.byType(VideoPlayerScreen), findsOneWidget);

      // Transient inactive lifecycle events must not pause active playback.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      expect(player.pauseCalls, 0);
      expect(player.value.isPlaying, isTrue);

      // Swipe down across center of the video viewer to dismiss back to grid.
      await tester.fling(
        find.byType(VideoPlayerScreen),
        const Offset(0, 240),
        1000,
      );
      await tester.pumpAndSettle();

      expect(find.byType(VideoPlayerScreen), findsNothing);
      expect(player.pauseCalls, 0);
      expect(player.disposeCalls, 0);
      expect(player.value.isPlaying, isTrue);
      expect(controller.activeVideoController, same(player));
      expect(find.byType(ActiveVideoMiniBar), findsOneWidget);

      // Explicit pause on the mini-player pauses cleanly.
      await tester.tap(find.byIcon(Icons.pause_rounded));
      await tester.pump();
      expect(player.pauseCalls, 1);
      expect(player.value.isPlaying, isFalse);

      // Explicit close stops & disposes playback.
      await tester.tap(find.byIcon(Icons.close_rounded));
      await tester.pump();
      expect(player.disposeCalls, 1);
      expect(controller.activeVideoController, isNull);
    },
  );

  testWidgets(
    'Leaving VideoPlayerScreen with background playback OFF stops and disposes playback immediately',
    (tester) async {
      final player = _FakeVideoPlayerController();
      const videoItem = MediaItem(
        id: 'vid_2',
        title: 'Clip2.mp4',
        dateLabel: 'Dec 18',
        monthYear: 'December 2026',
        palette: [Color(0xFF3A6EA5), Color(0xFF141821)],
        artVariant: 0,
        isVideo: true,
        sourceAlbumId: 'alb_v',
      );
      final controller = GalleryController(
        mediaService: _TestDeviceMediaService(),
        autoLoad: false,
      );
      addTearDown(controller.dispose);
      expect(controller.isBackgroundPlayEnabled, isFalse);
      controller.setActiveVideoForTest(player, const [videoItem]);

      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () {
                    Navigator.of(context).push(
                      PageRouteBuilder<void>(
                        opaque: false,
                        pageBuilder: (_, _, _) => VideoPlayerScreen(
                          controller: controller,
                          albumTitle: 'Videos',
                          item: videoItem,
                          playlist: const [videoItem],
                        ),
                      ),
                    );
                  },
                  child: const Text('Open Video'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Video'));
      await tester.pumpAndSettle();
      expect(find.byType(VideoPlayerScreen), findsOneWidget);

      await tester.fling(
        find.byType(VideoPlayerScreen),
        const Offset(0, 240),
        1000,
      );
      await tester.pumpAndSettle();

      expect(find.byType(VideoPlayerScreen), findsNothing);
      expect(player.pauseCalls, greaterThanOrEqualTo(1));
      expect(player.disposeCalls, 1);
      expect(controller.activeVideoController, isNull);
    },
  );
}
