import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:radprolink/settings/app_settings.dart';
import 'package:radprolink/device/device_service.dart';

import '../fakes/fake_transport.dart';

void main() {
  group('formatTimeZone', () {
    test('formats hours with at least one decimal', () {
      expect(formatTimeZone(const Duration(hours: 2)), '2.0');
      expect(formatTimeZone(const Duration(hours: 5, minutes: 30)), '5.5');
      expect(formatTimeZone(const Duration(hours: 5, minutes: 45)), '5.75');
      expect(formatTimeZone(const Duration(hours: -3, minutes: -30)), '-3.5');
      expect(formatTimeZone(Duration.zero), '0.0');
    });
    test('unitTimeZoneHours matches the firmware truncation', () {
      expect(unitTimeZoneHours(const Duration(hours: 2)), 2);
      expect(unitTimeZoneHours(const Duration(hours: 5, minutes: 30)), 5);
      expect(unitTimeZoneHours(const Duration(hours: -3, minutes: -30)), -4);
    });
  });

  /// Connects a DeviceService to a fake unit; [reply] overrides replies.
  void withUnit(
    void Function(FakeAsync async, DeviceService s, FakeTransport t) body, {
    String? Function(String req)? reply,
  }) {
    fakeAsync((async) {
      // reply: null = healthy unit's answer, '' = stay silent
      final t = FakeTransport(
        handler: (r) {
          final v = reply?.call(r);
          if (v == '') return null;
          return v ?? healthyUnit(r);
        },
      );
      final s = DeviceService(
        opener: (_) async => t,
        settings: () => AppSettings.defaults.withValue('pollIntervalMs', 3600000),
      );
      s.connect();
      async.flushMicrotasks();
      expect(s.state, ConnState.connected);
      t.sent.clear();
      body(async, s, t);
      s.disconnect();
    });
  }

  String? okSet(String r) =>
      (r.startsWith('SET') || r.startsWith('RESET')) ? 'OK' : null;

  test('syncTime sends unix seconds then zone, updates cached zone', () {
    withUnit((async, s, t) {
      final now = DateTime.utc(2026, 11, 4, 12);
      SyncResult? ok;
      s.syncTime(now, const Duration(hours: 2)).then((v) => ok = v);
      async.flushMicrotasks();
      expect(t.sent, [
        'SET deviceTime ${now.millisecondsSinceEpoch ~/ 1000}',
        'SET deviceTimeZone 2.0',
      ]);
      expect(ok, SyncResult.ok);
      expect(s.timeZone, 2.0);
    }, reply: okSet);
  });

  test('syncTimeOnSecond waits for the phone\'s next full second', () {
    withUnit((async, s, t) {
      final start = DateTime.utc(2026, 11, 5, 4, 24, 46, 497);
      DateTime clock() => start.add(async.elapsed);
      SyncResult? ok;
      s
          .syncTimeOnSecond(const Duration(hours: 2), clock: clock)
          .then((v) => ok = v);
      async.elapse(const Duration(milliseconds: 500));
      expect(t.sent, isEmpty);
      async.elapse(const Duration(milliseconds: 10));
      expect(
        t.sent.first,
        'SET deviceTime ${start.millisecondsSinceEpoch ~/ 1000 + 1}',
      );
      expect(ok, SyncResult.ok);
    }, reply: okSet);
  });

  test('sync waits for a stalled poll and is not sent late (review #8)', () {
    var stall = false;
    withUnit((async, s, t) {
      stall = true;
      final start = DateTime.utc(2026, 11, 5, 4, 24, 46, 900);
      DateTime clock() => start.add(async.elapsed);
      // a request that takes 2.5 s (slow reply) is in flight
      s.client!.request('GET tubeRate').then((_) {}, onError: (_) {});
      SyncResult? ok;
      s
          .syncTimeOnSecond(const Duration(hours: 2), clock: clock)
          .then((v) => ok = v);
      async.elapse(const Duration(milliseconds: 2500));
      stall = false;
      t.emit([...'OK 1.0'.codeUnits, 13, 10]);
      async.elapse(const Duration(milliseconds: 1200));
      final set = t.sent.firstWhere((r) => r.startsWith('SET deviceTime'));
      // computed after the link was idle: 46.9 + 2.5 s -> next full second 50
      expect(set, 'SET deviceTime ${start.millisecondsSinceEpoch ~/ 1000 + 4}');
      expect(ok, SyncResult.ok);
    }, reply: (r) => stall && r.startsWith('GET') ? '' : okSet(r));
  });

  test('zone refused after the time was set -> zoneRefused (review #9)', () {
    withUnit((async, s, t) {
      SyncResult? ok;
      s.syncTime(DateTime.utc(2026), Duration.zero).then((v) => ok = v);
      async.flushMicrotasks();
      expect(ok, SyncResult.zoneRefused);
    }, reply: (r) => r.startsWith('SET deviceTimeZone') ? 'ERROR' : okSet(r));
  });

  test('clockDiffSeconds rounds instead of truncating', () {
    // Unit second 487 read at phone 487.115 s -> 0, not -1.
    final phone = DateTime.fromMillisecondsSinceEpoch(1793845487115);
    expect(clockDiffSeconds(1793845487, phone), 0);
    expect(clockDiffSeconds(1793845486, phone), -1);
    expect(clockDiffSeconds(1793852732, phone), 7245);
  });

  test('syncTime stops after an ERROR to SET deviceTime', () {
    withUnit((async, s, t) {
      SyncResult? ok;
      s.syncTime(DateTime.utc(2026), Duration.zero).then((v) => ok = v);
      async.flushMicrotasks();
      expect(ok, SyncResult.timeRefused);
      expect(t.sent.length, 1);
    }, reply: (r) => r.startsWith('SET') ? 'ERROR' : null);
  });

  test('setPower sends 1/0 and updates poweredOn', () {
    withUnit((async, s, t) {
      s.setPower(false);
      async.flushMicrotasks();
      expect(t.sent, ['SET devicePower 0']);
      expect(s.poweredOn, isFalse);
      s.setPower(true);
      async.flushMicrotasks();
      expect(t.sent.last, 'SET devicePower 1');
      expect(s.poweredOn, isTrue);
    }, reply: okSet);
  });

  test('eraseDatalog sends RESET datalog; ERROR -> false', () {
    withUnit((async, s, t) {
      bool? ok;
      s.eraseDatalog().then((v) => ok = v);
      async.flushMicrotasks();
      expect(t.sent, ['RESET datalog']);
      expect(ok, isFalse);
    }, reply: (r) => r.startsWith('RESET') ? 'ERROR' : null);
  });

  test('setTubeTime / setTubePulseCount send the value', () {
    withUnit((async, s, t) {
      s.setTubeTime(3600);
      async.flushMicrotasks();
      s.setTubePulseCount(4294967295);
      async.flushMicrotasks();
      expect(t.sent, ['SET tubeTime 3600', 'SET tubePulseCount 4294967295']);
    }, reply: okSet);
  });

  test('out of range values throw ArgumentError and send nothing', () {
    withUnit((async, s, t) {
      expect(() => s.setTubePulseCount(4294967296), throwsArgumentError);
      expect(() => s.setTubeTime(-1), throwsArgumentError);
      async.flushMicrotasks();
      expect(t.sent, isEmpty);
    }, reply: okSet);
  });

  test('control while disconnected throws StateError', () {
    fakeAsync((async) {
      final s = DeviceService(opener: (_) async => null);
      expect(() => s.setPower(true), throwsStateError);
    });
  });
}
