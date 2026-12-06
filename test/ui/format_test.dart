import 'package:flutter_test/flutter_test.dart';
import 'package:radprolink/ui/format.dart';

void main() {
  test('fmtDay: Today, Yesterday, else weekday day month year', () {
    final now = DateTime(2026, 11, 5, 4, 30);
    expect(fmtDay(DateTime(2026, 11, 5, 0, 1), now), 'Today');
    expect(fmtDay(DateTime(2026, 11, 4, 23, 59), now), 'Yesterday');
    expect(fmtDay(DateTime(2026, 11, 3, 12), now), 'Tue 3 Nov 2026');
  });

  test('fmtBytes', () {
    expect(fmtBytes(512), '512 B');
    expect(fmtBytes(29781), '29.8 kB');
  });

  test('fmtHours from seconds', () {
    expect(fmtHours(0), '0 h');
    expect(fmtHours(4442400), '1,234 h');
    expect(fmtHours(5400), '1.5 h');
  });

  test('fmtCount groups thousands', () {
    expect(fmtCount(25643), '25,643');
    expect(fmtCount(999), '999');
    expect(fmtCount(4294967295), '4,294,967,295');
  });
}
