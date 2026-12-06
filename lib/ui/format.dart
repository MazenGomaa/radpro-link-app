String two(int v) => v.toString().padLeft(2, '0');

/// Local `YYYY-MM-DD HH:mm` from ms since epoch.
String fmtDateTime(int ms) {
  final d = DateTime.fromMillisecondsSinceEpoch(ms);
  return '${d.year}-${two(d.month)}-${two(d.day)} ${two(d.hour)}:${two(d.minute)}';
}

/// Local `HH:mm:ss` from ms since epoch.
String fmtTime(int ms) {
  final d = DateTime.fromMillisecondsSinceEpoch(ms);
  return '${two(d.hour)}:${two(d.minute)}:${two(d.second)}';
}

/// Local `HH:mm` from ms since epoch.
String fmtHm(int ms) {
  final d = DateTime.fromMillisecondsSinceEpoch(ms);
  return '${two(d.hour)}:${two(d.minute)}';
}

/// `1 h 05 min`, `3 min 20 s`, `12 s`.
String fmtDuration(Duration d) {
  final h = d.inHours, m = d.inMinutes % 60, s = d.inSeconds % 60;
  if (h > 0) return '$h h ${two(m)} min';
  if (m > 0) return '$m min ${two(s)} s';
  return '$s s';
}

/// Unit clock (unix seconds, UTC) as `YYYY-MM-DD HH:mm:ss`, as stored.
String fmtDeviceTime(int s) {
  final d = DateTime.fromMillisecondsSinceEpoch(s * 1000, isUtc: true);
  return '${d.year}-${two(d.month)}-${two(d.day)} ${two(d.hour)}:${two(d.minute)}:${two(d.second)}';
}

const _wd = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _mo = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

/// Day heading for History: `Today`, `Yesterday`, `Tue 3 Nov 2026`.
String fmtDay(DateTime d, DateTime now) {
  final day = DateTime(d.year, d.month, d.day);
  final today = DateTime(now.year, now.month, now.day);
  final diff = today.difference(day).inHours;
  if (diff == 0) return 'Today';
  if (diff > 0 && diff <= 25) return 'Yesterday'; // 25: DST day
  return '${_wd[d.weekday - 1]} ${d.day} ${_mo[d.month - 1]} ${d.year}';
}

/// `25,643`.
String fmtCount(int v) {
  final s = v.abs().toString();
  final b = StringBuffer(v < 0 ? '-' : '');
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write(',');
    b.write(s[i]);
  }
  return b.toString();
}

/// `512 B`, `29.8 kB`.
String fmtBytes(int n) =>
    n < 1000 ? '$n B' : '${(n / 1000).toStringAsFixed(1)} kB';

/// Seconds as hours: `0 h`, `1.5 h`, `1,234 h`.
String fmtHours(int seconds) {
  final h = seconds / 3600;
  if (h == h.roundToDouble()) return '${fmtCount(h.round())} h';
  return h < 100 ? '${h.toStringAsFixed(1)} h' : '${fmtCount(h.round())} h';
}

/// Compact file-name stamp `YYYYMMDD-HHmmss` (local).
String fmtStamp(DateTime d) =>
    '${d.year}${two(d.month)}${two(d.day)}-${two(d.hour)}${two(d.minute)}${two(d.second)}';
