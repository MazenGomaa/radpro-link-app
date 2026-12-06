import 'package:flutter/material.dart';

import '../debug/debug_log.dart';
import '../device/connection_profile.dart';
import '../device/device_registry.dart';
import '../device/serial_transport.dart';
import '../model/models.dart';
import '../settings/app_settings.dart';
import '../settings/setting_spec.dart';
import '../settings/settings_store.dart';
import 'theme.dart';

const _savedNextConnect = 'Saved. Applies on the next connect';
const _savedNow = 'Saved. Applied now';

/// Settings main page: one row per group; each opens its own page. With a
/// [registry], a "Device profiles" row lists the per-device values.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key, required this.store, this.registry});

  final SettingsStore store;
  final DeviceRegistry? registry;

  static IconData iconOf(SettingsGroup g) => switch (g) {
    SettingsGroup.connection => Icons.usb,
    SettingsGroup.polling => Icons.timer_outlined,
    SettingsGroup.linkTiming => Icons.swap_horiz,
    SettingsGroup.logging => Icons.fiber_manual_record_outlined,
    SettingsGroup.datalogImport => Icons.download_outlined,
    SettingsGroup.debug => Icons.bug_report_outlined,
    SettingsGroup.defaults => Icons.tune,
  };

  static String summaryOf(SettingsGroup g, AppSettings s) => switch (g) {
    SettingsGroup.connection =>
      '${s.baud} ${s.dataBits}${s.parity.name[0].toUpperCase()}'
          '${s.stopBits} · '
          '${s.autoConnectOnAttach ? 'connect on attach' : 'manual connect'}',
    SettingsGroup.polling => 'Every ${s.pollInterval.inMilliseconds} ms',
    SettingsGroup.linkTiming =>
      'Timeout ${s.replyTimeout.inMilliseconds} ms · '
          'kick ${s.kickEnabled ? 'on' : 'off'}',
    SettingsGroup.logging => 'Stale after ${s.staleAfter.inSeconds} s',
    SettingsGroup.datalogImport =>
      '${s.datalogAttempts} attempts · clock valid from '
          '${_date(s.clockValidFrom)}',
    SettingsGroup.debug => '${s.logLength} lines',
    SettingsGroup.defaults => 'Dose unit ${s.doseUnit.label}',
  };

  Future<void> _resetAll(BuildContext context) async {
    if (!await _confirm(
      context,
      'Reset all settings to defaults?',
      'Reset all',
    )) {
      return;
    }
    await store.resetAll();
    debugLog.capacity = store.value.logLength;
    if (context.mounted) {
      showMessage(ScaffoldMessenger.of(context), 'All settings reset');
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final reg = registry;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Settings'),
        actions: [
          PopupMenuButton<void>(
            tooltip: 'More',
            itemBuilder: (_) => [
              PopupMenuItem<void>(
                onTap: () => _resetAll(context),
                child: const Text('Reset all settings'),
              ),
            ],
          ),
        ],
      ),
      body: ListenableBuilder(
        listenable: Listenable.merge([store, ?reg]),
        builder: (context, _) => ListView(
          padding: const EdgeInsets.only(bottom: messageRoom),
          children: [
            ListTile(
              leading: Icon(Icons.info_outline, color: scheme.primary),
              title: const Text('Changes apply on the next connect'),
              subtitle: const Text('The debug log length applies at once.'),
            ),
            const Divider(height: 1),
            for (final g in SettingsGroup.values)
              ListTile(
                leading: Icon(iconOf(g)),
                title: Text(g.label),
                subtitle: Text(summaryOf(g, store.value)),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(builder: (_) => _groupPage(g, store)),
                ),
              ),
            if (reg != null) ...[
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.devices_other),
                title: const Text('Device profiles'),
                subtitle: Text(
                  reg.profiledDevices.isEmpty
                      ? 'None yet: a device gets one when first connected'
                      : '${reg.profiledDevices.length} device(s)',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => _ProfilesPage(registry: reg, store: store),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

String _date(int unixSeconds) {
  final d = DateTime.fromMillisecondsSinceEpoch(
    unixSeconds * 1000,
    isUtc: true,
  );
  String two(int n) => n.toString().padLeft(2, '0');
  return '${d.year}-${two(d.month)}-${two(d.day)}';
}

Future<bool> _confirm(BuildContext context, String title, String action) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(ctx).pop(true),
          child: Text(action),
        ),
      ],
    ),
  );
  return ok ?? false;
}

