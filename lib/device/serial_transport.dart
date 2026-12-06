import 'dart:async';
import 'dart:typed_data';

import 'package:usb_serial/usb_serial.dart';

import '../debug/debug_log.dart';
import '../settings/app_settings.dart';
import 'connection_profile.dart';

abstract class SerialTransport {
  /// The device this link was opened to, when known.
  UsbDeviceRef? get device;

  /// The profile it was opened with; null = the Settings values.
  ConnectionProfile? get profile;

  Stream<Uint8List> get input;
  Future<void> write(Uint8List data);
  Future<void> close();
}

String _hex4(int? v) => v == null ? '?' : v.toRadixString(16).padLeft(4, '0');

/// One USB device as the app remembers it. Identity is VID:PID (+ serial when
/// the OS gives one); [name] (`/dev/bus/usb/...`) changes on every replug.
class UsbDeviceRef {
  const UsbDeviceRef({
    required this.vid,
    required this.pid,
    this.serial,
    required this.name,
    this.product = '',
    this.manufacturer = '',
  });

  factory UsbDeviceRef.of(UsbDevice d) => UsbDeviceRef(
        vid: d.vid,
        pid: d.pid,
        serial: (d.serial ?? '').isEmpty ? null : d.serial,
        name: d.deviceName,
        product: d.productName ?? '',
        manufacturer: d.manufacturerName ?? '',
      );

  /// Null when [json] is not a stored ref.
  static UsbDeviceRef? fromJson(Map<String, Object?> json) {
    final vid = json['vid'], pid = json['pid'], serial = json['serial'];
    if (vid is! int? || pid is! int? || serial is! String?) return null;
    if (vid == null && pid == null) return null;
    String str(String k) => json[k] is String ? json[k]! as String : '';
    return UsbDeviceRef(
      vid: vid,
      pid: pid,
      serial: serial,
      name: str('name'),
      product: str('product'),
      manufacturer: str('manufacturer'),
    );
  }

  final int? vid;
  final int? pid;
  final String? serial;
  final String name;
  final String product;
  final String manufacturer;

  /// `1a86:7523`, plus `#serial` when known.
  String get key =>
      '${vid?.toRadixString(16) ?? '?'}:${pid?.toRadixString(16) ?? '?'}'
      '${serial == null ? '' : '#$serial'}';

  /// `1A86:7523` for display.
  String get idText => '${_hex4(vid)}:${_hex4(pid)}'.toUpperCase();

  /// Same device: VID and PID equal, and the serial equal when both sides
  /// have one. The device name is ignored.
  bool matches(UsbDeviceRef other) =>
      vid == other.vid &&
      pid == other.pid &&
      (serial == null || other.serial == null || serial == other.serial);

  Map<String, Object?> toJson() => {
        'vid': vid,
        'pid': pid,
        'serial': serial,
        'name': name,
        'product': product,
        'manufacturer': manufacturer,
      };

  @override
  String toString() =>
      '$name $idText product=$product mfr=$manufacturer'
      '${serial == null ? '' : ' serial=$serial'}';
}

int usbParity(Parity p) => switch (p) {
      Parity.none => UsbPort.PARITY_NONE,
      Parity.odd => UsbPort.PARITY_ODD,
      Parity.even => UsbPort.PARITY_EVEN,
    };

int usbStopBits(int n) => n == 2 ? UsbPort.STOPBITS_2 : UsbPort.STOPBITS_1;

int usbDataBits(int n) => switch (n) {
      5 => UsbPort.DATABITS_5,
      6 => UsbPort.DATABITS_6,
      7 => UsbPort.DATABITS_7,
      _ => UsbPort.DATABITS_8,
    };

class UsbSerialTransport implements SerialTransport {
  UsbSerialTransport._(this._port, this.device, this.profile);

  final UsbPort _port;

  @override
  final UsbDeviceRef device;

  @override
  final ConnectionProfile profile;

  /// Every USB device the serial plugin sees (no VID filter), one debug line
  /// each.
  static Future<List<UsbDeviceRef>> list() async {
    final devices = await UsbSerial.listDevices();
    debugLog.add('USB', '${devices.length} device(s) listed');
    final refs = [for (final d in devices) UsbDeviceRef.of(d)];
    for (final r in refs) {
      debugLog.add('USB', '$r');
    }
    return refs;
  }

  /// Opens the attached device matching [ref] with profile [p].
  static Future<UsbSerialTransport?> open(
    UsbDeviceRef ref,
    ConnectionProfile p,
  ) async {
    final devices = await UsbSerial.listDevices();
    UsbDevice? dev;
    for (final d in devices) {
      if (UsbDeviceRef.of(d).matches(ref)) {
        dev = d;
        break;
      }
    }
    if (dev == null) {
      debugLog.add('USB', '${ref.idText} is not attached');
      return null;
    }
    final port = await dev.create();
    if (port == null) {
      debugLog.add('USB', 'create() returned null (permission denied?)');
      return null;
    }
    if (!await port.open()) {
      debugLog.add('USB', 'open() failed');
      return null;
    }
    await port.setDTR(p.dtr);
    await port.setRTS(p.rts);
    await port.setPortParameters(p.baud, usbDataBits(p.dataBits),
        usbStopBits(p.stopBits), usbParity(p.parity));
    await port.setFlowControl(UsbPort.FLOW_CONTROL_OFF);
    debugLog.add('USB', 'opened ${ref.idText} $p');
    return UsbSerialTransport._(port, ref, p);
  }

  @override
  Stream<Uint8List> get input => _port.inputStream ?? const Stream.empty();

  @override
  Future<void> write(Uint8List data) => _port.write(data);

  @override
  Future<void> close() async {
    try {
      await _port.close();
    } catch (e) {
      debugLog.add('USB', 'close error: $e');
    }
  }
}
