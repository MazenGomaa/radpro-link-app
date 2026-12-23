import 'package:flutter_test/flutter_test.dart';
import 'package:radprolink/device/attach_policy.dart';
import 'package:radprolink/device/serial_transport.dart';

const unit = UsbDeviceRef(
  vid: 0x1A86,
  pid: 0x7523,
  name: '/dev/bus/usb/001/002',
);
const keyboard = UsbDeviceRef(
  vid: 0x046D,
  pid: 0xC31C,
  name: '/dev/bus/usb/001/005',
);

void main() {
  test('keyboard attach while a unit is remembered -> ignore', () {
    expect(
      attachPolicy(
        kind: UsbEventKind.attached,
        eventDevice: keyboard,
        remembered: unit,
        open: null,
        autoConnect: true,
      ),
      AttachAction.ignore,
    );
  });

  test('remembered device attaches (new device name) -> connect', () {
    const replugged = UsbDeviceRef(
      vid: 0x1A86,
      pid: 0x7523,
      name: '/dev/bus/usb/001/009',
    );
    expect(
      attachPolicy(
        kind: UsbEventKind.attached,
        eventDevice: replugged,
        remembered: unit,
        open: null,
        autoConnect: true,
      ),
      AttachAction.connect,
    );
  });

  test('autoConnect off -> ignore', () {
    expect(
      attachPolicy(
        kind: UsbEventKind.attached,
        eventDevice: unit,
        remembered: unit,
        open: null,
        autoConnect: false,
      ),
      AttachAction.ignore,
    );
  });

  test('nothing remembered + a device attaches -> connect', () {
    expect(
      attachPolicy(
        kind: UsbEventKind.attached,
        eventDevice: unit,
        remembered: null,
        open: null,
        autoConnect: true,
      ),
      AttachAction.connect,
    );
  });

  test('detach of an unrelated device -> ignore', () {
    expect(
      attachPolicy(
        kind: UsbEventKind.detached,
        eventDevice: keyboard,
        remembered: unit,
        open: unit,
        autoConnect: true,
      ),
      AttachAction.ignore,
    );
  });

  test(
    'detach of the open one -> disconnect (autoConnect does not matter)',
    () {
      expect(
        attachPolicy(
          kind: UsbEventKind.detached,
          eventDevice: unit,
          remembered: unit,
          open: unit,
          autoConnect: false,
        ),
        AttachAction.disconnect,
      );
    },
  );

  test('detach while nothing is open -> disconnect (stops a retry)', () {
    expect(
      attachPolicy(
        kind: UsbEventKind.detached,
        eventDevice: unit,
        remembered: unit,
        open: null,
        autoConnect: true,
      ),
      AttachAction.disconnect,
    );
  });

  test('unrelated detach while the remembered unit is being retried -> ignore',
      () {
    expect(
      attachPolicy(
        kind: UsbEventKind.detached,
        eventDevice: keyboard,
        remembered: unit,
        open: null,
        autoConnect: true,
      ),
      AttachAction.ignore,
    );
  });

  test('unknown event or no device -> ignore', () {
    expect(
      attachPolicy(
        kind: UsbEventKind.other,
        eventDevice: unit,
        remembered: null,
        open: null,
        autoConnect: true,
      ),
      AttachAction.ignore,
    );
    expect(
      attachPolicy(
        kind: UsbEventKind.attached,
        eventDevice: null,
        remembered: null,
        open: null,
        autoConnect: true,
      ),
      AttachAction.ignore,
    );
  });

  test('kindOf maps the Android action strings', () {
    expect(
      kindOf('android.hardware.usb.action.USB_DEVICE_ATTACHED'),
      UsbEventKind.attached,
    );
    expect(
      kindOf('android.hardware.usb.action.USB_DEVICE_DETACHED'),
      UsbEventKind.detached,
    );
    expect(kindOf(null), UsbEventKind.other);
  });
}
