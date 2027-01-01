/// Health telemetry, the daemon self-test and the daemon error log.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../ui.dart';

class DiagnosticsScreen extends StatefulWidget {
  const DiagnosticsScreen({super.key});

  @override
  State<DiagnosticsScreen> createState() => _DiagnosticsScreenState();
}

class _DiagnosticsScreenState extends State<DiagnosticsScreen> {
  @override
  void initState() {
    super.initState();
    // The report is read on demand, so opening the screen is what loads it,
    // and the self-test runs once automatically so the screen is never
    // empty on first open.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final controller = DashScope.of(context);
      controller.loadDiagnostics();
      controller.runSelfTest();
    });
  }

  Future<void> _copyReport(String text) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Diagnostics report copied')));
  }

  @override
  Widget build(BuildContext context) {
    return DashView(
      builder: (context, controller) {
        final detail = controller.diagnosticsDetail;
        final log = (detail['log'] as List?) ?? const [];
        final zones = (detail['thermalZones'] as List?) ?? const [];
        final touch = controller.touchDetail;
        final selftest = controller.selfTest;
        final checks = (selftest?['checks'] as List?) ?? const [];
        final palette = DashPalette.of(context);
        return ScreenList(
          builder: (context, controller) {
            return [
              SurfaceCard(
                title: 'Health',
                subtitle: detail['kernel'] as String? ?? 'Kernel unknown',
                leading: const Icon(Icons.monitor_heart_outlined),
                trailing: IconButton(
                  tooltip: 'Reload',
                  onPressed: controller.loadDiagnostics,
                  icon: const Icon(Icons.refresh),
                ),
                child: MetricGrid(
                  children: [
                    MetricTile(
                      label: 'Hottest',
                      icon: Icons.local_fire_department_outlined,
                      value: detail['hottestC'] == null
                          ? '-'
                          : '${detail['hottestC']}',
                      unit: '°C',
                    ),
                    MetricTile(
                      label: 'Battery',
                      icon: Icons.battery_full,
                      value: detail['batteryCapacity'] == null
                          ? '-'
                          : '${detail['batteryCapacity']}',
                      unit: '%',
                    ),
                    MetricTile(
                      label: 'Free RAM',
                      icon: Icons.memory,
                      value: detail['memAvailableKB'] == null
                          ? '-'
                          : '${(detail['memAvailableKB'] as num).toInt() ~/ 1024}',
                      unit: 'MiB',
                    ),
                    MetricTile(
                      label: 'Touch',
                      icon: Icons.touch_app,
                      value: detail['touchRate'] == null
                          ? '-'
                          : '${detail['touchRate']}',
                      unit: 'Hz',
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              SurfaceCard(
                title: 'Self-test',
                subtitle: selftest == null
                    ? 'Read-only check of every daemon subsystem'
                    : 'Summary: ${selftest['summary']}',
                leading: const Icon(Icons.fact_check_outlined),
                trailing: IconButton(
                  tooltip: 'Run self-test',
                  onPressed: controller.runSelfTest,
                  icon: const Icon(Icons.fact_check_outlined),
                ),
                child: checks.isEmpty
                    ? Text(
                        'Not run yet. Tap the check icon to inspect every subsystem.',
                        style: Theme.of(context).textTheme.bodySmall,
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (final check in checks)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 4),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  SizedBox(
                                    width: 150,
                                    child: Text(
                                      (check as Map<String, dynamic>)['name']
                                              as String? ??
                                          '-',
                                      style: TextStyle(
                                        color: palette.text,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                  SizedBox(
                                    width: 86,
                                    child: Text(
                                      check['state'] as String? ?? '-',
                                      style: TextStyle(
                                        color: _stateColor(
                                          palette,
                                          check['state'] as String?,
                                        ),
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                  Expanded(
                                    child: Text(
                                      check['detail'] as String? ?? '',
                                      style: Theme.of(
                                        context,
                                      ).textTheme.bodySmall,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
              ),
              const SizedBox(height: 12),
              SurfaceCard(
                title: 'Touch output',
                subtitle: '1000 Hz resampler metrics',
                leading: const Icon(Icons.touch_app_outlined),
                child: MetricGrid(
                  children: [
                    MetricTile(
                      label: 'Panel rate',
                      value: '${touch['panelRate'] ?? '-'}',
                      unit: 'Hz',
                    ),
                    MetricTile(
                      label: 'Output rate',
                      value: '${touch['rate'] ?? '-'}',
                      unit: 'Hz',
                    ),
                    MetricTile(
                      label: 'Physical frames',
                      value: '${touch['physicalFrames'] ?? '-'}',
                    ),
                    MetricTile(
                      label: 'Injected frames',
                      value: '${touch['injectedFrames'] ?? '-'}',
                    ),
                    MetricTile(
                      label: 'Resampler',
                      value: touch['resampled'] == true
                          ? 'attached'
                          : touch['resamplerError'] == null ||
                                touch['resamplerError'] == 0
                          ? 'idle'
                          : 'error ${touch['resamplerError']}',
                    ),
                    MetricTile(
                      label: 'Attachment',
                      value: touch['attachment'] == 2
                          ? 'direct'
                          : touch['attachment'] == 1
                          ? 'service'
                          : 'none',
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              SurfaceCard(
                title: 'Thermal zones',
                subtitle: '${zones.length} sensors',
                leading: const Icon(Icons.thermostat),
                trailing: IconButton(
                  tooltip: 'Copy diagnostics report',
                  onPressed: () => _copyReport(controller.diagnosticsReport),
                  icon: const Icon(Icons.copy_all_outlined),
                ),
                child: Column(
                  children: [
                    for (final zone in zones)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                (zone as Map<String, dynamic>)['type']
                                        as String? ??
                                    '-',
                                style: TextStyle(color: palette.text),
                              ),
                            ),
                            Text(
                              '${zone['celsius']} °C',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              SurfaceCard(
                title: 'Daemon log',
                subtitle: '${log.length} entries',
                leading: const Icon(Icons.receipt_long_outlined),
                trailing: IconButton(
                  tooltip: 'Clear',
                  onPressed: log.isEmpty ? null : controller.clearDiagnostics,
                  icon: const Icon(Icons.delete_outline),
                ),
                child: log.isEmpty
                    ? Text(
                        'No failures recorded.',
                        style: Theme.of(context).textTheme.bodySmall,
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (final entry in log)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 4),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${(entry as Map<String, dynamic>)['area']} · '
                                    '${entry['code']}',
                                    style: TextStyle(
                                      color: palette.warn,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  Text(
                                    entry['message'] as String? ?? '',
                                    style: Theme.of(
                                      context,
                                    ).textTheme.bodySmall,
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
              ),
            ];
          },
        );
      },
    );
  }

  static Color _stateColor(DashPalette palette, String? state) =>
      switch (state) {
        'ok' => palette.accent,
        'drift' => palette.warn,
        'unsupported' => palette.muted,
        _ => palette.text,
      };
}
