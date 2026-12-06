import 'package:flutter/material.dart';

import '../data/app_database.dart';
import '../datalog/datalog_importer.dart';
import '../debug/debug_log.dart';
import '../device/device_service.dart';
import '../history/grouping.dart';
import '../logging/log_recorder.dart';
import '../model/models.dart';
import 'dose_unit_dialog.dart';
import 'format.dart';
import 'live_screen.dart' show fmtDose;
import 'session_screen.dart';
import '../settings/settings_scope.dart';
import 'theme.dart';

class HistoryScreen extends StatefulWidget {
  const HistoryScreen({
    super.key,
    required this.db,
    required this.recorder,
    required this.device,
    required this.importer,
  });

  final AppDatabase db;
  final LogRecorder recorder;
  final DeviceService device;
  final DatalogImporter importer;

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  List<Session>? _sessions;
  Map<int, SessionSummary> _summaries = const {};
  bool _wasRecording = false;
  bool _wasImporting = false;

  @override
  void initState() {
    super.initState();
    widget.recorder.addListener(_onRecorder);
    widget.importer.addListener(_onImporter);
    _reload();
  }

  @override
  void dispose() {
    widget.recorder.removeListener(_onRecorder);
    widget.importer.removeListener(_onImporter);
    super.dispose();
  }

  void _onImporter() {
    // reload when a download ends (stored, cancelled or failed)
    final busy = widget.importer.busy;
    if (_wasImporting && !busy) _reload();
    _wasImporting = busy;
  }

  void _onRecorder() {
    // reload when a session starts or stops (not on every reading)
    if (widget.recorder.recording != _wasRecording) _reload();
  }

  int _reloadSeq = 0;

  Future<void> _reload() async {
    // Reloads can overlap (download end, log start/stop, back from a log):
    // only the newest one may set the list.
    final seq = ++_reloadSeq;
    _wasRecording = widget.recorder.recording;
    final s = await widget.db.sessions();
    var sum = const <int, SessionSummary>{};
    try {
      sum = await widget.db.sessionSummaries();
    } catch (e) {
      debugLog.add('ERR', 'session summaries: $e');
    }
    if (mounted && seq == _reloadSeq) {
      setState(() {
        _sessions = s;
        _summaries = sum;
      });
    }
  }

