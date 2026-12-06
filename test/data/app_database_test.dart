import 'package:flutter_test/flutter_test.dart';
import 'package:radprolink/data/app_database.dart';
import 'package:radprolink/history/stats.dart';
import 'package:radprolink/model/models.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Reading r(int sessionId, int t, {int? dev, int pc = 0}) => Reading(
  sessionId: sessionId,
  tMs: t,
  deviceTime: dev,
  pulseCount: pc,
  rateCpm: 1.5,
  batteryV: 4.1,
);

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  Future<AppDatabase> openDb() => AppDatabase.open(path: inMemoryDatabasePath);

  test('create session, add readings, read back in t_ms order', () async {
    final db = await openDb();
    final id = await db.createSession(
      Session(
        source: 'phone',
        startedAt: 1000,
        doseUnit: DoseUnit.uGyh,
        sensitivity: 68.27,
        deviceUid: 'abc',
      ),
    );
    await db.addReading(r(id, 3000, pc: 3));
    await db.addReading(r(id, 1000, pc: 1));
    await db.addReading(r(id, 2000, pc: 2));
    final rows = await db.readings(id);
    expect(rows.map((e) => e.tMs), [1000, 2000, 3000]);
    expect(rows.map((e) => e.pulseCount), [1, 2, 3]);
    final s = (await db.sessions()).single;
    expect(s.id, id);
    expect(s.source, 'phone');
    expect(s.doseUnit, DoseUnit.uGyh);
    expect(s.sensitivity, 68.27);
    expect(s.deviceUid, 'abc');
    expect(s.endedAt, isNull);
    expect(s.clockSuspect, isFalse);
    await db.close();
  });

  test('sessionSummaries: count and average match computeStats', () async {
    final db = await openDb();
    final s = Session(
      source: 'device',
      startedAt: 0,
      doseUnit: DoseUnit.uSvh,
      sensitivity: 68.27,
    );
    final a = await db.createSession(s);
    final b = await db.createSession(s);
    await db.createSession(s); // no readings
    // a: device times, a counter reset, a wrap, phone-time fallback
    final ra = [
      r(a, 0, dev: 100, pc: 10),
      r(a, 60000, dev: 160, pc: 70),
      r(a, 120000, dev: 220, pc: 5), // reset -> skipped
      r(a, 180000, dev: 280, pc: 35),
      r(a, 240000, dev: 400, pc: 95), // unit clock stepped: phone time used
      r(a, 300000, pc: 0xFFFFFFF0),
      r(a, 360000, pc: 0x10), // wrap: 32 pulses
    ];
    for (final x in ra) {
      await db.addReading(x);
    }
    await db.addReading(r(b, 5000, pc: 1));
    final sum = await db.sessionSummaries();
    final want = computeStats(s, await db.readings(a));
    expect(sum[a]!.readings, 7);
    expect(sum[a]!.avgCpm, closeTo(want.avgCpm!, 1e-9));
    expect(sum[a]!.avgCpm, closeTo(45.5, 1e-9)); // 182 pulses over 4 min
    expect(sum[b]!.readings, 1);
    expect(sum[b]!.avgCpm, isNull);
    expect(sum.length, 2);
    // the fallback for SQLite < 3.25 gives the same numbers
    final alt = await db.sessionSummariesNoWindow();
    expect(alt.length, 2);
    expect(alt[a]!.readings, 7);
    expect(alt[a]!.avgCpm, closeTo(want.avgCpm!, 1e-9));
    expect(alt[b]!.avgCpm, isNull);
    await db.close();
  });

  test('endSession sets ended_at', () async {
    final db = await openDb();
    final id = await db.createSession(
      Session(source: 'phone', startedAt: 1000, doseUnit: DoseUnit.cpm),
    );
    await db.endSession(id, 5000);
    expect((await db.sessions()).single.endedAt, 5000);
    await db.close();
  });

  test('closeDanglingSessions sets ended_at to last reading time', () async {
    final db = await openDb();
    final a = await db.createSession(
      Session(source: 'phone', startedAt: 500, doseUnit: DoseUnit.cpm),
    );
    await db.addReading(r(a, 1000));
    await db.addReading(r(a, 2000));
    final b = await db.createSession(
      Session(source: 'phone', startedAt: 9000, doseUnit: DoseUnit.cpm),
    );
    final done = await db.createSession(
      Session(
        source: 'phone',
        startedAt: 100,
        endedAt: 200,
        doseUnit: DoseUnit.cpm,
      ),
    );
    expect(await db.closeDanglingSessions(), 2);
    final byId = {for (final s in await db.sessions()) s.id: s};
    expect(byId[a]!.endedAt, 2000);
    expect(byId[b]!.endedAt, 9000); // no readings: started_at
    expect(byId[done]!.endedAt, 200); // untouched
    expect(await db.closeDanglingSessions(), 0);
    await db.close();
  });

  test('deleteSession removes its readings', () async {
    final db = await openDb();
    final id = await db.createSession(
      Session(source: 'phone', startedAt: 1, doseUnit: DoseUnit.cpm),
    );
    await db.addReading(r(id, 1));
    await db.deleteSession(id);
    expect(await db.sessions(), isEmpty);
    expect(await db.readings(id), isEmpty);
    await db.close();
  });
}
