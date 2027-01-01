// Live hardware overview and daemon ownership state.
library;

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

class OverviewScreen extends StatelessWidget {
  const OverviewScreen({super.key});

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
        final minHz = (gpu['minHz'] as num?)?.toInt() ?? 0;
        final maxHz = (gpu['maxHz'] as num?)?.toInt() ?? 0;
        final zramSize = (controller.memory['zramSize'] as num?)?.toInt() ?? 0;
        final algorithm = controller.memory['zramAlgorithm'] as String? ?? '-';
        final limit = controller.chargeLimit;
        final capacity = controller.capacity;
        final guardC = controller.thermalGuardC;
        final clusters =
            controller.cpu['clusters'] as Map<String, dynamic>? ?? const {};

        return [
          _DaemonHero(controller: controller),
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
            title: 'LIVE STATE',
            subtitle: 'Read from kernel nodes',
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
                      value: limit == null || limit == 0 ? 'Off' : '$limit',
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
                      value: '${minHz ~/ 1_000_000}',
                      unit: 'MHz',
                    ),
                    MetricTile(
                      label: 'GPU ceiling',
                      icon: Icons.speed,
                      value: '${maxHz ~/ 1_000_000}',
                      unit: 'MHz',
                    ),
                    MetricTile(
                      label: 'ZRAM',
                      icon: Icons.memory,
                      value: '${zramSize ~/ (1024 * 1024 * 1024)}',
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
          const SizedBox(height: 12),
          const SectionHeader(
            title: 'CPU CLUSTERS',
            subtitle: 'MT6991 · policies 0, 4, 7',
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
                          curKHz: (entry.value['curKHz'] as num?)?.toInt() ?? 0,
                          governor: entry.value['governor'] as String? ?? '-',
                        ),
                    ],
                  ),
          ),
        ];
      },
    );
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
            Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: (connected ? palette.accent : palette.warn)
                        .withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Icon(
                    connected ? Icons.memory : Icons.sync_problem,
                    color: connected ? palette.accent : palette.warn,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Dash kernel daemon',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        controller.daemonDevice == null
                            ? 'Xiaomi Dash · MT6991'
                            : 'Xiaomi Dash · MT6991 · ${controller.daemonDevice}',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                StatusPill(
                  label: status,
                  icon: connected
                      ? Icons.check_circle_outline
                      : Icons.warning_amber_outlined,
                  color: connected ? palette.accent : palette.warn,
                ),
              ],
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: MetricTile(
                    label: 'Foreground app',
                    icon: Icons.apps,
                    value: controller.activeApp ?? 'none',
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: MetricTile(
                    label: 'Owned controls',
                    icon: Icons.lock_outline,
                    value: ownedCount == 0 ? 'none' : '$ownedCount',
                    color: ownedCount == 0 ? null : palette.warn,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: FilledButton.tonalIcon(
                    onPressed: controller.busy ? null : controller.refresh,
                    icon: const Icon(Icons.refresh),
                    label: const Text('Refresh'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: controller.busy || controller.owned.isEmpty
                        ? null
                        : controller.releaseAll,
                    icon: const Icon(Icons.restore),
                    label: const Text('Release all'),
                  ),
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
  final int curKHz;
  final String governor;

  @override
  Widget build(BuildContext context) {
    final palette = DashPalette.of(context);
    final ratio = maxKHz > 0 ? (curKHz / maxKHz).clamp(0.0, 1.0) : 0.0;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: palette.accent,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 10),
              Text(
                'policy$policy',
                style: TextStyle(
                  color: palette.text,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  governor,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
              Text(
                '${mhzLabel(curKHz)} MHz',
                style: TextStyle(
                  color: palette.text,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '${mhzLabel(minKHz)}-${mhzLabel(maxKHz)} MHz',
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
