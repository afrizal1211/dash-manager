/// Health telemetry and the daemon error log.
library;

import 'package:flutter/material.dart';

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

  @override
  Widget build(BuildContext context) {
    return DashView(
      builder: (context, controller) {
        final detail = controller.diagnosticsDetail;
        final log = (detail['log'] as List?) ?? const [];
        final zones = (detail['thermalZones'] as List?) ?? const [];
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
              title: 'Thermal zones',
              subtitle: '${zones.length} sensors',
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
}
