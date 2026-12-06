import 'dart:async';

import 'package:flutter/foundation.dart';

import '../debug/debug_log.dart';
import '../model/models.dart';
import '../protocol/replies.dart';
import 'radpro_client.dart';
import '../settings/app_settings.dart';
import 'reading_source.dart';
import 'serial_transport.dart';

typedef Opener = Future<SerialTransport?> Function(AppSettings settings);

enum ConnState { disconnected, connecting, connected }

/// Result of [DeviceService.syncTime].
enum SyncResult { ok, timeRefused, zoneRefused }

class DeviceService extends ChangeNotifier implements ReadingSource {
  DeviceService({required this.opener, AppSettings Function()? settings})
    : _settingsOf = settings ?? (() => AppSettings.defaults);

  final Opener opener;
  final AppSettings Function() _settingsOf;

  /// Snapshot taken at the last connect; changes in Settings apply on the
  /// next connect.
  AppSettings _settings = AppSettings.defaults;

  Duration get pollInterval => _settings.pollInterval;

  /// After the link fails (3 polls without a reply) while the cable is still
  /// in, connect is retried after each of these delays, then every last one,
  /// until it works, the user taps Disconnect, or the cable is pulled.
  List<Duration> get reconnectDelays => _settings.reconnectDelays;

  ConnState _state = ConnState.disconnected;
  DeviceInfo? _info;
  double? _sensitivity;
  String? _tubeType;
  bool? _poweredOn;
  double? _timeZone;
  LiveReading? _latest;
  final Set<String> _unsupported = {};
  RadProClient? _client;
  SerialTransport? _transport;
  Timer? _timer;
  bool _polling = false;
  bool _holdPolls = false;
  int _failures = 0;

  /// Bumped by every connect and disconnect: an older call that resumes
  /// after an await sees a different value and stops.
  int _gen = 0;
  Timer? _reconnectTimer;
  int _reconnectTry = 0;
  bool _retrying = false;

  final StreamController<LiveReading> _readings =
      StreamController<LiveReading>.broadcast();

  ConnState get state => _state;
  @override
  DeviceInfo? get info => _info;
  @override
  double? get sensitivity => _sensitivity;
  String? get tubeType => _tubeType;
  bool? get poweredOn => _poweredOn;
  double? get timeZone => _timeZone;
  LiveReading? get latest => _latest;

  /// GET names the connected device answered ERROR to at connect (it does
  /// not have them): the UI hides those fields. Cleared on disconnect.
  Set<String> get unsupported => Set.unmodifiable(_unsupported);
  @override
  Stream<LiveReading> get readings => _readings.stream;
  RadProClient? get client => _client;

  /// The device of the open link (null when none is open or unknown).
  UsbDeviceRef? get currentRef => _transport?.device;

  /// True while waiting to reconnect after a link failure.
  bool get reconnecting => _retrying;

  void _setState(ConnState s) {
    if (_state == s) return;
    debugLog.add('STATE', '${_state.name} -> ${s.name}');
    _state = s;
    notifyListeners();
  }

  /// Connect requested by the user or a USB attach: resets the retry series.
  Future<void> connect() {
    _cancelReconnect();
    return _connect();
  }

  Future<void> _connect() async {
    if (_state != ConnState.disconnected) return;
    final gen = ++_gen;
    _settings = _settingsOf();
    _setState(ConnState.connecting);
    SerialTransport? t;
    try {
      t = await opener(_settings);
    } catch (e) {
      debugLog.add('ERR', 'open failed: $e');
    }
    if (gen != _gen) {
      // disconnected (unplug, user) while opening
      try {
        await t?.close();
      } catch (_) {}
      return;
    }
    if (t == null) {
      _setState(ConnState.disconnected);
      if (_retrying) _scheduleReconnect();
      return;
    }
    // Kick behaviour is per device (its profile); timing stays global.
    final p = t.profile;
    final client = RadProClient(
      t,
      inactivityTimeout: _settings.replyTimeout,
      settleAfterTimeout: _settings.settleAfterTimeout,
      kickEnabled: p?.kickEnabled ?? _settings.kickEnabled,
      kickAfter: p?.kickAfter ?? _settings.kickAfter,
      kickCommand: p?.kickCommand ?? _settings.kickCommand,
      kickCollect: _settings.kickCollect,
      kickSettle: _settings.kickSettle,
      maxKicks: _settings.maxKicks,
    );
    _transport = t;
    _client = client;
    _failures = 0;
    client.closed.then((_) {
      if (identical(_client, client)) disconnect();
    });
    await _initialReads(client);
    if (gen != _gen || !identical(_client, client)) return;
    _retrying = false;
    _reconnectTry = 0;
    _setState(ConnState.connected);
    _timer = Timer.periodic(pollInterval, (_) => _tick());
  }

  Future<String> _get(RadProClient c, String name) async {
    final r = await c.request('GET $name');
    if (!r.ok) throw _ErrorReply(name);
    return r.value;
  }

