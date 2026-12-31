/// Live hardware overview and daemon ownership state.
library;

import 'package:flutter/material.dart';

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

  @override
  Widget build(BuildContext context) {
    return DashView(
      builder: (context, controller) {
        final gpu = controller.gpu;
        final minHz = (gpu['minHz'] as num?)?.toInt() ?? 0;
        final maxHz = (gpu['maxHz'] as num?)?.toInt() ?? 0;
        final zramSize = (controller.memory['zramSize'] as num?)?.toInt() ?? 0;
        final algorithm = controller.memory['zramAlgorithm'] as String? ?? '-';

        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (controller.error != null) ...[
              ErrorBanner(message: controller.error!),
              const SizedBox(height: 12),
            ],
            SurfaceCard(
              title: 'Daemon',
              subtitle: controller.connected
                  ? 'Connected'
                  : 'Waiting for daemon',
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: 'Refresh',
                    onPressed: controller.busy ? null : controller.refresh,
                    icon: const Icon(Icons.refresh),
                  ),
                  IconButton(
                    tooltip: 'Release owned controls',
                    onPressed: controller.busy || controller.owned.isEmpty
                        ? null
                        : controller.releaseAll,
                    icon: const Icon(Icons.restore),
                  ),
                ],
              ),
              child: Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  MetricTile(
                    label: 'Foreground app',
                    value: controller.activeApp ?? 'none',
                  ),
                  MetricTile(
                    label: 'Owned controls',
                    value: controller.owned.isEmpty
                        ? 'none'
                        : controller.owned.join(', '),
                  ),
                ],
              ),
            ),
            if (controller.ownedEntries.isNotEmpty) ...[
              const SizedBox(height: 12),
              SurfaceCard(
                title: 'Owned controls',
                subtitle: 'Tap the remove icon to release one control',
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final entry in controller.ownedEntries)
                      InputChip(
                        label: Text('${entry['control']} (${entry['owner']})'),
                        deleteButtonTooltipMessage:
                            'Release ${entry['control']}',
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
            SurfaceCard(
              title: 'Live state',
              subtitle: 'Read back from kernel nodes',
              child: GridView.count(
                crossAxisCount: 2,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 10,
                crossAxisSpacing: 10,
                childAspectRatio: 1.7,
                children: [
                  MetricTile(
                    label: 'Brightness',
                    value: '${controller.brightness ?? '-'}',
                    unit: '/255',
                  ),
                  MetricTile(
                    label: 'Swappiness',
                    value: '${controller.swappiness ?? '-'}',
                  ),
                  MetricTile(
                    label: 'GPU floor',
                    value: '${minHz ~/ 1_000_000}',
                    unit: 'MHz',
                  ),
                  MetricTile(
                    label: 'GPU ceiling',
                    value: '${maxHz ~/ 1_000_000}',
                    unit: 'MHz',
                  ),
                  MetricTile(
                    label: 'ZRAM',
                    value: '${zramSize ~/ (1024 * 1024 * 1024)}',
                    unit: 'GiB',
                  ),
                  MetricTile(label: 'ZRAM algorithm', value: algorithm),
                  MetricTile(
                    label: 'Touch',
                    value: '${controller.touchDetail['rate'] ?? '-'}',
                    unit: 'Hz',
                  ),
                  MetricTile(
                    label: 'Charge limit',
                    value:
                        controller.chargeLimit == null ||
                            controller.chargeLimit == 0
                        ? 'Off'
                        : '${controller.chargeLimit}',
                    unit:
                        controller.chargeLimit == null ||
                            controller.chargeLimit == 0
                        ? null
                        : '%',
                  ),
                  MetricTile(
                    label: 'Thermal guard',
                    value: controller.thermalGuardC == 0
                        ? 'Off'
                        : '${controller.thermalGuardC}',
                    unit: controller.thermalGuardC == 0 ? null : '°C',
                  ),
                  MetricTile(
                    label: 'Daemon version',
                    value: controller.daemonVersion ?? '-',
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            SurfaceCard(
              title: 'Hardware studio',
              subtitle: 'Touch, display, canvas, memory, health',
              child: Column(
                children: [
                  for (final (icon, label, subtitle, screen) in [
                    (
                      Icons.touch_app_outlined,
                      'Touch',
                      'Report rate',
                      const TouchScreen(),
                    ),
                    (
                      Icons.palette_outlined,
                      'Display Studio',
                      'Colour, white balance, calibration',
                      const DisplayStudioScreen(),
                    ),
                    (
                      Icons.aspect_ratio_outlined,
                      'Resolution',
                      'Canvas size and density',
                      const ResolutionScreen(),
                    ),
                    (
                      Icons.memory_outlined,
                      'ZRAM',
                      'Compressed swap',
                      const ZramScreen(),
                    ),
                    (
                      Icons.palette_outlined,
                      'System Colors',
                      'Material You palette',
                      const SystemColorsScreen(),
                    ),
                    (
                      Icons.monitor_heart_outlined,
                      'Diagnostics',
                      'Health, self-test and daemon log',
                      const DiagnosticsScreen(),
                    ),
                    (
                      Icons.dns_outlined,
                      'Daemon',
                      'Version, self-test and controls',
                      const DaemonScreen(),
                    ),
                  ])
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(icon, color: DashColors.accent),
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
            SurfaceCard(
              title: 'CPU clusters',
              subtitle: 'Dash MT6991: policies 0, 4, 7',
              child: Column(
                children: [
                  for (final entry
                      in (controller.cpu['clusters'] as Map<String, dynamic>? ??
                              {})
                          .entries)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Row(
                        children: [
                          Text(
                            'policy${entry.key}',
                            style: const TextStyle(
                              color: DashColors.text,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const Spacer(),
                          Text(
                            '${(entry.value['minKHz'] as num?)?.toInt() ?? 0} - '
                            '${(entry.value['maxKHz'] as num?)?.toInt() ?? 0} kHz',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}