  Future<bool> _confirmDelete(Session s) async {
    if (widget.recorder.recording && widget.recorder.sessionId == s.id) {
      showMessage(
        ScaffoldMessenger.of(context),
        'Stop the log before deleting it',
      );
      return false;
    }
    if (widget.importer.busy) {
      // the download may be adding records to this log
      showMessage(
        ScaffoldMessenger.of(context),
        'Wait for the download to finish before deleting a log',
      );
      return false;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete this log?'),
        content: Text(
          'The log of ${fmtDateTime(s.startedAt)} and all its readings will be '
          'deleted from the phone. The unit keeps its own copy until you erase it.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    return ok ?? false;
  }

  @override
  Widget build(BuildContext context) {
    final list = _sessions;
    // The Download button is the shell's FAB ([DownloadFab]), so floating
    // messages sit above it instead of covering it.
    return list == null
        ? const Center(child: CircularProgressIndicator())
        : Column(
            children: [
              _progress(),
              Expanded(
                child: RefreshIndicator(
                  onRefresh: _reload,
                  child: list.isEmpty ? _empty() : _list(list),
                ),
              ),
            ],
          );
  }

  Widget _empty() => ListView(
    padding: const EdgeInsets.all(32),
    children: [
      Text(
        'No logs yet. Start a log on the Live tab, or download the log '
        'stored in the unit.',
        textAlign: TextAlign.center,
        style: Theme.of(context).textTheme.bodyLarge
            ?.copyWith(color: AppColors.of(context).muted),
      ),
    ],
  );

  Widget _list(List<Session> list) {
    final groups = groupSessions(list, DateTime.now());
    final items = <Widget>[];
    for (final g in groups) {
      items.add(_heading(g));
      for (final s in g.sessions) {
        items.add(_tile(s, g.unknownDate, list));
      }
    }
    items.add(
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
        child: Text(
          'Long-press a log to delete it.',
          style: Theme.of(context).textTheme.bodySmall
              ?.copyWith(color: AppColors.of(context).muted),
        ),
      ),
    );
    items.add(const SizedBox(height: 88)); // room above the FAB
    return ListView(children: items);
  }

  Widget _heading(SessionGroup g) {
    final text = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(g.heading, style: text.titleSmall?.copyWith(color: c.muted)),
          if (g.unknownDate)
            Text(
              'Logged while the unit clock was wrong. The dates shown are the '
              "unit's, not real ones.",
              style: text.bodySmall?.copyWith(color: c.muted),
            ),
        ],
      ),
    );
  }

  Widget _tile(Session s, bool unknownDate, List<Session> list) {
    final text = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    final live = widget.recorder.recording && widget.recorder.sessionId == s.id;
    final sum = _summaries[s.id];
    final dur = s.endedAt != null
        ? fmtDuration(Duration(milliseconds: s.endedAt! - s.startedAt))
        : (live ? null : 'open');
    final n = sum?.readings ?? 0;
    final parts = [
      s.source == 'device' ? 'Unit log' : 'Phone log',
      ?dur,
      '${fmtCount(n)} ${n == 1 ? 'record' : 'records'}',
    ];
    final avg = sum?.avgCpm;
    final sens = s.sensitivity;
    final String trailing;
    if (avg == null) {
      trailing = '';
    } else if (s.doseUnit == DoseUnit.cpm || sens == null || sens <= 0) {
      trailing = '${avg.toStringAsFixed(1)} cpm';
    } else {
      trailing = '${fmtDose(avg / sens)} ${s.doseUnit.label}';
    }
    // Left/right swipes change tabs (HomeShell), so delete is a long-press.
    return ListTile(
      key: ValueKey(s.id),
      onLongPress: () async {
        if (!await _confirmDelete(s)) return;
        await widget.db.deleteSession(s.id!);
        debugLog.add('HIST', 'deleted session ${s.id}');
        if (mounted) setState(() => list.remove(s));
      },
      leading: Icon(
        s.source == 'device'
            ? Icons.memory_outlined
            : Icons.phone_android_outlined,
        color: c.muted,
      ),
      title: Text(
        unknownDate ? fmtDateTime(s.startedAt) : fmtHm(s.startedAt),
        style: unknownDate ? text.titleMedium?.copyWith(color: c.muted) : null,
      ),
      subtitle: Text(parts.join(', ')),
      trailing: live
          ? Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.circle, size: 10, color: c.attention),
                const SizedBox(width: 6),
                const Text('Logging'),
              ],
            )
          : (unknownDate
                ? Tooltip(
                    message: 'Unit clock was wrong',
                    child: Icon(
                      Icons.warning_amber_outlined,
                      color: c.attention,
                    ),
                  )
                : Text(trailing, style: text.titleSmall)),
      onTap: () async {
        await Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => SessionScreen(db: widget.db, session: s),
          ),
        );
        _reload();
      },
    );
  }

  Widget _progress() => ListenableBuilder(
    listenable: widget.importer,
    builder: (context, _) {
      final imp = widget.importer;
      if (!imp.busy) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 8, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    imp.cancelling
                        ? 'Cancelling. The unit finishes sending first '
                              '(${fmtBytes(imp.bytesReceived)}).'
                        : 'Downloading the unit log: ${fmtBytes(imp.bytesReceived)}',
                  ),
                ),
                TextButton(
                  onPressed: imp.cancelling ? null : imp.cancel,
                  child: const Text('Cancel'),
                ),
              ],
            ),
            const LinearProgressIndicator(),
          ],
        ),
      );
    },
  );
}

/// "Download from unit" button, shown by the shell on the History tab.
class DownloadFab extends StatelessWidget {
  const DownloadFab({super.key, required this.device, required this.importer});

  final DeviceService device;
  final DatalogImporter importer;

  Future<void> _download(BuildContext context) async {
    final unit = await pickDoseUnit(
      context,
      'Dose unit for the downloaded logs',
      preferred: SettingsScope.maybeOf(context)?.value.doseUnit,
    );
    if (unit == null || !context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    String msg;
    try {
      final res = await importer.downloadAndImport(unit: unit);
      msg = res.recordsAdded == 0
          ? 'Nothing new in the unit log'
          : 'Downloaded ${fmtCount(res.recordsAdded)} new records '
                '(${res.sessionsAdded} new logs)';
    } on ImportCancelled {
      msg = 'Download cancelled. Nothing was saved.';
    } on UnitIdUnknown {
      msg =
          'Could not read the unit ID, so stored records can\'t be matched. '
          'Nothing was saved. Disconnect, connect and try again.';
    } on DatalogRefused {
      msg =
          'The unit refused to send its log. Turn the unit off and on, '
          'then try again.';
    } on FormatException {
      msg =
          'The unit log arrived damaged 3 times. Nothing was saved. '
          'Check the cable and try again.';
    } catch (e) {
      msg = 'Download failed. Nothing was saved. ($e)';
    }
    showMessage(messenger, msg);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([importer, device]),
    builder: (context, _) {
      if (importer.busy) return const SizedBox.shrink();
      final connected = device.state == ConnState.connected;
      return FloatingActionButton.extended(
        icon: const Icon(Icons.download_outlined),
        label: const Text('Download from unit'),
        tooltip: connected ? null : 'Connect the unit first',
        onPressed: connected ? () => _download(context) : null,
        backgroundColor: connected
            ? null
            : Theme.of(context).colorScheme.surfaceContainerHigh,
        foregroundColor: connected ? null : AppColors.of(context).muted,
      );
    },
  );
}