  Future<void> _initialReads(RadProClient c) async {
    Future<void> step(
      String name,
      void Function(String v) apply, {
      bool retry = true,
    }) async {
      if (!identical(_client, c)) return;
      try {
        String v;
        try {
          v = await _get(c, name);
        } on RadProTimeout {
          if (!retry) rethrow;
          debugLog.add('ERR', 'initial GET $name timed out, retrying once');
          v = await _get(c, name);
        }
        apply(v);
      } on RadProClosed {
        rethrowClosed();
      } on _ErrorReply {
        // The device does not have this value: not a link failure.
        _unsupported.add(name);
        debugLog.add('INFO', 'device has no $name (ERROR reply), field hidden');
      } catch (e) {
        debugLog.add('ERR', 'initial GET $name: $e');
      }
    }

    try {
      await step('tubeSensitivity', (v) => _sensitivity = parseDecimal(v));
      await step('tubeType', (v) => _tubeType = v);
      await step('devicePower', (v) => _poweredOn = parseUInt32(v) != 0);
      await step('deviceTimeZone', (v) => _timeZone = parseDecimal(v));
      // Last, and never retried: the unit's two-part reply to GET deviceId has been seen to stall until a
      // later write, which would shift every reply after it (CH340 64-byte packet quirk).
      await step('deviceId', (v) => _info = parseDeviceId(v), retry: false);
    } on _Closed {
      // link vanished; closed future triggers disconnect()
    }
  }

  /// The unit's id; reads `GET deviceId` again if it failed at connect.
  /// Null when that fails too.
  Future<DeviceInfo?> refreshInfo() async {
    if (_info != null) return _info;
    final c = _client;
    if (_state != ConnState.connected || c == null) return null;
    try {
      final v = await _get(c, 'deviceId');
      if (identical(_client, c)) {
        _info = parseDeviceId(v);
        notifyListeners();
      }
    } catch (e) {
      debugLog.add('ERR', 'GET deviceId again: $e');
    }
    return _info;
  }

  Never rethrowClosed() => throw _Closed();

  Future<void> _tick() async {
    final c = _client;
    if (_state != ConnState.connected ||
        c == null ||
        _polling ||
        _holdPolls ||
        c.busy) {
      return;
    }
    _polling = true;
    try {
      final rate = parseDecimal(await _get(c, 'tubeRate'));
      final pulses = parseUInt32(await _get(c, 'tubePulseCount'));
      final batt = parseDecimal(await _get(c, 'deviceBatteryVoltage'));
      final dt = parseUInt32(await _get(c, 'deviceTime'));
      // Power can change on the unit itself (key, auto shutdown).
      final power = parseUInt32(await _get(c, 'devicePower')) != 0;
      if (!identical(_client, c)) return;
      final r = LiveReading(
        phoneTime: DateTime.now(),
        deviceTime: dt,
        rateCpm: rate,
        pulseCount: pulses,
        batteryV: batt,
      );
      _failures = 0;
      _latest = r;
      _poweredOn = power;
      _readings.add(r);
      notifyListeners();
    } catch (e) {
      if (!identical(_client, c)) return;
      _failures++;
      debugLog.add('ERR', 'poll failed ($_failures/3): $e');
      if (_failures >= 3) {
        await disconnect();
        // The cable is still in (no detach), so nothing else reconnects.
        _retrying = true;
        _reconnectTry = 0;
        _scheduleReconnect();
      }
    } finally {
      _polling = false;
    }
  }

  void _scheduleReconnect() {
    _reconnectTimer?.cancel();
    if (reconnectDelays.isEmpty) return;
    final d =
        reconnectDelays[_reconnectTry.clamp(0, reconnectDelays.length - 1)];
    _reconnectTry++;
    debugLog.add('STATE', 'reconnecting in ${d.inSeconds} s');
    notifyListeners();
    _reconnectTimer = Timer(d, () {
      if (_retrying && _state == ConnState.disconnected) _connect();
    });
  }

  void _cancelReconnect() {
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _retrying = false;
    _reconnectTry = 0;
  }

  /// Closes the link and forgets the unit's cached state. Also stops a
  /// pending reconnect (user's Disconnect, cable pulled).
  Future<void> disconnect() async {
    _cancelReconnect();
    final c = _client;
    final t = _transport;
    if (c == null && _state == ConnState.disconnected) return;
    final gen = ++_gen;
    _timer?.cancel();
    _timer = null;
    _client = null;
    _transport = null;
    _info = null;
    _sensitivity = null;
    _tubeType = null;
    _poweredOn = null;
    _timeZone = null;
    _latest = null;
    _unsupported.clear();
    c?.dispose();
    try {
      await t?.close();
    } catch (e) {
      debugLog.add('ERR', 'close failed: $e');
    }
    if (gen == _gen) _setState(ConnState.disconnected);
  }

