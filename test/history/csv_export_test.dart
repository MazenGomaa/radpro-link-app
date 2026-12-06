import 'package:flutter_test/flutter_test.dart';
import 'package:radprolink/history/csv_export.dart';
import 'package:radprolink/model/models.dart';

Session s(DoseUnit unit) => Session(
  id: 1,
  source: 'phone',
  startedAt: 0,
  doseUnit: unit,
  sensitivity: 68.27,
);

final rows = [
  Reading(
    sessionId: 1,
    tMs: 1762257600000,
    deviceTime: 1762257600,
    pulseCount: 10,
    rateCpm: 13.654,
    batteryV: 4.18,
  ),
  Reading(sessionId: 1, tMs: 1762257601000, pulseCount: 11),
];

void main() {
  test('uSv/h: header and rows', () {
    final lines = sessionToCsv(
      s(DoseUnit.uSvh),
      rows,
    ).trimRight().split('\r\n');
    expect(lines, [
      'phone_time_iso,device_time,pulse_count,rate_cpm,dose_rate_uSv_h,battery_v',
      '2025-11-04T12:00:00.000Z,1762257600,10,13.654,0.2,4.18',
      '2025-11-04T12:00:01.000Z,,11,,,',
    ]);
  });
  test('uGy/h header', () {
    expect(
      sessionToCsv(s(DoseUnit.uGyh), rows).split('\r\n').first,
      'phone_time_iso,device_time,pulse_count,rate_cpm,dose_rate_uGy_h,battery_v',
    );
  });
  test('cpm only: 5 columns', () {
    final lines = sessionToCsv(s(DoseUnit.cpm), rows).trimRight().split('\r\n');
    expect(
      lines.first,
      'phone_time_iso,device_time,pulse_count,rate_cpm,battery_v',
    );
    expect(lines.length, 3);
    expect(lines.every((l) => l.split(',').length == 5), isTrue);
  });
}
