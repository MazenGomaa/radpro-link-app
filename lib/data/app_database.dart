import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../model/models.dart';

class SessionSummary {
  const SessionSummary(this.readings, this.avgCpm);
  final int readings;
  final double? avgCpm;
}

class AppDatabase {
  AppDatabase._(this._db);

  final Database _db;

  /// [path] null: the app's default database file. Tests pass
  /// `inMemoryDatabasePath` after setting `databaseFactory` to the ffi one.
  static Future<AppDatabase> open({String? path}) async {
    final dbPath = path ?? p.join(await getDatabasesPath(), 'radprolink.db');
    final db = await databaseFactory.openDatabase(
      dbPath,
      options: OpenDatabaseOptions(version: 1, onCreate: _create),
    );
    return AppDatabase._(db);
  }

  static Future<void> _create(Database db, int version) async {
    await db.execute('''
CREATE TABLE sessions(
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  source TEXT NOT NULL,
  started_at INTEGER NOT NULL,
  ended_at INTEGER,
  dose_unit TEXT NOT NULL,
  sensitivity REAL,
  device_uid TEXT,
  clock_suspect INTEGER NOT NULL DEFAULT 0
)''');
    await db.execute('''
CREATE TABLE readings(
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  session_id INTEGER NOT NULL,
  t_ms INTEGER NOT NULL,
  device_time INTEGER,
  pulse_count INTEGER NOT NULL,
  rate_cpm REAL,
  battery_v REAL
)''');
    await db.execute(
      'CREATE INDEX readings_session_t ON readings(session_id, t_ms)',
    );
  }

  Future<int> createSession(Session s) => _db.insert('sessions', s.toMap());

  Future<void> endSession(int id, int endedAtMs) => _db.update(
    'sessions',
    {'ended_at': endedAtMs},
    where: 'id = ?',
    whereArgs: [id],
  );

  Future<void> addReading(Reading r) => _db.insert('readings', r.toMap());

  Future<List<Session>> sessions() async {
    final rows = await _db.query(
      'sessions',
      orderBy: 'started_at DESC, id DESC',
    );
    return rows.map(Session.fromMap).toList();
  }

  Future<List<Reading>> readings(int sessionId) async {
    final rows = await _db.query(
      'readings',
      where: 'session_id = ?',
      whereArgs: [sessionId],
      orderBy: 't_ms ASC, id ASC',
    );
    return rows.map(Reading.fromMap).toList();
  }

  Future<void> deleteSession(int id) => _db.transaction((txn) async {
    await txn.delete('readings', where: 'session_id = ?', whereArgs: [id]);
    await txn.delete('sessions', where: 'id = ?', whereArgs: [id]);
  });

  /// Sessions left open (app killed, phone rebooted) get ended_at = time of
  /// their last reading, or started_at if they have none. Returns how many.
  Future<int> closeDanglingSessions() => _db.rawUpdate('''
UPDATE sessions SET ended_at = COALESCE(
  (SELECT MAX(t_ms) FROM readings WHERE readings.session_id = sessions.id),
  started_at)
WHERE ended_at IS NULL''');

  /// Reading count and average rate of every session that has readings, for
  /// the History list. Same rules as `computeStats` (stats.dart): interval
  /// from t_ms; uint32 wrap; a jump of more than 2^31 is a counter reset and
  /// that interval is left out. Window functions need SQLite 3.25 (Android
  /// 11); older phones get [sessionSummariesNoWindow].
  Future<Map<int, SessionSummary>> sessionSummaries() async {
    List<Map<String, Object?>> rows;
    try {
      rows = await _db.rawQuery('''
WITH x AS (
  SELECT session_id AS sid, t_ms, pulse_count AS p,
    LAG(t_ms) OVER w AS pt, LAG(pulse_count) OVER w AS pp
  FROM readings WINDOW w AS (PARTITION BY session_id ORDER BY t_ms, id)),
y AS (
  SELECT sid, CASE WHEN t_ms - pt > 0 THEN t_ms - pt END AS dt,
    ((p - pp) & 4294967295) AS d
  FROM x)
SELECT sid, COUNT(*) AS n,
  SUM(CASE WHEN dt IS NOT NULL AND d <= 2147483648 THEN d ELSE 0 END) AS tot,
  SUM(CASE WHEN dt IS NOT NULL AND d <= 2147483648 THEN dt ELSE 0 END) AS cov
FROM y GROUP BY sid''');
    } on DatabaseException {
      return sessionSummariesNoWindow();
    }
    return {
      for (final r in rows)
        r['sid'] as int: SessionSummary(
          r['n'] as int,
          (r['cov'] as int) > 0
              ? (r['tot'] as int) * 60000 / (r['cov'] as int)
              : null,
        ),
    };
  }

