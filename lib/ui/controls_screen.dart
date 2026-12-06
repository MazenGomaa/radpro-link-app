import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_version.dart';
import '../datalog/datalog_importer.dart';
import '../debug/debug_log.dart';
import '../device/device_service.dart';
import 'format.dart';
import 'theme.dart';

class ControlsScreen extends StatelessWidget {
  const ControlsScreen({
    super.key,
    required this.device,
    required this.importer,
  });

  final DeviceService device;
  final DatalogImporter importer;

  /// Runs a control and says what happened: [done] on OK, [refused] when the
  /// unit answers ERROR.
  Future<void> _run(
    BuildContext context,
    String done,
    String refused,
    Future<bool> Function() action,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    String msg;
    try {
      msg = await action() ? done : refused;
    } catch (e) {
      msg = 'Could not reach the unit: $e';
    }
    debugLog.add('CTRL', msg);
    showMessage(messenger, msg);
  }

  Future<int?> _askNumber(
    BuildContext context,
    String title,
    String label,
    int initial, {
    String Function(int v)? preview,
  }) async {
    final ctrl = TextEditingController(text: '$initial');
    try {
      return await _numberDialog(context, title, ctrl, label, preview);
    } finally {
      ctrl.dispose();
    }
  }

  Future<int?> _numberDialog(
    BuildContext context,
    String title,
    TextEditingController ctrl,
    String label,
    String Function(int v)? preview,
  ) {
    String helper() {
      final v = int.tryParse(ctrl.text);
      if (v == null || v > 0xFFFFFFFF) return '0 to 4,294,967,295';
      return preview?.call(v) ?? '0 to 4,294,967,295';
    }

    return showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: StatefulBuilder(
          builder: (ctx, setLocal) => TextField(
            controller: ctrl,
            autofocus: true,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            onChanged: (_) => setLocal(() {}),
            decoration: InputDecoration(labelText: label, helperText: helper()),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () {
              final v = int.tryParse(ctrl.text);
              if (v == null || v > 0xFFFFFFFF) return;
              Navigator.pop(ctx, v);
            },
            child: const Text('Set'),
          ),
        ],
      ),
    );
  }

  Future<void> _syncTime(BuildContext context) async {
    final now = DateTime.now();
    final off = now.timeZoneOffset;
    final unitZone = unitTimeZoneHours(off);
    if (off.inMinutes % 60 != 0) {
      final go = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Time zone'),
          content: Text(
            'The phone is at UTC${formatTimeZone(off)} h. The unit only stores '
            'whole-hour zones and will use UTC${unitZone >= 0 ? '+' : ''}$unitZone. '
            'The unit clock itself (UTC) is set exactly.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Sync'),
            ),
          ],
        ),
      );
      if (go != true) return;
    }
    if (!context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    String msg;
    try {
      msg = switch (await device.syncTimeOnSecond(off)) {
        SyncResult.ok => 'Unit clock set to phone time',
        SyncResult.timeRefused => 'The unit refused the new time',
        SyncResult.zoneRefused =>
          'Unit clock set, but the unit refused the time zone',
      };
    } catch (e) {
      msg = 'Could not reach the unit: $e';
    }
    debugLog.add('CTRL', msg);
    showMessage(messenger, msg);
  }

  /// Reads the current value for a dialog; null (and a message) if the unit
  /// did not answer: the dialog must never pre-fill a made-up value.
  Future<int?> _readCurrent(
    BuildContext context,
    String what,
    Future<int> Function() read,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      return await read();
    } catch (e) {
      debugLog.add('ERR', 'read $what: $e');
      showMessage(messenger, 'Could not read the current $what. Try again.');
      return null;
    }
  }

  Future<void> _tubeTime(BuildContext context) async {
    final current = await _readCurrent(
      context,
      'tube time',
      device.readTubeTime,
    );
    if (current == null || !context.mounted) return;
    final v = await _askNumber(
      context,
      'Set tube time',
      'Tube life time in seconds',
      current,
      preview: (v) => '= ${fmtHours(v)}',
    );
    if (v == null || !context.mounted) return;
    await _run(
      context,
      'Tube time set to ${fmtHours(v)}',
      'The unit refused the tube time',
      () => device.setTubeTime(v),
    );
  }

  Future<void> _pulseCount(BuildContext context) async {
    final current = await _readCurrent(
      context,
      'pulse count',
      device.readPulseCount,
    );
    if (current == null || !context.mounted) return;
    final v = await _askNumber(
      context,
      'Set tube pulse count',
      'Pulse count',
      current,
      preview: (v) => fmtCount(v),
    );
    if (v == null || !context.mounted) return;
    await _run(
      context,
      'Pulse count set to ${fmtCount(v)}',
      'The unit refused the pulse count',
      () => device.setTubePulseCount(v),
    );
  }

  Future<void> _erase(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Erase the unit log?'),
        content: const Text(
          'Erase all records stored in the unit? This cannot be undone. '
          'Download them first from History if you need them.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Erase'),
          ),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    await _run(
      context,
      'Unit log erased',
      'The unit refused to erase its log',
      device.eraseDatalog,
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([device, importer]),
      builder: (context, _) {
        final connected = device.state == ConnState.connected;
        final enabled = connected && !importer.busy;
        final info = device.info;
        final r = device.latest;
        final clockDiff = (connected && r?.deviceTime != null)
            ? clockDiffSeconds(r!.deviceTime!, r.phoneTime)
            : null;
        final tz = device.timeZone;
        final absent = device.unsupported;
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, messageRoom),
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  children: [
                    _row('Hardware', info?.hardware ?? '--'),
                    _row('Software', info?.software ?? '--'),
                    _row('UID', info?.uid ?? '--'),
                    if (!absent.contains('tubeType'))
                      _row('Tube', device.tubeType ?? '--'),
                    if (!absent.contains('tubeSensitivity'))
                      _row(
                        'Sensitivity',
                        device.sensitivity != null
                            ? '${device.sensitivity} cpm/(µSv/h)'
                            : '--',
                      ),
                    _row(
                      'Power',
                      device.poweredOn == null
                          ? '--'
                          : (device.poweredOn! ? 'on' : 'off'),
                    ),
                    if (!absent.contains('deviceTimeZone'))
                      _row(
                        'Unit time zone',
                        tz == null
                            ? '--'
                            : 'UTC${tz >= 0 ? '+' : ''}${tz.toStringAsFixed(0)}',
                      ),
                    _row(
                      'Unit clock (UTC)',
                      connected && r?.deviceTime != null
                          ? fmtDeviceTime(r!.deviceTime!)
                          : '--',
                    ),
                    _row(
                      'Unit clock - phone',
                      clockDiff == null
                          ? '--'
                          : '${clockDiff > 0 ? '+' : ''}$clockDiff s (±1 s)',
                    ),
                  ],
                ),
              ),
            ),
            if (importer.busy)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  'Controls are disabled while downloading from the unit.',
                ),
              ),
            const SizedBox(height: 8),
            FilledButton.icon(
              icon: const Icon(Icons.schedule),
              label: const Text('Set unit clock to phone time'),
              onPressed: enabled ? () => _syncTime(context) : null,
            ),
            const SizedBox(height: 8),
            SwitchListTile(
              title: const Text('Unit power'),
              subtitle: const Text(
                'Turns the unit on or off. The link stays up while it is off.',
              ),
              value: device.poweredOn ?? false,
              onChanged: enabled && device.poweredOn != null
                  ? (v) => _run(
                      context,
                      v ? 'Unit turned on' : 'Unit turned off',
                      v
                          ? 'The unit refused to turn on'
                          : 'The unit refused to turn off',
                      () => device.setPower(v),
                    )
                  : null,
            ),
            const SizedBox(height: 8),
            OutlinedButton(
              onPressed: enabled ? () => _tubeTime(context) : null,
              child: const Text('Set tube time'),
            ),
            const SizedBox(height: 8),
            OutlinedButton(
              onPressed: enabled ? () => _pulseCount(context) : null,
              child: const Text('Set tube pulse count'),
            ),
            const SizedBox(height: 24),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: Theme.of(context).colorScheme.error,
              ),
              icon: const Icon(Icons.delete_forever_outlined),
              label: const Text('Erase the unit log'),
              onPressed: enabled ? () => _erase(context) : null,
            ),
            const SizedBox(height: 24),
            Text(
              'Rad Pro Link $appVersion',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: AppColors.of(context).muted),
            ),
          ],
        );
      },
    );
  }

  Widget _row(String k, String v) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: Text(k)),
        Flexible(child: Text(v, textAlign: TextAlign.right)),
      ],
    ),
  );
}
