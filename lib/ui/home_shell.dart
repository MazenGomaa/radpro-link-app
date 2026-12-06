import 'package:flutter/material.dart';

import '../data/app_database.dart';
import '../datalog/datalog_importer.dart';
import '../debug/debug_log_screen.dart';
import '../device/device_registry.dart';
import '../device/device_service.dart';
import '../logging/log_recorder.dart';
import '../settings/settings_scope.dart';
import 'controls_screen.dart';
import 'device_picker_sheet.dart';
import 'history_screen.dart';
import 'live_screen.dart';
import 'settings_screen.dart';
import 'theme.dart';

/// App bar (with the debug-log button) + bottom navigation.
class HomeShell extends StatefulWidget {
  const HomeShell({
    super.key,
    required this.device,
    required this.recorder,
    required this.db,
    required this.registry,
  });

  final DeviceService device;
  final LogRecorder recorder;
  final AppDatabase db;
  final DeviceRegistry registry;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _tab = 0;
  final PageController _pager = PageController();
  late final DatalogImporter _importer = DatalogImporter(
    widget.device,
    widget.db,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final s = SettingsScope.maybeOf(context)?.value;
    if (s != null) {
      _importer.attempts = s.datalogAttempts;
      _importer.clockValidFrom = s.clockValidFrom;
      _importer.futureSlack = s.futureSlack;
      widget.recorder.staleAfter = s.staleAfter;
    }
  }

  @override
  void dispose() {
    _pager.dispose();
    _importer.dispose();
    super.dispose();
  }

  bool _tapping = false;

  Future<void> _goTo(int i) async {
    setState(() => _tab = i);
    // Live -> Controls passes History: don't flash its FAB on the way.
    _tapping = true;
    await _pager.animateToPage(
      i,
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeOutCubic,
    );
    _tapping = false;
  }

  void _onPageChanged(int i) {
    if (!_tapping) setState(() => _tab = i);
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      LiveScreen(
        device: widget.device,
        recorder: widget.recorder,
        importer: _importer,
      ),
      HistoryScreen(
        db: widget.db,
        recorder: widget.recorder,
        device: widget.device,
        importer: _importer,
      ),
      ControlsScreen(device: widget.device, importer: _importer),
    ];
    return Scaffold(
      appBar: AppBar(
        title: const Text('Rad Pro Link'),
        actions: [
          ConnectionBadge(
            device: widget.device,
            onTap: (context) => showDevicePicker(
              context,
              registry: widget.registry,
              device: widget.device,
            ),
          ),
          IconButton(
            tooltip: 'Settings',
            icon: const Icon(Icons.settings_outlined),
            onPressed: () {
              final store = SettingsScope.maybeOf(context);
              if (store == null) return;
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) =>
                      SettingsScreen(store: store, registry: widget.registry),
                ),
              );
            },
          ),
          IconButton(
            tooltip: 'Debug log',
            icon: const Icon(Icons.bug_report_outlined),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const DebugLogScreen()),
            ),
          ),
        ],
      ),
      // Swipe left/right between the tabs; pages keep their state.
      body: PageView(
        controller: _pager,
        onPageChanged: _onPageChanged,
        children: [for (final p in pages) _KeepAlive(child: p)],
      ),
      floatingActionButton: _tab == 1
          ? DownloadFab(device: widget.device, importer: _importer)
          : null,
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: _goTo,
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.speed_outlined),
            label: 'Live',
          ),
          NavigationDestination(icon: Icon(Icons.history), label: 'History'),
          NavigationDestination(icon: Icon(Icons.tune), label: 'Controls'),
        ],
      ),
    );
  }
}

class _KeepAlive extends StatefulWidget {
  const _KeepAlive({required this.child});
  final Widget child;

  @override
  State<_KeepAlive> createState() => _KeepAliveState();
}

class _KeepAliveState extends State<_KeepAlive>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}

/// Small status in the app bar: filled dot = connected, spinner =
/// connecting, hollow dot = not connected. Tap opens the device picker.
class ConnectionBadge extends StatelessWidget {
  const ConnectionBadge({super.key, required this.device, this.onTap});
  final DeviceService device;
  final void Function(BuildContext context)? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final muted = AppColors.of(context).muted;
    return ListenableBuilder(
      listenable: device,
      builder: (context, _) {
        final (label, Widget mark) = switch (device.state) {
          ConnState.connected => (
            'Connected',
            Icon(Icons.circle, size: 10, color: scheme.primary),
          ),
          ConnState.connecting => (
            'Connecting',
            SizedBox.square(
              dimension: 10,
              child: CircularProgressIndicator(strokeWidth: 2, color: muted),
            ),
          ),
          ConnState.disconnected => (
            'Not connected',
            Icon(Icons.circle_outlined, size: 10, color: muted),
          ),
        };
        return Semantics(
          label: 'Unit: $label',
          button: onTap != null,
          excludeSemantics: true,
          child: InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: onTap == null ? null : () => onTap!(context),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  mark,
                  const SizedBox(width: 6),
                  Text(
                    label,
                    style: Theme.of(context).textTheme.labelLarge?.copyWith(
                      color: device.state == ConnState.connected
                          ? scheme.onSurface
                          : muted,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
