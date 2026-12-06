import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:radprolink/debug/debug_log.dart';
import 'package:radprolink/device/device_registry.dart';
import 'package:radprolink/device/serial_transport.dart';
import 'package:radprolink/settings/app_settings.dart';
import 'package:radprolink/settings/settings_store.dart';
import 'package:radprolink/ui/settings_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<SettingsStore> pumpScreen(WidgetTester tester) async {
  SharedPreferences.setMockInitialValues({});
  final store = await SettingsStore.load();
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.5;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(home: SettingsScreen(store: store)));
  return store;
}

Future<void> openGroup(WidgetTester tester, SettingsGroup g) async {
  await tester.tap(find.text(g.label));
  await tester.pumpAndSettle();
}

/// Opens the edit dialog of [label] and types [text] into it.
Future<void> editValue(WidgetTester tester, String label, String text) async {
  await tester.tap(find.text(label));
  await tester.pumpAndSettle();
  await tester.enterText(find.byKey(const ValueKey('edit-field')), text);
  await tester.pump();
}

FilledButton saveButton(WidgetTester tester) =>
    tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Save'));

void main() {
  testWidgets('main page lists every group, nothing expands', (tester) async {
    await pumpScreen(tester);
    for (final g in SettingsGroup.values) {
      expect(find.text(g.label), findsOneWidget);
    }
    expect(find.byType(ExpansionTile), findsNothing);
  });

  testWidgets('main page says changes apply on the next connect', (
    tester,
  ) async {
    await pumpScreen(tester);
    expect(find.text('Changes apply on the next connect'), findsOneWidget);
  });

  testWidgets('group row shows a summary of its values', (tester) async {
    await pumpScreen(tester);
    expect(find.text('115200 8N1 · connect on attach'), findsOneWidget);
    expect(find.text('Every 1000 ms'), findsOneWidget);
  });

  testWidgets('99999999 in reply timeout: range message, Save disabled', (
    tester,
  ) async {
    final store = await pumpScreen(tester);
    await openGroup(tester, SettingsGroup.linkTiming);
    await editValue(tester, 'Reply timeout', '99999999');
    expect(find.text('Enter a value from 500 to 30000 ms'), findsOneWidget);
    expect(saveButton(tester).onPressed, isNull);
    expect(store.value.replyTimeout, AppSettings.defaults.replyTimeout);
  });

  testWidgets('kick command "SET x" shows error and cannot be saved', (
    tester,
  ) async {
    final store = await pumpScreen(tester);
    await openGroup(tester, SettingsGroup.linkTiming);
    await editValue(tester, 'Kick command', 'SET x');
    expect(find.text('Must start with "GET "'), findsOneWidget);
    expect(saveButton(tester).onPressed, isNull);
    expect(store.value.kickCommand, 'GET devicePower');
  });

  testWidgets('Save stores the value, confirms, row shows it', (tester) async {
    final store = await pumpScreen(tester);
    await openGroup(tester, SettingsGroup.polling);
    await editValue(tester, 'Poll interval', '2000');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(store.value.pollInterval, const Duration(seconds: 2));
    expect(find.text('Saved. Applies on the next connect'), findsOneWidget);
    expect(find.text('2000 ms'), findsOneWidget);
  });

  testWidgets('Cancel does not save', (tester) async {
    final store = await pumpScreen(tester);
    await openGroup(tester, SettingsGroup.polling);
    await editValue(tester, 'Poll interval', '2000');
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(store.value.pollInterval, AppSettings.defaults.pollInterval);
    expect(find.text('1000 ms'), findsOneWidget);
  });

  testWidgets('switch saves at once and confirms', (tester) async {
    final store = await pumpScreen(tester);
    await openGroup(tester, SettingsGroup.linkTiming);
    await tester.tap(find.text('Kick on silence'));
    await tester.pumpAndSettle();
    expect(store.value.kickEnabled, isFalse);
    expect(find.text('Saved. Applies on the next connect'), findsOneWidget);
  });

  testWidgets('choice setting opens a list and saves the pick', (tester) async {
    final store = await pumpScreen(tester);
    await openGroup(tester, SettingsGroup.connection);
    await tester.tap(find.text('Parity'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Even'));
    await tester.pumpAndSettle();
    expect(store.value.parity, Parity.even);
  });

  testWidgets('Reset group restores defaults and notifies', (tester) async {
    final store = await pumpScreen(tester);
    await openGroup(tester, SettingsGroup.polling);
    await editValue(tester, 'Poll interval', '2000');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    var n = 0;
    store.addListener(() => n++);
    await tester.tap(find.byTooltip('More'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reset Polling'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reset'));
    await tester.pumpAndSettle();
    expect(store.value.pollInterval, AppSettings.defaults.pollInterval);
    expect(n, 1);
    expect(find.text('1000 ms'), findsOneWidget);
  });

  testWidgets('debug log length applies at once', (tester) async {
    await pumpScreen(tester);
    addTearDown(() => debugLog.capacity = 2000);
    await openGroup(tester, SettingsGroup.debug);
    await editValue(tester, 'Debug log length', '150');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(debugLog.capacity, 150);
    expect(find.text('Saved. Applied now'), findsOneWidget);
  });

  group('Device profiles', () {
    const ch340 = UsbDeviceRef(
      vid: 0x1A86,
      pid: 0x7523,
      name: '/dev/bus/usb/001/002',
      product: 'USB Serial',
    );

    Future<(SettingsStore, DeviceRegistry)> pumpWithRegistry(
      WidgetTester tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      final store = await SettingsStore.load();
      final reg = await DeviceRegistry.load();
      reg.profileFor(ch340, store.value);
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.5;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: SettingsScreen(store: store, registry: reg),
        ),
      );
      return (store, reg);
    }

    testWidgets('row hidden without a registry', (tester) async {
      await pumpScreen(tester);
      expect(find.text('Device profiles'), findsNothing);
    });

    testWidgets('lists devices; edit baud saves to the device profile only', (
      tester,
    ) async {
      final (store, reg) = await pumpWithRegistry(tester);
      await tester.tap(find.text('Device profiles'));
      await tester.pumpAndSettle();
      expect(find.text('USB Serial'), findsOneWidget);
      await tester.tap(find.text('USB Serial'));
      await tester.pumpAndSettle();
      expect(find.text('Used for this device only.'), findsOneWidget);
      await editValue(tester, 'Baud rate', '9600');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(reg.profileFor(ch340, store.value).baud, 9600);
      expect(store.value.baud, 115200);
      expect(find.text('Saved. Applies on the next connect'), findsOneWidget);
      expect(find.text('9600 baud'), findsOneWidget);
    });

    testWidgets('kick switch and reset to preset', (tester) async {
      final (store, reg) = await pumpWithRegistry(tester);
      await tester.tap(find.text('Device profiles'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('USB Serial'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Kick on silence'));
      await tester.pumpAndSettle();
      expect(reg.profileFor(ch340, store.value).kickEnabled, isFalse);
      await tester.tap(find.byTooltip('More'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Reset to preset'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Reset'));
      await tester.pumpAndSettle();
      expect(reg.profileFor(ch340, store.value).kickEnabled, isTrue);
    });

    testWidgets('connection group says values are starting values', (
      tester,
    ) async {
      await pumpScreen(tester);
      await openGroup(tester, SettingsGroup.connection);
      expect(find.textContaining('starting values'), findsOneWidget);
    });
  });
}
