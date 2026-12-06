import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:radprolink/settings/app_settings.dart';
import 'package:radprolink/device/connection_profile.dart';
import 'package:radprolink/device/device_service.dart';
import 'package:radprolink/device/serial_transport.dart';
import 'package:radprolink/model/models.dart';
import 'package:radprolink/protocol/replies.dart';

import '../fakes/fake_transport.dart';

void main() {
  test('connect reads id/sensitivity/type/power/tz, then one LiveReading per second', () {
    fakeAsync((async) {
      final t = FakeTransport(handler: healthyUnit);
      final s = DeviceService(opener: (_) async => t);
      final out = <LiveReading>[];
      s.readings.listen(out.add);
      s.connect();
      async.flushMicrotasks();
      expect(s.state, ConnState.connected);
      expect(s.info?.software, 'Rad Pro 3.1.2test2/en');
      expect(s.sensitivity, closeTo(153.8, 1e-9));
      expect(s.tubeType, 'J306');
      expect(s.poweredOn, isTrue);
      expect(s.timeZone, 2.0);
      async.elapse(const Duration(seconds: 3));
      expect(out.length, 3);
      expect(out.first.rateCpm, closeTo(142.857, 1e-9));
      expect(out.first.pulseCount, 1000);
      expect(out.first.batteryV, closeTo(3.912, 1e-9));
      expect(out.first.deviceTime, 1762257600);
      expect(s.latest, same(out.last));
      s.disconnect();
    });
  });

  test('opener returning null leaves state disconnected', () {
    fakeAsync((async) {
      final s = DeviceService(opener: (_) async => null);
      s.connect();
      async.flushMicrotasks();
      expect(s.state, ConnState.disconnected);
    });
  });

  test('3 failed polls -> state disconnected', () {
    fakeAsync((async) {
      final t = FakeTransport(
        handler: (r) => r == 'GET tubeRate' ? 'ERROR' : healthyUnit(r),
      );
      final s = DeviceService(opener: (_) async => t);
      s.connect();
      async.flushMicrotasks();
      expect(s.state, ConnState.connected);
      async.elapse(const Duration(seconds: 2));
      expect(s.state, ConnState.connected);
      async.elapse(const Duration(seconds: 2));
      expect(s.state, ConnState.disconnected);
      expect(t.closed, isTrue);
    });
  });

  test('after 3 failed polls it reconnects by itself (review #7)', () {
    fakeAsync((async) {
      var broken = false;
      var opens = 0;
      late FakeTransport t;
      final s = DeviceService(
        opener: (_) async {
          opens++;
          return t = FakeTransport(
            handler: (r) =>
                broken && r == 'GET tubeRate' ? 'ERROR' : healthyUnit(r),
          );
        },
      );
      s.connect();
      async.flushMicrotasks();
      broken = true;
      async.elapse(const Duration(seconds: 4));
      expect(s.state, ConnState.disconnected);
      expect(s.reconnecting, isTrue);
      broken = false;
      async.elapse(const Duration(seconds: 3)); // first retry after 2 s
      expect(opens, 2);
      expect(s.state, ConnState.connected);
      expect(s.reconnecting, isFalse);
      expect(t.closed, isFalse);
      s.disconnect();
    });
  });

  test('user Disconnect stops the reconnect series', () {
    fakeAsync((async) {
      var opens = 0;
      final s = DeviceService(
        opener: (_) async {
          opens++;
          return FakeTransport(
            handler: (r) => r == 'GET tubeRate' ? 'ERROR' : healthyUnit(r),
          );
        },
      );
      s.connect();
      async.elapse(const Duration(seconds: 4));
      expect(s.reconnecting, isTrue);
      s.disconnect();
      async.elapse(const Duration(seconds: 60));
      expect(opens, 1);
      expect(s.state, ConnState.disconnected);
    });
  });

  test('disconnect clears the cached unit state (review #10)', () {
    fakeAsync((async) {
      final t = FakeTransport(handler: healthyUnit);
      final s = DeviceService(opener: (_) async => t);
      s.connect();
      async.elapse(const Duration(seconds: 2));
      expect(s.info, isNotNull);
      expect(s.latest, isNotNull);
      s.disconnect();
      async.flushMicrotasks();
      expect([
        s.info,
        s.sensitivity,
        s.tubeType,
        s.poweredOn,
        s.timeZone,
        s.latest,
      ], everyElement(isNull));
    });
  });

  test('power changed on the unit shows up within a poll (review #10)', () {
    fakeAsync((async) {
      var power = '1';
      final t = FakeTransport(
        handler: (r) => r == 'GET devicePower' ? 'OK $power' : healthyUnit(r),
      );
      final s = DeviceService(opener: (_) async => t);
      s.connect();
      async.flushMicrotasks();
      expect(s.poweredOn, isTrue);
      power = '0';
      async.elapse(const Duration(seconds: 2));
      expect(s.poweredOn, isFalse);
      s.disconnect();
    });
  });

  test('unplug while opening: connect does not go on (review #12)', () {
    fakeAsync((async) {
      final t = FakeTransport(handler: healthyUnit);
      final open = Completer<FakeTransport?>();
      final s = DeviceService(opener: (_) => open.future);
      s.connect();
      async.flushMicrotasks();
      expect(s.state, ConnState.connecting);
      s.disconnect(); // USB detach
      async.flushMicrotasks();
      open.complete(t);
      async.flushMicrotasks();
      expect(s.state, ConnState.disconnected);
      expect(t.closed, isTrue);
      expect(t.sent, isEmpty);
    });
  });

  test('refreshInfo reads deviceId again when it failed at connect', () {
    fakeAsync((async) {
      var idOk = false;
      final t = FakeTransport(
        handler: (r) => r == 'GET deviceId' && !idOk ? 'ERROR' : healthyUnit(r),
      );
      final s = DeviceService(
        opener: (_) async => t,
        settings: () => AppSettings.defaults.withValue('pollIntervalMs', 3600000),
      );
      s.connect();
      async.flushMicrotasks();
      expect(s.info, isNull);
      idOk = true;
      DeviceInfo? got;
      s.refreshInfo().then((v) => got = v);
      async.flushMicrotasks();
      expect(got?.software, 'Rad Pro 3.1.2test2/en');
      expect(s.info, same(got));
      s.disconnect();
    });
  });

  test('unplug -> state disconnected', () {
    fakeAsync((async) {
      final t = FakeTransport(handler: healthyUnit);
      final s = DeviceService(opener: (_) async => t);
      s.connect();
      async.flushMicrotasks();
      t.unplug();
      async.flushMicrotasks();
      expect(s.state, ConnState.disconnected);
    });
  });

  test('poll skipped while client busy', () {
    fakeAsync((async) {
      var quiet = false;
      final t = FakeTransport(
        handler: (r) => quiet && (r == 'GET tubeRate' || r == 'GET devicePower')
            ? null
            : healthyUnit(r),
      );
      final s = DeviceService(opener: (_) async => t);
      s.connect();
      async.flushMicrotasks();
      quiet = true; // silent from now on, including the kick
      async.elapse(const Duration(milliseconds: 2500));
      expect(t.sent.where((r) => r == 'GET tubeRate').length, 1);
      s.disconnect();
    });
  });

  test('initial read retried once after a timeout', () {
    fakeAsync((async) {
      var idCalls = 0;
      final t = FakeTransport(
        handler: (r) {
          if (r == 'GET tubeSensitivity' && idCalls++ == 0) return null;
          return healthyUnit(r);
        },
      );
      final s = DeviceService(opener: (_) async => t);
      s.connect();
      async.elapse(const Duration(seconds: 6));
      expect(s.info?.software, 'Rad Pro 3.1.2test2/en');
      expect(s.sensitivity, closeTo(153.8, 1e-9));
      s.disconnect();
    });
  });

  test('stalled GET deviceId (never answers) does not corrupt the other initial reads', () {
    fakeAsync((async) {
      final t = FakeTransport(
        handler: (r) => r == 'GET deviceId' ? null : healthyUnit(r),
      );
      final s = DeviceService(opener: (_) async => t);
      s.connect();
      async.elapse(const Duration(seconds: 6));
      expect(s.state, ConnState.connected);
      expect(s.info, isNull);
      expect(s.sensitivity, closeTo(153.8, 1e-9));
      expect(s.tubeType, 'J306');
      expect(s.poweredOn, isTrue);
      expect(s.timeZone, 2.0);
      expect(t.sent.where((r) => r == 'GET deviceId').length, 1);
      s.disconnect();
    });
  });

  test('DeviceService uses pollInterval from settings (200 ms -> 5 polls in 1 s)',
      () {
    fakeAsync((async) {
      final t = FakeTransport(handler: healthyUnit);
      final s = DeviceService(
        opener: (_) async => t,
        settings: () => AppSettings.defaults.withValue('pollIntervalMs', 200),
      );
      final out = <LiveReading>[];
      s.readings.listen(out.add);
      s.connect();
      async.flushMicrotasks();
      out.clear();
      async.elapse(const Duration(seconds: 1));
      expect(out.length, 5);
      s.disconnect();
    });
  });

  group('ERROR means absent', () {
    test('ERROR to GET tubeType: unsupported, no retry, link stays up', () {
      fakeAsync((async) {
        final t = FakeTransport(
          handler: (r) => r == 'GET tubeType' ? 'ERROR' : healthyUnit(r),
        );
        final s = DeviceService(opener: (_) async => t);
        s.connect();
        async.flushMicrotasks();
        expect(s.state, ConnState.connected);
        expect(s.unsupported, {'tubeType'});
        expect(s.tubeType, isNull);
        expect(t.sent.where((r) => r == 'GET tubeType').length, 1);
        async.elapse(const Duration(seconds: 2));
        expect(s.state, ConnState.connected);
        s.disconnect();
      });
    });

    test('timeout on GET tubeType does not mark it unsupported', () {
      fakeAsync((async) {
        final t = FakeTransport(
          handler: (r) => r == 'GET tubeType' ? null : healthyUnit(r),
        );
        final s = DeviceService(opener: (_) async => t);
        s.connect();
        async.elapse(const Duration(seconds: 20));
        expect(s.unsupported, isEmpty);
        s.disconnect();
        async.flushMicrotasks();
      });
    });

    test('unsupported is cleared on disconnect', () {
      fakeAsync((async) {
        final t = FakeTransport(
          handler: (r) => r == 'GET deviceTimeZone' ? 'ERROR' : healthyUnit(r),
        );
        final s = DeviceService(opener: (_) async => t);
        s.connect();
        async.flushMicrotasks();
        expect(s.unsupported, {'deviceTimeZone'});
        s.disconnect();
        async.flushMicrotasks();
        expect(s.unsupported, isEmpty);
      });
    });
  });

  test('currentRef and kick come from the opened link (profile)', () {
    fakeAsync((async) {
      const ref = UsbDeviceRef(vid: 0x0483, pid: 0x5740, name: 'x');
      final t = FakeTransport(handler: healthyUnit, holdFullPackets: true)
        ..device = ref
        ..profile = ConnectionProfile.fromSettings(AppSettings.defaults)
            .copyWith(kickEnabled: false);
      final s = DeviceService(opener: (_) async => t);
      s.connect();
      async.elapse(const Duration(seconds: 1));
      expect(s.currentRef!.key, ref.key);
      expect(s.client!.kickEnabled, isFalse);
      s.disconnect();
      async.flushMicrotasks();
      expect(s.currentRef, isNull);
    });
  });
}
