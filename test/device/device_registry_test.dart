import 'package:flutter_test/flutter_test.dart';
import 'package:radprolink/debug/debug_log.dart';
import 'package:radprolink/device/connection_profile.dart';
import 'package:radprolink/device/device_registry.dart';
import 'package:radprolink/device/serial_transport.dart';
import 'package:radprolink/settings/app_settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fakes/fake_transport.dart';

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
);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('type and remembered device persist across load', () async {
    final r = await DeviceRegistry.load();
    expect(r.type, ConnectionType.usb);
    expect(r.remembered, isNull);
    await r.remember(
      ch340,
      presetFor(vid: ch340.vid, pid: ch340.pid, settings: AppSettings.defaults),
    );
    final again = await DeviceRegistry.load();
    expect(again.remembered!.key, ch340.key);
    expect(again.remembered!.product, 'USB Serial');
  });

  test('setType(bluetooth) persists', () async {
    final r = await DeviceRegistry.load();
    await r.setType(ConnectionType.bluetooth);
    expect((await DeviceRegistry.load()).type, ConnectionType.bluetooth);
  });

  test(
    'profileFor creates the preset on first use, saved one afterwards',
    () async {
      final r = await DeviceRegistry.load();
      final first = r.profileFor(ch340, AppSettings.defaults);
      expect(first.kickEnabled, isTrue);
      // Settings changed later: the stored profile wins.
      final s2 = AppSettings.defaults.withValue('baud', 9600);
      expect(r.profileFor(ch340, s2).baud, 115200);
      await Future<void>.delayed(Duration.zero);
      final again = await DeviceRegistry.load();
      expect(again.profileFor(ch340, s2).baud, 115200);
      expect(again.profiledDevices.single.key, ch340.key);
    },
  );

  test('saveProfile stores per device and notifies', () async {
    final r = await DeviceRegistry.load();
    var n = 0;
    r.addListener(() => n++);
    final p = r.profileFor(ftdi, AppSettings.defaults).copyWith(baud: 9600);
    await r.saveProfile(ftdi, p);
    expect(n, 1);
    expect(
      (await DeviceRegistry.load()).profileFor(ftdi, AppSettings.defaults),
      p,
    );
    expect(r.profileFor(ch340, AppSettings.defaults).baud, 115200);
  });

  test('a corrupt stored entry is ignored, load never throws', () async {
    SharedPreferences.setMockInitialValues({
      'device.type': 'zigbee',
      'device.remembered': '{not json',
      'device.profile.1a86:7523': '{"ref": 5}',
    });
    final r = await DeviceRegistry.load();
    expect(r.type, ConnectionType.usb);
    expect(r.remembered, isNull);
    expect(r.profileFor(ch340, AppSettings.defaults).kickEnabled, isTrue);
  });

  test('forget clears remembered but keeps the stored profile', () async {
    final r = await DeviceRegistry.load();
    final p = r.profileFor(ch340, AppSettings.defaults).copyWith(baud: 9600);
    await r.remember(ch340, p);
    await r.forget();
    expect(r.remembered, isNull);
    final again = await DeviceRegistry.load();
    expect(again.remembered, isNull);
    expect(again.profileFor(ch340, AppSettings.defaults).baud, 9600);
  });

  // Android hides the serial until USB permission is granted, so the same
  // device is listed without it first and with it later.
  group('serial hidden until permission', () {
    const hidden = UsbDeviceRef(vid: 0x0483, pid: 0x5740, name: 'a');
    const shown = UsbDeviceRef(
      vid: 0x0483,
      pid: 0x5740,
      serial: 'A1',
      name: 'a',
    );
    const other = UsbDeviceRef(
      vid: 0x0483,
      pid: 0x5740,
      serial: 'B2',
      name: 'b',
    );
    final d = AppSettings.defaults;

    test('edited profile is used when the serial is hidden again', () async {
      final r = await DeviceRegistry.load();
      final p = r.profileFor(shown, d).copyWith(baud: 9600);
      await r.saveProfile(shown, p);
      expect(r.profileFor(hidden, d).baud, 9600);
      await r.remember(hidden, r.profileFor(hidden, d));
      final again = await DeviceRegistry.load();
      expect(again.profiledDevices.single.serial, 'A1');
      expect(again.profileFor(hidden, d).baud, 9600);
    });

    test('profile made before permission follows the serial', () async {
      final r = await DeviceRegistry.load();
      await r.saveProfile(hidden, r.profileFor(hidden, d).copyWith(baud: 9600));
      expect(r.profileFor(shown, d).baud, 9600);
      await Future<void>.delayed(Duration.zero);
      final again = await DeviceRegistry.load();
      expect(again.profiledDevices.single.serial, 'A1');
      expect(again.profileFor(shown, d).baud, 9600);
    });

    test('two units with different serials keep their own profiles', () async {
      final r = await DeviceRegistry.load();
      await r.saveProfile(shown, r.profileFor(shown, d).copyWith(baud: 9600));
      expect(r.profileFor(other, d).baud, 115200);
      expect(r.profiledDevices.length, 2);
    });
  });

  group('chooseDevice', () {
    test('remembered device present among two -> that one', () {
      expect(chooseDevice([ftdi, ch340], ch340)!.key, ch340.key);
    });
    test('remembered absent -> none (never silently another device)', () {
      expect(chooseDevice([ftdi], ch340), isNull);
    });
    test('nothing remembered -> first device', () {
      expect(chooseDevice([ftdi, ch340], null)!.key, ftdi.key);
      expect(chooseDevice([], null), isNull);
    });
  });

  group('usbOpener', () {
    test('opens the remembered device with its profile', () async {
      final r = await DeviceRegistry.load();
      await r.remember(ch340, r.profileFor(ch340, AppSettings.defaults));
      UsbDeviceRef? opened;
      ConnectionProfile? used;
      final open = usbOpener(
        registry: r,
        lister: () async => [ftdi, ch340],
        open: (ref, p) async {
          opened = ref;
          used = p;
          return FakeTransport();
        },
      );
      expect(await open(AppSettings.defaults), isNotNull);
      expect(opened!.key, ch340.key);
      expect(used!.kickEnabled, isTrue);
    });

    test('remembered absent -> null, nothing opened', () async {
      final r = await DeviceRegistry.load();
      await r.remember(ch340, r.profileFor(ch340, AppSettings.defaults));
      var opens = 0;
      final open = usbOpener(
        registry: r,
        lister: () async => [ftdi],
        open: (_, _) async {
          opens++;
          return FakeTransport();
        },
      );
      expect(await open(AppSettings.defaults), isNull);
      expect(opens, 0);
    });

    test('Bluetooth chosen -> USB not opened', () async {
      final r = await DeviceRegistry.load();
      await r.setType(ConnectionType.bluetooth);
      var listed = 0;
      final open = usbOpener(
        registry: r,
        lister: () async {
          listed++;
          return [ch340];
        },
        open: (_, _) async => FakeTransport(),
      );
      expect(await open(AppSettings.defaults), isNull);
      expect(listed, 0);
    });
  });

  test('remember and forget write PICK lines to the debug log', () async {
    final r = await DeviceRegistry.load();
    await r.remember(ch340, r.profileFor(ch340, AppSettings.defaults));
    await r.forget();
    final picks = debugLog.lines.where((l) => l.contains(' PICK ')).toList();
    expect(picks[picks.length - 2], contains('remembered 1A86:7523'));
    expect(picks.last, contains('forgot 1A86:7523'));
  });
}
