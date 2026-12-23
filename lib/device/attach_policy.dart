import 'package:usb_serial/usb_serial.dart';

import 'serial_transport.dart';

enum UsbEventKind { attached, detached, other }

enum AttachAction { connect, disconnect, ignore }

UsbEventKind kindOf(String? action) => switch (action) {
  UsbEvent.ACTION_USB_ATTACHED => UsbEventKind.attached,
  UsbEvent.ACTION_USB_DETACHED => UsbEventKind.detached,
  _ => UsbEventKind.other,
};

/// What a USB attach/detach event does to the link. Another device coming or
/// going (hub port, keyboard) never drops it.
/// - attach: connect only with [autoConnect] on, and only for the remembered
///   device (any device when nothing is remembered);
/// - detach: disconnect only for the open device; when nothing is open (a
///   retry may be pending) only for the remembered one, or any device when
///   nothing is remembered.
AttachAction attachPolicy({
  required UsbEventKind kind,
  required UsbDeviceRef? eventDevice,
  required UsbDeviceRef? remembered,
  required UsbDeviceRef? open,
  required bool autoConnect,
}) {
  if (eventDevice == null) return AttachAction.ignore;
  switch (kind) {
    case UsbEventKind.attached:
      if (!autoConnect) return AttachAction.ignore;
      if (remembered != null && !remembered.matches(eventDevice)) {
        return AttachAction.ignore;
      }
      return AttachAction.connect;
    case UsbEventKind.detached:
      final ours = open ?? remembered;
      if (ours != null && !ours.matches(eventDevice)) {
        return AttachAction.ignore;
      }
      return AttachAction.disconnect;
    case UsbEventKind.other:
      return AttachAction.ignore;
  }
}
