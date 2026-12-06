import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:radprolink/settings/app_settings.dart';
import 'package:radprolink/data/app_database.dart';
import 'package:radprolink/datalog/datalog_importer.dart';
import 'package:radprolink/device/device_service.dart';
import 'package:radprolink/model/models.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../fakes/fake_transport.dart';

const uid = '0123456789abcdef01234567';
const twoSessions =
    'OK time,tubePulseCount'
    ';;1762257600,100;1762257660,250;1762257720,400'
    ';;1762300000,0;1762300060,60';

String? unit(String req, String datalog) {
  if (req == 'GET deviceId') {
    return 'OK UNI-T UT334A;Rad Pro 3.1.2test2/en;$uid';
  }
  if (req.startsWith('GET datalog')) return datalog;
  return healthyUnit(req);
}

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  late AppDatabase db;
  late DeviceService dev;
  late FakeTransport t;
  var datalog = twoSessions;

  setUp(() async {
    datalog = twoSessions;
    db = await AppDatabase.open(path: inMemoryDatabasePath);
    t = FakeTransport(handler: (r) => unit(r, datalog));
    dev = DeviceService(
      opener: (_) async => t, // reads `t` at each connect
      settings: () => AppSettings.defaults.withValue('pollIntervalMs', 3600000),
    );
    await dev.connect();
    expect(dev.state, ConnState.connected);
  });

  tearDown(() async {
    await dev.disconnect();
    await db.close();
  });

  test('imports 2 sessions, rates filled, source device', () async {
    final progress = <int>[];
    final res = await DatalogImporter(
      dev,
      db,
    ).downloadAndImport(unit: DoseUnit.uGyh, onProgress: progress.add);
    expect(t.sent.last, 'GET datalog');
    expect(
      [res.sessionsAdded, res.recordsAdded, res.recordsSkipped],
      [2, 5, 0],
    );
    expect(progress, isNotEmpty);
    expect(progress.last, twoSessions.length + 2);

    final sessions = (await db.sessions()).reversed.toList(); // oldest first
    expect(sessions.length, 2);
    final a = sessions[0];
    expect(a.source, 'device');
    expect(a.deviceUid, uid);
    expect(a.doseUnit, DoseUnit.uGyh);
    expect(a.sensitivity, closeTo(153.8, 1e-9));
    expect(a.startedAt, 1762257600000);
    expect(a.endedAt, 1762257720000);
    expect(a.clockSuspect, isFalse);
    final ra = await db.readings(a.id!);
    expect(ra.map((r) => r.deviceTime), [1762257600, 1762257660, 1762257720]);
    expect(ra.map((r) => r.tMs), [1762257600000, 1762257660000, 1762257720000]);
    expect(ra.map((r) => r.rateCpm), [null, 150.0, 150.0]);
    expect((await db.readings(sessions[1].id!)).map((r) => r.rateCpm), [
      null,
      60.0,
    ]);
  });

  test('second import of same log adds nothing', () async {
    final imp = DatalogImporter(dev, db);
    await imp.downloadAndImport(unit: DoseUnit.uSvh);
    final res = await imp.downloadAndImport(unit: DoseUnit.uSvh);
    expect(
      [res.sessionsAdded, res.recordsAdded, res.recordsSkipped],
      [0, 0, 5],
    );
    expect((await db.sessions()).length, 2);
  });

  test(
    'a session that grew since the last import gets the new records appended',
    () async {
      final imp = DatalogImporter(dev, db);
      await imp.downloadAndImport(unit: DoseUnit.uSvh);
      datalog = '$twoSessions;1762300120,180';
      final res = await imp.downloadAndImport(unit: DoseUnit.uSvh);
      expect(
        [res.sessionsAdded, res.recordsAdded, res.recordsSkipped],
        [0, 1, 5],
      );
      final newest = (await db.sessions()).first;
      expect(newest.endedAt, 1762300120000);
      expect((await db.readings(newest.id!)).map((r) => r.rateCpm), [
        null,
        60.0,
        120.0,
      ]);
    },
  );

  test('unplug during download -> throws, database unchanged', () async {
    t.handler = (r) => r.startsWith('GET datalog') ? null : unit(r, datalog);
    final f = DatalogImporter(dev, db).downloadAndImport(unit: DoseUnit.uSvh);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    t.emit(latin1.encode('OK time,tubePulseCount;;1762257600,100;17622'));
    await Future<void>.delayed(const Duration(milliseconds: 50));
    t.unplug();
    await expectLater(f, throwsA(anything));
    expect(await db.sessions(), isEmpty);
  });

  test('ERROR reply -> throws, nothing written', () async {
    datalog = 'ERROR';
    await expectLater(
      DatalogImporter(dev, db).downloadAndImport(unit: DoseUnit.uSvh),
      throwsA(anything),
    );
    expect(await db.sessions(), isEmpty);
  });

  test('session starting 1970 -> clock_suspect', () async {
    datalog = 'OK time,tubePulseCount;;10,0;70,30';
    await DatalogImporter(dev, db).downloadAndImport(unit: DoseUnit.uSvh);
    expect((await db.sessions()).single.clockSuspect, isTrue);
  });

  test('session in the future (corrupt unit clock) -> clock_suspect', () async {
    datalog = 'OK time,tubePulseCount;;4189775056,0;4189775116,30';
    await DatalogImporter(
      dev,
      db,
      clock: () => DateTime.utc(2026, 11, 5),
    ).downloadAndImport(unit: DoseUnit.uSvh);
    expect((await db.sessions()).single.clockSuspect, isTrue);
  });

  test('clock set back inside a unit session: split, no fake spike', () async {
    // test-phone log 2026-11-05: sync moved the unit clock back 2 h mid-session.
    datalog =
        'OK time,tubePulseCount;;1762257600,100;1762257660,110'
        ';1762250000,200;1762250060,210';
    final res = await DatalogImporter(
      dev,
      db,
    ).downloadAndImport(unit: DoseUnit.uSvh);
    expect([res.sessionsAdded, res.recordsAdded], [2, 4]);
    final s = (await db.sessions()).reversed.toList();
    expect(s.map((x) => x.startedAt), [1762250000000, 1762257600000]);
    final rates = [
      for (final x in s) (await db.readings(x.id!)).map((r) => r.rateCpm),
    ];
    expect(rates, [
      [null, 10.0],
      [null, 10.0],
    ]);
  });

  test('same time with another pulse count is a new record', () async {
    final imp = DatalogImporter(dev, db);
    await imp.downloadAndImport(unit: DoseUnit.uSvh);
    datalog = 'OK time,tubePulseCount;;1762257660,900;1762257720,960';
    final res = await imp.downloadAndImport(unit: DoseUnit.uSvh);
    expect(
      [res.sessionsAdded, res.recordsAdded, res.recordsSkipped],
      [1, 2, 0],
    );
  });

  test('garbled reply is downloaded again', () async {
    var n = 0;
    t.handler = (r) {
      if (r.startsWith('GET datalog')) {
        n++;
        return n == 1
            ? 'OK time,tubePulseCount;;1762257600,1009063556532,9072'
            : twoSessions;
      }
      return unit(r, datalog);
    };
    final res = await DatalogImporter(
      dev,
      db,
    ).downloadAndImport(unit: DoseUnit.uSvh);
    expect(n, 2);
    expect(res.recordsAdded, 5);
  });

  test('garbled 3 times -> throws, nothing written', () async {
    var n = 0;
    t.handler = (r) {
      if (r.startsWith('GET datalog')) {
        n++;
        return 'OK time,tubePulseCount;;1,x';
      }
      return unit(r, datalog);
    };
    await expectLater(
      DatalogImporter(dev, db).downloadAndImport(unit: DoseUnit.uSvh),
      throwsFormatException,
    );
    expect(n, 3);
    expect(await db.sessions(), isEmpty);
  });

  test(
    'unit log ring wrapped: the cut session still continues (review #2)',
    () async {
      final imp = DatalogImporter(dev, db);
      await imp.downloadAndImport(unit: DoseUnit.uSvh);
      // oldest page erased: first session lost its `;;` and first record, and grew
      datalog =
          'OK time,tubePulseCount;1762257660,250;1762257720,400;1762257780,550'
          ';;1762300000,0;1762300060,60';
      final res = await imp.downloadAndImport(unit: DoseUnit.uSvh);
      expect(
        [res.sessionsAdded, res.recordsAdded, res.recordsSkipped],
        [0, 1, 4],
      );
      final s = (await db.sessions()).reversed.toList();
      expect(s.length, 2);
      expect(s[0].startedAt, 1762257600000);
      expect(s[0].endedAt, 1762257780000);
      expect((await db.readings(s[0].id!)).map((r) => r.rateCpm), [
        null,
        150.0,
        150.0,
        150.0,
      ]);
    },
  );

  test(
    'unit ID read again before the import if it failed at connect (review #1)',
    () async {
      final imp = DatalogImporter(dev, db);
      await imp.downloadAndImport(unit: DoseUnit.uSvh);
      // reconnect: deviceId fails once at connect, works on the retry
      await dev.disconnect();
      var idCalls = 0;
      t = FakeTransport(
        handler: (r) =>
            r == 'GET deviceId' && idCalls++ == 0 ? 'ERROR' : unit(r, datalog),
      );
      await dev.connect();
      expect(dev.info, isNull);
      final res = await imp.downloadAndImport(unit: DoseUnit.uSvh);
      expect([res.sessionsAdded, res.recordsAdded], [0, 0]);
      expect((await db.sessions()).length, 2);
    },
  );

  test('unit ID unknown -> refused, nothing written (review #1)', () async {
    await dev.disconnect();
    t = FakeTransport(
      handler: (r) => r == 'GET deviceId' ? 'ERROR' : unit(r, datalog),
    );
    await dev.connect();
    await expectLater(
      DatalogImporter(dev, db).downloadAndImport(unit: DoseUnit.uSvh),
      throwsA(isA<UnitIdUnknown>()),
    );
    expect(await db.sessions(), isEmpty);
    expect(t.sent, isNot(contains('GET datalog')));
  });

  test('ERROR to GET datalog -> DatalogRefused (review #6)', () async {
    datalog = 'ERROR';
    await expectLater(
      DatalogImporter(dev, db).downloadAndImport(unit: DoseUnit.uSvh),
      throwsA(isA<DatalogRefused>()),
    );
  });

  test('busy flag while downloading', () async {
    final imp = DatalogImporter(dev, db);
    final states = <bool>[];
    imp.addListener(() => states.add(imp.busy));
    await imp.downloadAndImport(unit: DoseUnit.uSvh);
    expect(states.first, isTrue);
    expect(imp.busy, isFalse);
  });

  test('importer attempts 1 does not retry', () async {
    var n = 0;
    t.handler = (r) {
      if (r.startsWith('GET datalog')) {
        n++;
        return 'OK time,tubePulseCount;;1,x';
      }
      return unit(r, datalog);
    };
    await expectLater(
      DatalogImporter(dev, db, attempts: 1)
          .downloadAndImport(unit: DoseUnit.uSvh),
      throwsA(anything),
    );
    expect(n, 1);
  });

  test('importer honours clockValidFrom and futureSlack', () async {
    // Records are from 2025-11; a clock-valid limit after them marks suspect.
    await DatalogImporter(dev, db, clockValidFrom: 1800000000)
        .downloadAndImport(unit: DoseUnit.uSvh);
    expect((await db.sessions()).every((s) => s.clockSuspect), isTrue);
    await db.close();
    db = await AppDatabase.open(path: inMemoryDatabasePath);
    // Phone clock before the records: zero slack marks them suspect,
    // a huge slack does not.
    DateTime early() => DateTime.utc(2025, 1, 1);
    await DatalogImporter(dev, db,
            clock: early, futureSlack: const Duration(days: 3650))
        .downloadAndImport(unit: DoseUnit.uSvh);
    expect((await db.sessions()).any((s) => s.clockSuspect), isFalse);
    await db.close();
    db = await AppDatabase.open(path: inMemoryDatabasePath);
    await DatalogImporter(dev, db, clock: early, futureSlack: Duration.zero)
        .downloadAndImport(unit: DoseUnit.uSvh);
    expect((await db.sessions()).every((s) => s.clockSuspect), isTrue);
  });
}
