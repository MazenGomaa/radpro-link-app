import 'package:flutter_foreground_task/flutter_foreground_task.dart';

import '../debug/debug_log.dart';
import 'background_service.dart';

/// Android foreground service (type connectedDevice) with a persistent
/// notification. It only keeps the process alive: serial and database stay in
/// the main isolate.
class AndroidBackgroundService implements BackgroundService {
  static void init() {
    FlutterForegroundTask.init(
      androidNotificationOptions: AndroidNotificationOptions(
        channelId: 'radprolink_logging',
        channelName: 'Rad Pro Link logging',
        channelDescription: 'Shown while Rad Pro Link records readings.',
      ),
      iosNotificationOptions: const IOSNotificationOptions(),
      foregroundTaskOptions: ForegroundTaskOptions(
        eventAction: ForegroundTaskEventAction.nothing(),
        allowWakeLock: true,
      ),
    );
  }

  @override
  Future<void> start(String text) async {
    try {
      var perm = await FlutterForegroundTask.checkNotificationPermission();
      if (perm != NotificationPermission.granted) {
        perm = await FlutterForegroundTask.requestNotificationPermission();
      }
      debugLog.add('FGS', 'notification permission: ${perm.name}');
      final r = await FlutterForegroundTask.startService(
        serviceTypes: [ForegroundServiceTypes.connectedDevice],
        notificationTitle: 'Rad Pro Link',
        notificationText: text,
      );
      debugLog.add('FGS', r is ServiceRequestSuccess ? 'service started' : 'start failed: $r');
    } catch (e) {
      debugLog.add('ERR', 'foreground service start failed: $e');
    }
  }

  @override
  Future<void> update(String text) async {
    try {
      await FlutterForegroundTask.updateService(
          notificationTitle: 'Rad Pro Link', notificationText: text);
    } catch (e) {
      debugLog.add('ERR', 'foreground service update failed: $e');
    }
  }

  @override
  Future<void> stop() async {
    try {
      final r = await FlutterForegroundTask.stopService();
      debugLog.add('FGS', r is ServiceRequestSuccess ? 'service stopped' : 'stop: $r');
    } catch (e) {
      debugLog.add('ERR', 'foreground service stop failed: $e');
    }
  }
}
