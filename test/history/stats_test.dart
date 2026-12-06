import 'package:flutter_test/flutter_test.dart';
import 'package:radprolink/history/stats.dart';
import 'package:radprolink/model/models.dart';

Reading r({required int t, int? dev, required int pc, double? rate}) => Reading(
  sessionId: 1,
  tMs: t,
  deviceTime: dev,
  pulseCount: pc,
  rateCpm: rate,
);

Session s(DoseUnit unit, {double? sens = 150, int? endedAt}) => Session(
  id: 1,
  source: 'phone',
  startedAt: 0,
  endedAt: endedAt,
  doseUnit: unit,
  sensitivity: sens,
);

void main() {
  group('pulseDelta', () {
    test('normal', () => expect(pulseDelta(100, 250), 150));
    test('wrap at 2^32', () => expect(pulseDelta(4294967290, 5), 11));
    test('reset by SET tubePulseCount', () => expect(pulseDelta(1000, 10), -1));
  });

  group('rateBetween', () {
    test('uses device time', () {
      expect(
        rateBetween(r(t: 0, dev: 100, pc: 0), r(t: 60000, dev: 160, pc: 150)),
        150.0,
      );
    });
    test('phone time is used, not the unit clock (review #4)', () {
      // phone says 30 s, unit says 60 s (clock synced forward) -> 300 cpm
      expect(
        rateBetween(r(t: 0, dev: 100, pc: 0), r(t: 30000, dev: 160, pc: 150)),
        300.0,
      );
    });
    test('unit-clock jitter 0/2 s does not bias the average low', () {
      // polls 1 s apart by the phone; unit second deltas 0, 2, 0, 2
      final st = computeStats(s(DoseUnit.cpm), [
        r(t: 0, dev: 100, pc: 0),
        r(t: 1000, dev: 100, pc: 1),
        r(t: 2000, dev: 102, pc: 2),
        r(t: 3000, dev: 102, pc: 3),
        r(t: 4000, dev: 104, pc: 4),
      ]);
      expect(st.avgCpm, 60.0);
    });
    test('falls back to phone time when device time missing or equal', () {
      expect(rateBetween(r(t: 0, pc: 0), r(t: 30000, pc: 150)), 300.0);
      expect(
        rateBetween(r(t: 0, dev: 5, pc: 0), r(t: 30000, dev: 5, pc: 150)),
        300.0,
      );
    });
    test('reset gives null', () {
      expect(
        rateBetween(r(t: 0, dev: 100, pc: 1000), r(t: 60000, dev: 160, pc: 10)),
        isNull,
      );
    });
    test('dt <= 0 gives null', () {
      expect(rateBetween(r(t: 1000, pc: 0), r(t: 1000, pc: 10)), isNull);
    });
  });

  group('computeStats', () {
    final three = [
      r(t: 0, dev: 1000, pc: 0, rate: 140),
      r(t: 60000, dev: 1060, pc: 150, rate: 160),
      r(t: 120000, dev: 1120, pc: 300, rate: 150),
    ];
    test('uSv/h session', () {
      final st = computeStats(s(DoseUnit.uSvh, endedAt: 120000), three);
      expect(st.totalCounts, 300);
      expect(st.avgCpm, 150);
      expect(st.maxCpm, 160);
      expect(st.doseTotal, closeTo(0.0333, 1e-4));
      expect(st.duration, const Duration(minutes: 2));
    });
    test('cpm unit -> doseTotal null', () {
      expect(computeStats(s(DoseUnit.cpm), three).doseTotal, isNull);
    });
    test('missing sensitivity -> doseTotal null', () {
      expect(
        computeStats(s(DoseUnit.uGyh, sens: null), three).doseTotal,
        isNull,
      );
    });
    test(
      'reset interval is skipped, max from rateBetween when rate_cpm missing',
      () {
        final st = computeStats(s(DoseUnit.uSvh), [
          r(t: 0, dev: 0, pc: 0),
          r(t: 60000, dev: 60, pc: 120),
          r(t: 120000, dev: 120, pc: 5), // reset
          r(t: 180000, dev: 180, pc: 65),
        ]);
        expect(st.totalCounts, 180);
        expect(st.avgCpm, 90); // 180 counts over 2 valid minutes
        expect(st.maxCpm, 120);
      },
    );
    test('empty and single reading', () {
      final e = computeStats(s(DoseUnit.uSvh), []);
      expect([e.totalCounts, e.avgCpm, e.maxCpm], [0, null, null]);
      final one = computeStats(s(DoseUnit.uSvh), [r(t: 0, pc: 7, rate: 12)]);
      expect([one.totalCounts, one.avgCpm, one.maxCpm], [0, null, 12]);
    });
    test('open session duration runs to the last reading', () {
      expect(
        computeStats(s(DoseUnit.cpm), three).duration,
        const Duration(minutes: 2),
      );
    });
  });

  group('chartRates', () {
    test('one point per reading with a rate', () {
      final pts = chartRates([
        r(t: 0, dev: 0, pc: 0),
        r(t: 60000, dev: 60, pc: 120),
        r(t: 120000, dev: 120, pc: 240, rate: 99),
      ]);
      expect(pts.map((p) => [p.tMs, p.cpm]).toList(), [
        [60000, 120.0],
        [120000, 99.0],
      ]);
    });
    test('downsampled to maxPoints by bucket mean', () {
      final rs = [
        for (var i = 0; i < 1000; i++)
          r(t: i * 1000, pc: 0, rate: i.toDouble()),
      ];
      final pts = chartRates(rs, maxPoints: 100);
      expect(pts.length, 100);
      expect(pts.first.cpm, closeTo(4.5, 1e-9)); // mean of 0..9
      expect(pts.first.tMs, 4500);
    });
  });
}
