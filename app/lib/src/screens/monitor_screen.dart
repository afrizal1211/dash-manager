/// Live hardware monitoring: CPU/GPU load and clocks, memory, battery and
/// thermal readings, sampled from the daemon once a second with a short
/// rolling history for each graph.
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../controller.dart';
import '../ui.dart';
import 'gaming_screen.dart';
import 'app_callback_card.dart';
import 'fps_meter_card.dart';

class MonitorScreen extends StatefulWidget {
  const MonitorScreen({super.key});

  @override
  State<MonitorScreen> createState() => _MonitorScreenState();
}

class _MonitorScreenState extends State<MonitorScreen> {
  /// One sample a second: enough to see a dip, cheap enough to leave the
  /// daemon idle between ticks.
  static const _period = Duration(seconds: 1);

  /// How many samples each graph keeps, so a minute of history fits.
  static const _history = 60;

  Timer? _timer;
  bool _sampling = false;
  final List<double?> _cpu = [];
  final List<double?> _gpu = [];
  final List<double?> _mem = [];
  final List<double?> _batteryTemp = [];

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(_period, (_) => _sample());
    WidgetsBinding.instance.addPostFrameCallback((_) => _sample());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  static void _push(List<double?> series, double? value) {
    series.add(value);
    if (series.length > _history) series.removeAt(0);
  }

  Future<void> _sample() async {
    // A hidden tab keeps its history but stops reading the daemon.
    if (!mounted ||
        _sampling ||
        (WidgetsBinding.instance.lifecycleState != null &&
            WidgetsBinding.instance.lifecycleState !=
                AppLifecycleState.resumed) ||
        !TickerMode.valuesOf(context).enabled ||
        ModalRoute.of(context)?.isCurrent == false) {
      return;
    }
    final controller = DashScope.of(context);
    _sampling = true;
    try {
      await controller.sampleMetrics();
    } finally {
      _sampling = false;
    }
    if (!mounted) return;
    setState(() {
      _push(_cpu, controller.metric('cpuPercent')?.toDouble());
      _push(_gpu, controller.metric('gpuLoadPercent')?.toDouble());
      _push(_mem, controller.metric('memUsedPercent')?.toDouble());
      _push(_batteryTemp, controller.metricDouble('batteryTempC'));
    });
  }

  @override
  Widget build(BuildContext context) {
    return ScreenList(
      builder: (context, controller) {
        final palette = DashPalette.of(context);
        String percent(String key) {
          final value = controller.metric(key);
          return value == null ? '--' : '$value';
        }

        final gpuHz = controller.metric('gpuHz');
        final totalKB = controller.metric('memTotalKB');
        final availableKB = controller.metric('memAvailableKB');
        final temp = controller.metricDouble('batteryTempC');
        final hottest = controller.metric('hottestC');
        final load = controller.metricDouble('load1');

        return [
          SurfaceCard(
            title: 'Gaming performance',
            subtitle: 'Games, automatic recording, and session analytics',
            leading: const Icon(Icons.sports_esports_outlined),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.tonalIcon(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => GamingScreen(client: controller.client),
                    ),
                  ),
                  icon: const Icon(Icons.sports_esports_outlined),
                  label: const Text('Games'),
                ),
                TextButton.icon(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => GamingScreen(
                        client: controller.client,
                        initialTab: 1,
                      ),
                    ),
                  ),
                  icon: const Icon(Icons.query_stats),
                  label: const Text('Performance history'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          FpsMeterCard(controller: controller),
          const SizedBox(height: 12),
          const AppCallbackCard(),
          const SizedBox(height: 12),
          if (controller.metricsError != controller.error)
            if (controller.metricsError case final message?) ...[
              ErrorBanner(message: message),
              const SizedBox(height: 12),
            ],
          const SectionHeader(
            title: 'LIVE',
            subtitle: 'Sampled every second from the kernel',
          ),
          MetricGrid(
            children: [
              MetricTile(
                label: 'CPU',
                icon: Icons.developer_board,
                value: percent('cpuPercent'),
                unit: '%',
                color: palette.accent,
              ),
              MetricTile(
                label: 'GPU load',
                icon: Icons.memory,
                value: percent('gpuLoadPercent'),
                unit: '%',
              ),
              MetricTile(
                label: 'GPU clock',
                icon: Icons.speed,
                value: gpuHz == null ? '--' : mhzLabel(gpuHz ~/ 1000),
                unit: 'MHz',
              ),
              MetricTile(
                label: 'RAM used',
                icon: Icons.storage,
                value: percent('memUsedPercent'),
                unit: '%',
              ),
              MetricTile(
                label: 'Battery',
                icon: Icons.battery_std,
                value: controller.metric('batteryPercent') == null
                    ? '--'
                    : '${controller.metric('batteryPercent')}',
                unit: '%',
              ),
              MetricTile(
                label: 'Battery temp',
                icon: Icons.thermostat,
                value: temp == null ? '--' : temp.toStringAsFixed(1),
                unit: '°C',
                color: temp != null && temp >= 40 ? palette.danger : null,
              ),
              MetricTile(
                label: 'Hottest zone',
                icon: Icons.local_fire_department,
                value: hottest == null ? '--' : '$hottest',
                unit: '°C',
              ),
              MetricTile(
                label: 'Load average · 1 min',
                icon: Icons.timeline,
                value: load == null ? '--' : load.toStringAsFixed(2),
              ),
            ],
          ),
          const SizedBox(height: 12),
          SurfaceCard(
            title: 'CPU clusters',
            subtitle: 'Live clock per cpufreq policy',
            leading: const Icon(Icons.developer_board),
            child: Column(
              children: [
                for (final policy in controller.cpuPolicies)
                  _ClusterRow(policy: policy, controller: controller),
              ],
            ),
          ),
          const SizedBox(height: 12),
          SurfaceCard(
            title: 'History',
            subtitle: 'Last ${_history}s, newest on the right',
            leading: const Icon(Icons.show_chart),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _GraphRow(label: 'CPU', series: _cpu, color: palette.accent),
                const SizedBox(height: 10),
                _GraphRow(label: 'GPU load', series: _gpu, color: palette.warn),
                const SizedBox(height: 10),
                _GraphRow(label: 'RAM', series: _mem, color: palette.text),
              ],
            ),
          ),
          const SizedBox(height: 12),
          SurfaceCard(
            title: 'Memory',
            subtitle: 'RAM and zRAM as the kernel reports them',
            leading: const Icon(Icons.storage),
            child: MetricGrid(
              children: [
                MetricTile(
                  label: 'Total',
                  value: totalKB == null
                      ? '--'
                      : (totalKB / 1024 / 1024).toStringAsFixed(1),
                  unit: 'GB',
                ),
                MetricTile(
                  label: 'Available',
                  value: availableKB == null
                      ? '--'
                      : (availableKB / 1024 / 1024).toStringAsFixed(1),
                  unit: 'GB',
                ),
                MetricTile(
                  label: 'zRAM',
                  value: controller.metric('zramMB')?.toString() ?? '--',
                  unit: 'MB',
                ),
                MetricTile(
                  label: 'Battery temp',
                  value: _batteryTemp.isEmpty
                      ? '--'
                      : (_batteryTemp.last == null
                            ? '--'
                            : _batteryTemp.last!.toStringAsFixed(1)),
                  unit: '°C',
                ),
              ],
            ),
          ),
        ];
      },
    );
  }
}

