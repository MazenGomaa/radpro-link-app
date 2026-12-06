import 'dart:math' as math;

/// Axis helpers for the session chart: round steps, short labels.

/// A 1/2/5 x 10^n step that splits [range] into about [ticks] parts.
double niceStep(double range, {int ticks = 5}) {
  if (range <= 0) return 1;
  final raw = range / ticks;
  final mag = math.pow(10, (math.log(raw) / math.ln10).floor()).toDouble();
  final f = raw / mag - 1e-9; // 0.2 / 0.1 = 2.0000000000000004
  final m = f <= 1 ? 1 : (f <= 2 ? 2 : (f <= 5 ? 5 : 10));
  return _clean(m * mag);
}

/// Axis top (a multiple of the step, at least [peak]) and the step.
(double, double) niceMax(double peak) {
  if (peak <= 0) return (1.0, 0.2);
  final step = niceStep(peak);
  return (_clean((peak / step).ceil() * step), step);
}

bool onStep(double v, double step) {
  final q = v / step;
  return (q - q.round()).abs() < 1e-6;
}

double _clean(double v) => double.parse(v.toStringAsPrecision(10));

String _trim(double v, int decimals) {
  var s = v.toStringAsFixed(decimals);
  if (s.contains('.')) s = s.replaceFirst(RegExp(r'\.?0+$'), '');
  return s;
}

/// 25, 2.5, 1.5k, 12k, 2.5M.
String compactNumber(double v) {
  final a = v.abs();
  if (a >= 1e6) return '${_trim(v / 1e6, 1)}M';
  if (a >= 1e3) return '${_trim(v / 1e3, 1)}k';
  return _trim(v, 1);
}

/// Two significant digits, no exponent: 0.073, 1.5, 146.
String compactDose(double v) {
  if (v == 0) return '0';
  if (v.abs() >= 100) return v.toStringAsFixed(0);
  return v.toStringAsPrecision(2);
}

const _timeSteps = [
  1, 2, 5, 10, 15, 30, // s
  60, 120, 300, 600, 900, 1800, // min
  3600, 7200, 10800, 21600, 43200, // h
  86400, 172800, 604800, // d
];

/// A round time step (ms) that splits [rangeMs] into at most about 4 parts.
int niceTimeStepMs(int rangeMs) {
  final want = rangeMs / 4 / 1000;
  for (final s in _timeSteps) {
    if (s >= want) return s * 1000;
  }
  return _timeSteps.last * 1000;
}
