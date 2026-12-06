class LiveReading {
  const LiveReading({
    required this.phoneTime,
    required this.deviceTime,
    required this.rateCpm,
    required this.pulseCount,
    required this.batteryV,
  });

  final DateTime phoneTime;
  final int? deviceTime;
  final double rateCpm;
  final int pulseCount;
  final double batteryV;
}

enum DoseUnit {
  cpm,
  uSvh,
  uGyh;

  String get label => switch (this) {
        DoseUnit.cpm => 'cpm',
        DoseUnit.uSvh => 'µSv/h',
        DoseUnit.uGyh => 'µGy/h',
      };
}

/// A logging session (phone-recorded or imported from the unit's datalog).
class Session {
  Session({
    this.id,
    required this.source,
    required this.startedAt,
    this.endedAt,
    required this.doseUnit,
    this.sensitivity,
    this.deviceUid,
    this.clockSuspect = false,
  });

  final int? id;

  /// 'phone' or 'device'.
  final String source;

  /// Milliseconds since epoch.
  final int startedAt;
  final int? endedAt;
  final DoseUnit doseUnit;
  final double? sensitivity;
  final String? deviceUid;
  final bool clockSuspect;

  Map<String, Object?> toMap() => {
        if (id != null) 'id': id,
        'source': source,
        'started_at': startedAt,
        'ended_at': endedAt,
        'dose_unit': doseUnit.name,
        'sensitivity': sensitivity,
        'device_uid': deviceUid,
        'clock_suspect': clockSuspect ? 1 : 0,
      };

  static Session fromMap(Map<String, Object?> m) => Session(
        id: m['id'] as int?,
        source: m['source'] as String,
        startedAt: m['started_at'] as int,
        endedAt: m['ended_at'] as int?,
        doseUnit: DoseUnit.values.byName(m['dose_unit'] as String),
        sensitivity: (m['sensitivity'] as num?)?.toDouble(),
        deviceUid: m['device_uid'] as String?,
        clockSuspect: (m['clock_suspect'] as int? ?? 0) != 0,
      );
}

/// One stored sample. [tMs] is phone time (ms since epoch) for phone sessions.
class Reading {
  Reading({
    this.id,
    required this.sessionId,
    required this.tMs,
    this.deviceTime,
    required this.pulseCount,
    this.rateCpm,
    this.batteryV,
  });

  final int? id;
  final int sessionId;
  final int tMs;
  final int? deviceTime;
  final int pulseCount;
  final double? rateCpm;
  final double? batteryV;

  Map<String, Object?> toMap() => {
        if (id != null) 'id': id,
        'session_id': sessionId,
        't_ms': tMs,
        'device_time': deviceTime,
        'pulse_count': pulseCount,
        'rate_cpm': rateCpm,
        'battery_v': batteryV,
      };

  static Reading fromMap(Map<String, Object?> m) => Reading(
        id: m['id'] as int?,
        sessionId: m['session_id'] as int,
        tMs: m['t_ms'] as int,
        deviceTime: m['device_time'] as int?,
        pulseCount: m['pulse_count'] as int,
        rateCpm: (m['rate_cpm'] as num?)?.toDouble(),
        batteryV: (m['battery_v'] as num?)?.toDouble(),
      );
}