/// One cpufreq policy: its governor and clock against the policy maximum.
class _ClusterRow extends StatelessWidget {
  const _ClusterRow({required this.policy, required this.controller});

  final int policy;
  final DashController controller;

  @override
  Widget build(BuildContext context) {
    final palette = DashPalette.of(context);
    final cluster =
        (controller.cpu['clusters'] as Map<String, dynamic>?)?['$policy']
            as Map<String, dynamic>?;
    final maxKHz = (cluster?['maxKHz'] as num?)?.toInt() ?? 0;
    final live = (controller.metrics['clusters'] as List?)
        ?.whereType<Map<String, dynamic>>()
        .where((row) => (row['policy'] as num?)?.toInt() == policy)
        .firstOrNull;
    final curKHz = (live?['curKHz'] as num?)?.toInt();
    final governor = cluster?['governor'] as String? ?? '-';
    final share = curKHz == null || maxKHz <= 0
        ? 0.0
        : (curKHz / maxKHz).clamp(0.0, 1.0);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(
                'Policy $policy',
                style: TextStyle(color: palette.text, fontSize: 13),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  governor,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: palette.muted, fontSize: 11),
                ),
              ),
              Text(
                curKHz == null ? '--' : '${mhzLabel(curKHz)} MHz',
                style: TextStyle(
                  color: palette.accent,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 5),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: share,
              minHeight: 5,
              backgroundColor: palette.surfaceHigh,
              color: palette.accent,
            ),
          ),
        ],
      ),
    );
  }
}

/// A labelled rolling graph: one line, one colour, a fixed 0..[max] scale.
class _GraphRow extends StatelessWidget {
  const _GraphRow({
    required this.label,
    required this.series,
    required this.color,
  });

  final String label;
  final List<double?> series;
  final Color color;

  /// Graphs share one scale: every series here is a percentage.
  static const max = 100.0;

  @override
  Widget build(BuildContext context) {
    final palette = DashPalette.of(context);
    final last = series.isEmpty ? null : series.last;
    return Row(
      children: [
        SizedBox(
          width: 58,
          child: Text(
            label,
            style: TextStyle(color: palette.muted, fontSize: 11),
          ),
        ),
        Expanded(
          child: SizedBox(
            height: 40,
            child: CustomPaint(
              painter: _SparkPainter(values: series, max: max, color: color),
            ),
          ),
        ),
        const SizedBox(width: 8),
        SizedBox(
          width: 40,
          child: Text(
            last == null ? '--' : last.toStringAsFixed(0),
            textAlign: TextAlign.right,
            style: TextStyle(
              color: palette.text,
              fontSize: 12,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ],
    );
  }
}

/// Draws [values] as a filled line across the available width, 0 at the
/// bottom and [max] at the top. Gaps (null samples) break the line instead of
/// pretending the value was zero.
class _SparkPainter extends CustomPainter {
  const _SparkPainter({
    required this.values,
    required this.max,
    required this.color,
  });

  final List<double?> values;
  final double max;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.6
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    final fill = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [color.withValues(alpha: 0.35), color.withValues(alpha: 0)],
      ).createShader(Offset.zero & size);

    if (values.length < 2) return;
    final step = size.width / (values.length - 1);
    final path = Path();
    final area = Path();
    var open = false;
    for (var i = 0; i < values.length; i++) {
      final value = values[i];
      if (value == null) {
        open = false;
        continue;
      }
      final x = i * step;
      final y = size.height - (value.clamp(0, max) / max) * size.height;
      if (open) {
        path.lineTo(x, y);
        area.lineTo(x, y);
      } else {
        path.moveTo(x, y);
        area.moveTo(x, size.height);
        area.lineTo(x, y);
        open = true;
      }
    }
    if (open) {
      area.lineTo(size.width, size.height);
      area.close();
      canvas.drawPath(area, fill);
    }
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(_SparkPainter old) =>
      old.values.length != values.length ||
      old.color != color ||
      old.max != max ||
      (values.isNotEmpty &&
          old.values.isNotEmpty &&
          old.values.last != values.last);
}