/// Display text of one stored value.
String _show(SettingSpec<dynamic> spec, Object v) {
  if (spec.key == 'clockValidFromS') return _date(v as int);
  if (spec.key == 'doseUnit') return DoseUnit.values.byName(v as String).label;
  if (spec.key == 'parity') {
    final s = v as String;
    return s[0].toUpperCase() + s.substring(1);
  }
  final text = v is List ? v.join(', ') : '$v';
  return spec.unit.isEmpty ? text : '$text ${spec.unit}';
}

/// Page of one Settings group.
Widget _groupPage(SettingsGroup group, SettingsStore store) {
  final hasProfileKeys = appSettingSpecs.any(
    (s) => s.group == group && ConnectionProfile.keys.contains(s.key),
  );
  return _SpecListPage(
    title: group.label,
    specs: appSettingSpecs.where((s) => s.group == group).toList(),
    listenable: store,
    valueOf: (k) => store.value.valueOf(k),
    note: hasProfileKeys
        ? 'Connection and kick values here are the starting values for a '
              'device used for the first time. A device already used keeps its '
              'own values: Settings > Device profiles.'
        : null,
    save: (spec, v) async {
      await store.update(store.value.withValue(spec.key, v));
      if (spec.key == 'logLength') {
        debugLog.capacity = v as int;
        return _savedNow;
      }
      return _savedNextConnect;
    },
    resetLabel: 'Reset ${group.label}',
    resetConfirm: 'Reset ${group.label} to defaults?',
    reset: () async {
      await store.resetGroup(group);
      if (group == SettingsGroup.debug) {
        debugLog.capacity = store.value.logLength;
      }
      return '${group.label} reset';
    },
  );
}

/// List of the devices that have a profile.
class _ProfilesPage extends StatelessWidget {
  const _ProfilesPage({required this.registry, required this.store});

