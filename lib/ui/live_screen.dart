import 'package:flutter/material.dart';

import '../datalog/datalog_importer.dart';
import '../device/device_service.dart';
import '../logging/log_recorder.dart';
import '../model/models.dart';
import 'dose_unit_dialog.dart';
import 'format.dart';
import '../settings/settings_scope.dart';
import 'theme.dart';

/// Dose rate with about 3 significant digits: 0.073, 1.46, 12.3.
String fmtDose(double v) => v < 1
    ? v.toStringAsFixed(3)
    : (v < 10 ? v.toStringAsFixed(2) : v.toStringAsFixed(1));

/// Tube line under the readouts. Leaves out what the unit answered ERROR to
/// ([absent]); null when it has neither.
String? tubeLine(String? type, double? sens, Set<String> absent) {
  final noType = absent.contains('tubeType');
  final noSens = absent.contains('tubeSensitivity');
  final sensText = sens != null ? '$sens cpm per µSv/h' : 'sensitivity --';
  if (noType && noSens) return null;
  if (noType) return sens != null ? 'Sensitivity $sensText' : 'Sensitivity --';
  if (type == null) return 'Tube --';
  return noSens ? 'Tube $type' : 'Tube $type, $sensText';
}

class LiveScreen extends StatelessWidget {
  const LiveScreen({
    super.key,
    required this.device,
    required this.recorder,
    required this.importer,
  });

  final DeviceService device;
  final LogRecorder recorder;
  final DatalogImporter importer;

  Future<void> _start(BuildContext context) async {
    final unit = await pickDoseUnit(
      context,
      'Dose unit for this log',
      preferred: SettingsScope.maybeOf(context)?.value.doseUnit,
    );
    if (unit != null) await recorder.start(unit);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([device, recorder, importer]),
      builder: (context, _) {
        final text = Theme.of(context).textTheme;
        final c = AppColors.of(context);
        final connected = device.state == ConnState.connected;
        final r = connected ? device.latest : null;
        final sens = device.sensitivity;
        // Hero: dose rate in the log's unit (µSv/h when not logging); cpm
        // when the log is "cpm only" or the sensitivity is unknown.
        final unit = recorder.recording ? recorder.unit! : DoseUnit.uSvh;
        final showDose = unit != DoseUnit.cpm && sens != null && sens > 0;
        final dose = (r != null && showDose) ? r.rateCpm / sens : null;
        final cpm = r?.rateCpm;

        final hero = showDose
            ? (dose != null ? fmtDose(dose) : '--')
            : (cpm != null ? cpm.toStringAsFixed(1) : '--');

        return ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, messageRoom),
          children: [
            if (importer.busy)
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(
                      'Downloading the unit log '
                      '(${fmtBytes(importer.bytesReceived)}). '
                      '${recorder.recording ? 'Live logging pauses until it ends.' : 'Live values pause until it ends.'}',
                    ),
                  ),
                ),
              ),
            const SizedBox(height: 16),
            Text(
              showDose ? 'Dose rate' : 'Count rate',
              style: text.labelLarge?.copyWith(color: c.muted),
            ),
            Text(hero, style: text.displayLarge),
            Text(
              showDose ? unit.label : 'cpm',
              style: text.titleLarge?.copyWith(color: c.muted),
            ),
            if (showDose) ...[
              const SizedBox(height: 8),
              Text(
                cpm != null ? '${cpm.toStringAsFixed(1)} cpm' : '-- cpm',
                style: text.titleMedium,
              ),
            ],
            if (!connected) ...[
              const SizedBox(height: 16),
              Text(
                device.state == ConnState.connecting
                    ? 'Connecting to the unit.'
                    : 'Plug the unit into the phone with a USB-C cable. '
                          'It connects by itself.',
                style: text.bodyLarge?.copyWith(color: c.muted),
              ),
            ],
            const SizedBox(height: 24),
            const Divider(),
            const SizedBox(height: 16),
            Row(
              children: [
                _readout(
                  context,
                  'Pulses',
                  r != null ? fmtCount(r.pulseCount) : '--',
                ),
                _readout(
                  context,
                  'Battery',
                  r != null ? '${r.batteryV.toStringAsFixed(2)} V' : '--',
                ),
                _readout(
                  context,
                  'Unit clock',
                  r?.deviceTime != null ? fmtTime(r!.deviceTime! * 1000) : '--',
                ),
              ],
            ),
            if (tubeLine(device.tubeType, sens, device.unsupported)
                case final line?) ...[
              const SizedBox(height: 12),
              Text(line, style: text.bodyMedium?.copyWith(color: c.muted)),
            ],
            const SizedBox(height: 32),
            if (recorder.recording) _recordingBanner(context),
            FilledButton.icon(
              icon: Icon(
                recorder.recording ? Icons.stop : Icons.fiber_manual_record,
              ),
              label: Text(recorder.recording ? 'Stop log' : 'Start log'),
              onPressed: recorder.recording
                  ? recorder.stop
                  : (connected ? () => _start(context) : null),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              icon: Icon(connected ? Icons.usb_off : Icons.usb),
              label: Text(
                device.state == ConnState.connecting
                    ? 'Connecting'
                    : connected
                    ? 'Disconnect'
                    : (device.reconnecting
                          ? 'Link lost, retrying. Connect now'
                          : 'Connect'),
              ),
              onPressed: device.state == ConnState.connecting
                  ? null
                  : (connected ? device.disconnect : device.connect),
            ),
          ],
        );
      },
    );
  }

  Widget _recordingBanner(BuildContext context) {
    final c = AppColors.of(context);
    final text = Theme.of(context).textTheme;
    final start = recorder.startedAtMs;
    final elapsed = start == null
        ? ''
        : fmtDuration(
            Duration(
              milliseconds: DateTime.now().millisecondsSinceEpoch - start,
            ),
          );
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        children: [
          Icon(Icons.circle, size: 12, color: c.attention),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Logging for $elapsed, ${fmtCount(recorder.readingCount)} readings',
              style: text.titleMedium,
            ),
          ),
        ],
      ),
    );
  }

  Widget _readout(BuildContext context, String label, String value) {
    final text = Theme.of(context).textTheme;
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: text.labelMedium?.copyWith(
              color: AppColors.of(context).muted,
            ),
          ),
          const SizedBox(height: 2),
          Text(value, style: text.titleMedium),
        ],
      ),
    );
  }
}
