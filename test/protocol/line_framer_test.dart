import 'package:flutter_test/flutter_test.dart';
import 'package:radprolink/protocol/line_framer.dart';

void main() {
  test('splits on CRLF across chunks', () async {
    final f = LineFramer();
    final out = <String>[];
    f.lines.listen(out.add);
    f.addBytes('OK 14'.codeUnits);
    f.addBytes('2.857\r\nOK 15'.codeUnits);
    f.addBytes('00\r\n'.codeUnits);
    await pumpEventQueue();
    expect(out, ['OK 142.857', 'OK 1500']);
  });

  test('drops noise lines, keeps replies', () async {
    final f = LineFramer();
    final out = <String>[];
    f.lines.listen(out.add);
    f.addBytes([0xFF, 0x00, 0x13, 0x0D, 0x0A, ...'ERROR\r\n'.codeUnits]);
    await pumpEventQueue();
    expect(out, ['ERROR']);
  });

  test('handles a 200 kB single line', () async {
    final f = LineFramer();
    final out = <String>[];
    f.lines.listen(out.add);
    final sb = StringBuffer('OK time,tubePulseCount');
    for (var i = 0; i < 10000; i++) {
      sb.write(';1690000000,1542');
    }
    final line = sb.toString();
    final bytes = '$line\r\n'.codeUnits;
    for (var i = 0; i < bytes.length; i += 1000) {
      f.addBytes(bytes.sublist(i, i + 1000 > bytes.length ? bytes.length : i + 1000));
    }
    await pumpEventQueue();
    expect(out.length, 1);
    expect(out.first.length, line.length);
  });

  test('hasPartial is true between a partial line and its CRLF', () {
    final f = LineFramer();
    expect(f.hasPartial, isFalse);
    f.addBytes('OK UNI-T;'.codeUnits);
    expect(f.hasPartial, isTrue);
    f.addBytes([13, 10]);
    expect(f.hasPartial, isFalse);
  });
}
