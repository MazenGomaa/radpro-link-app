import 'dart:async';

import 'package:flutter/foundation.dart';

import '../data/app_database.dart';
import '../debug/debug_log.dart';
import '../device/reading_source.dart';
import '../model/models.dart';
import 'background_service.dart';

/// Records the live readings of one session into SQLite while the app (kept
/// alive by [BackgroundService]) is running.
class LogRecorder extends ChangeNotifier {
  LogRecorder(
    this._source,
    this._db,
    this._background, {
    DateTime Function()? clock,
    this.staleAfter = const Duration(seconds: 5),
  }) : _clock = clock ?? DateTime.now;

  /// No reading for this long while logging: the notification says the unit
  /// is not connected (instead of a count that silently stops).
  Duration staleAfter;
  Timer? _staleTimer;
  bool _stale = false;

  final ReadingSource _source;
  final AppDatabase _db;
  final BackgroundService _background;
  final DateTime Function() _clock;

  StreamSubscription<LiveReading>? _sub;
  Future<void> _chain = Future<void>.value();
  bool _recording = false;
  int? _sessionId;
  DoseUnit? _unit;
  int _count = 0;
  int? _lastReadingMs;

  bool get recording => _recording;
  int? get sessionId => _sessionId;
  DoseUnit? get unit => _unit;
  int get readingCount => _count;

  /// Phone time (ms) the current session started; null when not recording.
  int? get startedAtMs => _recording ? _startedAt : null;
  int? _startedAt;

  String _text() => _stale
      ? 'Rad Pro Link: logging, unit not connected ($_count readings)'
      : 'Rad Pro Link: logging, $_count readings';

  /// True while logging but no reading came for [staleAfter].
  bool get waitingForUnit => _recording && _stale;

  void _armStale() {
    _staleTimer?.cancel();
    _staleTimer = Timer(staleAfter, () {
      if (!_recording) return;
      _stale = true;
      debugLog.add('LOG', 'no reading for ${staleAfter.inSeconds} s');
      _background.update(_text());
      notifyListeners();
    });
  }

  Future<void> start(DoseUnit unit) async {
    if (_recording) return;
    final now = _clock().millisecondsSinceEpoch;
    _sessionId = await _db.createSession(
      Session(
        source: 'phone',
        startedAt: now,
        doseUnit: unit,
        sensitivity: _source.sensitivity,
        deviceUid: _source.info?.uid,
      ),
    );
    _unit = unit;
    _startedAt = now;
    _count = 0;
    _lastReadingMs = null;
    _recording = true;
    _stale = false;
    debugLog.add('LOG', 'session $_sessionId started (${unit.name})');
    _sub = _source.readings.listen(_onReading);
    _armStale();
    await _background.start(_text());
    notifyListeners();
  }

  void _onReading(LiveReading r) {
    final id = _sessionId;
    if (!_recording || id == null) return;
    _armStale();
    final wasStale = _stale;
    _stale = false;
    _chain = _chain
        .then((_) async {
          await _db.addReading(
            Reading(
              sessionId: id,
              tMs: r.phoneTime.millisecondsSinceEpoch,
              deviceTime: r.deviceTime,
              pulseCount: r.pulseCount,
              rateCpm: r.rateCpm,
              batteryV: r.batteryV,
            ),
          );
          _count++;
          _lastReadingMs = r.phoneTime.millisecondsSinceEpoch;
          if (wasStale || _count == 1 || _count % 10 == 0) {
            await _background.update(_text());
          }
          notifyListeners();
        })
        .catchError((Object e) {
          debugLog.add('ERR', 'log write failed: $e');
        });
  }

  /// Completes when all queued writes are done.
  Future<void> flush() => _chain;

  Future<void> stop() async {
    if (!_recording) return;
    _recording = false;
    _staleTimer?.cancel();
    _stale = false;
    await _sub?.cancel();
    _sub = null;
    await flush();
    final id = _sessionId;
    if (id != null) {
      await _db.endSession(
        id,
        _lastReadingMs ?? _clock().millisecondsSinceEpoch,
      );
      debugLog.add('LOG', 'session $id stopped, $_count readings');
    }
    await _background.stop();
    notifyListeners();
  }

  @override
  void dispose() {
    _staleTimer?.cancel();
    _sub?.cancel();
    super.dispose();
  }
}
