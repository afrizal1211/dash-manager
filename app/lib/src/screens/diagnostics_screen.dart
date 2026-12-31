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
    // The report is read on demand, so opening the screen is what loads it.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) DashScope.of(context).loadDiagnostics();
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
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (controller.error != null) ...[
              ErrorBanner(message: controller.error!),
              const SizedBox(height: 12),
            ],
            SurfaceCard(
              title: 'Health',
              subtitle: detail['kernel'] as String? ?? 'Kernel unknown',
              trailing: IconButton(
                tooltip: 'Reload',
                onPressed: controller.loadDiagnostics,
                icon: const Icon(Icons.refresh),
              ),
              child: GridView.count(
                crossAxisCount: 2,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 10,
                crossAxisSpacing: 10,
                childAspectRatio: 1.7,
                children: [
                  MetricTile(
                    label: 'Hottest',
                    value: detail['hottestC'] == null
                        ? '-'
                        : '${detail['hottestC']}',
                    unit: '°C',
                  ),
                  MetricTile(
                    label: 'Battery',
                    value: detail['batteryCapacity'] == null
                        ? '-'
                        : '${detail['batteryCapacity']}',
                    unit: '%',
                  ),
                  MetricTile(
                    label: 'Free RAM',
                    value: detail['memAvailableKB'] == null
                        ? '-'
                        : '${(detail['memAvailableKB'] as num).toInt() ~/ 1024}',
                    unit: 'MiB',
                  ),
                  MetricTile(
                    label: 'Touch',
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
                                    style: const TextStyle(
                                      color: DashColors.text,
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
              child: GridView.count(
                crossAxisCount: 2,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 10,
                crossAxisSpacing: 10,
                childAspectRatio: 1.7,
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
                              style: const TextStyle(color: DashColors.text),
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
                                  style: const TextStyle(
                                    color: DashColors.warn,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                Text(
                                  entry['message'] as String? ?? '',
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

  static Color _stateColor(String? state) => switch (state) {
    'ok' => DashColors.accent,
    'drift' => DashColors.warn,
    'unsupported' => DashColors.muted,
    _ => DashColors.text,
  };
}