  // ---- Controls. Each returns true on OK, false on ERROR, throws on
  // timeout/closed. Argument and connection checks throw synchronously.

  RadProClient _requireClient() {
    final c = _client;
    if (_state != ConnState.connected || c == null) {
      throw StateError('Unit not connected');
    }
    return c;
  }

  Future<bool> _set(RadProClient c, String command) async {
    final r = await c.request(command);
    debugLog.add('CTRL', '$command -> ${r.ok ? 'OK' : 'ERROR'}');
    return r.ok;
  }

  /// `SET deviceTime <unix s>` then `SET deviceTimeZone <hours>`.
  Future<SyncResult> syncTime(DateTime now, Duration offset) {
    final c = _requireClient();
    return () async {
      if (!await _set(
        c,
        'SET deviceTime ${now.millisecondsSinceEpoch ~/ 1000}',
      )) {
        return SyncResult.timeRefused;
      }
      if (!await _set(c, 'SET deviceTimeZone ${formatTimeZone(offset)}')) {
        return SyncResult.zoneRefused;
      }
      _timeZone = unitTimeZoneHours(offset).toDouble();
      notifyListeners();
      return SyncResult.ok;
    }();
  }

  /// [syncTime] sent right after the phone's next full second, so the unit
  /// (whole seconds only) starts that second in step with the phone. Polls
  /// are held meanwhile and the link must be idle first, so the time is not
  /// queued behind a poll and sent late. Whether the FM33 RTC also restarts
  /// its sub-second count on the write is unknown.
  Future<SyncResult> syncTimeOnSecond(
    Duration offset, {
    DateTime Function() clock = DateTime.now,
  }) async {
    final c = _requireClient();
    _holdPolls = true;
    try {
      final idleBy = clock().add(const Duration(seconds: 10));
      while (c.busy) {
        if (clock().isAfter(idleBy)) throw RadProTimeout('link busy');
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      final ms = clock().millisecondsSinceEpoch;
      await Future<void>.delayed(Duration(milliseconds: 1000 - ms % 1000));
      final now = clock();
      // Round: a timer firing a few ms early must not send the previous second.
      final second = (now.millisecondsSinceEpoch + 500) ~/ 1000;
      return await syncTime(
        DateTime.fromMillisecondsSinceEpoch(second * 1000),
        offset,
      );
    } finally {
      _holdPolls = false;
    }
  }

  Future<bool> setPower(bool on) {
    final c = _requireClient();
    return () async {
      final ok = await _set(c, 'SET devicePower ${on ? 1 : 0}');
      if (ok) {
        _poweredOn = on;
        notifyListeners();
      }
      return ok;
    }();
  }

  Future<bool> eraseDatalog() => _set(_requireClient(), 'RESET datalog');

  static void _checkUInt32(int v, String name) {
    if (v < 0 || v > 0xFFFFFFFF) {
      throw ArgumentError.value(v, name, 'must be 0...4294967295');
    }
  }

  Future<bool> setTubeTime(int seconds) {
    _checkUInt32(seconds, 'seconds');
    return _set(_requireClient(), 'SET tubeTime $seconds');
  }

  Future<bool> setTubePulseCount(int count) {
    _checkUInt32(count, 'count');
    return _set(_requireClient(), 'SET tubePulseCount $count');
  }

  /// Reads `GET tubeTime` (seconds), for the controls dialog default.
  Future<int> readTubeTime() async =>
      parseUInt32(await _get(_requireClient(), 'tubeTime'));

  /// Reads `GET tubePulseCount` now, for the controls dialog default.
  Future<int> readPulseCount() async =>
      parseUInt32(await _get(_requireClient(), 'tubePulseCount'));

  @override
  void dispose() {
    _timer?.cancel();
    _reconnectTimer?.cancel();
    _readings.close();
    super.dispose();
  }
}

/// Offset in hours with up to 2 decimals, at least one (`2.0`, `5.5`, `5.75`, `-3.5`).
String formatTimeZone(Duration offset) {
  var s = (offset.inMinutes / 60).toStringAsFixed(2);
  s = s.replaceFirst(RegExp(r'0$'), '');
  return s == '-0.0' ? '0.0' : s;
}

/// The zone the unit will actually store: the firmware keeps whole hours
/// only, as `(int)(value + 12) - 12` (rtc.c `setDeviceTimeZone`).
int unitTimeZoneHours(Duration offset) =>
    (offset.inMinutes / 60 + 12).floor() - 12;

/// Unit clock minus phone clock, rounded to whole seconds. The unit reports
/// whole seconds, so the result is good to about ±1 s.
int clockDiffSeconds(int deviceTime, DateTime phone) =>
    ((deviceTime * 1000 - phone.millisecondsSinceEpoch) / 1000).round();

class _Closed implements Exception {}

/// The device answered ERROR to a GET.
class _ErrorReply implements Exception {
  _ErrorReply(this.name);

  final String name;

  @override
  String toString() => 'ERROR reply to GET $name';
}
