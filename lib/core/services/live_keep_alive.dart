import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';

/// Keeps the app running while the user is live, so a phone call or switching apps
/// doesn't freeze it.
///
/// Android freezes or closes apps in the background. A frozen host stops sending the
/// "still live" heartbeat, and the server then ends the live. A foreground service
/// (the "You're live" notification) tells Android to keep the app, its camera and its
/// microphone running.
class LiveKeepAlive {
  LiveKeepAlive._();

  static bool _initialized = false;
  static bool _running = false;

  /// Call when the live starts (while the app is on screen: Android only allows a
  /// camera service to start from the foreground).
  static Future<void> start({String title = "You're live on TiVOO", String text = 'Tap to return to your live'}) async {
    if (kIsWeb || !Platform.isAndroid || _running) return;
    try {
      if (!_initialized) {
        FlutterForegroundTask.init(
          androidNotificationOptions: AndroidNotificationOptions(
            channelId: 'tivoo_live',
            channelName: 'Live',
            channelDescription: 'Shown while you are live so the live keeps running.',
            onlyAlertOnce: true,
          ),
          iosNotificationOptions: const IOSNotificationOptions(showNotification: false, playSound: false),
          foregroundTaskOptions: ForegroundTaskOptions(
            eventAction: ForegroundTaskEventAction.nothing(),
            allowWakeLock: true,
            allowWifiLock: true,
          ),
        );
        _initialized = true;
      }
      // Without this permission the service still runs; Android only hides the notification.
      if (await FlutterForegroundTask.checkNotificationPermission() != NotificationPermission.granted) {
        await FlutterForegroundTask.requestNotificationPermission();
      }
      final result = await FlutterForegroundTask.startService(
        serviceId: 4242,
        serviceTypes: const [ForegroundServiceTypes.camera, ForegroundServiceTypes.microphone],
        notificationTitle: title,
        notificationText: text,
        callback: _startCallback,
      );
      _running = result is ServiceRequestSuccess;
    } catch (e) {
      // The live still works on screen; it just isn't protected in the background.
      debugPrint('LiveKeepAlive: could not start: $e');
    }
  }

  /// Call when the live ends or the live screen closes.
  static Future<void> stop() async {
    if (!_running) return;
    _running = false;
    try {
      await FlutterForegroundTask.stopService();
    } catch (_) {}
  }
}

@pragma('vm:entry-point')
void _startCallback() {
  FlutterForegroundTask.setTaskHandler(_IdleTaskHandler());
}

/// The service only keeps the app alive; the live itself runs in the app as usual.
class _IdleTaskHandler extends TaskHandler {
  @override
  Future<void> onStart(DateTime timestamp, TaskStarter starter) async {}

  @override
  void onRepeatEvent(DateTime timestamp) {}

  @override
  Future<void> onDestroy(DateTime timestamp, bool isTimeout) async {}
}
