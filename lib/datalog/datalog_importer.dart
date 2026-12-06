import 'package:flutter/foundation.dart';

import '../data/app_database.dart';
import '../debug/debug_log.dart';
import '../device/device_service.dart';
import '../history/stats.dart';
import '../model/models.dart';
import '../protocol/datalog.dart';
import '../settings/app_settings.dart';

class ImportResult {
  const ImportResult(
    this.sessionsAdded,
    this.recordsAdded,
    this.recordsSkipped,
  );
  final int sessionsAdded;
  final int recordsAdded;
  final int recordsSkipped;

  @override
  String toString() =>
      '$sessionsAdded session(s) added, $recordsAdded record(s) added, $recordsSkipped already stored';
}

class ImportCancelled implements Exception {
  @override
  String toString() => 'Import cancelled';
}

/// `GET deviceId` failed: without the unit's UID the stored records can't be
/// matched and every record would be stored a second time.
class UnitIdUnknown implements Exception {
  @override
  String toString() => 'Unit ID unknown';
}

/// The unit answered ERROR to `GET datalog`. Rad Pro does this while its
/// datalog read is still marked active (e.g. a download was cut off by an
/// unplug); turning the unit off and on clears it.
class DatalogRefused implements Exception {
  @override
  String toString() => 'Unit answered ERROR to GET datalog';
}

/// Downloads the unit's datalog (`GET datalog`) and stores it as History
/// sessions (source `device`). Nothing is written unless the whole reply
/// arrived and parsed.
class DatalogImporter extends ChangeNotifier {
  /// [attempts]: download tries when a reply does not parse (bytes lost on the
  /// link). A session is clock_suspect if it starts before [clockValidFrom]
  /// (unix s: unit clock not set) or ends more than [futureSlack] after the
  /// phone's current time (corrupt unit clock).
  DatalogImporter(
    this._device,
    this._db, {
    DateTime Function()? clock,
    int? attempts,
    int? clockValidFrom,
    Duration? futureSlack,
  }) : _clock = clock ?? DateTime.now,
       attempts = attempts ?? AppSettings.defaults.datalogAttempts,
       clockValidFrom = clockValidFrom ?? AppSettings.defaults.clockValidFrom,
       futureSlack = futureSlack ?? AppSettings.defaults.futureSlack;

  int attempts;
  int clockValidFrom;
  Duration futureSlack;

  final DeviceService _device;
  final AppDatabase _db;
  final DateTime Function() _clock;

  bool _busy = false;
  bool _cancel = false;
  int _bytes = 0;

  bool get busy => _busy;
  int get bytesReceived => _bytes;

  /// The unit keeps sending; the reply is discarded when it ends.
  void cancel() {
    if (_busy) {
      _cancel = true;
      debugLog.add('DLOG', 'cancel requested');
      notifyListeners();
    }
  }

  bool get cancelling => _cancel;

  Future<ImportResult> downloadAndImport({
    DoseUnit unit = DoseUnit.uSvh,
    void Function(int bytes)? onProgress,
  }) async {
    final client = _device.client;
    if (_device.state != ConnState.connected || client == null) {
      throw StateError('Unit not connected');
    }
    if (_busy) throw StateError('Download already running');
    _busy = true;
    _cancel = false;
    _bytes = 0;
    notifyListeners();
    try {
      final uid = (await _device.refreshInfo())?.uid;
      if (uid == null) throw UnitIdUnknown();
      late List<List<DatalogRecord>> sessions;
      for (var attempt = 1; ; attempt++) {
        final sw = Stopwatch()..start();
        debugLog.add(
          'DLOG',
          'download started (attempt $attempt/$attempts)',
        );
        _bytes = 0;
        notifyListeners();
        final reply = await client.request(
          'GET datalog',
          onProgress: (n) {
            _bytes = n;
            onProgress?.call(n);
            if (n == 1 || n % 512 < 64) notifyListeners();
          },
        );
        debugLog.add(
          'DLOG',
          'reply ${reply.value.length} chars in ${sw.elapsedMilliseconds} ms',
        );
        if (!reply.ok) throw DatalogRefused();
        if (_cancel) throw ImportCancelled();
        try {
          sessions = parseDatalog(reply.value);
          break;
        } on FormatException catch (e) {
          final at = reply.value.indexOf(e.source?.toString() ?? '\u0000');
          debugLog.add(
            'DLOG',
            'garbled reply (bytes lost on the link) at char $at: ${e.message} "${e.source}"',
          );
          if (attempt >= attempts) rethrow;
        }
      }
      final res = await _store(
        [for (final s in sessions) ...splitAtClockSteps(s)],
        unit,
        uid,
      );
      debugLog.add('DLOG', 'import: $res');
      return res;
    } catch (e) {
      debugLog.add('ERR', 'datalog import failed: $e');
      rethrow;
    } finally {
      _busy = false;
      _cancel = false;
      notifyListeners();
    }
  }

  Future<ImportResult> _store(
    List<List<DatalogRecord>> sessions,
    DoseUnit unit,
    String uid,
  ) async {
    final known = await _db.deviceRecords(uid);
    final futureLimit =
        _clock().add(futureSlack).millisecondsSinceEpoch ~/ 1000;
    final newSessions = <(Session, List<Reading>)>[];
    final appends = <(int, int, List<Reading>)>[];
    var added = 0, skipped = 0;

    for (final recs in sessions) {
      // Readings for the whole downloaded session (for the rates), then drop known ones.
      final all = [
        for (final x in recs)
          Reading(
            sessionId: 0,
            tMs: x.time * 1000,
            deviceTime: x.time,
            pulseCount: x.pulseCount,
          ),
      ];
      final fresh = <Reading>[];
      // The stored session this part continues: the one holding its first
      // known record. Not the start time: once the unit's log ring wraps,
      // the session's first records (and its `;;`) are gone from the reply.
      int? storedIn;
      for (var i = 0; i < all.length; i++) {
        final sid = known[(all[i].deviceTime!, all[i].pulseCount)];
        if (sid != null) {
          storedIn ??= sid;
          skipped++;
          continue;
        }
        final a = all[i];
        fresh.add(
          Reading(
            sessionId: 0,
            tMs: a.tMs,
            deviceTime: a.deviceTime,
            pulseCount: a.pulseCount,
            rateCpm: i > 0 ? rateBetween(all[i - 1], a) : null,
          ),
        );
      }
      if (fresh.isEmpty) continue;
      added += fresh.length;
      if (storedIn != null) {
        appends.add((storedIn, fresh.last.tMs, fresh));
      } else {
        newSessions.add((
          Session(
            source: 'device',
            startedAt: fresh.first.tMs,
            endedAt: fresh.last.tMs,
            doseUnit: unit,
            sensitivity: _device.sensitivity,
            deviceUid: uid,
            clockSuspect:
                recs.first.time < clockValidFrom ||
                recs.last.time > futureLimit,
          ),
          fresh,
        ));
      }
    }
    await _db.writeImport(newSessions: newSessions, appends: appends);
    return ImportResult(newSessions.length, added, skipped);
  }
}
