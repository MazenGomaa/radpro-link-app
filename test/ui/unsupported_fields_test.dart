import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:radprolink/data/app_database.dart';
import 'package:radprolink/datalog/datalog_importer.dart';
import 'package:radprolink/device/device_service.dart';
import 'package:radprolink/ui/controls_screen.dart';
import 'package:radprolink/ui/live_screen.dart';
import 'package:radprolink/ui/theme.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../fakes/fake_transport.dart';

/// Connects a service whose unit answers ERROR to [refused], shows the
/// Controls screen.
Future<DeviceService> pumpControls(
  WidgetTester tester,
  Set<String> refused,
) async {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  final db = (await tester.runAsync(
    () => AppDatabase.open(path: inMemoryDatabasePath),
  ))!;
  final t = FakeTransport(
    handler: (r) =>
        refused.contains(r.replaceFirst('GET ', '')) ? 'ERROR' : healthyUnit(r),
  );
  final device = DeviceService(opener: (_) async => t);
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.5;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: buildTheme(Brightness.light),
      home: Scaffold(
        body: ControlsScreen(
          device: device,
          importer: DatalogImporter(device, db),
        ),
      ),
    ),
  );
  device.connect();
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 10));
  }
  expect(device.state, ConnState.connected);
  addTearDown(() => tester.runAsync(db.close));
  return device;
}

void main() {
  testWidgets('tube row hidden when tubeType unsupported', (tester) async {
    final device = await pumpControls(tester, {'tubeType'});
    expect(find.text('Tube'), findsNothing);
    expect(find.text('Sensitivity'), findsOneWidget);
    await device.disconnect();
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('sensitivity and time zone rows hidden when unsupported', (
    tester,
  ) async {
    final device = await pumpControls(tester, {
      'tubeSensitivity',
      'deviceTimeZone',
    });
    expect(find.text('Sensitivity'), findsNothing);
    expect(find.text('Unit time zone'), findsNothing);
    expect(find.text('Tube'), findsOneWidget);
    await device.disconnect();
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });

  test('live tube line leaves out what the unit does not have', () {
    expect(tubeLine('J306', 153.8, const {}), 'Tube J306, 153.8 cpm per µSv/h');
    expect(
      tubeLine(null, 153.8, const {'tubeType'}),
      'Sensitivity 153.8 cpm per µSv/h',
    );
    expect(tubeLine('J306', null, const {'tubeSensitivity'}), 'Tube J306');
    expect(tubeLine(null, null, const {'tubeType', 'tubeSensitivity'}), isNull);
    expect(tubeLine(null, null, const {}), 'Tube --');
    expect(tubeLine('J306', null, const {}), 'Tube J306, sensitivity --');
  });
}
