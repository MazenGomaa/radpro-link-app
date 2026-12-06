import 'dart:io';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../data/app_database.dart';
import '../debug/debug_log.dart';
import '../history/csv_export.dart';
import '../history/stats.dart';
import '../model/models.dart';
import 'chart_axis.dart';
import 'format.dart';
import 'live_screen.dart' show fmtDose;
import 'theme.dart';

class SessionScreen extends StatefulWidget {
  const SessionScreen({super.key, required this.db, required this.session});

  final AppDatabase db;
  final Session session;

  @override
  State<SessionScreen> createState() => _SessionScreenState();
}

/// The zoom hint is shown on the first chart opened in each app run.
bool _hintShown = false;

class _SessionScreenState extends State<SessionScreen> {
  List<Reading>? _readings;

  Session get s => widget.session;
  double? get _sens => (s.doseUnit != DoseUnit.cpm && (s.sensitivity ?? 0) > 0)
      ? s.sensitivity
      : null;

  late final bool _showHint;

  @override
  void initState() {
    super.initState();
    _showHint = !_hintShown;
    _hintShown = true;
    _load();
  }

  Future<void> _load() async {
    final r = await widget.db.readings(s.id!);
    debugLog.add('HIST', 'session ${s.id}: ${r.length} readings loaded');
    if (mounted) setState(() => _readings = r);
  }

