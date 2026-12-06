import 'dart:async';

import '../debug/debug_log.dart';

/// Turns serial bytes into reply lines (without CRLF). Only lines starting
/// with `OK` or `ERROR` are emitted; anything else is logged as RX-DROP.
class LineFramer {
  final _controller = StreamController<String>.broadcast();
  final StringBuffer _buf = StringBuffer();
  bool _lastWasCr = false;

  Stream<String> get lines => _controller.stream;

  /// True while a line has started but its CRLF has not arrived yet.
  bool get hasPartial => _buf.isNotEmpty || _lastWasCr;

  void addBytes(List<int> bytes) {
    for (final b in bytes) {
      if (b == 0x0A && _lastWasCr) {
        _lastWasCr = false;
        _emit(_buf.toString());
        _buf.clear();
        continue;
      }
      if (_lastWasCr) {
        _buf.writeCharCode(0x0D);
        _lastWasCr = false;
      }
      if (b == 0x0D) {
        _lastWasCr = true;
      } else if (b == 0x0A) {
        // bare LF: also treat as line end
        _emit(_buf.toString());
        _buf.clear();
      } else {
        _buf.writeCharCode(b); // Latin-1
      }
    }
  }

  void _emit(String line) {
    if (line.startsWith('OK') || line.startsWith('ERROR')) {
      _controller.add(line);
    } else if (line.isNotEmpty) {
      final shown = line.length > 80 ? '${line.substring(0, 80)}...' : line;
      debugLog.add('RX-DROP', shown.codeUnits
          .map((c) => c < 0x20 || c > 0x7E ? '\\x${c.toRadixString(16).padLeft(2, '0')}' : String.fromCharCode(c))
          .join());
    }
  }

  void dispose() => _controller.close();
}