  /// [sessionSummaries] without window functions: one pass over the readings
  /// in Dart (slower; for SQLite before 3.25).
  Future<Map<int, SessionSummary>> sessionSummariesNoWindow() async {
    final rows = await _db.rawQuery(
      'SELECT session_id AS sid, t_ms, pulse_count AS p FROM readings '
      'ORDER BY session_id, t_ms, id',
    );
    final out = <int, SessionSummary>{};
    int? sid, pt, pp;
    var n = 0, tot = 0, cov = 0;
    void flush() {
      if (sid != null) {
        out[sid] = SessionSummary(n, cov > 0 ? tot * 60000 / cov : null);
      }
    }

    for (final r in rows) {
      final s = r['sid'] as int, t = r['t_ms'] as int, p = r['p'] as int;
      if (s != sid) {
        flush();
        sid = s;
        n = 0;
        tot = 0;
        cov = 0;
        pt = null;
        pp = null;
      }
      n++;
      final prev = pt;
      if (prev != null && t - prev > 0) {
        final d = (p - pp!) & 0xFFFFFFFF;
        if (d <= 0x80000000) {
          tot += d;
          cov += t - prev;
        }
      }
      pt = t;
      pp = p;
    }
    flush();
    return out;
  }

  /// Every stored (device_time, pulse_count) of the unit's imported sessions
  /// with this UID, mapped to its session id. Time alone is not unique once
  /// the unit clock was set back.
  Future<Map<(int, int), int>> deviceRecords(String uid) async {
    final rows = await _db.rawQuery(
      '''
SELECT r.device_time AS t, r.pulse_count AS p, r.session_id AS sid
FROM readings r JOIN sessions s ON s.id = r.session_id
WHERE s.source = 'device' AND r.device_time IS NOT NULL AND s.device_uid = ?''',
      [uid],
    );
    return {
      for (final r in rows) (r['t'] as int, r['p'] as int): r['sid'] as int,
    };
  }

  /// Writes a datalog import in one transaction: new sessions with their
  /// readings, and readings appended to existing sessions (ended_at moves
  /// later, never earlier). The readings' sessionId is ignored and set here.
  /// An append to a session deleted meanwhile is dropped.
  Future<void> writeImport({
    required List<(Session, List<Reading>)> newSessions,
    required List<(int sessionId, int endedAtMs, List<Reading>)> appends,
  }) => _db.transaction((txn) async {
    Future<void> put(int id, List<Reading> rs) async {
      final b = txn.batch();
      for (final r in rs) {
        b.insert('readings', {...r.toMap()..remove('id'), 'session_id': id});
      }
      await b.commit(noResult: true);
    }

    for (final (s, rs) in newSessions) {
      final id = await txn.insert('sessions', s.toMap()..remove('id'));
      await put(id, rs);
    }
    for (final (id, end, rs) in appends) {
      final n = await txn.rawUpdate(
        'UPDATE sessions SET ended_at = MAX(COALESCE(ended_at, 0), ?) WHERE id = ?',
        [end, id],
      );
      if (n == 1) await put(id, rs);
    }
  });

  Future<void> close() => _db.close();
}
