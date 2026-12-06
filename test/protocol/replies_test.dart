import 'package:flutter_test/flutter_test.dart';
import 'package:radprolink/protocol/replies.dart';

void main() {
  test('parseReply', () {
    expect(parseReply('OK 1.421').value, '1.421');
    expect(parseReply('OK').ok, isTrue);
    expect(parseReply('OK').value, '');
    expect(parseReply('ERROR').ok, isFalse);
  });
  test('numeric parsers', () {
    expect(parseUInt32('4294967295'), 4294967295);
    expect(() => parseUInt32('-1'), throwsFormatException);
    expect(() => parseUInt32('4294967296'), throwsFormatException);
    expect(parseDecimal('142.857'), closeTo(142.857, 1e-9));
    expect(() => parseDecimal('abc'), throwsFormatException);
  });
  test('parseDeviceId', () {
    final d = parseDeviceId('UNI-T UT334A;Rad Pro 3.1.2test2/en;0a1b2c');
    expect([d.hardware, d.software, d.uid],
        ['UNI-T UT334A', 'Rad Pro 3.1.2test2/en', '0a1b2c']);
    expect(parseDeviceId('UNI-T UT334A;Rad Pro 3.1.2test2/en').uid, isNull);
  });
}
