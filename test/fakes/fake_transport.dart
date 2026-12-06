import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:radprolink/device/connection_profile.dart';
import 'package:radprolink/device/serial_transport.dart';

/// Scriptable transport: [handler] maps a request line to a reply line
/// (without CRLF), or null to stay silent.
class FakeTransport implements SerialTransport {
  FakeTransport({this.handler, this.holdFullPackets = false});

  final bool holdFullPackets;

  @override
  UsbDeviceRef? device;

  @override
  ConnectionProfile? profile;
  final List<int> _held = [];

  String? Function(String request)? handler;
  final List<String> sent = [];
  final StreamController<Uint8List> _in = StreamController<Uint8List>();
  bool closed = false;

  @override
  Stream<Uint8List> get input => _in.stream;

  @override
  Future<void> write(Uint8List data) async {
    if (closed) throw StateError('transport closed');
    final req = latin1.decode(data).replaceAll('\r\n', '');
    sent.add(req);
    final reply = handler?.call(req);
    if (reply != null) {
      final bytes = [...latin1.encode(reply), 13, 10];
      scheduleMicrotask(() {
        if (holdFullPackets && bytes.length % 32 == 0) {
          // CH340 quirk: a reply ending on a full 32-byte packet is not delivered
          // until more data follows.
          _held.addAll(bytes);
          return;
        }
        emit([..._held, ...bytes]);
        _held.clear();
      });
    }
  }

  void emit(List<int> bytes) {
    if (!_in.isClosed) _in.add(Uint8List.fromList(bytes));
  }

  /// Simulates pulling the cable.
  void unplug() {
    closed = true;
    _in.close();
  }

  @override
  Future<void> close() async => unplug();
}

/// Replies like a healthy Rad Pro unit.
String? healthyUnit(String req) {
  switch (req) {
    case 'GET deviceId':
      return 'OK UNI-T UT334A;Rad Pro 3.1.2test2/en';
    case 'GET tubeSensitivity':
      return 'OK 153.800';
    case 'GET tubeType':
      return 'OK J306';
    case 'GET devicePower':
      return 'OK 1';
    case 'GET deviceTimeZone':
      return 'OK 2.0';
    case 'GET tubeRate':
      return 'OK 142.857';
    case 'GET tubePulseCount':
      return 'OK 1000';
    case 'GET deviceBatteryVoltage':
      return 'OK 3.912';
    case 'GET deviceTime':
      return 'OK 1762257600';
  }
  return 'ERROR';
}
