/// Groups shown as sections in the settings screen; each is also a reset unit.
enum SettingsGroup {
  connection,
  polling,
  linkTiming,
  logging,
  datalogImport,
  debug,
  defaults;

  String get label => switch (this) {
        SettingsGroup.connection => 'Connection',
        SettingsGroup.polling => 'Polling',
        SettingsGroup.linkTiming => 'Link timing',
        SettingsGroup.logging => 'Logging',
        SettingsGroup.datalogImport => 'Datalog import',
        SettingsGroup.debug => 'Debug',
        SettingsGroup.defaults => 'Defaults',
      };
}

/// One setting: its key, default, allowed values and texts. The stored value
/// type is [T] (ints for durations, enum names as strings, bool, ...).
class SettingSpec<T extends Object> {
  const SettingSpec({
    required this.key,
    required this.group,
    required this.label,
    required this.help,
    required this.defaultValue,
    required this.alternative,
    this.min,
    this.max,
    this.allowed,
    this.unit = '',
    this.check,
    this.parse,
  });

  final String key;
  final SettingsGroup group;
  final String label;
  final String help;
  final T defaultValue;

  /// A valid value different from the default (used by tests and "reset" demos).
  final T alternative;
  final int? min;
  final int? max;
  final List<T>? allowed;
  final String unit;

  /// Extra validation for values the range cannot express; returns a message.
  final String? Function(T v)? check;

  /// Converts a stored raw value; returns null when it is the wrong type.
  final T? Function(Object? raw)? parse;

  /// Error message for [v], or null when it is valid.
  String? validate(T v) {
    final allowed = this.allowed;
    if (allowed != null && !allowed.contains(v)) {
      return 'Allowed: ${allowed.join(', ')}';
    }
    final min = this.min, max = this.max;
    if (v is int && min != null && max != null && (v < min || v > max)) {
      final u = unit.isEmpty ? '' : ' $unit';
      return 'Enter a value from $min to $max$u';
    }
    return check?.call(v);
  }

  /// The stored [raw] value when it has the right type and is valid, else the
  /// default. Never throws.
  T clampOrDefault(Object? raw) => accept(raw) ?? defaultValue;

  /// [raw] as a valid value, or null when it has the wrong type or is out of
  /// range. Never throws.
  T? accept(Object? raw) {
    try {
      final T? v = parse != null ? parse!(raw) : (raw is T ? raw : null);
      if (v == null || validate(v) != null) return null;
      return v;
    } catch (_) {
      return null;
    }
  }
}
