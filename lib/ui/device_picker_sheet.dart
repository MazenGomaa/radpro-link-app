import 'package:flutter/material.dart';

import '../device/device_registry.dart';
import '../device/device_service.dart';
import '../device/serial_transport.dart';
import '../settings/app_settings.dart';
import '../settings/settings_scope.dart';
import 'theme.dart';

/// Bottom sheet to choose how and to what the app connects: USB or
/// Bluetooth, and which USB device. Tapping a device remembers it and
/// connects to it.
Future<void> showDevicePicker(
  BuildContext context, {
  required DeviceRegistry registry,
  required DeviceService device,
  Future<List<UsbDeviceRef>> Function() lister = UsbSerialTransport.list,
}) {
  final store = SettingsScope.maybeOf(context);
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _DevicePickerSheet(
      registry: registry,
      device: device,
      lister: lister,
      settings: () => store?.value ?? AppSettings.defaults,
    ),
  );
}

class _DevicePickerSheet extends StatefulWidget {
  const _DevicePickerSheet({
    required this.registry,
    required this.device,
    required this.lister,
    required this.settings,
  });

  final DeviceRegistry registry;
  final DeviceService device;
  final Future<List<UsbDeviceRef>> Function() lister;
  final AppSettings Function() settings;

  @override
  State<_DevicePickerSheet> createState() => _DevicePickerSheetState();
}

class _DevicePickerSheetState extends State<_DevicePickerSheet> {
  late Future<List<UsbDeviceRef>> _devices = widget.lister();

  DeviceRegistry get _reg => widget.registry;

  void _refresh() {
    final next = widget.lister();
    setState(() {
      _devices = next;
    });
  }

  Future<void> _pick(UsbDeviceRef ref) async {
    await _reg.remember(ref, _reg.profileFor(ref, widget.settings()));
    if (mounted) Navigator.of(context).pop();
    await widget.device.disconnect();
    await widget.device.connect();
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return ListenableBuilder(
      listenable: _reg,
      builder: (context, _) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.8,
          ),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(0, 0, 0, 16),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 8, 8),
                child: Row(
                  children: [
                    Expanded(child: Text('Device', style: text.titleLarge)),
                    if (_reg.type == ConnectionType.usb)
                      IconButton(
                        tooltip: 'Refresh',
                        icon: const Icon(Icons.refresh),
                        onPressed: _refresh,
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: SegmentedButton<ConnectionType>(
                  segments: const [
                    ButtonSegment(
                      value: ConnectionType.usb,
                      icon: Icon(Icons.usb),
                      label: Text('USB'),
                    ),
                    ButtonSegment(
                      value: ConnectionType.bluetooth,
                      icon: Icon(Icons.bluetooth),
                      label: Text('Bluetooth'),
                    ),
                  ],
                  selected: {_reg.type},
                  onSelectionChanged: (s) => _reg.setType(s.single),
                ),
              ),
              const SizedBox(height: 8),
              if (_reg.type == ConnectionType.bluetooth)
                const _Note(
                  icon: Icons.bluetooth_disabled,
                  text: 'Bluetooth: coming in the next version',
                )
              else
                _usbList(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _usbList() => FutureBuilder<List<UsbDeviceRef>>(
    future: _devices,
    builder: (context, snap) {
      if (snap.connectionState != ConnectionState.done) {
        return const Padding(
          padding: EdgeInsets.all(24),
          child: Center(child: CircularProgressIndicator()),
        );
      }
      if (snap.hasError) {
        return _Note(
          icon: Icons.error_outline,
          text: 'Could not list USB devices: ${snap.error}',
        );
      }
      final found = snap.data ?? const [];
      final remembered = _reg.remembered;
      final rememberedAttached =
          remembered != null && found.any(remembered.matches);
      return Column(
        children: [
          if (found.isEmpty && remembered == null)
            const _Note(
              icon: Icons.usb_off,
              text: 'No USB serial device found. Plug the unit in.',
            ),
          if (remembered != null && !rememberedAttached)
            _tile(remembered, attached: false),
          for (final d in found) _tile(d, attached: true),
          if (found.isNotEmpty && !rememberedAttached)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Text(
                'Tap a device to remember it and connect.',
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: AppColors.of(context).muted),
              ),
            ),
        ],
      );
    },
  );

  Widget _tile(UsbDeviceRef d, {required bool attached}) {
    final scheme = Theme.of(context).colorScheme;
    final muted = AppColors.of(context).muted;
    final isRemembered = _reg.remembered?.matches(d) ?? false;
    final open = widget.device.currentRef?.matches(d) ?? false;
    final title = d.product.isNotEmpty ? d.product : d.name;
    final details = [
      if (d.manufacturer.isNotEmpty) d.manufacturer,
      d.idText,
      if (!attached) 'not attached',
      if (open) 'connected',
    ].join(' · ');
    return ListTile(
      leading: Icon(
        isRemembered ? Icons.check_circle : Icons.usb,
        color: isRemembered ? scheme.primary : muted,
      ),
      title: Text(title),
      subtitle: isRemembered
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Remembered', style: TextStyle(color: scheme.primary)),
                Text(details),
              ],
            )
          : Text(details),
      trailing: isRemembered
          ? TextButton(onPressed: _reg.forget, child: const Text('Forget'))
          : null,
      onTap: attached ? () => _pick(d) : null,
    );
  }
}

class _Note extends StatelessWidget {
  const _Note({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => ListTile(
    leading: Icon(icon, color: AppColors.of(context).muted),
    title: Text(text),
  );
}
