import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:radprolink/device/device_registry.dart';
import 'package:radprolink/device/device_service.dart';
import 'package:radprolink/device/serial_transport.dart';
import 'package:radprolink/settings/app_settings.dart';
import 'package:radprolink/ui/device_picker_sheet.dart';
import 'package:radprolink/ui/home_shell.dart';
import 'package:radprolink/ui/theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

const ch340 = UsbDeviceRef(
  vid: 0x1A86,
  pid: 0x7523,
  name: '/dev/bus/usb/001/002',
  product: 'USB Serial',
  manufacturer: 'wch.cn',
);
const ftdi = UsbDeviceRef(
  vid: 0x0403,
  pid: 0x6001,
  name: '/dev/bus/usb/001/003',
  product: 'FT232R USB UART',
  manufacturer: 'FTDI',
);

class Rig {
  Rig(this.registry, this.device);
  final DeviceRegistry registry;
  final DeviceService device;
  int opens = 0;
}

/// Pumps a page with an "open" button that shows the picker.
Future<Rig> pumpPicker(
  WidgetTester tester, {
  Future<List<UsbDeviceRef>> Function()? lister,
}) async {
  SharedPreferences.setMockInitialValues({});
  final registry = await DeviceRegistry.load();
  late Rig rig;
  final device = DeviceService(
    opener: (_) async {
      rig.opens++;
      return null;
    },
  );
  rig = Rig(registry, device);
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.5;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: buildTheme(Brightness.light),
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showDevicePicker(
              context,
              registry: registry,
              device: device,
              lister: lister ?? () async => [ch340, ftdi],
            ),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  );
  return rig;
}

Future<void> openSheet(WidgetTester tester) async {
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('lists devices from the lister with VID:PID', (tester) async {
    await pumpPicker(tester);
    await openSheet(tester);
    expect(find.text('USB Serial'), findsOneWidget);
    expect(find.textContaining('1A86:7523'), findsOneWidget);
    expect(find.text('FT232R USB UART'), findsOneWidget);
    expect(find.textContaining('0403:6001'), findsOneWidget);
  });

  testWidgets('tap remembers the device and connects', (tester) async {
    final rig = await pumpPicker(tester);
    await openSheet(tester);
    await tester.tap(find.text('FT232R USB UART'));
    await tester.pumpAndSettle();
    expect(rig.registry.remembered!.key, ftdi.key);
    expect(rig.opens, 1);
    expect(find.text('FT232R USB UART'), findsNothing); // sheet closed
  });

  testWidgets('remembered device is marked; Forget clears the mark', (
    tester,
  ) async {
    final rig = await pumpPicker(tester);
    await rig.registry.remember(
      ch340,
      rig.registry.profileFor(ch340, AppSettings.defaults),
    );
    await openSheet(tester);
    expect(find.text('Remembered'), findsOneWidget);
    await tester.tap(find.text('Forget'));
    await tester.pumpAndSettle();
    expect(rig.registry.remembered, isNull);
    expect(find.text('Remembered'), findsNothing);
  });

  testWidgets('remembered device that is not attached is still listed', (
    tester,
  ) async {
    final rig = await pumpPicker(tester, lister: () async => [ftdi]);
    await rig.registry.remember(
      ch340,
      rig.registry.profileFor(ch340, AppSettings.defaults),
    );
    await openSheet(tester);
    expect(find.text('USB Serial'), findsOneWidget);
    expect(find.textContaining('not attached'), findsOneWidget);
  });

  testWidgets('Bluetooth segment shows the coming-soon text', (tester) async {
    final rig = await pumpPicker(tester);
    await openSheet(tester);
    await tester.tap(find.text('Bluetooth'));
    await tester.pumpAndSettle();
    expect(find.text('Bluetooth: coming in the next version'), findsOneWidget);
    expect(rig.registry.type, ConnectionType.bluetooth);
    await tester.tap(find.text('USB'));
    await tester.pumpAndSettle();
    expect(rig.registry.type, ConnectionType.usb);
    expect(find.text('USB Serial'), findsOneWidget);
  });

  testWidgets('empty list message', (tester) async {
    await pumpPicker(tester, lister: () async => []);
    await openSheet(tester);
    expect(
      find.text('No USB serial device found. Plug the unit in.'),
      findsOneWidget,
    );
  });

  testWidgets('lister error is shown, sheet stays open', (tester) async {
    await pumpPicker(
      tester,
      lister: () async => throw StateError('no USB host'),
    );
    await openSheet(tester);
    expect(find.textContaining('no USB host'), findsOneWidget);
    expect(find.text('Device'), findsOneWidget); // sheet title
  });

  testWidgets('refresh lists again', (tester) async {
    var calls = 0;
    await pumpPicker(
      tester,
      lister: () async {
        calls++;
        return calls == 1 ? [] : [ch340];
      },
    );
    await openSheet(tester);
    expect(find.text('USB Serial'), findsNothing);
    await tester.tap(find.byTooltip('Refresh'));
    await tester.pumpAndSettle();
    expect(find.text('USB Serial'), findsOneWidget);
  });

  testWidgets('badge tap opens the sheet', (tester) async {
    final rig = await pumpPicker(tester);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        home: Scaffold(
          appBar: AppBar(
            actions: [
              ConnectionBadge(
                device: rig.device,
                onTap: (context) => showDevicePicker(
                  context,
                  registry: rig.registry,
                  device: rig.device,
                  lister: () async => [ch340],
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.tap(find.text('Not connected'));
    await tester.pumpAndSettle();
    expect(find.text('USB Serial'), findsOneWidget);
  });

  testWidgets('hint says a tap remembers the device', (tester) async {
    await pumpPicker(tester);
    await openSheet(tester);
    expect(
      find.text('Tap a device to remember it and connect.'),
      findsOneWidget,
    );
  });
}
