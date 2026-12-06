import 'package:flutter/foundation.dart';

import '../model/models.dart';
import 'setting_spec.dart';

enum Parity { none, odd, even }

String? _checkDelays(List<int> v) {
  if (v.isEmpty || v.length > 4) return 'Enter 1 to 4 values';
  for (final d in v) {
    if (d < 1 || d > 600) return 'Each value must be 1 to 600 s';
  }
  return null;
}

List<int>? _parseDelays(Object? raw) {
  if (raw is List<int>) return raw;
  if (raw is! String || raw.trim().isEmpty) return null;
  final out = <int>[];
  for (final p in raw.split(',')) {
    final n = int.tryParse(p.trim());
    if (n == null) return null;
    out.add(n);
  }
  return out;
}

String? _checkKick(String v) {
  if (!v.startsWith('GET ')) return 'Must start with "GET "';
  if (v.length < 5 || v.length > 64) return 'Use 5 to 64 characters';
  return null;
}

const _secondsFromEpoch2000 = 946684800; // 2000-01-01 UTC

/// All settings, in the order the screen shows them. Built on each call so the
/// upper bound of `clockValidFromS` is "today".
List<SettingSpec<dynamic>> get appSettingSpecs {
  final today = DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000;
  const c = SettingsGroup.connection,
      p = SettingsGroup.polling,
      t = SettingsGroup.linkTiming;
  return <SettingSpec<dynamic>>[
    const SettingSpec<int>(
        key: 'baud', group: c, label: 'Baud rate',
        help: 'Serial speed. 115200 for Rad Pro.',
        defaultValue: 115200, alternative: 9600,
        min: 1200, max: 3000000, unit: 'baud'),
    const SettingSpec<int>(
        key: 'dataBits', group: c, label: 'Data bits',
        help: 'Usually 8.', defaultValue: 8, alternative: 7,
        allowed: [5, 6, 7, 8]),
    const SettingSpec<String>(
        key: 'parity', group: c, label: 'Parity', help: 'Usually none.',
        defaultValue: 'none', alternative: 'even',
        allowed: ['none', 'odd', 'even']),
    const SettingSpec<int>(
        key: 'stopBits', group: c, label: 'Stop bits', help: 'Usually 1.',
        defaultValue: 1, alternative: 2, allowed: [1, 2]),
    const SettingSpec<bool>(
        key: 'dtr', group: c, label: 'DTR line',
        help: 'Drive DTR high after opening.',
        defaultValue: false, alternative: true),
    const SettingSpec<bool>(
        key: 'rts', group: c, label: 'RTS line',
        help: 'Drive RTS high after opening.',
        defaultValue: false, alternative: true),
    const SettingSpec<bool>(
        key: 'autoConnectOnAttach', group: c, label: 'Connect on attach',
        help: 'Connect when the device is plugged in.',
        defaultValue: true, alternative: false),
    const SettingSpec<int>(
        key: 'pollIntervalMs', group: p, label: 'Poll interval',
        help: 'Time between live readings.',
        defaultValue: 1000, alternative: 2000,
        min: 200, max: 60000, unit: 'ms'),
    SettingSpec<List<int>>(
        key: 'reconnectDelaysS', group: p, label: 'Reconnect delays',
        help: 'Seconds to wait before each retry, 1 to 4 values, comma separated.',
        defaultValue: const [2, 5, 10, 30], alternative: const [3, 6],
        unit: 's', check: _checkDelays, parse: _parseDelays),
    const SettingSpec<int>(
        key: 'replyTimeoutMs', group: t, label: 'Reply timeout',
        help: 'How long to wait for a reply.',
        defaultValue: 3000, alternative: 4000,
        min: 500, max: 30000, unit: 'ms'),
    const SettingSpec<int>(
        key: 'settleAfterTimeoutMs', group: t, label: 'Settle after timeout',
        help: 'Pause after a timeout so a late reply is not mixed up.',
        defaultValue: 1000, alternative: 1500,
        min: 0, max: 10000, unit: 'ms'),
    const SettingSpec<bool>(
        key: 'kickEnabled', group: t, label: 'Kick on silence',
        help: 'Send a short command when a reply is held back (CH340).',
        defaultValue: true, alternative: false),
    const SettingSpec<int>(
        key: 'kickAfterMs', group: t, label: 'Kick after',
        help: 'Silence before the kick command is sent.',
        defaultValue: 500, alternative: 600,
        min: 100, max: 5000, unit: 'ms'),
    SettingSpec<String>(
        key: 'kickCommand', group: t, label: 'Kick command',
        help: 'A GET command with a short reply.',
        defaultValue: 'GET devicePower', alternative: 'GET deviceTime',
        check: _checkKick),
    const SettingSpec<int>(
        key: 'kickCollectMs', group: t, label: 'Kick collect time',
        help: 'How long to collect replies after a kick.',
        defaultValue: 100, alternative: 150,
        min: 20, max: 2000, unit: 'ms'),
    const SettingSpec<int>(
        key: 'kickSettleMs', group: t, label: 'Kick settle time',
        help: 'Pause after a kick before the next request.',
        defaultValue: 200, alternative: 250,
        min: 0, max: 2000, unit: 'ms'),
    const SettingSpec<int>(
        key: 'maxKicks', group: t, label: 'Max kicks',
        help: 'Kicks per request before giving up.',
        defaultValue: 20, alternative: 10, min: 1, max: 100),
    const SettingSpec<int>(
        key: 'staleAfterS', group: SettingsGroup.logging,
        label: 'Stale after',
        help: 'A reading older than this is treated as missing.',
        defaultValue: 5, alternative: 6, min: 1, max: 300, unit: 's'),
    const SettingSpec<int>(
        key: 'datalogAttempts', group: SettingsGroup.datalogImport,
        label: 'Download attempts',
        help: 'Tries before a datalog download fails.',
        defaultValue: 3, alternative: 2, min: 1, max: 10),
    SettingSpec<int>(
        key: 'clockValidFromS', group: SettingsGroup.datalogImport,
        label: 'Clock valid from',
        help: 'Unit times before this date are treated as an unset clock '
            '(seconds since 1970).',
        defaultValue: 1577836800, alternative: 1262304000,
        min: _secondsFromEpoch2000, max: today, unit: 's'),
    const SettingSpec<int>(
        key: 'futureSlackDays', group: SettingsGroup.datalogImport,
        label: 'Future slack',
        help: 'Unit times further ahead than this are treated as wrong.',
        defaultValue: 1, alternative: 2, min: 0, max: 365, unit: 'days'),
    const SettingSpec<int>(
        key: 'logLength', group: SettingsGroup.debug,
        label: 'Debug log length',
        help: 'Lines kept in the debug log. Applies at once.',
        defaultValue: 2000, alternative: 3000,
        min: 100, max: 20000, unit: 'lines'),
    SettingSpec<String>(
        key: 'doseUnit', group: SettingsGroup.defaults,
        label: 'Dose unit',
        help: 'Unit offered first when logging.',
        defaultValue: DoseUnit.uSvh.name, alternative: DoseUnit.cpm.name,
        allowed: [for (final u in DoseUnit.values) u.name]),
  ];
}

