import 'package:flutter_test/flutter_test.dart';
import 'package:radprolink/device/connection_profile.dart';
import 'package:radprolink/settings/app_settings.dart';

void main() {
  // Settings that differ from the defaults, so "comes from Settings" is visible.
  final s = AppSettings.defaults
      .withValue('baud', 9600)
      .withValue('dtr', true)
      .withValue('kickEnabled', false)
      .withValue('kickAfterMs', 800);

  test('CH340 preset turns the kick on, rest from Settings', () {
    final p = presetFor(vid: 0x1A86, pid: 0x7523, settings: s);
    expect(p.kickEnabled, isTrue);
    expect(p.baud, 9600);
    expect(p.dtr, isTrue);
    expect(p.kickAfter, const Duration(milliseconds: 800));
  });

  test('CDC 0483:5740 preset turns the kick off', () {
    final on = s.withValue('kickEnabled', true);
    expect(presetFor(vid: 0x0483, pid: 0x5740, settings: on).kickEnabled,
        isFalse);
  });

  test('FTDI gets the generic values from Settings', () {
    expect(presetFor(vid: 0x0403, pid: 0x6001, settings: s),
        ConnectionProfile.fromSettings(s));
  });

  test('unknown ids get the generic values', () {
    expect(presetFor(vid: null, pid: null, settings: s),
        ConnectionProfile.fromSettings(s));
  });

  test('json round-trip', () {
    final p = presetFor(vid: 0x1A86, pid: 0x7523, settings: s)
        .copyWith(parity: Parity.even, stopBits: 2, kickCommand: 'GET tubeRate');
    final back = ConnectionProfile.fromJson(p.toJson(),
        fallback: ConnectionProfile.fromSettings(AppSettings.defaults));
    expect(back, p);
  });

  test('fromJson with baud 0 falls back to the generic baud', () {
    final generic = ConnectionProfile.fromSettings(s);
    final json = {...generic.copyWith(stopBits: 2).toJson(), 'baud': 0};
    final p = ConnectionProfile.fromJson(json, fallback: generic);
    expect(p.baud, 9600);
    expect(p.stopBits, 2);
  });

  test('fromJson with a non-GET kick command or junk keeps the fallback', () {
    final generic = ConnectionProfile.fromSettings(s);
    final p = ConnectionProfile.fromJson(
        {'kickCommand': 'SET devicePower 0', 'parity': 'mark', 'dtr': 'yes'},
        fallback: generic);
    expect(p, generic);
  });
}