  final DeviceRegistry registry;
  final SettingsStore store;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Device profiles')),
      body: ListenableBuilder(
        listenable: registry,
        builder: (context, _) {
          final devices = registry.profiledDevices;
          if (devices.isEmpty) {
            return const ListTile(
              leading: Icon(Icons.info_outline),
              title: Text('No device profiles yet'),
              subtitle: Text(
                'A device gets a profile the first time the app connects '
                'to it.',
              ),
            );
          }
          return ListView(
            children: [
              for (final d in devices)
                ListTile(
                  leading: Icon(
                    registry.remembered?.matches(d) ?? false
                        ? Icons.check_circle
                        : Icons.usb,
                  ),
                  title: Text(d.product.isNotEmpty ? d.product : d.idText),
                  subtitle: Text(
                    '${d.idText} · '
                    '${registry.profileFor(d, store.value)}',
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(builder: (_) => _profilePage(d)),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _profilePage(UsbDeviceRef d) {
    ConnectionProfile current() => registry.profileFor(d, store.value);
    return _SpecListPage(
      title: d.product.isNotEmpty ? '${d.product} (${d.idText})' : d.idText,
      specs: profileSpecs,
      listenable: registry,
      valueOf: (k) => current().valueOf(k),
      note: 'Used for this device only.',
      save: (spec, v) async {
        await registry.saveProfile(d, current().withValue(spec.key, v));
        return _savedNextConnect;
      },
      resetLabel: 'Reset to preset',
      resetConfirm: 'Reset this device to its preset?',
      reset: () async {
        await registry.saveProfile(
          d,
          presetFor(vid: d.vid, pid: d.pid, settings: store.value),
        );
        return 'Profile reset';
      },
    );
  }
}

/// A page of settings rows: switches save at once; other values open a
/// dialog with Save. Used for Settings groups and device profiles.
class _SpecListPage extends StatelessWidget {
  const _SpecListPage({
    required this.title,
    required this.specs,
    required this.listenable,
    required this.valueOf,
    required this.save,
    required this.resetLabel,
    required this.resetConfirm,
    required this.reset,
    this.note,
  });

  final String title;
  final List<SettingSpec<dynamic>> specs;
  final Listenable listenable;
  final Object Function(String key) valueOf;

  /// Stores the value; returns the confirmation text.
  final Future<String> Function(SettingSpec<dynamic> spec, Object v) save;
  final String resetLabel;
  final String resetConfirm;
  final Future<String> Function() reset;
  final String? note;

  Future<void> _save(
    BuildContext context,
    SettingSpec<dynamic> spec,
    Object v,
  ) async {
    final msg = await save(spec, v);
    if (context.mounted) showMessage(ScaffoldMessenger.of(context), msg);
  }

  Future<void> _edit(BuildContext context, SettingSpec<dynamic> spec) async {
    final cur = valueOf(spec.key);
    Object? picked;
    if (spec.key == 'clockValidFromS') {
      final d = await showDatePicker(
        context: context,
        initialDate: DateTime.fromMillisecondsSinceEpoch(
          (cur as int) * 1000,
          isUtc: true,
        ),
        firstDate: DateTime.utc(2000),
        lastDate: DateTime.now(),
        helpText: spec.label,
      );
      if (d != null) {
        picked =
            DateTime.utc(d.year, d.month, d.day).millisecondsSinceEpoch ~/ 1000;
      }
    } else if (spec.allowed != null) {
      picked = await showDialog<Object>(
        context: context,
        builder: (ctx) => SimpleDialog(
          title: Text(spec.label),
          children: [
            for (final a in spec.allowed!)
              ListTile(
                leading: Icon(
                  a == cur
                      ? Icons.radio_button_checked
                      : Icons.radio_button_off,
                ),
                title: Text(_show(spec, a as Object)),
                onTap: () => Navigator.of(ctx).pop(a),
              ),
          ],
        ),
      );
    } else {
      picked = await showDialog<Object>(
        context: context,
        builder: (_) => _EditDialog(spec: spec, current: cur),
      );
    }
    if (picked != null && context.mounted) await _save(context, spec, picked);
  }

  Future<void> _reset(BuildContext context) async {
    if (!await _confirm(context, resetConfirm, 'Reset')) return;
    final msg = await reset();
    if (context.mounted) showMessage(ScaffoldMessenger.of(context), msg);
  }

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return Scaffold(
      appBar: AppBar(
        title: Text(title),
        actions: [
          PopupMenuButton<void>(
            tooltip: 'More',
            itemBuilder: (_) => [
              PopupMenuItem<void>(
                onTap: () => _reset(context),
                child: Text(resetLabel),
              ),
            ],
          ),
        ],
      ),
      body: ListenableBuilder(
        listenable: listenable,
        builder: (context, _) => ListView(
          padding: const EdgeInsets.only(bottom: messageRoom),
          children: [
            if (note != null)
              ListTile(
                leading: Icon(Icons.info_outline, color: muted),
                subtitle: Text(note!),
              ),
            for (final spec in specs)
              if (valueOf(spec.key) case final bool on)
                SwitchListTile(
                  title: Text(spec.label),
                  subtitle: Text(spec.help),
                  value: on,
                  onChanged: (v) => _save(context, spec, v),
                )
              else
                ListTile(
                  title: Text(spec.label),
                  subtitle: Text(_show(spec, valueOf(spec.key))),
                  trailing: const Icon(Icons.edit_outlined, size: 20),
                  onTap: () => _edit(context, spec),
                ),
          ],
        ),
      ),
    );
  }
}

/// Text entry for one value: shows help and range, Save only when valid.
class _EditDialog extends StatefulWidget {
  const _EditDialog({required this.spec, required this.current});

  final SettingSpec<dynamic> spec;
  final Object current;

  @override
  State<_EditDialog> createState() => _EditDialogState();
}

class _EditDialogState extends State<_EditDialog> {
  late final TextEditingController _text;
  Object? _value;
  String? _error;

  SettingSpec<dynamic> get spec => widget.spec;

  @override
  void initState() {
    super.initState();
    final v = widget.current;
    _text = TextEditingController(text: v is List ? v.join(', ') : '$v');
    _value = v;
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _onChanged(String raw) {
    final cur = widget.current;
    final Object? parsed = switch (cur) {
      int _ => int.tryParse(raw.trim()),
      List _ => spec.parse?.call(raw),
      _ => raw,
    };
    setState(() {
      _value = parsed;
      _error = parsed == null
          ? (cur is int
                ? 'Enter a whole number'
                : 'Enter whole numbers separated by commas')
          : spec.validate(parsed);
    });
  }

  String get _range {
    final u = spec.unit.isEmpty ? '' : ' ${spec.unit}';
    if (spec.min != null && spec.max != null) {
      return 'Range ${spec.min} to ${spec.max}$u';
    }
    return '';
  }

  @override
  Widget build(BuildContext context) {
    final valid = _error == null && _value != null;
    final text = Theme.of(context).textTheme;
    return AlertDialog(
      title: Text(spec.label),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(spec.help, style: text.bodyMedium),
          const SizedBox(height: 12),
          TextField(
            key: const ValueKey('edit-field'),
            controller: _text,
            autofocus: true,
            keyboardType: widget.current is String
                ? TextInputType.text
                : TextInputType.number,
            decoration: InputDecoration(
              suffixText: spec.unit.isEmpty ? null : spec.unit,
              helperText: _range.isEmpty ? null : _range,
              errorText: _error,
              errorMaxLines: 2,
            ),
            onChanged: _onChanged,
            onSubmitted: (_) {
              if (valid) Navigator.of(context).pop(_value);
            },
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: valid ? () => Navigator.of(context).pop(_value) : null,
          child: const Text('Save'),
        ),
      ],
    );
  }
}
