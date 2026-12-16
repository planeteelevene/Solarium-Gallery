import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

import '../models/gallery_models.dart';
import '../services/file_activity_notifications.dart';
import '../state/gallery_controller.dart';
import '../theme/solarium_theme.dart';

class VideoPlayerScreen extends StatefulWidget {
  const VideoPlayerScreen({
    super.key,
    required this.controller,
    required this.albumTitle,
    required this.item,
    this.playlist,
    this.initialIndex = 0,
  });

  final GalleryController controller;
  final String albumTitle;
  final MediaItem item;
  final List<MediaItem>? playlist;
  final int initialIndex;

  @override
  State<VideoPlayerScreen> createState() => _VideoPlayerScreenState();
}

class _VideoPlayerScreenState extends State<VideoPlayerScreen>
    with WidgetsBindingObserver {
  VideoPlayerController? _player;
  final ValueNotifier<bool> _showControls = ValueNotifier(true);
  bool _locked = false;
  bool _loop = true;
  bool _backgroundPlay = false;
  bool _portraitLock = false;
  bool _wasPlayingBeforeBackground = false;
  final ValueNotifier<double> _hudValue = ValueNotifier(0.0);
  final ValueNotifier<bool> _showHud = ValueNotifier(false);
  final ValueNotifier<String> _hudLabel = ValueNotifier('');
  Timer? _hudTimer;
  Timer? _controlHideTimer;
  double _brightness = 1.0;
  double _volume = 1.0;
  bool _brightnessGesture = true;
  bool _levelGestureActive = false;
  bool _seekGestureActive = false;
  Duration _seekStartPosition = Duration.zero;
  Duration _seekPreviewPosition = Duration.zero;
  final ValueNotifier<Duration> _seekPreviewNotifier = ValueNotifier(
    Duration.zero,
  );
  final ValueNotifier<Uint8List?> _previewFrameNotifier = ValueNotifier(null);
  final ValueNotifier<double> _previewXNotifier = ValueNotifier(0);
  final ValueNotifier<bool> _previewVisibleNotifier = ValueNotifier(false);
  final Map<int, Uint8List> _previewFrames = <int, Uint8List>{};
  final List<int> _previewLru = <int>[];
  final MethodChannel _nativeChannel = const MethodChannel(
    'solarium/device_storage',
  );
  Timer? _previewTimer;
  bool _previewRequestInFlight = false;
  String? _videoPath;
  bool _wasPlayingBeforeSeek = false;
  double _speed = 1.0;
  bool _showSpeedTray = false;
  bool _initializing = true;
  String? _error;
  late MediaItem _displayItem;

  static const _speeds = <double>[0.25, 0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0];

  @override
  void initState() {
    super.initState();
    _displayItem = widget.item;
    WidgetsBinding.instance.addObserver(this);
    FileActivityNotifications.instance.playbackAction = _handlePlaybackAction;
    _nativeChannel.setMethodCallHandler(_handleNativeMethodCall);
    widget.controller.addListener(_onControllerChanged);
    _backgroundPlay = widget.controller.isBackgroundPlayEnabled;
    unawaited(_initialize());
  }

  void _onControllerChanged() {
    final active = widget.controller.activeVideoController;
    if (!mounted) return;
    setState(() {
      if (active != null) _player = active;
      final current = widget.controller.activeVideoItem;
      if (current != null) _displayItem = current;
    });
  }

  Future<void> _handleNativeMethodCall(MethodCall call) async {
    if (!mounted) return;
    if (call.method == 'nativePipAction') {
      final action = (call.arguments as Map?)?['action'];
      if (action == 'play_pause') {
        await _togglePlay();
      } else if (action == 'background_audio') {
        await _enableBackgroundPlayback();
      } else if (action == 'stop') {
        await _stopBackgroundPlayback();
      }
    } else if (call.method == 'pipModeChanged' &&
        (call.arguments as Map?)?['isInPictureInPictureMode'] == true) {
      _showControls.value = false;
    } else if (call.method == 'nativeMediaAction') {
      final action = (call.arguments as Map?)?['action'];
      if (action == 'com.example.solarium_gallery_flutter.PIP_PLAY_PAUSE') {
        await _togglePlay();
      } else if (action == 'com.example.solarium_gallery_flutter.MEDIA_SEEK') {
        final position = (call.arguments as Map?)?['position'] as int?;
        if (position != null) {
          await _player?.seekTo(Duration(milliseconds: position));
          await widget.controller.syncActiveMediaSession();
        }
      }
    }
  }

  void _handlePlaybackAction(String actionId) {
    if (!mounted) return;
    if (actionId == 'play_pause') {
      unawaited(_togglePlay());
    } else if (actionId == 'stop') {
      unawaited(_stopBackgroundPlayback());
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final player = _player;
    if (player == null) return;
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive) {
      _wasPlayingBeforeBackground = player.value.isPlaying;
      if (!_backgroundPlay) unawaited(player.pause());
    } else if (state == AppLifecycleState.resumed &&
        _wasPlayingBeforeBackground) {
      unawaited(player.play());
    }
  }

  Future<void> _initialize() async {
    final items = widget.playlist ?? <MediaItem>[widget.item];
    final current = widget.controller.activeVideoItem;
    final player = current?.id == widget.item.id
        ? widget.controller.activeVideoController
        : await widget.controller.startActiveVideoPlayback(
            items: items,
            index: widget.initialIndex,
            albumTitle: widget.albumTitle,
          );
    if (player == null) {
      if (mounted)
        setState(() {
          _initializing = false;
          _error = 'This video is no longer available.';
        });
      return;
    }
    if (!mounted) return;
    _player = player;
    if (current?.id != widget.item.id) {
      await player.seekTo(Duration.zero);
      await player.setLooping(_loop);
      await player.setPlaybackSpeed(_speed);
    }
    if (!mounted) return;
    setState(() => _initializing = false);
    _scheduleControlHide();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (FileActivityNotifications.instance.playbackAction != null) {
      FileActivityNotifications.instance.playbackAction = null;
    }
    _showControls.dispose();
    _hudValue.dispose();
    _showHud.dispose();
    _hudLabel.dispose();
    _hudTimer?.cancel();
    _controlHideTimer?.cancel();
    _previewTimer?.cancel();
    _seekPreviewNotifier.dispose();
    _previewFrameNotifier.dispose();
    _previewXNotifier.dispose();
    _previewVisibleNotifier.dispose();
    _nativeChannel.setMethodCallHandler(null);
    widget.controller.removeListener(_onControllerChanged);
    if (!widget.controller.isBackgroundPlayEnabled) {
      unawaited(widget.controller.stopActiveVideoPlayback());
    }
    SystemChrome.setPreferredOrientations(const [DeviceOrientation.portraitUp]);
    super.dispose();
  }

  void _haptic() => HapticFeedback.lightImpact();

  void _startLevelGesture(DragStartDetails details) {
    if (_locked) return;
    final width = MediaQuery.sizeOf(context).width;
    final size = MediaQuery.sizeOf(context);
    final padding = MediaQuery.paddingOf(context);
    final usableHeight = size.height - padding.top - padding.bottom;
    final activeHeight =
        usableHeight * widget.controller.settings.gestureZoneHeight;
    final minY = padding.top + (usableHeight - activeHeight) / 2;
    final maxY = minY + activeHeight;
    if (details.globalPosition.dy < minY || details.globalPosition.dy > maxY) {
      _levelGestureActive = false;
      return;
    }
    final zone = widget.controller.settings.gestureZoneWidth;
    final x = details.globalPosition.dx;
    if (x <= width * zone) {
      _brightnessGesture = true;
      _levelGestureActive = true;
    } else if (x >= width * (1 - zone)) {
      _brightnessGesture = false;
      _levelGestureActive = true;
    } else {
      _levelGestureActive = false;
    }
    _seekGestureActive = false;
  }

  void _updateLevelGesture(DragUpdateDetails details) {
    if (_locked || !_levelGestureActive) return;
    final next =
        (_brightnessGesture ? _brightness : _volume) - details.delta.dy / 420;
    final value = next.clamp(0.0, 1.0);
    if (_brightnessGesture) {
      _brightness = value;
      unawaited(_setNativeLevel('setScreenBrightness', value));
    } else {
      _volume = value;
      unawaited(_setNativeLevel('setMediaVolume', value));
      unawaited(_player?.setVolume(value));
    }
    _hudValue.value = value;
    _hudLabel.value = '${(value * 100).round()}%';
    _showHud.value = true;
    HapticFeedback.selectionClick();
  }

  Future<void> _setNativeLevel(String method, double value) async {
    try {
      await const MethodChannel('solarium/device_storage')
          .invokeMethod<bool>(method, {'value': value});
    } on PlatformException {
      // The in-player volume/brightness state remains usable on unsupported platforms.
    }
  }

  void _endLevelGesture(DragEndDetails details) {
    _levelGestureActive = false;
    _scheduleHudDismiss();
  }

  void _startSeekGesture(DragStartDetails details) {
    if (_locked || _player == null) return;
    _seekGestureActive = true;
    _levelGestureActive = false;
    _seekStartPosition = _player!.value.position;
    _seekPreviewPosition = _seekStartPosition;
    _seekPreviewNotifier.value = _seekStartPosition;
    _wasPlayingBeforeSeek = _player!.value.isPlaying;
    _showHud.value = true;
    _hudLabel.value = _formatSeekHud(_seekPreviewPosition, Duration.zero);
  }

  void _updateSeekGesture(DragUpdateDetails details) {
    if (_locked || !_seekGestureActive) return;
    final player = _player;
    if (player == null) return;
    final duration = player.value.duration;
    final width = MediaQuery.sizeOf(context).width;
    final deltaMs = (details.delta.dx / width * duration.inMilliseconds * 1.8)
        .round();
    _seekPreviewPosition = _clampPosition(
      _seekPreviewPosition + Duration(milliseconds: deltaMs),
      duration,
    );
    _seekPreviewNotifier.value = _seekPreviewPosition;
    _hudLabel.value = _formatSeekHud(
      _seekPreviewPosition,
      _seekPreviewPosition - _seekStartPosition,
    );
    _showHud.value = true;
    _showPreviewAt(_seekPreviewPosition, details.globalPosition.dx);
    HapticFeedback.selectionClick();
  }

  void _endSeekGesture(DragEndDetails details) {
    if (!_seekGestureActive) return;
    _seekGestureActive = false;
    final target = _seekPreviewPosition;
    _commitSeek(target);
    _previewVisibleNotifier.value = false;
    _scheduleHudDismiss();
  }

  void _showPreviewAt(Duration target, double x) {
    final player = _player;
    final duration = player?.value.duration ?? Duration.zero;
    final second = target.inSeconds.clamp(0, duration.inSeconds);
    _previewXNotifier.value = x;
    _previewVisibleNotifier.value = true;
    final cached = _previewFrames[second];
    if (cached != null) {
      _previewFrameNotifier.value = cached;
    }
    _previewTimer?.cancel();
    _previewTimer = Timer(const Duration(milliseconds: 105), () {
      unawaited(_extractPreviewFrame(second));
    });
  }

  Future<void> _extractPreviewFrame(int second) async {
    final path = _videoPath;
    if (path == null ||
        _previewRequestInFlight ||
        _previewFrames.containsKey(second)) {
      return;
    }
    _previewRequestInFlight = true;
    try {
      final bytes = await _nativeChannel.invokeMethod<Uint8List>(
        'extractVideoFrame',
        {'path': path, 'timeUs': second * Duration.microsecondsPerSecond},
      );
      if (!mounted || bytes == null) return;
      _previewFrames[second] = bytes;
      _previewLru.remove(second);
      _previewLru.add(second);
      while (_previewLru.length > 32) {
        _previewFrames.remove(_previewLru.removeAt(0));
      }
      _previewFrameNotifier.value = bytes;
    } on PlatformException {
      // The player remains usable if native frame extraction is unavailable.
    } finally {
      _previewRequestInFlight = false;
    }
  }

  void _commitSeek(Duration target) {
    final player = _player;
    if (player == null || !player.value.isInitialized) return;
    unawaited(() async {
      await player.seekTo(target);
      if (_wasPlayingBeforeSeek && mounted && player.value.isInitialized) {
        await player.play();
      }
      await widget.controller.syncActiveMediaSession();
    }());
  }

  Duration _clampPosition(Duration value, Duration duration) {
    if (value < Duration.zero) return Duration.zero;
    if (value > duration) return duration;
    return value;
  }

  String _formatSeekHud(Duration position, Duration delta) {
    final sign = delta.isNegative ? '-' : '+';
    final absolute = delta.abs();
    return '${_format(position)} ($sign${_format(absolute)})';
  }

  void _scheduleHudDismiss() {
    _hudTimer?.cancel();
    _hudTimer = Timer(const Duration(milliseconds: 600), () {
      if (!_showHud.value) return;
      _showHud.value = false;
    });
  }

  void _toggleControls() {
    if (_locked) return;
    HapticFeedback.selectionClick();
    _showControls.value = !_showControls.value;
    if (_showControls.value) _scheduleControlHide();
  }

  void _scheduleControlHide() {
    _controlHideTimer?.cancel();
    _controlHideTimer = Timer(const Duration(milliseconds: 3500), () {
      if (!mounted || _locked || _showSpeedTray || !_showControls.value) {
        return;
      }
      _showControls.value = false;
    });
  }

  Future<void> _selectSpeed(double speed) async {
    _haptic();
    final player = _player;
    setState(() {
      _speed = speed;
      _showSpeedTray = false;
    });
    if (player?.value.isInitialized == true) {
      await player!.setPlaybackSpeed(speed);
    }
    _scheduleControlHide();
  }

  Future<void> _toggleLoop() async {
    _haptic();
    setState(() => _loop = !_loop);
    if (_player?.value.isInitialized == true) {
      await _player!.setLooping(_loop);
    }
  }

  Future<void> _toggleOrientation() async {
    _haptic();
    setState(() => _portraitLock = !_portraitLock);
    await SystemChrome.setPreferredOrientations(
      _portraitLock
          ? const [
              DeviceOrientation.landscapeLeft,
              DeviceOrientation.landscapeRight,
            ]
          : const [DeviceOrientation.portraitUp],
    );
  }

  Future<void> _enterPictureInPicture() async {
    _haptic();
    final value = _player?.value;
    if (value == null || !value.isInitialized || value.aspectRatio <= 0) return;
    final width = (value.size.width * 100).round().clamp(1, 10000);
    final height = (value.size.height * 100).round().clamp(1, 10000);
    _showControls.value = false;
    try {
      await const MethodChannel('solarium/device_storage').invokeMethod<bool>(
        'enterPictureInPicture',
        {'width': width, 'height': height, 'isPlaying': value.isPlaying},
      );
    } on PlatformException {
      // PiP is unavailable on older Android versions or unsupported devices.
    }
  }

  Future<void> _seekRelative(Duration delta) async {
    _haptic();
    final player = _player;
    if (player == null || !player.value.isInitialized) return;
    final value = player.value;
    final target = value.position + delta;
    await player.seekTo(
      target < Duration.zero
          ? Duration.zero
          : target > value.duration
          ? value.duration
          : target,
    );
    await widget.controller.syncActiveMediaSession();
  }

  Future<void> _togglePlay() async {
    _haptic();
    final player = _player;
    if (player == null || !player.value.isInitialized) return;
    if (player.value.isPlaying) {
      await player.pause();
    } else {
      await player.play();
    }
    unawaited(
      _nativeChannel.invokeMethod<void>('updatePipPlaybackState', {
        'isPlaying': player.value.isPlaying,
      }),
    );
    if (mounted) setState(() {});
    await widget.controller.syncActiveMediaSession();
  }

  Future<void> _stopBackgroundPlayback() async {
    _backgroundPlay = false;
    await widget.controller.setBackgroundPlayEnabled(false);
    if (mounted) setState(() {});
  }

  Future<void> _toggleBackgroundPlayback() async {
    _haptic();
    final next = !_backgroundPlay;
    if (!mounted) return;
    setState(() => _backgroundPlay = next);
    await widget.controller.setBackgroundPlayEnabled(next);
  }

  Future<void> _enableBackgroundPlayback() async {
    if (_backgroundPlay) return;
    if (mounted) setState(() => _backgroundPlay = true);
    await widget.controller.setBackgroundPlayEnabled(true);
  }

  Future<void> _share() async {
    _haptic();
    await widget.controller.shareItems([_displayItem]);
  }

  Future<void> _showOverflow(SolariumPalette palette) async {
    _haptic();
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: palette.card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 10),
            Container(
              width: 38,
              height: 4,
              decoration: BoxDecoration(
                color: palette.textSecondary,
                borderRadius: BorderRadius.circular(99),
              ),
            ),
            ListTile(
              leading: const Icon(Icons.share_rounded),
              title: const Text('Share'),
              onTap: () {
                HapticFeedback.lightImpact();
                Navigator.pop(sheetContext);
                _share();
              },
            ),
            ListTile(
              leading: const Icon(Icons.info_outline_rounded),
              title: const Text('Details'),
              onTap: () {
                HapticFeedback.lightImpact();
                Navigator.pop(sheetContext);
                _showDetails(palette);
              },
            ),
            ListTile(
              leading: const Icon(Icons.edit_rounded),
              title: const Text('Rename'),
              onTap: () {
                HapticFeedback.lightImpact();
                Navigator.pop(sheetContext);
                _showRename(palette);
              },
            ),
            ListTile(
              leading: const Icon(Icons.delete_outline_rounded),
              title: const Text('Delete'),
              onTap: () async {
                HapticFeedback.lightImpact();
                Navigator.pop(sheetContext);
                final confirmed = await showDialog<bool>(
                  context: context,
                  builder: (dialogContext) => AlertDialog(
                    title: const Text('Move video to Trash?'),
                    content: Text('Move "${_displayItem.title}" to Trash?'),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(dialogContext, false),
                        child: const Text('Cancel'),
                      ),
                      FilledButton(
                        onPressed: () => Navigator.pop(dialogContext, true),
                        child: const Text('Delete'),
                      ),
                    ],
                  ),
                );
                if (confirmed == true && mounted) {
                  await widget.controller.moveItemsToTrash(
                    _displayItem.sourceAlbumId ?? '',
                    {_displayItem.id},
                  );
                  if (mounted) Navigator.pop(context);
                }
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showDetails(SolariumPalette palette) async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(_displayItem.title),
        content: Text(
          '${_displayItem.dateLabel}\n${_displayItem.sizeLabel}\n\n'
          '${_displayItem.assetEntity?.mimeType ?? 'video/*'}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Future<void> _showRename(SolariumPalette palette) async {
    final controller = TextEditingController(text: _displayItem.title);
    final value = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Rename video'),
        content: TextField(controller: controller, maxLines: 2),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, controller.text),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (value == null || value.trim().isEmpty) return;
    widget.controller.renameMediaItem(
      _displayItem.sourceAlbumId ?? '',
      _displayItem.id,
      value,
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = SolariumPalette.fromSettings(
      widget.controller.settings,
      MediaQuery.platformBrightnessOf(context),
    );
    return Scaffold(
      backgroundColor: Colors.black,
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _toggleControls,
        onVerticalDragStart: _startLevelGesture,
        onVerticalDragUpdate: _updateLevelGesture,
        onVerticalDragEnd: _endLevelGesture,
        onHorizontalDragStart: _startSeekGesture,
        onHorizontalDragUpdate: _updateSeekGesture,
        onHorizontalDragEnd: _endSeekGesture,
        child: Stack(
          children: [
            Center(
              child: _initializing
                  ? const CircularProgressIndicator(color: Colors.white)
                  : _error != null
                  ? Text(_error!, style: const TextStyle(color: Colors.white))
                  : ValueListenableBuilder<VideoPlayerValue>(
                      valueListenable: _player!,
                      builder: (context, value, _) => AspectRatio(
                        aspectRatio: value.aspectRatio == 0
                            ? 16 / 9
                            : value.aspectRatio,
                        child: VideoPlayer(_player!),
                      ),
                    ),
            ),
            ValueListenableBuilder<bool>(
              valueListenable: _showControls,
              builder: (context, visible, _) => IgnorePointer(
                ignoring: !visible || _locked,
                child: AnimatedOpacity(
                  opacity: visible && !_locked ? 1 : 0,
                  duration: const Duration(milliseconds: 180),
                  child: SafeArea(
                    child: Stack(
                      children: [
                        Positioned(
                          top: 14,
                          left: 16,
                          right: 16,
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  _displayItem.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w800,
                                    fontSize: 15,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        Positioned(
                          left: 12,
                          right: 12,
                          bottom: MediaQuery.paddingOf(context).bottom + 42,
                          child: _buildControls(palette),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            ValueListenableBuilder<bool>(
              valueListenable: _previewVisibleNotifier,
              builder: (context, visible, _) => IgnorePointer(
                child: AnimatedOpacity(
                  opacity: visible ? 1 : 0,
                  duration: const Duration(milliseconds: 150),
                  child: ValueListenableBuilder<Uint8List?>(
                    valueListenable: _previewFrameNotifier,
                    builder: (context, bytes, _) {
                      if (bytes == null) return const SizedBox.shrink();
                      return ValueListenableBuilder<double>(
                        valueListenable: _previewXNotifier,
                        builder: (context, x, _) {
                          final width = MediaQuery.sizeOf(context).width;
                          final left = (x - 80).clamp(8.0, width - 168.0);
                          return Align(
                            alignment: Alignment.bottomLeft,
                            child: Padding(
                              padding: EdgeInsets.only(
                                left: left,
                                bottom:
                                    MediaQuery.paddingOf(context).bottom + 188,
                              ),
                              child: Container(
                                width: 160,
                                height: 108,
                                clipBehavior: Clip.antiAlias,
                                decoration: BoxDecoration(
                                  color: const Color(0xFF111114),
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(color: Colors.white24),
                                ),
                                child: Stack(
                                  fit: StackFit.expand,
                                  children: [
                                    Image.memory(
                                      bytes,
                                      fit: BoxFit.contain,
                                      gaplessPlayback: true,
                                      filterQuality: FilterQuality.low,
                                    ),
                                    Align(
                                      alignment: Alignment.bottomCenter,
                                      child: ValueListenableBuilder<Duration>(
                                        valueListenable: _seekPreviewNotifier,
                                        builder: (context, position, _) =>
                                            Container(
                                              margin: const EdgeInsets.only(
                                                bottom: 6,
                                              ),
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 9,
                                                    vertical: 3,
                                                  ),
                                              decoration: BoxDecoration(
                                                color: Colors.black87,
                                                borderRadius:
                                                    BorderRadius.circular(12),
                                              ),
                                              child: Text(
                                                _format(position),
                                                style: const TextStyle(
                                                  color: Colors.white,
                                                  fontSize: 11,
                                                  fontWeight: FontWeight.w800,
                                                ),
                                              ),
                                            ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      );
                    },
                  ),
                ),
              ),
            ),
            if (_locked)
              Positioned.fill(
                child: Center(
                  child: _VideoCircleButton(
                    icon: Icons.lock_open_rounded,
                    onTap: () {
                      HapticFeedback.lightImpact();
                      setState(() {
                        _locked = false;
                        _showControls.value = true;
                      });
                    },
                  ),
                ),
              ),
            Positioned.fill(
              child: IgnorePointer(
                child: ValueListenableBuilder<bool>(
                  valueListenable: _showHud,
                  builder: (context, visible, _) => Center(
                    child: AnimatedOpacity(
                      opacity: visible ? 1 : 0,
                      duration: const Duration(milliseconds: 120),
                      child: ValueListenableBuilder<double>(
                        valueListenable: _hudValue,
                        builder: (context, value, _) => Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 22,
                            vertical: 14,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFF1E1E24),
                            borderRadius: BorderRadius.circular(28),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                _seekGestureActive
                                    ? Icons.swap_horiz_rounded
                                    : _brightnessGesture
                                    ? Icons.brightness_6_rounded
                                    : Icons.volume_up_rounded,
                                color: Colors.white,
                              ),
                              const SizedBox(width: 10),
                              ValueListenableBuilder<String>(
                                valueListenable: _hudLabel,
                                builder: (context, label, _) => Text(
                                  label.isEmpty
                                      ? '${(value * 100).round()}%'
                                      : label,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildControls(SolariumPalette palette) {
    final player = _player;
    if (player == null) return const SizedBox.shrink();
    return ValueListenableBuilder<VideoPlayerValue>(
      valueListenable: player,
      builder: (context, value, _) {
        final duration = value.duration;
        final max = duration.inMilliseconds <= 0
            ? 1.0
            : duration.inMilliseconds.toDouble();
        final position = value.position.inMilliseconds
            .clamp(0, duration.inMilliseconds)
            .toDouble();
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_showSpeedTray) ...[
              _buildSpeedTray(palette),
              const SizedBox(height: 6),
            ],
            Row(
              children: [
                Text(_format(value.position), style: _videoTextStyle),
                Expanded(
                  child: SliderTheme(
                    data: SliderTheme.of(context).copyWith(
                      trackHeight: 2,
                      thumbShape: const RoundSliderThumbShape(
                        enabledThumbRadius: 5,
                      ),
                      overlayShape: SliderComponentShape.noOverlay,
                      activeTrackColor: palette.accent,
                      inactiveTrackColor: Colors.white38,
                      thumbColor: Colors.white,
                    ),
                    child: ValueListenableBuilder<Duration>(
                      valueListenable: _seekPreviewNotifier,
                      builder: (context, preview, _) => Slider(
                        value:
                            (_seekGestureActive
                                    ? preview.inMilliseconds.toDouble()
                                    : position)
                                .clamp(0, max),
                        min: 0,
                        max: max,
                        onChangeStart: (_) {
                          _seekGestureActive = true;
                          _wasPlayingBeforeSeek = value.isPlaying;
                        },
                        onChanged: (next) {
                          HapticFeedback.selectionClick();
                          final target = Duration(milliseconds: next.round());
                          _seekPreviewNotifier.value = target;
                          _seekPreviewPosition = target;
                          final trackWidth =
                              MediaQuery.sizeOf(context).width - 96;
                          _showPreviewAt(
                            target,
                            48 + (next / max).clamp(0.0, 1.0) * trackWidth,
                          );
                        },
                        onChangeEnd: (next) {
                          final target = Duration(milliseconds: next.round());
                          _seekGestureActive = false;
                          _commitSeek(target);
                          _previewVisibleNotifier.value = false;
                          _scheduleHudDismiss();
                        },
                      ),
                    ),
                  ),
                ),
                Text(_format(duration), style: _videoTextStyle),
              ],
            ),
            const SizedBox(height: 4),
            _buildSegmentedRow(palette),
            const SizedBox(height: 4),
            _buildUtilityRow(palette),
          ],
        );
      },
    );
  }

  Widget _buildUtilityRow(SolariumPalette palette) {
    final actions = <Widget>[
      _VideoPill(
        label: '${_speed}x',
        icon: Icons.speed_rounded,
        onTap: () {
          _haptic();
          setState(() => _showSpeedTray = !_showSpeedTray);
        },
        segmentIndex: 0,
        segmentCount: 6,
      ),
      _VideoPill(
        label: 'Loop',
        icon: Icons.repeat_rounded,
        active: _loop,
        onTap: _toggleLoop,
        segmentIndex: 1,
        segmentCount: 6,
      ),
      _VideoPill(
        label: 'Bg Play',
        icon: Icons.headphones_rounded,
        active: _backgroundPlay,
        onTap: _toggleBackgroundPlayback,
        segmentIndex: 2,
        segmentCount: 6,
      ),
      _VideoPill(
        label: 'PiP',
        icon: Icons.picture_in_picture_alt_rounded,
        onTap: _enterPictureInPicture,
        segmentIndex: 3,
        segmentCount: 6,
      ),
      _VideoPill(
        label: 'Rotate',
        icon: Icons.screen_rotation_rounded,
        active: _portraitLock,
        onTap: _toggleOrientation,
        segmentIndex: 4,
        segmentCount: 6,
      ),
      _VideoPill(
        label: 'Lock',
        icon: Icons.lock_rounded,
        onTap: () {
          _haptic();
          setState(() {
            _locked = true;
            _showControls.value = false;
          });
        },
        segmentIndex: 5,
        segmentCount: 6,
      ),
    ];
    return Row(
      children: [
        for (var index = 0; index < actions.length; index++) ...[
          if (index > 0) const SizedBox(width: 3),
          Expanded(child: actions[index]),
        ],
      ],
    );
  }

  Widget _buildSegmentedRow(SolariumPalette palette) {
    final actions = <Widget>[
      _VideoPill(
        label: 'Back',
        icon: Icons.arrow_back_rounded,
        onTap: () => Navigator.of(context).pop(),
        segmentIndex: 0,
        segmentCount: 5,
      ),
      _VideoPill(
        label: '−10',
        icon: Icons.replay_10_rounded,
        onTap: () => _seekRelative(const Duration(seconds: -10)),
        segmentIndex: 1,
        segmentCount: 5,
      ),
      _VideoPill(
        label: '',
        icon: (_player?.value.isPlaying ?? false)
            ? Icons.pause_rounded
            : Icons.play_arrow_rounded,
        active: true,
        onTap: _togglePlay,
        segmentIndex: 2,
        segmentCount: 5,
      ),
      _VideoPill(
        label: '+10',
        icon: Icons.forward_10_rounded,
        onTap: () => _seekRelative(const Duration(seconds: 10)),
        segmentIndex: 3,
        segmentCount: 5,
      ),
      _VideoPill(
        label: 'More',
        icon: Icons.more_vert_rounded,
        onTap: () => _showOverflow(palette),
        segmentIndex: 4,
        segmentCount: 5,
      ),
    ];
    return Row(
      children: [
        for (var index = 0; index < actions.length; index++) ...[
          if (index > 0) const SizedBox(width: 3),
          Expanded(child: actions[index]),
        ],
      ],
    );
  }

  Widget _buildSpeedTray(SolariumPalette palette) {
    return Material(
      color: const Color(0xFF1E1E24),
      borderRadius: BorderRadius.circular(22),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (var index = 0; index < _speeds.length; index++) ...[
              if (index > 0) const SizedBox(width: 2),
              Expanded(
                child: _VideoPill(
                  label: '${_speeds[index]}x',
                  icon: Icons.speed_rounded,
                  active: _speed == _speeds[index],
                  onTap: () => _selectSpeed(_speeds[index]),
                  segmentIndex: index,
                  segmentCount: _speeds.length,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  static const _videoTextStyle = TextStyle(
    color: Colors.white,
    fontSize: 11,
    fontWeight: FontWeight.w700,
  );

  String _format(Duration duration) {
    final seconds = duration.inSeconds;
    final minutes = seconds ~/ 60;
    return '$minutes:${(seconds % 60).toString().padLeft(2, '0')}';
  }
}

class _VideoCircleButton extends StatelessWidget {
  const _VideoCircleButton({required this.icon, required this.onTap});

  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white.withValues(alpha: 0.14),
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: () {
          HapticFeedback.lightImpact();
          onTap();
        },
        child: SizedBox(
          width: 44,
          height: 44,
          child: Icon(icon, color: Colors.white, size: 21),
        ),
      ),
    );
  }
}

class _VideoPill extends StatelessWidget {
  const _VideoPill({
    required this.label,
    required this.icon,
    required this.onTap,
    this.active = false,
    this.segmentIndex,
    this.segmentCount,
  });

  final String label;
  final IconData icon;
  final VoidCallback onTap;
  final bool active;
  final int? segmentIndex;
  final int? segmentCount;

  BorderRadius get _radius {
    final index = segmentIndex;
    final count = segmentCount;
    if (index == null || count == null || count <= 1) {
      return BorderRadius.circular(28);
    }
    const inner = Radius.circular(6);
    const outer = Radius.circular(28);
    return BorderRadius.only(
      topLeft: index == 0 ? outer : inner,
      bottomLeft: index == 0 ? outer : inner,
      topRight: index == count - 1 ? outer : inner,
      bottomRight: index == count - 1 ? outer : inner,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      color: active
          ? Theme.of(context).colorScheme.primary
          : const Color(0xFF1E1E24),
      borderRadius: _radius,
      child: InkWell(
        borderRadius: _radius,
        onTap: () {
          HapticFeedback.lightImpact();
          onTap();
        },
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: label.isEmpty ? 15 : 11,
            vertical: 9,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, color: Colors.white, size: 18),
              if (label.isNotEmpty) ...[
                const SizedBox(width: 5),
                Text(
                  label,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
