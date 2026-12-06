import 'package:flutter_test/flutter_test.dart';
import 'package:radprolink/history/grouping.dart';
import 'package:radprolink/model/models.dart';

Session s(DateTime t, {bool suspect = false}) => Session(
  source: 'device',
  startedAt: t.millisecondsSinceEpoch,
  doseUnit: DoseUnit.uSvh,
  clockSuspect: suspect,
);

void main() {
  test('day groups newest first, wrong-clock sessions last', () {
    final now = DateTime(2026, 11, 5, 9);
    final list = [
      s(DateTime(2102, 10, 8), suspect: true), // sorts first by date
      s(DateTime(2026, 11, 5, 4)),
      s(DateTime(2026, 11, 4, 22)),
      s(DateTime(2026, 11, 4, 9)),
      s(DateTime(2003, 1, 1), suspect: true),
    ];
    final g = groupSessions(list, now);
    expect(g.map((e) => e.heading), ['Today', 'Yesterday', 'Unknown date']);
    expect(g.map((e) => e.sessions.length), [1, 2, 2]);
    expect(g.last.unknownDate, isTrue);
    expect(g.first.unknownDate, isFalse);
  });

  test('empty', () => expect(groupSessions([], DateTime(2026)), isEmpty));
}
