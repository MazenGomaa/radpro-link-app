import 'package:flutter_test/flutter_test.dart';
import 'package:radprolink/protocol/datalog.dart';

DatalogRecord rec(int t, int pc) => DatalogRecord(t, pc);

void main() {
  test('one session', () {
    expect(
      parseDatalog(
        'time,tubePulseCount;;1690000000,1542;1690000060,1618;1690000120,1693',
      ),
      [
        [rec(1690000000, 1542), rec(1690000060, 1618), rec(1690000120, 1693)],
      ],
    );
  });
  test(';; starts a new session', () {
    final s = parseDatalog('time,tubePulseCount;;1,5;2,6;;10,7');
    expect(s, [
      [rec(1, 5), rec(2, 6)],
      [rec(10, 7)],
    ]);
  });
  test('records before the first ;; form their own session', () {
    expect(parseDatalog('time,tubePulseCount;1,5;;2,6'), [
      [rec(1, 5)],
      [rec(2, 6)],
    ]);
  });
  test('empty log', () => expect(parseDatalog('time,tubePulseCount'), isEmpty));
  test('empty sessions dropped', () {
    expect(parseDatalog('time,tubePulseCount;;;;3,4'), [
      [rec(3, 4)],
    ]);
  });
  test('wrong field list', () {
    expect(() => parseDatalog('foo,bar;;1,2'), throwsFormatException);
  });
  test('bad record', () {
    expect(
      () => parseDatalog('time,tubePulseCount;;1,x'),
      throwsFormatException,
    );
    expect(
      () => parseDatalog('time,tubePulseCount;;12'),
      throwsFormatException,
    );
  });
  test('values above uint32 (lost separator) are bad records', () {
    // Seen on the test phone: bytes lost mid-stream merged two records.
    expect(
      () => parseDatalog('time,tubePulseCount;;1767290919,9063556532'),
      throwsFormatException,
    );
    expect(
      () => parseDatalog('time,tubePulseCount;;17672909199,1'),
      throwsFormatException,
    );
  });

  group('splitAtClockSteps', () {
    const r = DatalogRecord.new;
    test('no step: unchanged', () {
      expect(splitAtClockSteps([r(10, 1), r(70, 2), r(70, 3)]), [
        [r(10, 1), r(70, 2), r(70, 3)],
      ]);
    });
    test('clock set back inside a session: split there', () {
      expect(
        splitAtClockSteps([r(1000, 1), r(1060, 2), r(500, 3), r(560, 4)]),
        [
          [r(1000, 1), r(1060, 2)],
          [r(500, 3), r(560, 4)],
        ],
      );
    });
    test('clock set forward far (sync after an RTC reset): split there', () {
      // 1 min logging in 2000, then Sync jumps to 2026 (review #3)
      expect(
        splitAtClockSteps([
          r(946684800, 1),
          r(946684860, 2),
          r(946684920, 3),
          r(1793860000, 4),
          r(1793860060, 5),
        ]),
        [
          [r(946684800, 1), r(946684860, 2), r(946684920, 3)],
          [r(1793860000, 4), r(1793860060, 5)],
        ],
      );
    });
    test('normal gaps of a 60 min log are not split', () {
      final recs = [for (var i = 0; i < 5; i++) r(1793860000 + i * 3600, i)];
      expect(splitAtClockSteps(recs), [recs]);
    });
    test('small forward sync (seconds) is not split', () {
      expect(splitAtClockSteps([r(100, 1), r(101, 2), r(140, 3), r(141, 4)]), [
        [r(100, 1), r(101, 2), r(140, 3), r(141, 4)],
      ]);
    });
    test('empty', () => expect(splitAtClockSteps([]), isEmpty));
  });
}