  Future<void> _export() async {
    final r = _readings;
    if (r == null) return;
    try {
      final dir = await getTemporaryDirectory();
      final name =
          'radprolink-session-${s.id}-'
          '${fmtStamp(DateTime.fromMillisecondsSinceEpoch(s.startedAt))}.csv';
      final f = File(p.join(dir.path, name));
      await f.writeAsString(sessionToCsv(s, r));
      debugLog.add(
        'HIST',
        'CSV written: ${f.path} (${await f.length()} bytes)',
      );
      final res = await SharePlus.instance.share(
        ShareParams(
          files: [XFile(f.path, mimeType: 'text/csv')],
          subject: name,
        ),
      );
      debugLog.add('HIST', 'share result: ${res.status.name}');
    } catch (e) {
      debugLog.add('ERR', 'CSV export failed: $e');
      if (mounted) {
        showMessage(ScaffoldMessenger.of(context), 'Export failed: $e');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = _readings;
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                s.clockSuspect
                    ? fmtDateTime(s.startedAt)
                    : '${fmtDay(DateTime.fromMillisecondsSinceEpoch(s.startedAt), DateTime.now())}, '
                          '${fmtHm(s.startedAt)}',
              ),
              Text(
                s.source == 'device' ? 'Unit log' : 'Phone log',
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: AppColors.of(context).muted),
              ),
            ],
          ),
          actions: [
            IconButton(
              tooltip: 'Reload',
              icon: const Icon(Icons.refresh),
              onPressed: _load,
            ),
            IconButton(
              tooltip: 'Export CSV',
              icon: const Icon(Icons.ios_share),
              onPressed: r == null || r.isEmpty ? null : _export,
            ),
          ],
          bottom: const TabBar(
            tabs: [
              Tab(text: 'Chart'),
              Tab(text: 'Stats'),
              Tab(text: 'Table'),
            ],
          ),
        ),
        body: r == null
            ? const Center(child: CircularProgressIndicator())
            : SafeArea(
                top: false, // keep the chart's time axis above the nav bar
                child: TabBarView(
                  physics: const NeverScrollableScrollPhysics(), // chart owns horizontal drags
                  children: [_chart(r), _stats(r), _table(r)],
                ),
              ),
      ),
    );
  }

  Widget _chart(List<Reading> r) {
    final pts = chartRates(r);
    if (pts.length < 2) {
      return const Center(child: Text('Not enough data for a chart'));
    }
    final sens = _sens;
    final spots = [for (final x in pts) FlSpot(x.tMs.toDouble(), x.cpm)];
    final minX = spots.first.x, maxX = spots.last.x;
    final peak = spots.map((e) => e.y).reduce((a, b) => a > b ? a : b);
    final (maxY, yStep) = niceMax(peak); // all-zero session: 0..1
    final xInterval = niceTimeStepMs((maxX - minX).toInt()).toDouble();
    Widget axisLabel(TitleMeta meta, String text) => SideTitleWidget(
      meta: meta,
      child: Text(text, style: const TextStyle(fontSize: 10)),
    );
    final st = computeStats(s, r);
    final c = AppColors.of(context);
    final text = Theme.of(context).textTheme;
    final showHint = _showHint;
    String rate(double? cpm) => cpm == null
        ? '--'
        : (sens == null
              ? '${cpm.toStringAsFixed(1)} cpm'
              : '${fmtDose(cpm / sens)} ${s.doseUnit.label}');
    Widget fig(String label, String value) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: text.labelMedium?.copyWith(color: c.muted)),
          Text(value, style: text.titleMedium),
        ],
      ),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 16, 8, 8),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(
              children: [
                fig('Average', rate(st.avgCpm)),
                fig('Maximum', rate(st.maxCpm)),
                sens == null
                    ? fig('Total counts', fmtCount(st.totalCounts))
                    : fig(
                        'Total dose',
                        st.doseTotal == null
                            ? '--'
                            : '${st.doseTotal!.toStringAsFixed(3)} '
                                  '${s.doseUnit == DoseUnit.uGyh ? 'µGy' : 'µSv'}',
                      ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(
              children: [
                Text('cpm', style: text.labelMedium?.copyWith(color: c.muted)),
                const Spacer(),
                if (sens != null)
                  Text(
                    s.doseUnit.label,
                    style: text.labelMedium?.copyWith(color: c.muted),
                  ),
              ],
            ),
          ),
          if (showHint)
            Text(
              'Pinch to zoom, drag to pan',
              style: text.bodySmall?.copyWith(color: c.muted),
            ),
          const SizedBox(height: 4),
          Expanded(
            child: LineChart(
              LineChartData(
                minX: minX,
                maxX: maxX,
                minY: 0,
                maxY: maxY,
                lineBarsData: [
                  LineChartBarData(
                    spots: spots,
                    isCurved: false,
                    dotData: const FlDotData(show: false),
                    barWidth: 1.5,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                ],
                gridData: const FlGridData(show: true),
                borderData: FlBorderData(show: false),
                titlesData: FlTitlesData(
                  topTitles: const AxisTitles(),
                  // Labels only on round steps: fl_chart also draws one at
                  // min/max, which overlapped the next label (APK 3 report).
                  leftTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 36,
                      interval: yStep,
                      getTitlesWidget: (v, meta) => onStep(v, yStep)
                          ? axisLabel(meta, compactNumber(v))
                          : const SizedBox.shrink(),
                    ),
                  ),
                  rightTitles: sens == null
                      ? const AxisTitles()
                      : AxisTitles(
                          sideTitles: SideTitles(
                            showTitles: true,
                            reservedSize: 40,
                            interval: yStep,
                            getTitlesWidget: (v, meta) => onStep(v, yStep)
                                ? axisLabel(meta, compactDose(v / sens))
                                : const SizedBox.shrink(),
                          ),
                        ),
                  bottomTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 28,
                      interval: xInterval,
                      getTitlesWidget: (v, meta) => onStep(v, xInterval)
                          ? axisLabel(
                              meta,
                              xInterval < 60000
                                  ? fmtTime(v.toInt())
                                  : fmtHm(v.toInt()),
                            )
                          : const SizedBox.shrink(),
                    ),
                  ),
                ),
                lineTouchData: LineTouchData(
                  touchTooltipData: LineTouchTooltipData(
                    getTooltipItems: (spots) => [
                      for (final t in spots)
                        LineTooltipItem(
                          '${fmtTime(t.x.toInt())}\n${t.y.toStringAsFixed(1)} cpm'
                          '${sens != null ? '\n${(t.y / sens).toStringAsFixed(3)} ${s.doseUnit.label}' : ''}',
                          const TextStyle(fontSize: 12),
                        ),
                    ],
                  ),
                ),
              ),
              transformationConfig: const FlTransformationConfig(
                scaleAxis: FlScaleAxis.horizontal,
                minScale: 1,
                maxScale: 100,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _stats(List<Reading> r) {
    final st = computeStats(s, r);
    String n(double? v, int d) => v == null ? '--' : v.toStringAsFixed(d);
    final unit = s.doseUnit;
    final doseLabel = unit == DoseUnit.uGyh ? 'µGy' : 'µSv';
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _row('Source', s.source == 'device' ? 'Unit log' : 'Phone log'),
        _row('Started', fmtDateTime(s.startedAt)),
        _row('Ended', s.endedAt != null ? fmtDateTime(s.endedAt!) : 'open'),
        _row('Duration', fmtDuration(st.duration)),
        _row('Readings', '${r.length}'),
        _row('Total counts', '${st.totalCounts}'),
        _row('Average', '${n(st.avgCpm, 1)} cpm'),
        _row('Maximum', '${n(st.maxCpm, 1)} cpm'),
        if (_sens != null) ...[
          _row(
            'Average dose rate',
            '${n(st.avgCpm == null ? null : st.avgCpm! / _sens!, 3)} ${unit.label}',
          ),
          _row('Total dose', '${n(st.doseTotal, 4)} $doseLabel'),
        ],
        _row('Dose unit', unit == DoseUnit.cpm ? 'cpm only' : unit.label),
        _row(
          'Sensitivity',
          s.sensitivity != null ? '${s.sensitivity} cpm/(µSv/h)' : '--',
        ),
        if (s.deviceUid != null) _row('Unit UID', s.deviceUid!),
        if (s.clockSuspect)
          const Padding(
            padding: EdgeInsets.only(top: 12),
            child: Text(
              'Warning: the unit clock was wrong when this was recorded '
              '(before 2020 or in the future), so its dates and times are wrong.',
            ),
          ),
      ],
    );
  }

  Widget _table(List<Reading> r) {
    final sens = _sens;
    const style = TextStyle(fontFeatures: tabular);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: Row(
            children: [
              const Expanded(flex: 3, child: Text('Time')),
              const Expanded(
                flex: 3,
                child: Text('Pulses', textAlign: TextAlign.right),
              ),
              const Expanded(
                flex: 2,
                child: Text('cpm', textAlign: TextAlign.right),
              ),
              if (sens != null)
                Expanded(
                  flex: 2,
                  child: Text(s.doseUnit.label, textAlign: TextAlign.right),
                ),
              const Expanded(
                flex: 2,
                child: Text('Batt V', textAlign: TextAlign.right),
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: ListView.builder(
            itemCount: r.length,
            itemExtent: 28,
            itemBuilder: (context, i) {
              final x = r[i];
              final cpm =
                  x.rateCpm ?? (i > 0 ? rateBetween(r[i - 1], x) : null);
              return Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: [
                    Expanded(
                      flex: 3,
                      child: Text(fmtTime(x.tMs), style: style),
                    ),
                    Expanded(
                      flex: 3,
                      child: Text(
                        '${x.pulseCount}',
                        textAlign: TextAlign.right,
                        style: style,
                      ),
                    ),
                    Expanded(
                      flex: 2,
                      child: Text(
                        cpm?.toStringAsFixed(1) ?? '--',
                        textAlign: TextAlign.right,
                        style: style,
                      ),
                    ),
                    if (sens != null)
                      Expanded(
                        flex: 2,
                        child: Text(
                          cpm == null ? '--' : (cpm / sens).toStringAsFixed(3),
                          textAlign: TextAlign.right,
                          style: style,
                        ),
                      ),
                    Expanded(
                      flex: 2,
                      child: Text(
                        x.batteryV?.toStringAsFixed(2) ?? '--',
                        textAlign: TextAlign.right,
                        style: style,
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _row(String k, String v) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: Text(k)),
        Flexible(child: Text(v, textAlign: TextAlign.right)),
      ],
    ),
  );
}