/// Immutable snapshot of every setting. Values are kept as stored (ints, bools,
/// strings); typed getters give durations and enums.
@immutable
class AppSettings {
  AppSettings._fromMap(Map<String, Object> m) : _v = Map.unmodifiable(m);

  final Map<String, Object> _v;

  static final AppSettings defaults = AppSettings._fromMap({
    for (final s in appSettingSpecs) s.key: s.defaultValue as Object,
  });

  /// Builds a snapshot from raw stored values; each bad or missing value falls
  /// back to its default, the others are kept.
  factory AppSettings.fromRaw(Map<String, Object?> raw) => AppSettings._fromMap({
        for (final s in appSettingSpecs)
          s.key: s.clampOrDefault(raw[s.key]) as Object,
      });

  Object valueOf(String key) => _v[key]!;

  AppSettings withValue(String key, Object value) {
    assert(_v.containsKey(key), 'unknown setting $key');
    return AppSettings._fromMap({..._v, key: value});
  }

  /// This snapshot with every key of [g] reset to its default.
  AppSettings resetGroup(SettingsGroup g) => AppSettings._fromMap({
        ..._v,
        for (final s in appSettingSpecs)
          if (s.group == g) s.key: s.defaultValue as Object,
      });

  int _i(String k) => _v[k]! as int;
  Duration _ms(String k) => Duration(milliseconds: _i(k));
  Duration _s(String k) => Duration(seconds: _i(k));

  int get baud => _i('baud');
  int get dataBits => _i('dataBits');
  Parity get parity => Parity.values.byName(_v['parity']! as String);
  int get stopBits => _i('stopBits');
  bool get dtr => _v['dtr']! as bool;
  bool get rts => _v['rts']! as bool;
  bool get autoConnectOnAttach => _v['autoConnectOnAttach']! as bool;
  Duration get pollInterval => _ms('pollIntervalMs');
  List<Duration> get reconnectDelays => [
        for (final d in _v['reconnectDelaysS']! as List<int>)
          Duration(seconds: d)
      ];
  Duration get replyTimeout => _ms('replyTimeoutMs');
  Duration get settleAfterTimeout => _ms('settleAfterTimeoutMs');
  bool get kickEnabled => _v['kickEnabled']! as bool;
  Duration get kickAfter => _ms('kickAfterMs');
  String get kickCommand => _v['kickCommand']! as String;
  Duration get kickCollect => _ms('kickCollectMs');
  Duration get kickSettle => _ms('kickSettleMs');
  int get maxKicks => _i('maxKicks');
  Duration get staleAfter => _s('staleAfterS');
  int get datalogAttempts => _i('datalogAttempts');

  /// Unix seconds; unit times before this are an unset clock.
  int get clockValidFrom => _i('clockValidFromS');
  Duration get futureSlack => Duration(days: _i('futureSlackDays'));
  int get logLength => _i('logLength');
  DoseUnit get doseUnit => DoseUnit.values.byName(_v['doseUnit']! as String);

  @override
  bool operator ==(Object other) =>
      other is AppSettings &&
      _v.length == other._v.length &&
      _v.keys.every((k) => _same(_v[k], other._v[k]));

  static bool _same(Object? a, Object? b) =>
      a is List && b is List ? listEquals(a, b) : a == b;

  @override
  int get hashCode => Object.hashAll(
      _v.entries.map((e) => Object.hash(e.key, e.value is List
          ? Object.hashAll(e.value as List)
          : e.value)));
}
