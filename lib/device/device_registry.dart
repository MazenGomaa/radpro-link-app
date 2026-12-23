import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../debug/debug_log.dart';
import '../settings/app_settings.dart';
import 'connection_profile.dart';
import 'device_service.dart';
import 'serial_transport.dart';

enum ConnectionType { usb, bluetooth }

const _typeKey = 'device.type';
const _rememberedKey = 'device.remembered';
const _profilePrefix = 'device.profile.';

/// Connection type, the remembered device and one [ConnectionProfile] per
/// device (keyed by [UsbDeviceRef.key]). Persisted; a corrupt entry is
/// ignored, loading never throws.
class DeviceRegistry extends ChangeNotifier {
  DeviceRegistry._(this._prefs, this._type, this._remembered, this._profiles);

  final SharedPreferences _prefs;
  ConnectionType _type;
  UsbDeviceRef? _remembered;

  /// key -> (device as last seen, stored profile JSON)
  final Map<String, (UsbDeviceRef, Map<String, Object?>)> _profiles;

  static Future<DeviceRegistry> load() async {
    final prefs = await SharedPreferences.getInstance();
    final type =
        ConnectionType.values
            .where((t) => t.name == prefs.get(_typeKey))
            .firstOrNull ??
        ConnectionType.usb;
    final remembered = _decodeRef(prefs.get(_rememberedKey));
    final profiles = <String, (UsbDeviceRef, Map<String, Object?>)>{};
    for (final k in prefs.getKeys()) {
      if (!k.startsWith(_profilePrefix)) continue;
      final m = _decode(prefs.get(k));
      final ref = m == null ? null : _refOf(m['ref']);
      final p = m?['profile'];
      if (ref == null || p is! Map<String, Object?>) continue;
      profiles[ref.key] = (ref, p);
    }
    return DeviceRegistry._(prefs, type, remembered, profiles);
  }

  ConnectionType get type => _type;
  UsbDeviceRef? get remembered => _remembered;

  /// Devices that have a stored profile, in key order.
  List<UsbDeviceRef> get profiledDevices {
    final keys = _profiles.keys.toList()..sort();
    return [for (final k in keys) _profiles[k]!.$1];
  }

  Future<void> setType(ConnectionType t) async {
    _type = t;
    await _prefs.setString(_typeKey, t.name);
    notifyListeners();
  }

  /// Remembers [ref] as the device to connect to, with profile [p].
  Future<void> remember(UsbDeviceRef ref, ConnectionProfile p) async {
    _remembered = ref;
    debugLog.add('PICK', 'remembered ${ref.idText} (${ref.product}) $p');
    await _prefs.setString(_rememberedKey, jsonEncode(ref.toJson()));
    await _storeProfile(ref, p);
    notifyListeners();
  }

  /// Clears the remembered device; its stored profile stays.
  Future<void> forget() async {
    final old = _remembered;
    _remembered = null;
    if (old != null) debugLog.add('PICK', 'forgot ${old.idText}');
    await _prefs.remove(_rememberedKey);
    notifyListeners();
  }

  /// The stored profile of [ref]; on first use the USB-id preset, which is
  /// stored at once.
  ConnectionProfile profileFor(UsbDeviceRef ref, AppSettings settings) {
    final preset = presetFor(vid: ref.vid, pid: ref.pid, settings: settings);
    final key = _storedKey(ref);
    if (key != null) {
      final p = ConnectionProfile.fromJson(
        _profiles[key]!.$2,
        fallback: preset,
      );
      // The serial became known: move the profile to the full key.
      if (key != ref.key && ref.serial != null) {
        unawaited(_storeProfile(ref, p));
      }
      return p;
    }
    unawaited(_storeProfile(ref, preset));
    return preset;
  }

  Future<void> saveProfile(UsbDeviceRef ref, ConnectionProfile p) async {
    await _storeProfile(ref, p);
    notifyListeners();
  }

  /// Key the profile of [ref] is stored under, null when it has none. Android
  /// hides the serial until USB permission is granted, so the same device can
  /// come with and without it.
  String? _storedKey(UsbDeviceRef ref) => _profiles.containsKey(ref.key)
      ? ref.key
      : _profiles.entries
            .where((e) => e.value.$1.matches(ref))
            .firstOrNull
            ?.key;

  Future<void> _storeProfile(UsbDeviceRef ref, ConnectionProfile p) async {
    final json = p.toJson();
    final old = _storedKey(ref);
    if (old != null && ref.serial == null) {
      ref = _profiles[old]!.$1; // keep the entry that has the serial
    }
    if (old != ref.key) _profiles.remove(old);
    _profiles[ref.key] = (ref, json);
    await _prefs.setString(
      '$_profilePrefix${ref.key}',
      jsonEncode({'ref': ref.toJson(), 'profile': json}),
    );
    if (old != null && old != ref.key) {
      await _prefs.remove('$_profilePrefix$old');
    }
  }

  static Map<String, Object?>? _decode(Object? raw) {
    if (raw is! String) return null;
    try {
      final v = jsonDecode(raw);
      return v is Map<String, Object?> ? v : null;
    } catch (_) {
      return null;
    }
  }

  static UsbDeviceRef? _refOf(Object? m) =>
      m is Map<String, Object?> ? UsbDeviceRef.fromJson(m) : null;

  static UsbDeviceRef? _decodeRef(Object? raw) => _refOf(_decode(raw));
}

/// Device to open: the remembered one when attached (never another one in
/// its place), else the first device when nothing is remembered.
UsbDeviceRef? chooseDevice(
  List<UsbDeviceRef> available,
  UsbDeviceRef? remembered,
) {
  if (remembered != null) {
    return available.where(remembered.matches).firstOrNull;
  }
  return available.firstOrNull;
}

/// The [Opener] for [DeviceService]: lists USB devices, picks one with
/// [chooseDevice] and opens it with its profile.
Opener usbOpener({
  required DeviceRegistry registry,
  Future<List<UsbDeviceRef>> Function() lister = UsbSerialTransport.list,
  Future<SerialTransport?> Function(UsbDeviceRef, ConnectionProfile) open =
      UsbSerialTransport.open,
}) => (settings) async {
  if (registry.type != ConnectionType.usb) {
    debugLog.add(
      'USB',
      'connection type is ${registry.type.name}: '
          'USB not opened',
    );
    return null;
  }
  final remembered = registry.remembered;
  final ref = chooseDevice(await lister(), remembered);
  if (ref == null) {
    debugLog.add(
      'USB',
      remembered == null
          ? 'no USB serial device found'
          : 'remembered ${remembered.idText} is not attached',
    );
    return null;
  }
  return open(ref, registry.profileFor(ref, settings));
};
