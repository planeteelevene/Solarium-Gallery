import 'package:flutter_local_notifications/flutter_local_notifications.dart';

class FileActivityNotifications {
  FileActivityNotifications._();

  static final FileActivityNotifications instance =
      FileActivityNotifications._();

  static const int _transferNotificationId = 71204;
  static const String _channelId = 'gallery_file_activity_v2';
  static const String defaultIcon = 'ic_stat_solarium';
  static const String copyIcon = 'ic_stat_solarium_copy';

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  bool _initialized = false;
  int _transferToken = 0;
  bool _transferActive = false;
  void Function(String actionId)? playbackAction;

  static const AndroidNotificationChannel channel = AndroidNotificationChannel(
    _channelId,
    'Gallery File Activity',
    description: 'Updates about gallery file operations.',
    importance: Importance.high,
    playSound: false,
    enableVibration: false,
  );

  Future<void> initialize() async {
    if (_initialized) return;
    const settings = InitializationSettings(
      android: AndroidInitializationSettings('ic_stat_solarium'),
      iOS: DarwinInitializationSettings(),
    );
    await _plugin.initialize(
      settings,
      onDidReceiveNotificationResponse: (response) {
        final actionId = response.actionId;
        if (actionId != null) playbackAction?.call(actionId);
      },
    );
    final android = _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    await android?.createNotificationChannel(channel);
    await android?.requestNotificationsPermission();
    _initialized = true;
  }

  Future<void> _showWithIconFallback({
    required int id,
    required String title,
    required String body,
    required String icon,
    bool ongoing = false,
    bool autoCancel = true,
    bool onlyAlertOnce = false,
    bool showProgress = false,
    int maxProgress = 0,
    int progress = 0,
    AndroidNotificationCategory? category,
    List<AndroidNotificationAction>? actions,
  }) async {
    Future<void> showUsing(String iconName) {
      return _plugin.show(
        id,
        title,
        body,
        NotificationDetails(
          android: AndroidNotificationDetails(
            _channelId,
            'Gallery File Activity',
            channelDescription: 'Updates about gallery file operations.',
            icon: iconName,
            importance: Importance.high,
            priority: Priority.high,
            playSound: false,
            enableVibration: false,
            onlyAlertOnce: onlyAlertOnce,
            ongoing: ongoing,
            autoCancel: autoCancel,
            showProgress: showProgress,
            maxProgress: maxProgress,
            progress: progress,
            category: category,
            actions: actions,
          ),
        ),
      );
    }

    try {
      await showUsing(icon);
    } catch (_) {
      if (icon != defaultIcon) {
        try {
          await showUsing(defaultIcon);
          return;
        } catch (_) {}
      }
      await showUsing('@mipmap/ic_launcher');
    }
  }

  Future<void> notify(
    String title,
    String message, {
    int? id,
    String icon = defaultIcon,
  }) async {
    await initialize();
    final now = DateTime.now();
    final hour12 = now.hour % 12 == 0 ? 12 : now.hour % 12;
    final period = now.hour < 12 ? 'AM' : 'PM';
    final timestamp =
        '$hour12:${now.minute.toString().padLeft(2, '0')} $period';
    await _showWithIconFallback(
      id: id ?? now.millisecondsSinceEpoch.remainder(100000),
      title: title,
      body: '$message · $timestamp',
      icon: icon,
    );
  }

  Future<void> showProgress({
    required int progress,
    required int total,
    String icon = defaultIcon,
  }) async {
    if (progress <= 0) {
      _transferToken++;
      _transferActive = true;
    } else if (!_transferActive) {
      return;
    }
    final token = _transferToken;
    await initialize();
    if (!_transferActive || token != _transferToken) return;
    await _showWithIconFallback(
      id: _transferNotificationId,
      title: 'Gallery transfer',
      body: 'Transferring $progress of $total files',
      icon: icon,
      onlyAlertOnce: true,
      ongoing: true,
      autoCancel: false,
      showProgress: true,
      maxProgress: total,
      progress: progress,
    );
  }

  Future<void> cancelProgress({
    String? failureMessage,
    String icon = defaultIcon,
  }) async {
    _transferToken++;
    _transferActive = false;
    await initialize();
    await _plugin.cancel(_transferNotificationId);
    if (failureMessage != null && failureMessage.isNotEmpty) {
      await notify('Transfer stopped', failureMessage, icon: icon);
    }
  }

  Future<void> finishProgress(
    String message, {
    String icon = defaultIcon,
  }) async {
    _transferToken++;
    _transferActive = false;
    await initialize();
    await _plugin.cancel(_transferNotificationId);
    await notify('Transfer complete', message, icon: icon);
  }

  Future<void> showBackgroundPlayback(String title) async {
    await initialize();
    await _showWithIconFallback(
      id: 71205,
      title: 'Playing in background',
      body: title,
      icon: defaultIcon,
      ongoing: true,
      autoCancel: false,
      category: AndroidNotificationCategory.transport,
      actions: const <AndroidNotificationAction>[
        AndroidNotificationAction(
          'play_pause',
          'Play / Pause',
          showsUserInterface: false,
        ),
        AndroidNotificationAction(
          'stop',
          'Stop',
          cancelNotification: true,
          showsUserInterface: false,
        ),
      ],
    );
  }

  Future<void> stopBackgroundPlayback() => _plugin.cancel(71205);
}
