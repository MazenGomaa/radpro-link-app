import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_settings.dart';
import 'setting_spec.dart';

export 'setting_spec.dart' show SettingsGroup;

/// Persists [AppSettings] in SharedPreferences. A bad stored value falls back
/// to its default for that key only; loading never throws.
class SettingsStore extends ChangeNotifier {
  SettingsStore._(this._prefs, this._value);

  final SharedPreferences _prefs;
  AppSettings _value;

  static Future<SettingsStore> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = <String, Object?>{
      for (final k in prefs.getKeys()) k: prefs.get(k),
    };
    return SettingsStore._(prefs, AppSettings.fromRaw(raw));
  }

  AppSettings get value => _value;

  Future<void> update(AppSettings s) async {
    await _write(s);
    _value = s;
    notifyListeners();
  }

  Future<void> resetGroup(SettingsGroup g) async {
    for (final spec in appSettingSpecs) {
      if (spec.group == g) await _prefs.remove(spec.key);
    }
    _value = _value.resetGroup(g);
    notifyListeners();
  }

  Future<void> resetAll() async {
    for (final spec in appSettingSpecs) {
      await _prefs.remove(spec.key);
    }
    _value = AppSettings.defaults;
    notifyListeners();
  }

  Future<void> _write(AppSettings s) async {
    for (final spec in appSettingSpecs) {
      final v = s.valueOf(spec.key);
      if (v is int) {
        await _prefs.setInt(spec.key, v);
      } else if (v is bool) {
        await _prefs.setBool(spec.key, v);
      } else if (v is String) {
        await _prefs.setString(spec.key, v);
      } else if (v is List<int>) {
        await _prefs.setString(spec.key, v.join(','));
      }
    }
  }
}
