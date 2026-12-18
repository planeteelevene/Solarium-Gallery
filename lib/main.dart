import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import 'l10n/solarium_strings.dart';
import 'models/gallery_models.dart';
import 'screens/albums_screen.dart';
import 'state/gallery_controller.dart';
import 'theme/solarium_theme.dart';
import 'widgets/transfer_progress_overlay.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  PaintingBinding.instance.imageCache.maximumSize = 4000;
  PaintingBinding.instance.imageCache.maximumSizeBytes = 256 << 20;
  final imageCache = PaintingBinding.instance.imageCache;
  imageCache.maximumSize = 1500;
  imageCache.maximumSizeBytes = 250 << 20;
  final appSupport = await getApplicationSupportDirectory();
  final cacheFile = File('${appSupport.path}/albums_cache.json');
  final cachedAlbums = cacheFile.existsSync()
      ? GalleryController.decodeAlbumCache(cacheFile.readAsStringSync())
      : <AlbumItem>[];
  final controller = GalleryController(
    autoLoad: false,
    initialAlbums: cachedAlbums,
    hydrateCachedAlbumsInBackground: true,
  );
  await controller.prepareBeforeFirstFrame();
  runApp(SolariumGalleryApp(controller: controller));
}

class SolariumGalleryApp extends StatefulWidget {
  const SolariumGalleryApp({super.key, this.controller});

  final GalleryController? controller;

  @override
  State<SolariumGalleryApp> createState() => _SolariumGalleryAppState();
}

class _SolariumGalleryAppState extends State<SolariumGalleryApp>
    with WidgetsBindingObserver {
  final GlobalKey<ScaffoldMessengerState> _messengerKey =
      GlobalKey<ScaffoldMessengerState>();
  GalleryController? _ownedController;

  GalleryController get _controller =>
      widget.controller ?? (_ownedController ??= GalleryController());

  late AppThemeOption _themeOption;
  late Color _accentColor;
  Color? _surfaceGreyColor;
  late bool _amoledPitchBlack;
  late String _appLanguage;
  late bool _materialYouDynamic;
  late String _appFont;
  String? _customFontName;
  String? _customFontPath;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _syncThemeFields(_controller.settings);
    _controller.addListener(_onControllerChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _controller.loadStatus == MediaLoadStatus.initial) {
        unawaited(_controller.initializeOnStartup());
      }
    });
  }

  @override
  void didUpdateWidget(covariant SolariumGalleryApp oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      (oldWidget.controller ?? _ownedController)?.removeListener(
        _onControllerChanged,
      );
      _syncThemeFields(_controller.settings);
      _controller.addListener(_onControllerChanged);
    }
  }

  void _syncThemeFields(AppSettings s) {
    _themeOption = s.themeOption;
    _accentColor = s.accentColor;
    _surfaceGreyColor = s.surfaceGreyColor;
    _amoledPitchBlack = s.amoledPitchBlack;
    _appLanguage = s.appLanguage;
    _materialYouDynamic = s.materialYouDynamic;
    _appFont = s.appFont;
    _customFontName = s.customFontName;
    _customFontPath = s.customFontPath;
  }

  void _onControllerChanged() {
    final s = _controller.settings;
    if (s.themeOption != _themeOption ||
        s.accentColor.toARGB32() != _accentColor.toARGB32() ||
        s.surfaceGreyColor?.toARGB32() != _surfaceGreyColor?.toARGB32() ||
        s.amoledPitchBlack != _amoledPitchBlack ||
        s.appLanguage != _appLanguage ||
        s.materialYouDynamic != _materialYouDynamic ||
        s.appFont != _appFont ||
        s.customFontName != _customFontName ||
        s.customFontPath != _customFontPath) {
      if (mounted) {
        setState(() {
          _syncThemeFields(s);
        });
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller.removeListener(_onControllerChanged);
    _ownedController?.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      unawaited(_controller.flushPersistence());
    } else if (state == AppLifecycleState.resumed) {
      unawaited(_controller.refreshMediaIfPermitted());
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = _controller.settings;
    final themeMode = switch (settings.themeOption) {
      AppThemeOption.system => ThemeMode.system,
      AppThemeOption.light => ThemeMode.light,
      AppThemeOption.dark => ThemeMode.dark,
    };

    return MaterialApp(
      title: 'Solarium Gallery',
      debugShowCheckedModeBanner: false,
      locale: SolariumStrings.localeFor(settings.appLanguage),
      scaffoldMessengerKey: _messengerKey,
      themeMode: themeMode,
      theme: SolariumTheme.buildTheme(settings, Brightness.light),
      darkTheme: SolariumTheme.buildTheme(settings, Brightness.dark),
      home: Stack(
        children: [
          AlbumsScreen(controller: _controller),
          ListenableBuilder(
            listenable: _controller,
            builder: (context, _) =>
                TransferProgressOverlay(controller: _controller),
          ),
        ],
      ),
    );
  }
}
