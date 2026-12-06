import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:radprolink/data/app_database.dart';
import 'package:radprolink/device/reading_source.dart';
import 'package:radprolink/logging/background_service.dart';
import 'package:radprolink/logging/log_recorder.dart';
import 'package:radprolink/model/models.dart';
import 'package:radprolink/protocol/replies.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class FakeSource implements ReadingSource {
  final StreamController<LiveReading> ctrl =
      StreamController<LiveReading>.broadcast();
  @override
  double? sensitivity = 68.27;
  @override
  DeviceInfo? info = const DeviceInfo('UNI-T UT334A', 'Rad Pro', 'uid123');
  @override
  Stream<LiveReading> get readings => ctrl.stream;
}

class FakeBackground implements BackgroundService {
  final List<String> calls = [];
  @override
  Future<void> start(String text) async => calls.add('start:$text');
  @override
  Future<void> update(String text) async => calls.add('update:$text');
  @override
  Future<void> stop() async => calls.add('stop');
}

LiveReading live(DateTime phone, int pulses, {int? dev}) => LiveReading(
  phoneTime: phone,
  deviceTime: dev,
  rateCpm: 6.5,
  pulseCount: pulses,
  batteryV: 4.19,
);

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  late AppDatabase db;
  late FakeSource src;
  late FakeBackground bg;
  late LogRecorder rec;

  setUp(() async {
    db = await AppDatabase.open(path: inMemoryDatabasePath);
    src = FakeSource();
    bg = FakeBackground();
    rec = LogRecorder(src, db, bg);
  });

  tearDown(() async {
    rec.dispose();
    await db.close();
  });

  test('recorder writes one row per LiveReading with the chosen unit and sensitivity', () async {
    await rec.start(DoseUnit.uGyh);
    expect(rec.recording, isTrue);
    expect(rec.unit, DoseUnit.uGyh);
    final t0 = DateTime(2026, 11, 4, 12);
    for (var i = 0; i < 3; i++) {
      src.ctrl.add(
        live(t0.add(Duration(seconds: i)), 100 + i, dev: 1793800000 + i),
      );
    }
    await pumpEventQueue();
    await rec.flush();
    final s = (await db.sessions()).single;
    expect(s.doseUnit, DoseUnit.uGyh);
    expect(s.sensitivity, 68.27);
    expect(s.deviceUid, 'uid123');
    expect(s.source, 'phone');
    expect((await db.readings(s.id!)).length, 3);
    expect(rec.readingCount, 3);
    await rec.stop();
    expect(rec.recording, isFalse);
    expect((await db.sessions()).single.endedAt, isNotNull);
  });

  test(
    'phone session timestamps use phone time even if device time < 2020',
    () async {
      await rec.start(DoseUnit.cpm);
      final phone = DateTime(2026, 11, 4, 12, 30);
      src.ctrl.add(live(phone, 5, dev: 5)); // unit clock 1970
      await pumpEventQueue();
      await rec.flush();
      final s = (await db.sessions()).single;
      final row = (await db.readings(s.id!)).single;
      expect(row.tMs, phone.millisecondsSinceEpoch);
      expect(row.deviceTime, 5); // stored raw
      expect(s.clockSuspect, isFalse);
      await rec.stop();
    },
  );

  test(
    'background service started on start, updated with count, stopped on stop',
    () async {
      await rec.start(DoseUnit.cpm);
      expect(bg.calls.first, startsWith('start:'));
      src.ctrl.add(live(DateTime(2026, 11, 4, 12), 1));
      await pumpEventQueue();
      await rec.flush();
      expect(
        bg.calls.any(
          (c) => c.startsWith('update:') && c.contains('1 readings'),
        ),
        isTrue,
      );
      await rec.stop();
      expect(bg.calls.last, 'stop');
    },
  );

  test(
    'readings arriving while not recording are ignored; stop is idempotent',
    () async {
      src.ctrl.add(live(DateTime(2026, 11, 4, 12), 1));
      await pumpEventQueue();
      await rec.flush();
      expect(await db.sessions(), isEmpty);
      await rec.stop();
      expect(bg.calls, isEmpty);
    },
  );

  test('no readings -> notification says unit not connected, then recovers (review #7)', () async {
    final r2 = LogRecorder(
      src,
      db,
      bg,
      staleAfter: const Duration(milliseconds: 50),
    );
    await r2.start(DoseUnit.cpm);
    await Future<void>.delayed(const Duration(milliseconds: 80));
    expect(r2.waitingForUnit, isTrue);
    expect(bg.calls.last, contains('unit not connected'));
    src.ctrl.add(live(DateTime(2026, 11, 4, 12), 1));
    await pumpEventQueue();
    await r2.flush();
    expect(r2.waitingForUnit, isFalse);
    expect(bg.calls.last, 'update:Rad Pro Link: logging, 1 readings');
    await r2.stop();
    r2.dispose();
  });

  test('a gap in readings (disconnect) keeps the same session', () async {
    await rec.start(DoseUnit.uSvh);
    src.ctrl.add(live(DateTime(2026, 11, 4, 12, 0, 0), 1));
    await pumpEventQueue();
    src.ctrl.add(live(DateTime(2026, 11, 4, 12, 5, 0), 2)); // 5 min later
    await pumpEventQueue();
    await rec.flush();
    expect((await db.sessions()).length, 1);
    expect((await db.readings((await db.sessions()).single.id!)).length, 2);
    await rec.stop();
  });
}
