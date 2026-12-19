import '../widgets/sample_artwork.dart';

import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

import '../models/gallery_models.dart';
import '../services/file_activity_notifications.dart';
import '../state/gallery_controller.dart';
import '../widgets/subtitle_sheet.dart';
import '../widgets/wiggle.dart';
import '../theme/solarium_theme.dart';
import '../widgets/more_options_sheet.dart';
import '../widgets/selection_bars.dart';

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
    with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  VideoPlayerController? _player;
  final ValueNotifier<bool> _showControls = ValueNotifier(true);
  bool _locked = false;
  bool _loop = true;
  bool _backgroundPlay = false;
  bool _rotationLocked = true;
  bool _wasPlayingBeforeBackground = false;
  final ValueNotifier<double> _hudValue = ValueNotifier(0.0);
  final ValueNotifier<bool> _showHud = ValueNotifier(false);
  final ValueNotifier<String> _hudLabel = ValueNotifier('');
  final ValueNotifier<IconData?> _hudIcon = ValueNotifier(null);
  Timer? _hudTimer;
  Timer? _controlHideTimer;
  double _brightness = 1.0;
  double _volume = 1.0;
  bool _brightnessGesture = true;
  bool _levelGestureActive = false;
  bool _dismissGestureActive = false;
  bool _inPipMode = false;
  bool _isDismissingRoute = false;
  final ValueNotifier<Offset> _dismissDragOffsetNotifier = ValueNotifier(
    Offset.zero,
  );
  late final AnimationController _dismissResetController;
  Offset _dismissResetFrom = Offset.zero;
  bool _seekGestureActive = false;
  bool _editingButtons = false;
  String? _swapRow;
  String? _swapId;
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
  bool _ended = false;
  bool _toggleInFlight = false;
  bool _restartingFromEnd = false;
  int _lastScrubHapticSecond = -1;
  int _lastLevelHapticStep = -1;
  bool? _optimisticPlaying;
  VideoPlayerController? _listenedPlayer;
  String? _error;
  late MediaItem _displayItem;

  static const _speeds = <double>[0.25, 0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0];

  @override
  void initState() {
    super.initState();
    _displayItem = widget.item;
    _dismissResetController =
        AnimationController(
          vsync: this,
          duration: const Duration(milliseconds: 180),
        )..addListener(() {
          final t = Curves.easeOutCubic.transform(
            _dismissResetController.value,
          );
          _dismissDragOffsetNotifier.value =
              Offset.lerp(_dismissResetFrom, Offset.zero, t) ?? Offset.zero;
        });
    WidgetsBinding.instance.addObserver(this);
    FileActivityNotifications.instance.playbackAction = _handlePlaybackAction;
    _nativeChannel.setMethodCallHandler(_handleNativeMethodCall);
    widget.controller.addListener(_onControllerChanged);
    _backgroundPlay = widget.controller.isBackgroundPlayEnabled;
    unawaited(_restoreAppOrientation());
    unawaited(_initialize());
  }

  MediaItem _resolveLiveDisplayItem(MediaItem base) {
    final ctrl = widget.controller;
    final customTitle = ctrl.customMediaTitleFor(base.id);
    if (customTitle != null &&
        customTitle.isNotEmpty &&
        customTitle != base.title) {
      return base.copyWith(title: customTitle);
    }
    final album = base.sourceAlbumId != null
        ? ctrl.findAlbumById(base.sourceAlbumId!)
        : null;
    final found = album?.items.where((m) => m.id == base.id).firstOrNull;
    return found ?? base;
  }

  void _onControllerChanged() {
    final active = widget.controller.activeVideoController;
    if (!mounted) return;
    final previousId = _displayItem.id;
    setState(() {
      if (active != null) _attachPlayerListener(active);
      final current = widget.controller.activeVideoItem;
      _displayItem = _resolveLiveDisplayItem(current ?? _displayItem);
    });
    if (_displayItem.id != previousId) {
      _previewFrames.clear();
      _previewLru.clear();
      _previewFrameNotifier.value = null;
      _videoPath = null;
      unawaited(_resolveVideoPath());
    }
  }

  String? _subtitlePath;

  Future<void> _applySubtitle(String? path) async {
    final player = _player;
    if (player == null) return;
    if (path == null) {
      await player.setClosedCaptionFile(null);
    } else {
      try {
        await player.setClosedCaptionFile(SubtitleSettings.parse(path));
      } catch (_) {
        return;
      }
    }
    if (mounted) setState(() => _subtitlePath = path);
  }

  Future<void> _autoSubtitle() async {
    await SubtitleSettings.instance.load();
    final file = await _displayItem.assetEntity?.file;
    final found = await SubtitleSettings.findSidecars(file?.path);
    if (!mounted || found.isEmpty || _subtitlePath != null) return;
    await _applySubtitle(found.first);
  }

  Future<void> _resolveVideoPath() async {
    final targetId = _displayItem.id;
    final file = await _displayItem.assetEntity?.file;
    if (!mounted || file == null || _displayItem.id != targetId) return;
    _videoPath = file.path;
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
    } else if (call.method == 'pipModeChanged') {
      final inPip =
          (call.arguments as Map?)?['isInPictureInPictureMode'] == true;
      _inPipMode = inPip;
      if (inPip) {
        _showControls.value = false;
      }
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
    if (state == AppLifecycleState.paused) {
      if (_isDismissingRoute ||
          _inPipMode ||
          _backgroundPlay ||
          widget.controller.isBackgroundPlayEnabled ||
          !(ModalRoute.of(context)?.isCurrent ?? true)) {
        return;
      }
      _wasPlayingBeforeBackground = player.value.isPlaying;
      if (player.value.isPlaying) unawaited(player.pause());
    } else if (state == AppLifecycleState.resumed &&
        _wasPlayingBeforeBackground) {
      _wasPlayingBeforeBackground = false;
      unawaited(player.play());
    }
  }

  Future<void> _initialize() async {
    final items = widget.playlist ?? <MediaItem>[widget.item];
    final current = widget.controller.activeVideoItem;
    final activeController = widget.controller.activeVideoController;
    final reusingActive =
        current?.id == widget.item.id &&
        activeController != null &&
        activeController.value.isInitialized;
    final player = reusingActive
        ? activeController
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
    _attachPlayerListener(player);
    unawaited(_resolveVideoPath());
    if (reusingActive) {
      final val = player.value;
      _loop = val.isLooping;
      _speed = val.playbackSpeed;
      _ended = !val.isLooping && val.isCompleted;
      _optimisticPlaying = val.isPlaying;
    } else {
      await player.seekTo(Duration.zero);
      await player.setLooping(_loop);
      await player.setPlaybackSpeed(_speed);
    }
    if (!mounted) return;
    setState(() => _initializing = false);
    _scheduleControlHide();
    unawaited(_autoSubtitle());
  }

  void _attachPlayerListener(VideoPlayerController player) {
    if (_listenedPlayer == player) return;
    _listenedPlayer?.removeListener(_onPlayerValueChanged);
    _listenedPlayer = player;
    _player = player;
    player.addListener(_onPlayerValueChanged);
  }

  void _onPlayerValueChanged() {
    final player = _player;
    if (!mounted || player == null) return;
    final val = player.value;
    if (!_toggleInFlight &&
        !_restartingFromEnd &&
        _optimisticPlaying != null &&
        val.isPlaying == _optimisticPlaying) {
      _optimisticPlaying = null;
    }
    if (_restartingFromEnd) {
      // Hold off EOF re-arming while seekTo(Duration.zero) + play() transitions
      // ExoPlayer out of Player.STATE_ENDED / isCompleted.
      return;
    }
    final isAtEnd =
        !val.isLooping &&
        val.isInitialized &&
        val.duration > Duration.zero &&
        (val.isCompleted ||
            (!val.isPlaying &&
                val.position >=
                    val.duration - const Duration(milliseconds: 120)));
    if (isAtEnd && !_ended) {
      _ended = true;
      _optimisticPlaying = false;
      _controlHideTimer?.cancel();
      _showControls.value = true;
      if (mounted) setState(() {});
    } else if (!isAtEnd && _ended) {
      _ended = false;
      if (mounted) setState(() {});
    }
  }

  @override
  void dispose() {
    final activePlayer = _player;
    _listenedPlayer?.removeListener(_onPlayerValueChanged);
    _listenedPlayer = null;
    WidgetsBinding.instance.removeObserver(this);
    if (FileActivityNotifications.instance.playbackAction != null) {
      FileActivityNotifications.instance.playbackAction = null;
    }
    _showControls.dispose();
    _hudValue.dispose();
    _showHud.dispose();
    _hudLabel.dispose();
    _hudIcon.dispose();
    _hudTimer?.cancel();
    _controlHideTimer?.cancel();
    _previewTimer?.cancel();
    _seekPreviewNotifier.dispose();
    _previewFrameNotifier.dispose();
    _previewXNotifier.dispose();
    _previewVisibleNotifier.dispose();
    _dismissDragOffsetNotifier.dispose();
    _dismissResetController.dispose();
    _nativeChannel.setMethodCallHandler(null);
    widget.controller.removeListener(_onControllerChanged);
    unawaited(_restoreAppOrientation());
    if (!_backgroundPlay &&
        !widget.controller.isBackgroundPlayEnabled &&
        widget.controller.activeVideoController != null &&
        (activePlayer == null ||
            widget.controller.activeVideoController == activePlayer)) {
      unawaited(
        Future<void>.microtask(widget.controller.stopActiveVideoPlayback),
      );
    }
    super.dispose();
  }

  void _haptic() => HapticFeedback.selectionClick();

  void _scrubHapticFor(Duration position) {
    final sec = position.inSeconds;
    if (sec != _lastScrubHapticSecond) {
      _lastScrubHapticSecond = sec;
      HapticFeedback.selectionClick();
    }
  }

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
    final x = details.globalPosition.dx;
    final zone = widget.controller.settings.gestureZoneWidth;
    final inVerticalBand =
        details.globalPosition.dy >= minY && details.globalPosition.dy <= maxY;
    if (inVerticalBand && x <= width * zone) {
      _brightnessGesture = true;
      _levelGestureActive = true;
      _dismissGestureActive = false;
    } else if (inVerticalBand && x >= width * (1 - zone)) {
      _brightnessGesture = false;
      _levelGestureActive = true;
      _dismissGestureActive = false;
    } else {
      _levelGestureActive = false;
      _dismissGestureActive = true;
      _dismissResetController.stop();
      _dismissDragOffsetNotifier.value = Offset.zero;
    }
    _seekGestureActive = false;
  }

  void _updateLevelGesture(DragUpdateDetails details) {
    if (_locked) return;
    if (_dismissGestureActive) {
      final current = _dismissDragOffsetNotifier.value;
      final nextY = (current.dy + details.delta.dy).clamp(0.0, double.infinity);
      final nextX = nextY > 0 ? current.dx + details.delta.dx * 0.35 : 0.0;
      _dismissDragOffsetNotifier.value = Offset(nextX, nextY);
      return;
    }
    if (!_levelGestureActive) return;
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
    _hudIcon.value = null;
    _hudValue.value = value;
    _hudLabel.value = '${(value * 100).round()}%';
    _showHud.value = true;
    final step = (value * 20).round();
    if (step != _lastLevelHapticStep) {
      _lastLevelHapticStep = step;
      HapticFeedback.selectionClick();
    }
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
    if (_dismissGestureActive) {
      _dismissGestureActive = false;
      final offset = _dismissDragOffsetNotifier.value;
      final velocityY = details.velocity.pixelsPerSecond.dy;
      final shouldDismiss =
          offset.dy > 110 || (velocityY > 650 && offset.dy > 24);
      if (shouldDismiss) {
        final stopOnDismiss =
            !_backgroundPlay && !widget.controller.isBackgroundPlayEnabled;
        if (stopOnDismiss) {
          _listenedPlayer?.removeListener(_onPlayerValueChanged);
          _listenedPlayer = null;
          unawaited(_player?.pause());
        }
        setState(() {
          _isDismissingRoute = true;
          if (stopOnDismiss) _player = null;
        });
        unawaited(_restoreAppOrientation());
        Navigator.of(context).pop();
      } else if (offset != Offset.zero) {
        _dismissResetFrom = offset;
        _dismissResetController.forward(from: 0);
      }
      return;
    }
    _levelGestureActive = false;
    _lastLevelHapticStep = -1;
    _scheduleHudDismiss();
  }

  void _cancelVerticalDragGesture() {
    _levelGestureActive = false;
    _lastLevelHapticStep = -1;
    if (_dismissGestureActive) {
      _dismissGestureActive = false;
      final offset = _dismissDragOffsetNotifier.value;
      if (offset != Offset.zero) {
        _dismissResetFrom = offset;
        _dismissResetController.forward(from: 0);
      }
    }
  }

  void _startSeekGesture(DragStartDetails details) {
    if (_locked || _player == null) return;
    _seekGestureActive = true;
    _levelGestureActive = false;
    _seekStartPosition = _player!.value.position;
    _seekPreviewPosition = _seekStartPosition;
    _lastScrubHapticSecond = _seekStartPosition.inSeconds;
    _seekPreviewNotifier.value = _seekStartPosition;
    _wasPlayingBeforeSeek = _player!.value.isPlaying;
    _hudIcon.value = null;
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
    _scrubHapticFor(_seekPreviewPosition);
  }

  void _endSeekGesture(DragEndDetails details) {
    if (!_seekGestureActive) return;
    _seekGestureActive = false;
    _lastScrubHapticSecond = -1;
    final target = _seekPreviewPosition;
    _commitSeek(target);
    _previewVisibleNotifier.value = false;
    _scheduleHudDismiss();
  }

  void _showPreviewAt(Duration target, double x) {
    final player = _player;
    final duration = player?.value.duration ?? Duration.zero;
    final maxSecond = duration.inSeconds > 0 ? duration.inSeconds : 0;
    final second = target.inSeconds.clamp(0, maxSecond);
    _previewXNotifier.value = x;
    _previewVisibleNotifier.value = true;
    final cached = _previewFrames[second];
    if (cached != null) {
      _previewFrameNotifier.value = cached;
      return;
    }
    if (!_previewRequestInFlight) {
      _previewTimer?.cancel();
      unawaited(_extractPreviewFrame(second));
      return;
    }
    _previewTimer?.cancel();
    _previewTimer = Timer(const Duration(milliseconds: 45), () {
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
    final duration = player.value.duration;
    if (duration > Duration.zero &&
        target < duration - const Duration(milliseconds: 150)) {
      _ended = false;
    }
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
      if (!mounted ||
          _locked ||
          _showSpeedTray ||
          _editingButtons ||
          !_showControls.value) {
        return;
      }
      _showControls.value = false;
    });
  }

  Future<void> _selectSpeed(double speed) async {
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
    setState(() {
      _loop = !_loop;
      if (_loop) _ended = false;
    });
    if (_player?.value.isInitialized == true) {
      await _player!.setLooping(_loop);
    }
  }

  Future<void> _setNativeOrientation(String mode) async {
    try {
      await _nativeChannel.invokeMethod<bool>('setScreenOrientation', {
        'mode': mode,
      });
    } on PlatformException {
      // SystemChrome fallback below still applies on unsupported platforms.
    } on MissingPluginException {
      // Ignore in widget tests or non-Android hosts without the channel handler.
    }
  }

  Future<void> _enableDynamicRotation() async {
    await SystemChrome.setPreferredOrientations(const [
      DeviceOrientation.portraitUp,
      DeviceOrientation.portraitDown,
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
    await _setNativeOrientation('full_sensor');
  }

  Future<void> _lockCurrentOrientation() async {
    final isLandscape =
        MediaQuery.orientationOf(context) == Orientation.landscape;
    await SystemChrome.setPreferredOrientations(
      isLandscape
          ? const [
              DeviceOrientation.landscapeLeft,
              DeviceOrientation.landscapeRight,
            ]
          : const [DeviceOrientation.portraitUp],
    );
    await _setNativeOrientation('lock_current');
  }

  Future<void> _restoreAppOrientation() async {
    await SystemChrome.setPreferredOrientations(const [
      DeviceOrientation.portraitUp,
    ]);
    await _setNativeOrientation('portrait');
  }

  Future<void> _toggleOrientation() async {
    final lock = !_rotationLocked;
    setState(() => _rotationLocked = lock);
    _hudIcon.value = lock
        ? Icons.screen_lock_rotation_rounded
        : Icons.screen_rotation_rounded;
    _hudLabel.value = lock ? 'Rotation locked' : 'Auto-rotate';
    _showHud.value = true;
    _scheduleHudDismiss();
    if (lock) {
      await _lockCurrentOrientation();
    } else {
      await _enableDynamicRotation();
    }
  }

  Future<void> _enterPictureInPicture() async {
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
    final player = _player;
    if (player == null || !player.value.isInitialized) return;
    final value = player.value;
    final target = value.position + delta;
    final clamped = target < Duration.zero
        ? Duration.zero
        : target > value.duration
        ? value.duration
        : target;
    if (value.duration > Duration.zero &&
        clamped < value.duration - const Duration(milliseconds: 150)) {
      _ended = false;
    }
    await player.seekTo(clamped);
    await widget.controller.syncActiveMediaSession();
  }

  Future<void> _togglePlay({bool emitHaptic = true}) async {
    if (_toggleInFlight) {
      debugPrint(
        'VideoPlayerScreen: ignored duplicate play/pause toggle while in flight',
      );
      return;
    }
    _toggleInFlight = true;
    try {
      if (emitHaptic) _haptic();
      final player = _player;
      if (player == null ||
          !player.value.isInitialized ||
          player.value.hasError) {
        return;
      }

      final val = player.value;
      final atEnd =
          _ended ||
          val.isCompleted ||
          (val.duration > Duration.zero &&
              val.position >= val.duration - const Duration(milliseconds: 150));

      if (val.isPlaying && !atEnd) {
        _optimisticPlaying = false;
        _controlHideTimer?.cancel();
        if (mounted) setState(() {});
        await player.pause();
        unawaited(
          _nativeChannel.invokeMethod<void>('updatePipPlaybackState', {
            'isPlaying': false,
          }),
        );
      } else {
        // Fast deterministic restart / resume without controller disposal or reload:
        // guard _onPlayerValueChanged before awaiting seekTo(Duration.zero) so
        // pre-seek isCompleted/position==duration or VideoEventType.completed's
        // un-awaited pause().then(seekTo(duration)) cannot re-arm EOF state.
        _restartingFromEnd = atEnd;
        _ended = false;
        _optimisticPlaying = true;
        _controlHideTimer?.cancel();
        if (atEnd) {
          _seekPreviewNotifier.value = Duration.zero;
          _seekPreviewPosition = Duration.zero;
        }
        if (mounted) setState(() {});
        if (atEnd) {
          // After EOF the native player won't reliably resume; a fresh
          // player (same as opening the video) starts instantly.
          _restartingFromEnd = false;
          await _switchRelativeVideo(0);
          if (mounted) setState(() => _optimisticPlaying = null);
          _scheduleControlHide();
          return;
        }
        await player.play();
        if (mounted) {
          _optimisticPlaying = player.value.isPlaying;
          setState(() {});
        }
        _scheduleControlHide();
        unawaited(
          _nativeChannel.invokeMethod<void>('updatePipPlaybackState', {
            'isPlaying': player.value.isPlaying,
          }),
        );
      }
      unawaited(widget.controller.syncActiveMediaSession());
    } finally {
      _restartingFromEnd = false;
      _toggleInFlight = false;
    }
  }

  Future<void> _switchRelativeVideo(int delta) async {
    final items = widget.playlist ?? widget.controller.activeVideoItems;
    if (items.isEmpty) return;
    final currentIdx = items.indexWhere((m) => m.id == _displayItem.id);
    final nextIdx =
        (currentIdx >= 0 ? currentIdx : widget.initialIndex) + delta;
    if (nextIdx < 0 || nextIdx >= items.length) return;

    final nextPlayer = await widget.controller.startActiveVideoPlayback(
      items: items,
      index: nextIdx,
      albumTitle: widget.albumTitle,
    );
    if (!mounted || nextPlayer == null) return;
    _attachPlayerListener(nextPlayer);
    await nextPlayer.setLooping(_loop);
    await nextPlayer.setPlaybackSpeed(_speed);
    if (widget.controller.settings.startVideosMuted) {
      await nextPlayer.setVolume(0);
    }
    setState(() {
      _ended = false;
      _restartingFromEnd = false;
      _optimisticPlaying = null;
      _displayItem = items[nextIdx];
      _seekPreviewNotifier.value = Duration.zero;
    });
  }

  Future<void> _stopBackgroundPlayback() async {
    _backgroundPlay = false;
    await widget.controller.setBackgroundPlayEnabled(false);
    if (mounted) setState(() {});
  }

  Future<void> _toggleBackgroundPlayback() async {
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
    await widget.controller.shareItems([_displayItem]);
  }

  Future<void> _showOverflow(SolariumPalette palette) async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: palette.menuSurface,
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
              leading: const Icon(Icons.subtitles_rounded),
              title: const Text('Subtitles'),
              onTap: () async {
                _haptic();
                await showSubtitleSheet(
                  context: sheetContext,
                  ctrl: widget.controller,
                  fonts: false,
                  palette: palette,
                  videoPath: () async =>
                      (await _displayItem.assetEntity?.file)?.path,
                  currentPath: _subtitlePath,
                  onSelect: _applySubtitle,
                );
              },
            ),
            ListTile(
              leading: const Icon(Icons.font_download_rounded),
              title: const Text('Fonts'),
              onTap: () async {
                _haptic();
                await showSubtitleSheet(
                  context: sheetContext,
                  ctrl: widget.controller,
                  fonts: true,
                  palette: palette,
                  videoPath: () async =>
                      (await _displayItem.assetEntity?.file)?.path,
                  currentPath: _subtitlePath,
                  onSelect: _applySubtitle,
                );
              },
            ),
            ListTile(
              leading: const Icon(Icons.share_rounded),
              title: const Text('Share'),
              onTap: () {
                _haptic();
                Navigator.pop(sheetContext);
                _share();
              },
            ),
            ListTile(
              leading: const Icon(Icons.info_outline_rounded),
              title: const Text('Details'),
              onTap: () {
                _haptic();
                Navigator.pop(sheetContext);
                _showDetails(palette);
              },
            ),
            ListTile(
              leading: const Icon(Icons.edit_rounded),
              title: const Text('Rename'),
              onTap: () {
                _haptic();
                Navigator.pop(sheetContext);
                _showRename(palette);
              },
            ),
            ListTile(
              leading: const Icon(Icons.delete_outline_rounded),
              title: const Text('Delete'),
              onTap: () async {
                _haptic();
                Navigator.pop(sheetContext);
                if (!mounted) return;
                final ctrl = widget.controller;
                final inTrash =
                    widget.albumTitle == 'Trash' ||
                    ctrl.trashItems.any((m) => m.id == _displayItem.id);
                if (!ctrl.settings.deleteInstantly) {
                  final confirmed = await showSolariumDeleteConfirmation(
                    context: context,
                    palette: palette,
                    title: inTrash
                        ? 'Delete "${_displayItem.title}" permanently?'
                        : 'Delete "${_displayItem.title}"?',
                    message: inTrash
                        ? 'This item will be permanently deleted and cannot be recovered.'
                        : 'This item will be moved to Trash.',
                    confirmLabel: inTrash ? 'Delete permanently' : 'Delete',
                  );
                  if (!confirmed || !mounted) return;
                }
                final ok = inTrash
                    ? await ctrl.permanentlyDeleteTrashItems({_displayItem.id})
                    : await ctrl.moveItemsToTrash(
                        _displayItem.sourceAlbumId ?? '',
                        {_displayItem.id},
                      );
                if (!mounted) return;
                if (!ok) {
                  showSolariumToast(
                    context,
                    'Could not delete ${_displayItem.title}',
                    bottom: 110,
                  );
                  return;
                }
                _isDismissingRoute = true;
                showSolariumToast(
                  context,
                  inTrash
                      ? 'Deleted ${_displayItem.title} permanently'
                      : 'Moved ${_displayItem.title} to Trash',
                  bottom: 110,
                );
                Navigator.pop(context);
              },
              onLongPress:
                  !(widget.albumTitle == 'Trash' ||
                      widget.controller.trashItems.any(
                        (m) => m.id == _displayItem.id,
                      ))
                  ? null
                  : () {
                      HapticFeedback.lightImpact();
                      Navigator.pop(sheetContext);
                      showSolariumTrashActionsSheet(
                        context: context,
                        palette: palette,
                        onRestore: () async {
                          await widget.controller.restoreTrashItems({
                            _displayItem.id,
                          });
                          if (!mounted) return;
                          showSolariumToast(
                            context,
                            'Restored ${_displayItem.title}',
                            bottom: 110,
                          );
                          Navigator.pop(context);
                        },
                        onDeletePermanently: () async {
                          final albumId = _displayItem.sourceAlbumId ?? '';
                          final ok = await widget.controller
                              .permanentlyDeleteMediaItem(
                                albumId,
                                _displayItem,
                              );
                          if (!mounted) return;
                          if (!ok) {
                            showSolariumToast(
                              context,
                              'Could not delete ${_displayItem.title}',
                              bottom: 110,
                            );
                            return;
                          }
                          _isDismissingRoute = true;
                          showSolariumToast(
                            context,
                            'Deleted ${_displayItem.title} permanently',
                            bottom: 110,
                          );
                          Navigator.pop(context);
                        },
                      );
                    },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showDetails(SolariumPalette palette) async {
    await showSolariumInfoDialog(
      context: context,
      palette: palette,
      title: _displayItem.title,
      message:
          '${_displayItem.dateLabel}\n${_displayItem.sizeLabel}\n\n'
          '${_displayItem.assetEntity?.mimeType ?? 'video/*'}',
    );
  }

  Future<void> _showRename(SolariumPalette palette) async {
    final value = await showSolariumRenameDialog(
      context: context,
      palette: palette,
      title: 'Rename video',
      initialValue: GalleryController.extractMediaBaseTitle(_displayItem),
    );
    if (value == null || value.trim().isEmpty) return;
    widget.controller.renameMediaItem(
      _displayItem.sourceAlbumId ?? '',
      _displayItem.id,
      value,
    );
    if (mounted) {
      setState(() => _displayItem = _resolveLiveDisplayItem(_displayItem));
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = SolariumPalette.fromSettings(
      widget.controller.settings,
      MediaQuery.platformBrightnessOf(context),
    );
    final videoContent = Center(
      child: _initializing
          ? const SolariumExpressiveLoader(color: Colors.white, size: 48)
          : _error != null
          ? Text(_error!, style: const TextStyle(color: Colors.white))
          : _player == null
          ? const SizedBox.shrink()
          : ValueListenableBuilder<VideoPlayerValue>(
              valueListenable: _player!,
              builder: (context, value, _) => AspectRatio(
                aspectRatio: value.aspectRatio == 0
                    ? 16 / 9
                    : value.aspectRatio,
                child: VideoPlayer(_player!),
              ),
            ),
    );
    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) {
          if (!_isDismissingRoute && mounted) {
            setState(() => _isDismissingRoute = true);
          } else {
            _isDismissingRoute = true;
          }
          unawaited(_restoreAppOrientation());
        }
      },
      child: ValueListenableBuilder<Offset>(
        valueListenable: _dismissDragOffsetNotifier,
        child: videoContent,
        builder: (context, dragOffset, child) {
          final dy = dragOffset.dy.clamp(0.0, 900.0);
          final bgAlpha = _isDismissingRoute
              ? 0.0
              : (1.0 - (dy / 420.0)).clamp(0.0, 1.0);
          final scale = (1.0 - (dy / 900.0) * 0.32).clamp(0.68, 1.0);
          return Scaffold(
            backgroundColor: Colors.black.withValues(alpha: bgAlpha),
            body: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _toggleControls,
              onDoubleTap: () {
                if (!_locked) {
                  final p = _player;
                  final willPlay =
                      !((_optimisticPlaying ?? (p?.value.isPlaying ?? false)) &&
                          !_ended);
                  _hudIcon.value = willPlay
                      ? Icons.play_arrow_rounded
                      : Icons.pause_rounded;
                  _hudLabel.value = willPlay ? 'Play' : 'Pause';
                  _showHud.value = true;
                  _scheduleHudDismiss();
                  unawaited(_togglePlay());
                }
              },
              onVerticalDragStart: _startLevelGesture,
              onVerticalDragUpdate: _updateLevelGesture,
              onVerticalDragEnd: _endLevelGesture,
              onVerticalDragCancel: _cancelVerticalDragGesture,
              onHorizontalDragStart: _startSeekGesture,
              onHorizontalDragUpdate: _updateSeekGesture,
              onHorizontalDragEnd: _endSeekGesture,
              child: Stack(
                children: [
                  Transform.translate(
                    offset: dragOffset,
                    child: Transform.scale(scale: scale, child: child),
                  ),
                  if (_player != null)
                    ValueListenableBuilder<bool>(
                      valueListenable: _showControls,
                      builder: (context, visible, _) => Positioned(
                        left: 24,
                        right: 24,
                        bottom: visible && !_locked ? 280 : 80,
                        child: IgnorePointer(
                          child: ListenableBuilder(
                            listenable: Listenable.merge([
                              _player!,
                              SubtitleSettings.instance,
                            ]),
                            builder: (context, _) {
                              final text = _player!.value.caption.text;
                              if (text.isEmpty) return const SizedBox.shrink();
                              return Text(
                                text,
                                textAlign: TextAlign.center,
                                style: SubtitleSettings.instance.captionStyle(),
                              );
                            },
                          ),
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
                                bottom:
                                    MediaQuery.orientationOf(context) ==
                                        Orientation.landscape
                                    ? 8
                                    : 16,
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
                                          MediaQuery.paddingOf(context).bottom +
                                          (MediaQuery.orientationOf(context) ==
                                                  Orientation.landscape
                                              ? 148
                                              : 156),
                                    ),
                                    child: Container(
                                      width: 160,
                                      height: 108,
                                      clipBehavior: Clip.antiAlias,
                                      decoration: BoxDecoration(
                                        color: const Color(0xFF111114),
                                        borderRadius: BorderRadius.circular(14),
                                        border: Border.all(
                                          color: Colors.white24,
                                        ),
                                      ),
                                      child: Stack(
                                        fit: StackFit.expand,
                                        children: [
                                          if (bytes != null)
                                            Image.memory(
                                              bytes,
                                              fit: BoxFit.cover,
                                              gaplessPlayback: true,
                                              filterQuality: FilterQuality.low,
                                            )
                                          else
                                            const Center(
                                              child: Icon(
                                                Icons.movie_outlined,
                                                color: Colors.white38,
                                                size: 28,
                                              ),
                                            ),
                                          Align(
                                            alignment: Alignment.bottomCenter,
                                            child: ValueListenableBuilder<Duration>(
                                              valueListenable:
                                                  _seekPreviewNotifier,
                                              builder: (context, position, _) =>
                                                  Container(
                                                    margin:
                                                        const EdgeInsets.only(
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
                                                          BorderRadius.circular(
                                                            12,
                                                          ),
                                                    ),
                                                    child: Text(
                                                      _format(position),
                                                      style: const TextStyle(
                                                        color: Colors.white,
                                                        fontSize: 11,
                                                        fontWeight:
                                                            FontWeight.w800,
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
                    Positioned(
                      right: MediaQuery.paddingOf(context).right + 12,
                      bottom:
                          MediaQuery.paddingOf(context).bottom +
                          (MediaQuery.orientationOf(context) ==
                                  Orientation.landscape
                              ? 8
                              : 16),
                      child: _VideoCircleButton(
                        icon: Icons.lock_open_rounded,
                        onTap: () {
                          setState(() {
                            _locked = false;
                            _showControls.value = true;
                          });
                        },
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
                                    ValueListenableBuilder<IconData?>(
                                      valueListenable: _hudIcon,
                                      builder: (context, override, _) => Icon(
                                        override ??
                                            (_seekGestureActive
                                                ? Icons.swap_horiz_rounded
                                                : _brightnessGesture
                                                ? Icons.brightness_6_rounded
                                                : Icons.volume_up_rounded),
                                        color: Colors.white,
                                      ),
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
        },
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
                  child: Listener(
                    behavior: HitTestBehavior.opaque,
                    onPointerDown: (_) => HapticFeedback.selectionClick(),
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
                          onChangeStart: (startValue) {
                            _seekGestureActive = true;
                            _wasPlayingBeforeSeek = value.isPlaying;
                            final target = Duration(
                              milliseconds: startValue.round(),
                            );
                            _lastScrubHapticSecond = target.inSeconds;
                            _seekPreviewNotifier.value = target;
                            _seekPreviewPosition = target;
                            final trackWidth =
                                MediaQuery.sizeOf(context).width - 96;
                            _showPreviewAt(
                              target,
                              48 +
                                  (startValue / max).clamp(0.0, 1.0) *
                                      trackWidth,
                            );
                          },
                          onChanged: (next) {
                            final target = Duration(milliseconds: next.round());
                            _scrubHapticFor(target);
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
                            _lastScrubHapticSecond = -1;
                            _commitSeek(target);
                            _previewVisibleNotifier.value = false;
                            _scheduleHudDismiss();
                          },
                        ),
                      ),
                    ),
                  ),
                ),
                Text(_format(duration), style: _videoTextStyle),
              ],
            ),
            if (_editingButtons) _buildEditBanner(),
            const SizedBox(height: 14),
            _buildSegmentedRow(palette),
            const SizedBox(height: 6),
            _buildUtilityRow(palette),
          ],
        );
      },
    );
  }

  void _setEditingButtons(bool value) {
    setState(() {
      _editingButtons = value;
      _swapRow = null;
      _swapId = null;
    });
    HapticFeedback.mediumImpact();
    if (value) {
      _controlHideTimer?.cancel();
    } else {
      _scheduleControlHide();
    }
  }

  Widget _editableRow(
    String rowKey,
    List<String> order,
    List<Widget> actions,
    void Function(List<String>) save,
  ) {
    final row = Row(
      children: [
        for (var index = 0; index < actions.length; index++) ...[
          if (index > 0) const SizedBox(width: 3),
          Expanded(
            child: _editingButtons
                ? _editableCell(rowKey, order, index, actions[index], save)
                : actions[index],
          ),
        ],
      ],
    );
    if (_editingButtons) return row;
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onLongPress: () => _setEditingButtons(true),
      child: row,
    );
  }

  Widget _editableCell(
    String rowKey,
    List<String> order,
    int index,
    Widget child,
    void Function(List<String>) save,
  ) {
    final id = order[index];
    final selected = _swapRow == rowKey && _swapId == id;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        HapticFeedback.selectionClick();
        if (_swapRow == rowKey && _swapId != null && _swapId != id) {
          final next = [...order];
          final from = next.indexOf(_swapId!);
          final tmp = next[from];
          next[from] = next[index];
          next[index] = tmp;
          save(next);
          setState(() {
            _swapRow = null;
            _swapId = null;
          });
        } else {
          setState(() {
            _swapRow = selected ? null : rowKey;
            _swapId = selected ? null : id;
          });
        }
      },
      child: Wiggle(
        seed: index,
        child: AnimatedScale(
          scale: selected ? 1.12 : 1,
          duration: const Duration(milliseconds: 120),
          child: DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              border: selected
                  ? Border.all(color: Colors.white, width: 2)
                  : null,
            ),
            child: AbsorbPointer(child: child),
          ),
        ),
      ),
    );
  }

  Widget _buildEditBanner() {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              _swapId == null
                  ? 'Tap a button, then tap another to swap'
                  : 'Now tap the button to swap with',
              style: const TextStyle(
                color: Colors.white70,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          TextButton(
            onPressed: widget.controller.resetVideoButtonLayout,
            child: const Text('Reset'),
          ),
          FilledButton(
            onPressed: () => _setEditingButtons(false),
            child: const Text('Done'),
          ),
        ],
      ),
    );
  }

  Widget _buildUtilityRow(SolariumPalette palette) {
    final builders = <String, Widget Function(int, int)>{
      'speed': (i, n) => _VideoPill(
        label: '${_speed}x',
        icon: Icons.speed_rounded,
        onTap: () {
          setState(() => _showSpeedTray = !_showSpeedTray);
        },
        segmentIndex: i,
        segmentCount: n,
      ),
      'loop': (i, n) => _VideoPill(
        label: 'Loop',
        icon: Icons.repeat_rounded,
        active: _loop,
        onTap: _toggleLoop,
        segmentIndex: i,
        segmentCount: n,
      ),
      'bgplay': (i, n) => _VideoPill(
        label: 'Bg Play',
        icon: Icons.headphones_rounded,
        active: _backgroundPlay,
        onTap: _toggleBackgroundPlayback,
        segmentIndex: i,
        segmentCount: n,
      ),
      'pip': (i, n) => _VideoPill(
        label: 'PiP',
        icon: Icons.picture_in_picture_alt_rounded,
        onTap: _enterPictureInPicture,
        segmentIndex: i,
        segmentCount: n,
      ),
      'rotate': (i, n) => _VideoPill(
        label: 'Rotate',
        icon: _rotationLocked
            ? Icons.screen_lock_rotation_rounded
            : Icons.screen_rotation_rounded,
        active: !_rotationLocked,
        onTap: _toggleOrientation,
        segmentIndex: i,
        segmentCount: n,
      ),
      'lock': (i, n) => _VideoPill(
        label: 'Lock',
        icon: Icons.lock_rounded,
        onTap: () {
          setState(() {
            _locked = true;
            _showControls.value = false;
          });
        },
        segmentIndex: i,
        segmentCount: n,
      ),
    };
    final order = widget.controller.videoUtilityOrder;
    final actions = <Widget>[
      for (var i = 0; i < order.length; i++)
        builders[order[i]]!(i, order.length),
    ];
    return _editableRow(
      'util',
      order,
      actions,
      widget.controller.setVideoUtilityOrder,
    );
  }

  IconData _rewindIconFor(int seconds) => switch (seconds) {
    5 => Icons.replay_5_rounded,
    10 => Icons.replay_10_rounded,
    _ => Icons.replay_rounded,
  };

  IconData _forwardIconFor(int seconds) => switch (seconds) {
    5 => Icons.forward_5_rounded,
    10 => Icons.forward_10_rounded,
    _ => Icons.forward_rounded,
  };

  Widget _buildSegmentedRow(SolariumPalette palette) {
    final skipSecs = widget.controller.settings.videoSkipSeconds.clamp(1, 10);
    final items = widget.playlist ?? widget.controller.activeVideoItems;
    final currentIdx = items.indexWhere((m) => m.id == _displayItem.id);
    final resolvedIdx = currentIdx >= 0 ? currentIdx : widget.initialIndex;
    final hasPrev = items.length > 1 && resolvedIdx > 0;
    final hasNext = items.length > 1 && resolvedIdx < items.length - 1;

    final builders = <String, Widget Function(int, int)>{
      'back': (i, n) => _VideoPill(
        label: 'Back',
        icon: Icons.arrow_back_rounded,
        onTap: () {
          final stopOnDismiss =
              !_backgroundPlay && !widget.controller.isBackgroundPlayEnabled;
          if (stopOnDismiss) {
            _listenedPlayer?.removeListener(_onPlayerValueChanged);
            _listenedPlayer = null;
            unawaited(_player?.pause());
          }
          setState(() {
            _isDismissingRoute = true;
            if (stopOnDismiss) _player = null;
          });
          unawaited(_restoreAppOrientation());
          Navigator.of(context).pop();
        },
        segmentIndex: i,
        segmentCount: n,
      ),
      'prev': (i, n) => Opacity(
        opacity: hasPrev ? 1.0 : 0.4,
        child: _VideoPill(
          label: 'Prev',
          icon: Icons.skip_previous_rounded,
          onTap: hasPrev ? () => _switchRelativeVideo(-1) : null,
          segmentIndex: i,
          segmentCount: n,
        ),
      ),
      'rewind': (i, n) => _VideoPill(
        label: '−$skipSecs',
        icon: (skipSecs == 5 || skipSecs == 10)
            ? _rewindIconFor(skipSecs)
            : Icons.forward_rounded,
        flipIconHorizontally: skipSecs != 5 && skipSecs != 10,
        onTap: () => _seekRelative(Duration(seconds: -skipSecs)),
        segmentIndex: i,
        segmentCount: n,
      ),
      'play': (i, n) => _VideoPill(
        label: '',
        icon: (_optimisticPlaying ?? (_player?.value.isPlaying ?? false))
            ? Icons.pause_rounded
            : Icons.play_arrow_rounded,
        active: true,
        onTap: () => _togglePlay(emitHaptic: false),
        segmentIndex: i,
        segmentCount: n,
      ),
      'forward': (i, n) => _VideoPill(
        label: '+$skipSecs',
        icon: _forwardIconFor(skipSecs),
        onTap: () => _seekRelative(Duration(seconds: skipSecs)),
        segmentIndex: i,
        segmentCount: n,
      ),
      'next': (i, n) => Opacity(
        opacity: hasNext ? 1.0 : 0.4,
        child: _VideoPill(
          label: 'Next',
          icon: Icons.skip_next_rounded,
          onTap: hasNext ? () => _switchRelativeVideo(1) : null,
          segmentIndex: i,
          segmentCount: n,
        ),
      ),
      'more': (i, n) => _VideoPill(
        label: 'More',
        icon: Icons.more_vert_rounded,
        onTap: () => _showOverflow(palette),
        segmentIndex: i,
        segmentCount: n,
      ),
    };
    final order = widget.controller.videoButtonOrder;
    final actions = <Widget>[
      for (var i = 0; i < order.length; i++)
        builders[order[i]]!(i, order.length),
    ];
    return _editableRow(
      'main',
      order,
      actions,
      widget.controller.setVideoButtonOrder,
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
    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: (_) => HapticFeedback.selectionClick(),
      child: Material(
        color: Colors.white.withValues(alpha: 0.14),
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(
            width: 44,
            height: 44,
            child: Icon(icon, color: Colors.white, size: 21),
          ),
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
    this.flipIconHorizontally = false,
    this.segmentIndex,
    this.segmentCount,
  });

  final String label;
  final IconData icon;
  final VoidCallback? onTap;
  final bool active;
  final bool flipIconHorizontally;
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
    final scheme = Theme.of(context).colorScheme;
    final foreground = active
        ? (scheme.primary.computeLuminance() > 0.55
              ? const Color(0xFF111114)
              : scheme.onPrimary)
        : Colors.white;
    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: onTap == null
          ? null
          : (_) => HapticFeedback.selectionClick(),
      child: Material(
        color: active ? scheme.primary : const Color(0xFF1E1E24),
        borderRadius: _radius,
        child: InkWell(
          borderRadius: _radius,
          onTap: onTap,
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: label.isEmpty ? 10 : 6,
              vertical: 9,
            ),
            child: Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    flipIconHorizontally
                        ? Transform.flip(
                            flipX: true,
                            child: Icon(icon, color: foreground, size: 18),
                          )
                        : Icon(icon, color: foreground, size: 18),
                    if (label.isNotEmpty) ...[
                      const SizedBox(width: 3),
                      Text(
                        label,
                        style: TextStyle(
                          color: foreground,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
