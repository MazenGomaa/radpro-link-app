import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:typed_data';

import '../debug/debug_log.dart';
import '../protocol/line_framer.dart';
import '../protocol/replies.dart';
import 'serial_transport.dart';

class RadProTimeout implements Exception {
  RadProTimeout(this.command);
  final String command;
  @override
  String toString() => 'RadProTimeout($command)';
}

class RadProClosed implements Exception {
  @override
  String toString() => 'RadProClosed';
}

class _Pending {
  _Pending(this.command, this.onProgress);
  final String command;
  final void Function(int received)? onProgress;
  int received = 0;
  final Completer<RadProReply> completer = Completer<RadProReply>();
}

/// Serialises requests: one in flight, replies matched in order.
/// The timeout restarts whenever any byte arrives.
class RadProClient {
  RadProClient(
    this._transport, {
    this.inactivityTimeout = const Duration(seconds: 3),
    this.settleAfterTimeout = const Duration(seconds: 1),
    this.kickAfter = const Duration(milliseconds: 500),
    this.kickCommand = 'GET devicePower',
    this.kickCollect = const Duration(milliseconds: 100),
    this.kickSettle = const Duration(milliseconds: 200),
    this.kickEnabled = true,
    this.maxKicks = 20,
  }) {
    _inputSub = _transport.input.listen(
      _onBytes,
      onDone: _onDone,
      onError: (Object e) {
        debugLog.add('ERR', 'input error: $e');
        _onDone();
      },
    );
    _lineSub = _framer.lines.listen(_onLine);
  }

  final SerialTransport _transport;
  final Duration inactivityTimeout;

  /// After a timeout the next request is held back this long and any line
  /// arriving meanwhile is dropped: replies carry no request id, so a late
  /// reply would otherwise be matched to the next request.
  final Duration settleAfterTimeout;

  /// CH340 quirk: the chip sends no zero-length packet, so a reply whose length
  /// is an exact multiple of the 32-byte packet size (GET deviceId is 64 bytes;
  /// about 1 in 32 datalog downloads) is held back by Android until the unit
  /// sends something else. After [kickAfter] of silence we send [kickCommand]
  /// (a cheap query with a short reply) to flush it. Lines then arrive as
  /// [real reply, kick reply]; a lone line is only the kick reply (the original
  /// was lost) and fails the request.
  ///
  /// The kick repeats after every [kickAfter] of silence (up to [maxKicks])
  /// until a line arrives: the unit ignores a kick while it is still sending a
  /// long reply (GET datalog), and the stuck tail comes only at the end.
  final Duration kickAfter;
  final int maxKicks;

  /// False for devices without the CH340 quirk: no kick is ever sent, a silent
  /// request just times out.
  final bool kickEnabled;
  final String kickCommand;
  final Duration kickCollect;

  /// After a kicked request ends, lines are dropped for this long.
  final Duration kickSettle;

  /// Whether [line] looks like the kick's own reply. For another kick command
  /// the reply is not known, only that it is short: a reply the CH340 holds
  /// back is at least 32 bytes (30 without CRLF).
  bool _isKickReply(String line) => kickCommand == 'GET devicePower'
      ? line == 'OK 0' || line == 'OK 1'
      : line.length < 30;
  final LineFramer _framer = LineFramer();
  final Queue<_Pending> _queue = Queue<_Pending>();
  final Completer<void> _closed = Completer<void>();
  late final StreamSubscription<Uint8List> _inputSub;
  late final StreamSubscription<String> _lineSub;
  _Pending? _inFlight;
  Timer? _timer;
  bool _isClosed = false;
  bool _settling = false;
  Timer? _settleTimer;
  Timer? _kickTimer;
  Timer? _collectTimer;
  bool _kicked = false;
  int _kicks = 0;
  bool _bytesSinceKick = false;
  final List<String> _kickLines = [];

  bool get busy => _inFlight != null || _queue.isNotEmpty;

  /// Completes when the link is gone (unplug or dispose).
  Future<void> get closed => _closed.future;

  /// [onProgress] gets the running byte count received while this request is
  /// in flight (for long replies such as GET datalog).
  Future<RadProReply> request(
    String command, {
    void Function(int received)? onProgress,
  }) {
    if (_isClosed) return Future.error(RadProClosed());
    final p = _Pending(command, onProgress);
    _queue.add(p);
    _pump();
    return p.completer.future;
  }

  void _pump() {
    if (_inFlight != null || _queue.isEmpty || _isClosed || _settling) return;
    final p = _queue.removeFirst();
    _inFlight = p;
    debugLog.add('TX', p.command);
    _restartTimer();
    _kicked = false;
    _kicks = 0;
    _kickLines.clear();
    _restartKickTimer();
    _transport
        .write(Uint8List.fromList(latin1.encode('${p.command}\r\n')))
        .catchError((Object e) {
          debugLog.add('ERR', 'write failed: $e');
          _failAll(RadProClosed());
        });
  }

  void _restartTimer() {
    _timer?.cancel();
    _timer = Timer(inactivityTimeout, _onTimeout);
  }

  void _restartKickTimer() {
    _kickTimer?.cancel();
    // Once a line came after a kick we are collecting, not kicking. A new kick
    // only after bytes arrived since the last one (the unit is still sending);
    // a silent unit gets a single kick.
    final collecting = _kickLines.isNotEmpty;
    final silentAfterKick = _kicked && !_bytesSinceKick;
    if (!kickEnabled ||
        collecting ||
        silentAfterKick ||
        _kicks >= maxKicks ||
        _inFlight == null) {
      return;
    }
    _kickTimer = Timer(kickAfter, _sendKick);
  }

