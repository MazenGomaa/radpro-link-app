import 'package:flutter/material.dart';
import 'package:usb_serial/usb_serial.dart';

import 'app_version.dart';
import 'data/app_database.dart';
import 'debug/debug_log.dart';
import 'device/attach_policy.dart';
import 'device/device_registry.dart';
import 'device/device_service.dart';
import 'device/serial_transport.dart';
import 'logging/foreground_service.dart';
import 'logging/log_recorder.dart';
import 'settings/settings_scope.dart';
import 'settings/settings_store.dart';
import 'ui/home_shell.dart';
import 'ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final settings = await SettingsStore.load();
  final registry = await DeviceRegistry.load();
  debugLog.capacity = settings.value.logLength;
  final device = DeviceService(
    opener: usbOpener(registry: registry),
    settings: () => settings.value,
  );
  debugLog.add('APP', 'started, version $appVersion');

  final db = await AppDatabase.open();
  final closed = await db.closeDanglingSessions();
  debugLog.add('APP', 'database open, closed $closed dangling session(s)');
  AndroidBackgroundService.init();
  final recorder = LogRecorder(device, db, AndroidBackgroundService());

  UsbSerial.usbEventStream?.listen((e) {
    debugLog.add('USB', 'event ${e.event} ${e.device}');
    final d = e.device;
    final action = attachPolicy(
      kind: kindOf(e.event),
      eventDevice: d == null ? null : UsbDeviceRef.of(d),
      remembered: registry.remembered,
      open: device.currentRef,
      autoConnect: settings.value.autoConnectOnAttach,
    );
    debugLog.add('USB', 'event -> ${action.name}');
    switch (action) {
      case AttachAction.connect:
        device.connect();
      case AttachAction.disconnect:
        device.disconnect();
      case AttachAction.ignore:
        break;
    }
  });

  runApp(
    SettingsScope(
      store: settings,
      child: RadProLinkApp(
        device: device,
        recorder: recorder,
        db: db,
        registry: registry,
      ),
    ),
  );
  device.connect(); // device may already be attached at launch
}

class RadProLinkApp extends StatelessWidget {
  const RadProLinkApp({
    super.key,
    required this.device,
    required this.recorder,
    required this.db,
    required this.registry,
  });

  final DeviceService device;
  final LogRecorder recorder;
  final AppDatabase db;
  final DeviceRegistry registry;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Rad Pro Link',
      theme: buildTheme(Brightness.light),
      darkTheme: buildTheme(Brightness.dark),
      home: HomeShell(
        device: device,
        recorder: recorder,
        db: db,
        registry: registry,
      ),
    );
  }
}
