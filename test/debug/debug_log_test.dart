import 'package:flutter_test/flutter_test.dart';
import 'package:radprolink/debug/debug_log.dart';

void main() {
  fileNameTests();
  test('ring buffer keeps the newest lines', () {
    final l = DebugLog(capacity: 3);
    for (var i = 1; i <= 5; i++) {
      l.add('T', 'line$i');
    }
    expect(l.lines.length, 3);
    expect(l.lines.first, endsWith('T line3'));
  });
  test('capacity change trims immediately', () {
    final l = DebugLog(capacity: 10);
    for (var i = 1; i <= 8; i++) {
      l.add('T', 'line$i');
    }
    var notified = 0;
    l.addListener(() => notified++);
    l.capacity = 3;
    expect(l.lines.length, 3);
    expect(l.lines.first, endsWith('T line6'));
    expect(notified, 1);
  });
  test('line format', () {
    final l = DebugLog();
    l.add('TX', 'GET deviceId');
    expect(l.lines.single, matches(RegExp(r'^\d\d:\d\d:\d\d\.\d{3} TX GET deviceId$')));
  });
  test('exportText joins lines; clear empties', () {
    final l = DebugLog();
    l.add('A', '1');
    l.add('A', '2');
    expect(l.exportText().split('\n').length, 2);
    l.clear();
    expect(l.lines, isEmpty);
  });
}

void fileNameTests() {
  test('log file name is timestamped .txt', () {
    expect(debugLogFileName(DateTime(2026, 11, 4, 20, 40, 29)),
        'radprolink-log-20261104-204029.txt');
  });
}
