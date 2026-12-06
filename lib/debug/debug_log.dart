import 'package:flutter/foundation.dart';

/// In-memory ring buffer of debug lines: `HH:mm:ss.SSS <tag> <text>`.
class DebugLog extends ChangeNotifier {
  DebugLog({this._capacity = 2000, DateTime Function()? clock})
      : _clock = clock ?? DateTime.now;

  int _capacity;
  int get capacity => _capacity;

  /// Changing the length trims the log at once.
  set capacity(int v) {
    _capacity = v;
    if (_lines.length > v) {
      _lines.removeRange(0, _lines.length - v);
      notifyListeners();
    }
  }
  final DateTime Function() _clock;
  final List<String> _lines = [];

  List<String> get lines => List.unmodifiable(_lines);

  void add(String tag, String text) {
    final t = _clock();
    String two(int n) => n.toString().padLeft(2, '0');
    final ts = '${two(t.hour)}:${two(t.minute)}:${two(t.second)}.'
        '${t.millisecond.toString().padLeft(3, '0')}';
    _lines.add('$ts $tag $text');
    while (_lines.length > _capacity) {
      _lines.removeAt(0);
    }
    notifyListeners();
  }

  String exportText() => _lines.join('\n');

  void clear() {
    _lines.clear();
    notifyListeners();
  }
}

final DebugLog debugLog = DebugLog();

/// Default file name when saving the log, e.g. radprolink-log-20261104-204029.txt
String debugLogFileName(DateTime t) {
  String two(int n) => n.toString().padLeft(2, '0');
  return 'radprolink-log-${t.year}${two(t.month)}${two(t.day)}-'
      '${two(t.hour)}${two(t.minute)}${two(t.second)}.txt';
}
