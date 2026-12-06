import 'package:flutter_test/flutter_test.dart';
import 'package:radprolink/device/serial_transport.dart';
import 'package:radprolink/settings/app_settings.dart';
import 'package:usb_serial/usb_serial.dart';

UsbDeviceRef ref({
  int? vid = 0x1A86,
  int? pid = 0x7523,
  String? serial,
  String name = '/dev/bus/usb/001/002',
}) =>
    UsbDeviceRef(
      vid: vid,
      pid: pid,
      serial: serial,
      name: name,
      product: 'USB Serial',
      manufacturer: 'wch.cn',
    );

void main() {
  test('matches ignores device name (Android renumbers on replug)', () {
    expect(ref().matches(ref(name: '/dev/bus/usb/001/007')), isTrue);
  });

  test('matches requires the same serial when both have one', () {
    expect(ref(serial: 'A1').matches(ref(serial: 'A1')), isTrue);
    expect(ref(serial: 'A1').matches(ref(serial: 'B2')), isFalse);
  });

  test('matches on VID:PID when a serial is missing on one side', () {
    expect(ref(serial: 'A1').matches(ref()), isTrue);
  });

  test('different VID or PID never matches', () {
    expect(ref().matches(ref(pid: 0x7522)), isFalse);
    expect(ref().matches(ref(vid: 0x0403)), isFalse);
  });

  test('key formats 1a86:7523, with #serial when present', () {
    expect(ref().key, '1a86:7523');
    expect(ref(serial: 'A1').key, '1a86:7523#A1');
    expect(ref(vid: null, pid: null).key, '?:?');
  });

  test('json round-trip', () {
    final r = ref(serial: 'A1');
    final back = UsbDeviceRef.fromJson(r.toJson());
    expect(back!.key, r.key);
    expect(back.name, r.name);
    expect(back.product, r.product);
    expect(UsbDeviceRef.fromJson({'vid': 'x'}), isNull);
  });

  test('parity/stop/data bits map to the UsbPort constants', () {
    expect(usbParity(Parity.none), UsbPort.PARITY_NONE);
    expect(usbParity(Parity.odd), UsbPort.PARITY_ODD);
    expect(usbParity(Parity.even), UsbPort.PARITY_EVEN);
    expect(usbStopBits(1), UsbPort.STOPBITS_1);
    expect(usbStopBits(2), UsbPort.STOPBITS_2);
    expect(usbDataBits(5), UsbPort.DATABITS_5);
    expect(usbDataBits(6), UsbPort.DATABITS_6);
    expect(usbDataBits(7), UsbPort.DATABITS_7);
    expect(usbDataBits(8), UsbPort.DATABITS_8);
  });
}
