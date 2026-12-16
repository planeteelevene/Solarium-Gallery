import 'package:flutter_local_notifications/flutter_local_notifications.dart';

class FileActivityNotifications {
  FileActivityNotifications._();

  static final FileActivityNotifications instance =
      FileActivityNotifications._();

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  bool _initialized = false;
  void Function(String actionId)? playbackAction;

  static const AndroidNotificationChannel channel = AndroidNotificationChannel(
    'gallery_file_activity',
    'Gallery File Activity',
    description: 'Quiet updates about gallery file operations.',
    importance: Importance.defaultImportance,
    playSound: false,
    enableVibration: false,
  );

  Future<void> initialize() async {
    if (_initialized) return;
    const settings = InitializationSettings(
      android: AndroidInitializationSettings('@mipmap/ic_launcher'),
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
    _initialized = true;
  }

  Future<void> notify(String title, String message, {int? id}) async {
    await initialize();
    final now = DateTime.now();
    final timestamp =
        '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
    await _plugin.show(
      id ?? now.millisecondsSinceEpoch.remainder(100000),
      title,
      '$message · $timestamp',
      const NotificationDetails(
        android: AndroidNotificationDetails(
          'gallery_file_activity',
          'Gallery File Activity',
          channelDescription: 'Quiet updates about gallery file operations.',
          importance: Importance.defaultImportance,
          priority: Priority.defaultPriority,
          playSound: false,
          enableVibration: false,
        ),
      ),
    );
  }

  Future<void> showProgress({required int progress, required int total}) async {
    await initialize();
    await _plugin.show(
      71204,
      'Gallery transfer',
      'Transferring $progress of $total files',
      NotificationDetails(
        android: AndroidNotificationDetails(
          'gallery_file_activity',
          'Gallery File Activity',
          channelDescription: 'Quiet updates about gallery file operations.',
          importance: Importance.defaultImportance,
          priority: Priority.defaultPriority,
          playSound: false,
          enableVibration: false,
          ongoing: true,
          showProgress: true,
          maxProgress: total,
          progress: progress,
        ),
      ),
    );
  }

  Future<void> finishProgress(String message) async {
    await _plugin.cancel(71204);
    await notify('Transfer complete', message);
  }

  Future<void> showBackgroundPlayback(String title) async {
    await initialize();
    await _plugin.show(
      71205,
      'Playing in background',
      title,
      const NotificationDetails(
        android: AndroidNotificationDetails(
          'gallery_file_activity',
          'Gallery File Activity',
          channelDescription: 'Quiet updates about gallery file operations.',
          importance: Importance.defaultImportance,
          priority: Priority.defaultPriority,
          playSound: false,
          enableVibration: false,
          ongoing: true,
          autoCancel: false,
          category: AndroidNotificationCategory.transport,
          actions: <AndroidNotificationAction>[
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
        ),
      ),
    );
  }

  Future<void> stopBackgroundPlayback() => _plugin.cancel(71205);
}
