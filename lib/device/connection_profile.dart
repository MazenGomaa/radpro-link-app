import '../settings/app_settings.dart';
import '../settings/setting_spec.dart';

/// USB ids used for presets. Only here: behaviour never depends on a model
/// list elsewhere.
const int _vidWch = 0x1A86; // CH340/CH341: needs the kick (see README, CH340 quirk)
const int _vidSt = 0x0483;
const int _pidStCdc = 0x5740; // STM32 USB CDC: no 32-byte hold, no kick

/// Line settings and kick behaviour for one device. Stored per device; uses
/// the same keys (and validation) as the matching global settings.
class ConnectionProfile {
  const ConnectionProfile({
    required this.baud,
    required this.dataBits,
    required this.parity,
    required this.stopBits,
    required this.dtr,
    required this.rts,
    required this.kickEnabled,
    required this.kickAfter,
    required this.kickCommand,
  });

  /// The generic profile: every value from Settings.
  factory ConnectionProfile.fromSettings(AppSettings s) => ConnectionProfile(
        baud: s.baud,
        dataBits: s.dataBits,
        parity: s.parity,
        stopBits: s.stopBits,
        dtr: s.dtr,
        rts: s.rts,
        kickEnabled: s.kickEnabled,
        kickAfter: s.kickAfter,
        kickCommand: s.kickCommand,
      );

  /// Keys stored in a profile (a subset of the Settings keys).
  static const keys = [
    'baud', 'dataBits', 'parity', 'stopBits', 'dtr', 'rts', //
    'kickEnabled', 'kickAfterMs', 'kickCommand',
  ];

  /// Reads a stored profile. A value with the wrong type or out of range
  /// takes the value from [fallback] for that key only. Never throws.
  factory ConnectionProfile.fromJson(
    Map<String, Object?> json, {
    required ConnectionProfile fallback,
  }) {
    final specs = {for (final s in appSettingSpecs) s.key: s};
    final fb = fallback.toJson();
    Object pick(String k) => specs[k]!.accept(json[k]) ?? fb[k]!;
    return ConnectionProfile(
      baud: pick('baud') as int,
      dataBits: pick('dataBits') as int,
      parity: Parity.values.byName(pick('parity') as String),
      stopBits: pick('stopBits') as int,
      dtr: pick('dtr') as bool,
      rts: pick('rts') as bool,
      kickEnabled: pick('kickEnabled') as bool,
      kickAfter: Duration(milliseconds: pick('kickAfterMs') as int),
      kickCommand: pick('kickCommand') as String,
    );
  }

  final int baud;
  final int dataBits;
  final Parity parity;
  final int stopBits;
  final bool dtr;
  final bool rts;
  final bool kickEnabled;
  final Duration kickAfter;
  final String kickCommand;

  Map<String, Object> toJson() => {
        'baud': baud,
        'dataBits': dataBits,
        'parity': parity.name,
        'stopBits': stopBits,
        'dtr': dtr,
        'rts': rts,
        'kickEnabled': kickEnabled,
        'kickAfterMs': kickAfter.inMilliseconds,
        'kickCommand': kickCommand,
      };

  /// Value of one key, as stored (same form as [AppSettings.valueOf]).
  Object valueOf(String key) => toJson()[key]!;

  /// This profile with one key changed (value in stored form).
  ConnectionProfile withValue(String key, Object value) =>
      ConnectionProfile.fromJson({...toJson(), key: value}, fallback: this);

  ConnectionProfile copyWith({
    int? baud,
    int? dataBits,
    Parity? parity,
    int? stopBits,
    bool? dtr,
    bool? rts,
    bool? kickEnabled,
    Duration? kickAfter,
    String? kickCommand,
  }) =>
      ConnectionProfile(
        baud: baud ?? this.baud,
        dataBits: dataBits ?? this.dataBits,
        parity: parity ?? this.parity,
        stopBits: stopBits ?? this.stopBits,
        dtr: dtr ?? this.dtr,
        rts: rts ?? this.rts,
        kickEnabled: kickEnabled ?? this.kickEnabled,
        kickAfter: kickAfter ?? this.kickAfter,
        kickCommand: kickCommand ?? this.kickCommand,
      );

  /// Short line form, e.g. `115200 8N1 dtr=false rts=false kick=on`.
  @override
  String toString() =>
      '$baud $dataBits${parity.name[0].toUpperCase()}$stopBits '
      'dtr=$dtr rts=$rts kick=${kickEnabled ? 'on' : 'off'}';

  @override
  bool operator ==(Object other) =>
      other is ConnectionProfile &&
      other.baud == baud &&
      other.dataBits == dataBits &&
      other.parity == parity &&
      other.stopBits == stopBits &&
      other.dtr == dtr &&
      other.rts == rts &&
      other.kickEnabled == kickEnabled &&
      other.kickAfter == kickAfter &&
      other.kickCommand == kickCommand;

  @override
  int get hashCode => Object.hash(baud, dataBits, parity, stopBits, dtr, rts,
      kickEnabled, kickAfter, kickCommand);
}

/// Starting profile for a device by USB id: CH340 → kick on; STM32 CDC →
/// kick off; anything else → the generic values from Settings.
ConnectionProfile presetFor({
  required int? vid,
  required int? pid,
  required AppSettings settings,
}) {
  final generic = ConnectionProfile.fromSettings(settings);
  if (vid == _vidWch) return generic.copyWith(kickEnabled: true);
  if (vid == _vidSt && pid == _pidStCdc) {
    return generic.copyWith(kickEnabled: false);
  }
  return generic;
}

/// Specs of the profile keys, in display order.
List<SettingSpec<dynamic>> get profileSpecs => [
      for (final k in ConnectionProfile.keys)
        appSettingSpecs.firstWhere((s) => s.key == k),
    ];
