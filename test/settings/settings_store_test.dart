import 'package:flutter_test/flutter_test.dart';
import 'package:radprolink/model/models.dart';
import 'package:radprolink/settings/app_settings.dart';
import 'package:radprolink/settings/setting_spec.dart';
import 'package:radprolink/settings/settings_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

SettingSpec<dynamic> specOf(String key) =>
    appSettingSpecs.firstWhere((s) => s.key == key);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test("defaults equal today's constants", () {
    final d = AppSettings.defaults;
    expect(d.replyTimeout, const Duration(seconds: 3));
    expect(d.kickCommand, 'GET devicePower');
    expect(d.maxKicks, 20);
    expect(d.clockValidFrom, 1577836800);
    expect(d.reconnectDelays, const [
      Duration(seconds: 2),
      Duration(seconds: 5),
      Duration(seconds: 10),
      Duration(seconds: 30),
    ]);
    expect(d.logLength, 2000);
    expect(d.baud, 115200);
    expect(d.pollInterval, const Duration(seconds: 1));
    expect(d.doseUnit, DoseUnit.uSvh);
  });

  test('save then load round-trips every field', () async {
    final store = await SettingsStore.load();
    var s = AppSettings.defaults;
    // Change every key to a different, valid value.
    for (final spec in appSettingSpecs) {
      s = s.withValue(spec.key, spec.alternative);
    }
    expect(s, isNot(AppSettings.defaults));
    await store.update(s);
    final again = await SettingsStore.load();
    expect(again.value, s);
  });

  test('out of range value falls back to default for that key only',
      () async {
    SharedPreferences.setMockInitialValues({
      'replyTimeoutMs': 99999999,
      'pollIntervalMs': 500,
    });
    final store = await SettingsStore.load();
    expect(store.value.replyTimeout, AppSettings.defaults.replyTimeout);
    expect(store.value.pollInterval, const Duration(milliseconds: 500));
  });

  test('wrong type falls back to default for that key only', () async {
    SharedPreferences.setMockInitialValues({
      'replyTimeoutMs': 'three',
      'pollIntervalMs': 500,
      'kickEnabled': 7,
    });
    final store = await SettingsStore.load();
    expect(store.value.replyTimeout, AppSettings.defaults.replyTimeout);
    expect(store.value.kickEnabled, AppSettings.defaults.kickEnabled);
    expect(store.value.pollInterval, const Duration(milliseconds: 500));
  });

  test('kickCommand without GET prefix is rejected by validate', () {
    final spec = specOf('kickCommand');
    expect(spec.validate('SET devicePower 1'), isNotNull);
    expect(spec.validate(''), isNotNull);
    expect(spec.validate('GET '), isNotNull); // shorter than 5
    expect(spec.validate('GET ${'x' * 61}'), isNotNull); // longer than 64
    expect(spec.validate('GET devicePower'), isNull);
  });

  test('baud 0 is rejected', () {
    final spec = specOf('baud');
    expect(spec.validate(0), isNotNull);
    expect(spec.validate(1199), isNotNull);
    expect(spec.validate(3000001), isNotNull);
    expect(spec.validate(9600), isNull);
  });

  test('reconnectDelays empty or 5 values is rejected', () {
    final spec = specOf('reconnectDelaysS');
    expect(spec.validate(<int>[]), isNotNull);
    expect(spec.validate(<int>[1, 2, 3, 4, 5]), isNotNull);
    expect(spec.validate(<int>[0]), isNotNull);
    expect(spec.validate(<int>[601]), isNotNull);
    expect(spec.validate(<int>[1, 600]), isNull);
  });

  test('resetGroup(linkTiming) restores only link-timing keys', () async {
    final store = await SettingsStore.load();
    await store.update(AppSettings.defaults
        .withValue('replyTimeoutMs', 4000)
        .withValue('pollIntervalMs', 2000));
    await store.resetGroup(SettingsGroup.linkTiming);
    expect(store.value.replyTimeout, AppSettings.defaults.replyTimeout);
    expect(store.value.pollInterval, const Duration(seconds: 2));
    final again = await SettingsStore.load();
    expect(again.value.replyTimeout, AppSettings.defaults.replyTimeout);
    expect(again.value.pollInterval, const Duration(seconds: 2));
  });

  test('resetAll restores all', () async {
    final store = await SettingsStore.load();
    await store.update(AppSettings.defaults
        .withValue('replyTimeoutMs', 4000)
        .withValue('pollIntervalMs', 2000));
    await store.resetAll();
    expect(store.value, AppSettings.defaults);
    expect((await SettingsStore.load()).value, AppSettings.defaults);
  });

  test('update notifies listeners once', () async {
    final store = await SettingsStore.load();
    var n = 0;
    store.addListener(() => n++);
    await store.update(AppSettings.defaults
        .withValue('replyTimeoutMs', 4000)
        .withValue('pollIntervalMs', 2000));
    expect(n, 1);
  });
}
