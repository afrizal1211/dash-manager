// Live hardware overview and daemon ownership state.
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../controller.dart';
import '../ui.dart';
import 'daemon_screen.dart';
import 'diagnostics_screen.dart';
import 'display_studio_screen.dart';
import 'resolution_screen.dart';
import 'touch_screen.dart';
import 'system_colors_screen.dart';
import 'zram_screen.dart';

class OverviewScreen extends StatefulWidget {
  const OverviewScreen({super.key});

  @override
  State<OverviewScreen> createState() => _OverviewScreenState();
}

class _OverviewScreenState extends State<OverviewScreen> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _sample());
    WidgetsBinding.instance.addPostFrameCallback((_) => _sample());
  }

  Future<void> _sample() async {
    if (!mounted ||
        (WidgetsBinding.instance.lifecycleState != null &&
            WidgetsBinding.instance.lifecycleState !=
                AppLifecycleState.resumed) ||
        !TickerMode.valuesOf(context).enabled ||
        ModalRoute.of(context)?.isCurrent == false) {
      return;
    }
    await DashScope.of(context).sampleMetrics();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  static const _studio = <(IconData, String, String, Widget)>[
    (
      Icons.touch_app_outlined,
      'Touch',
      'Report rate and 1000 Hz output',
      TouchScreen(),
    ),
    (
      Icons.palette_outlined,
      'Display Studio',
      'Colour, white balance, calibration',
      DisplayStudioScreen(),
    ),
    (
      Icons.aspect_ratio_outlined,
      'Resolution',
      'Canvas size, density and refresh rate',
      ResolutionScreen(),
    ),
    (
      Icons.memory_outlined,
      'ZRAM',
      'Compressed swap and compaction',
      ZramScreen(),
    ),
    (
      Icons.palette_outlined,
      'System Colors',
      'Material You palette',
      SystemColorsScreen(),
    ),
    (
      Icons.monitor_heart_outlined,
      'Diagnostics',
      'Health, self-test and daemon log',
      DiagnosticsScreen(),
    ),
    (
      Icons.dns_outlined,
      'Daemon',
      'Version, self-test and controls',
      DaemonScreen(),
    ),
  ];

  @override
  Widget build(BuildContext context) {
    return ScreenList(
      builder: (context, controller) {
        final palette = DashPalette.of(context);
        final gpu = controller.gpu;
        final minHz = (gpu['minHz'] as num?)?.toInt();
        final maxHz = (gpu['maxHz'] as num?)?.toInt();
        final zramSize = (controller.memory['zramSize'] as num?)?.toInt();
        final algorithm = controller.memory['zramAlgorithm'] as String? ?? '-';
        final limit = controller.chargeLimit;
        final capacity = controller.capacity;
        final guardC = controller.thermalGuardC;
        final clusters =
            controller.cpu['clusters'] as Map<String, dynamic>? ?? const {};

        return [
          _DaemonHero(controller: controller),
          const SizedBox(height: 12),
          const SectionHeader(
            title: 'LIVE HARDWARE',
            subtitle: 'Kernel telemetry · 1 second',
          ),
          if (controller.metricsError != controller.error)
            if (controller.metricsError case final message?) ...[
              ErrorBanner(message: message),
              const SizedBox(height: 12),
            ],
          MetricGrid(
            children: [
              MetricTile(
                label: 'CPU utilization',
                icon: Icons.developer_board_outlined,
                value: _reading(controller, 'cpuPercent'),
                unit: '%',
                color: palette.accent,
              ),
              MetricTile(
                label: 'GPU utilization',
                icon: Icons.memory_outlined,
                value: _reading(controller, 'gpuLoadPercent'),
                unit: '%',
                color: palette.secondary,
              ),
              MetricTile(
                label: 'GPU clock',
                icon: Icons.speed_outlined,
                value: controller.metric('gpuHz') == null
                    ? '--'
                    : mhzLabel(controller.metric('gpuHz')! ~/ 1000),
                unit: 'MHz',
              ),
              MetricTile(
                label: 'RAM usage',
                icon: Icons.storage_outlined,
                value: _reading(controller, 'memUsedPercent'),
                unit: '%',
              ),
              MetricTile(
                label: 'Battery level',
                icon: Icons.battery_std_outlined,
                value: _reading(controller, 'batteryPercent'),
                unit: '%',
              ),
              MetricTile(
                label: 'Battery temperature',
                icon: Icons.thermostat_outlined,
                value: _reading(controller, 'batteryTempC', decimals: 1),
                unit: '°C',
              ),
              MetricTile(
                label: 'Hottest thermal zone',
                icon: Icons.local_fire_department_outlined,
                value: _reading(controller, 'hottestC', decimals: 1),
                unit: '°C',
                color: palette.warn,
              ),
              MetricTile(
                label: 'Load average · 1 min',
                icon: Icons.timeline_outlined,
                value: _reading(controller, 'load1', decimals: 2),
              ),
            ],
          ),
          const SizedBox(height: 12),
          const SectionHeader(
            title: 'CPU CLUSTERS',
            subtitle: 'Detected cpufreq policies',
          ),
          SurfaceCard(
            title: 'Frequency window',
            subtitle: 'Now / min - max per cpufreq policy',
            leading: const Icon(Icons.developer_board_outlined),
            child: clusters.isEmpty
                ? Text(
                    'No CPU clusters reported.',
                    style: Theme.of(context).textTheme.bodySmall,
                  )
                : Column(
                    children: [
                      for (final entry in clusters.entries)
                        _ClusterRow(
                          policy: entry.key,
                          minKHz: (entry.value['minKHz'] as num?)?.toInt() ?? 0,
                          maxKHz: (entry.value['maxKHz'] as num?)?.toInt() ?? 0,
                          curKHz:
                              (controller.metrics['clusters'] as List?)
                                      ?.whereType<Map<String, dynamic>>()
                                      .where(
                                        (row) =>
                                            row['policy'].toString() ==
                                            entry.key,
                                      )
                                      .firstOrNull?['curKHz']
                                  as int?,
                          governor: entry.value['governor'] as String? ?? '-',
                        ),
                    ],
                  ),
          ),
          if (controller.ownedEntries.isNotEmpty) ...[
            const SizedBox(height: 12),
            SurfaceCard(
              title: 'Owned controls',
              subtitle:
                  '${controller.ownedEntries.length} active · tap the remove icon to release one',
              leading: const Icon(Icons.lock_outline),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final entry in controller.ownedEntries)
                    InputChip(
                      label: Text('${entry['control']} (${entry['owner']})'),
                      deleteButtonTooltipMessage: 'Release ${entry['control']}',
                      onDeleted: controller.busy
                          ? null
                          : () => controller.releaseControl(
                              entry['control'].toString(),
                            ),
                    ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 12),
          const SectionHeader(
            title: 'DEVICE CONFIGURATION',
            subtitle: 'Current controls and daemon information',
          ),
          SurfaceCard(
            title: 'System snapshot',
            subtitle: 'Battery, display, memory and touch',
            leading: const Icon(Icons.monitor_heart_outlined),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                MetricGrid(
                  children: [
                    MetricTile(
                      label: 'Battery',
                      icon: Icons.battery_charging_full,
                      value: capacity == null ? '-' : '$capacity',
                      unit: '%',
                      color: _batteryColor(palette, capacity),
                    ),
                    MetricTile(
                      label: 'Charge limit',
                      icon: Icons.bolt,
                      value: limit == null
                          ? '--'
                          : (limit == 0 ? 'Off' : '$limit'),
                      unit: limit == null || limit == 0 ? null : '%',
                    ),
                    MetricTile(
                      label: 'Brightness',
                      icon: Icons.brightness_6,
                      value: '${controller.brightness ?? '-'}',
                      unit: '/255',
                    ),
                    MetricTile(
                      label: 'Touch',
                      icon: Icons.touch_app,
                      value: '${controller.touchDetail['rate'] ?? '-'}',
                      unit: 'Hz',
                    ),
                    MetricTile(
                      label: 'GPU floor',
                      icon: Icons.speed,
                      value: minHz == null ? '--' : mhzLabel(minHz ~/ 1000),
                      unit: 'MHz',
                    ),
                    MetricTile(
                      label: 'GPU ceiling',
                      icon: Icons.speed,
                      value: maxHz == null ? '--' : mhzLabel(maxHz ~/ 1000),
                      unit: 'MHz',
                    ),
                    MetricTile(
                      label: 'ZRAM',
                      icon: Icons.memory,
                      value: zramSize == null
                          ? '--'
                          : (zramSize / (1024 * 1024 * 1024)).toStringAsFixed(
                              1,
                            ),
                      unit: 'GiB',
                    ),
                    MetricTile(
                      label: 'ZRAM algorithm',
                      icon: Icons.compress,
                      value: algorithm,
                    ),
                    MetricTile(
                      label: 'Swappiness',
                      icon: Icons.swap_vert,
                      value: '${controller.swappiness ?? '-'}',
                    ),
                    MetricTile(
                      label: 'Thermal guard',
                      icon: Icons.thermostat,
                      value: guardC == 0 ? 'Off' : '$guardC',
                      unit: guardC == 0 ? null : '°C',
                      color: controller.thermalLimited ? palette.warn : null,
                    ),
                    MetricTile(
                      label: 'Daemon version',
                      icon: Icons.dns_outlined,
                      value: controller.daemonVersion ?? '-',
                    ),
                    MetricTile(
                      label: 'Daemon device',
                      icon: Icons.phone_android,
                      value: controller.daemonDevice ?? '-',
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          const SectionHeader(title: 'HARDWARE STUDIO'),
          SurfaceCard(
            title: 'Tools',
            subtitle: 'Touch, display, canvas, memory, health',
            leading: const Icon(Icons.build_outlined),
            child: Column(
              children: [
                for (final (icon, label, subtitle, screen) in _studio)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(icon, color: palette.accent),
                    title: Text(label),
                    subtitle: Text(subtitle),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        // The pushed route is above the tab's DashScope,
                        // so the screen gets its own.
                        builder: (_) => DashScope(
                          controller: controller,
                          child: Scaffold(
                            appBar: AppBar(title: Text(label)),
                            body: screen,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ];
      },
    );
  }

  static String _reading(
    DashController controller,
    String key, {
    int decimals = 0,
  }) {
    final value = controller.metricDouble(key);
    return value == null ? '--' : value.toStringAsFixed(decimals);
  }

  static Color? _batteryColor(DashPalette palette, int? capacity) {
    if (capacity == null) return null;
    if (capacity <= 15) return palette.danger;
    if (capacity <= 35) return palette.warn;
    return palette.accent;
  }
}

/// The status hero at the top of the Overview tab.
class _DaemonHero extends StatelessWidget {
  const _DaemonHero({required this.controller});

  final DashController controller;

  @override
  Widget build(BuildContext context) {
    final palette = DashPalette.of(context);
    final connected = controller.connected;
    final ownedCount = controller.owned.length;
    final status = connected ? 'Connected' : 'Waiting for daemon';
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                StatusPill(
                  label: status,
                  icon: connected
                      ? Icons.check_circle_outline
                      : Icons.warning_amber_outlined,
                  color: connected ? palette.success : palette.warn,
                ),
                Text(
                  ownedCount == 0
                      ? 'No owned controls'
                      : '$ownedCount owned controls',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              controller.activeApp ?? 'No foreground application detected',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: 8),
            OverflowBar(
              spacing: 8,
              children: [
                TextButton.icon(
                  onPressed: controller.busy ? null : controller.refresh,
                  icon: const Icon(Icons.refresh),
                  label: const Text('Refresh'),
                ),
                OutlinedButton.icon(
                  onPressed: controller.busy || controller.owned.isEmpty
                      ? null
                      : controller.releaseAll,
                  icon: const Icon(Icons.restore),
                  label: const Text('Release all'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ClusterRow extends StatelessWidget {
  const _ClusterRow({
    required this.policy,
    required this.minKHz,
    required this.maxKHz,
    required this.curKHz,
    required this.governor,
  });

  final String policy;
  final int minKHz;
  final int maxKHz;
  final int? curKHz;
  final String governor;

  @override
  Widget build(BuildContext context) {
    final palette = DashPalette.of(context);
    final ratio = maxKHz > 0 && curKHz != null
        ? (curKHz! / maxKHz).clamp(0.0, 1.0)
        : 0.0;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                'policy$policy',
                style: TextStyle(
                  color: palette.text,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Text(governor, style: Theme.of(context).textTheme.bodySmall),
              Text(
                curKHz == null ? '-- MHz' : '${mhzLabel(curKHz!)} MHz',
                style: TextStyle(
                  color: palette.accent,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Text(
                '${mhzLabel(minKHz)}–${mhzLabel(maxKHz)} MHz',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: ratio,
              minHeight: 4,
              backgroundColor: palette.surfaceHigh,
              color: palette.accent,
            ),
          ),
        ],
      ),
    );
  }
}