  void _sendKick() {
    final p = _inFlight;
    if (p == null || _kickLines.isNotEmpty || _isClosed) return;
    _kicked = true;
    _kicks++;
    _bytesSinceKick = false;
    debugLog.add(
      'KICK',
      'no reply to "${p.command}" for ${kickAfter.inMilliseconds} ms, sending $kickCommand (kick $_kicks)',
    );
    _transport
        .write(Uint8List.fromList([...latin1.encode(kickCommand), 13, 10]))
        .catchError((Object e) {
          debugLog.add('ERR', 'kick write failed: $e');
          _failAll(RadProClosed());
        });
  }

  void _finishKick() {
    final p = _inFlight;
    final lines = List<String>.of(_kickLines);
    final kicks = _kicks;
    _kickLines.clear();
    _kicked = false;
    _kicks = 0;
    _kickTimer?.cancel();
    _collectTimer?.cancel();
    if (p == null || lines.isEmpty) return;
    _timer?.cancel();
    _inFlight = null;
    // The real reply is the first line that is not a kick reply; if all look
    // like kick replies, it is the first only when there is one more line
    // than kicks sent (e.g. the request was itself GET devicePower).
    final real =
        lines.where((l) => !_isKickReply(l)).firstOrNull ??
        (lines.length > kicks ? lines.first : null);
    if (real != null) {
      debugLog.add(
        'RX-KICK',
        lines.length == 1
            ? 'single line is not a kick reply, taken as the answer'
            : 'flushed ${lines.length} lines after $kicks kick(s), kick replies dropped',
      );
      try {
        p.completer.complete(parseReply(real));
      } catch (e) {
        p.completer.completeError(e);
      }
    } else {
      debugLog.add(
        'ERR',
        'only the kick reply came back: no reply to "${p.command}"',
      );
      p.completer.completeError(RadProTimeout(p.command));
    }
    // A kick reply may still be on its way (the unit answered a kick after
    // the collect window): hold the next request briefly and drop such lines.
    _settling = true;
    _settleTimer?.cancel();
    _settleTimer = Timer(kickSettle, () {
      _settling = false;
      _pump();
    });
  }

  void _onTimeout() {
    final p = _inFlight;
    if (p == null) return;
    _inFlight = null;
    _kicked = false;
    _kicks = 0;
    _kickLines.clear();
    _kickTimer?.cancel();
    _collectTimer?.cancel();
    debugLog.add('ERR', 'timeout waiting for reply to "${p.command}"');
    p.completer.completeError(RadProTimeout(p.command));
    _settling = true;
    _settleTimer = Timer(settleAfterTimeout, () {
      _settling = false;
      _pump();
    });
  }

  void _onBytes(Uint8List bytes) {
    final inFlight = _inFlight;
    if (inFlight != null) {
      _restartTimer();
      _bytesSinceKick = true;
      _restartKickTimer();
      final onProgress = inFlight.onProgress;
      if (onProgress != null) {
        inFlight.received += bytes.length;
        onProgress(inFlight.received);
      }
    }
    // Diagnostics: log chunks that do not end a line, and chunks that continue one.
    if (bytes.isNotEmpty && (bytes.last != 10 || _framer.hasPartial)) {
      final text = String.fromCharCodes(
        bytes.map((b) => (b < 0x20 || b > 0x7E) ? 0x2E : b).take(80),
      );
      debugLog.add('RX-PART', '${bytes.length} bytes: $text');
    }
    _framer.addBytes(bytes);
  }

  void _onLine(String line) {
    final shown = line.length > 200
        ? '${line.substring(0, 200)}... (${line.length} chars)'
        : line;
    if (_settling) {
      debugLog.add('RX-LATE', shown);
      return;
    }
    final p = _inFlight;
    if (p == null) {
      debugLog.add('RX-UNSOLICITED', shown);
      return;
    }
    if (_kicked) {
      debugLog.add('RX', shown);
      _kickLines.add(line);
      _kickTimer?.cancel();
      _collectTimer?.cancel();
      _collectTimer = Timer(kickCollect, _finishKick);
      return;
    }
    debugLog.add('RX', shown);
    _timer?.cancel();
    _kickTimer?.cancel();
    _inFlight = null;
    try {
      p.completer.complete(parseReply(line));
    } catch (e) {
      p.completer.completeError(e);
    }
    _pump();
  }

  void _onDone() {
    debugLog.add('USB', 'input closed');
    _failAll(RadProClosed());
  }

  void _failAll(Object error) {
    if (_isClosed) return;
    _isClosed = true;
    _timer?.cancel();
    _settleTimer?.cancel();
    _kickTimer?.cancel();
    _collectTimer?.cancel();
    final p = _inFlight;
    _inFlight = null;
    p?.completer.completeError(error);
    while (_queue.isNotEmpty) {
      _queue.removeFirst().completer.completeError(error);
    }
    if (!_closed.isCompleted) _closed.complete();
  }

  void dispose() {
    _failAll(RadProClosed());
    _inputSub.cancel();
    _lineSub.cancel();
    _framer.dispose();
  }
}
