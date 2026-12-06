import '../model/models.dart';

String _num(double? v) {
  if (v == null) return '';
  var s = v.toStringAsFixed(6);
  s = s.replaceFirst(RegExp(r'0+$'), '');
  return s.endsWith('.') ? s.substring(0, s.length - 1) : s;
}

/// CSV (RFC 4180 line ends, `.` decimals). Phone time is UTC ISO 8601,
/// device_time is the unit's raw unix seconds. The dose-rate column is
/// left out for cpm-only sessions.
String sessionToCsv(Session s, List<Reading> r) {
  final withDose = s.doseUnit != DoseUnit.cpm;
  final sens = s.sensitivity;
  final doseCol = s.doseUnit == DoseUnit.uGyh
      ? 'dose_rate_uGy_h'
      : 'dose_rate_uSv_h';
  final b = StringBuffer()
    ..write('phone_time_iso,device_time,pulse_count,rate_cpm,')
    ..write(withDose ? '$doseCol,' : '')
    ..write('battery_v\r\n');
  for (final x in r) {
    final dose = (x.rateCpm != null && sens != null && sens > 0)
        ? x.rateCpm! / sens
        : null;
    b
      ..write(
        DateTime.fromMillisecondsSinceEpoch(
          x.tMs,
          isUtc: true,
        ).toIso8601String(),
      )
      ..write(',${x.deviceTime ?? ''},${x.pulseCount},${_num(x.rateCpm)},')
      ..write(withDose ? '${_num(dose)},' : '')
      ..write('${_num(x.batteryV)}\r\n');
  }
  return b.toString();
}
