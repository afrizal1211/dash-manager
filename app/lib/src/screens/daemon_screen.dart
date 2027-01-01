/// Daemon identity and lifecycle controls.
library;

import 'package:flutter/material.dart';

import '../ui.dart';

class DaemonScreen extends StatelessWidget {
  const DaemonScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return ScreenList(
      builder: (context, controller) {
        final palette = DashPalette.of(context);
        final selftest = controller.selfTest;
        final summary = selftest?['summary'] as Map<String, dynamic>?;
        return [
          SurfaceCard(
            title: 'Daemon',
            subtitle: controller.connected ? 'Connected' : 'Disconnected',
            leading: const Icon(Icons.dns_outlined),
            trailing: IconButton(
              tooltip: 'Refresh daemon state',
              onPressed: controller.busy ? null : controller.refresh,
              icon: const Icon(Icons.refresh),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _InfoRow(
                  label: 'Protocol version',
                  value: controller.daemonVersion ?? '-',
                ),
                _InfoRow(
                  label: 'Device',
                  value: controller.daemonDevice ?? '-',
                ),
                const _InfoRow(label: 'Socket', value: '@dash-manager-dashd'),
                _InfoRow(
                  label: 'Owned controls',
                  value: controller.owned.isEmpty
                      ? 'none'
                      : controller.owned.join(', '),
                ),
                _InfoRow(
                  label: 'Active profile',
                  value: controller.activeApp ?? 'none',
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          SurfaceCard(
            title: 'Actions',
            subtitle: 'Controls that change daemon state',
            leading: const Icon(Icons.play_circle_outline),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.tonalIcon(
                  onPressed: controller.busy ? null : controller.runSelfTest,
                  icon: const Icon(Icons.fact_check_outlined),
                  label: const Text('Run self-test'),
                ),
                OutlinedButton.icon(
                  onPressed: controller.busy || controller.owned.isEmpty
                      ? null
                      : controller.releaseAll,
                  icon: const Icon(Icons.restore),
                  label: const Text('Release all controls'),
                ),
                OutlinedButton.icon(
                  onPressed: controller.busy ? null : controller.restartDaemon,
                  icon: const Icon(Icons.restart_alt),
                  label: const Text('Restart daemon'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          SurfaceCard(
            title: 'Self-test',
            subtitle: 'Read-only check of every subsystem',
            leading: const Icon(Icons.fact_check_outlined),
            trailing: IconButton(
              tooltip: 'Run self-test',
              onPressed: controller.busy ? null : controller.runSelfTest,
              icon: const Icon(Icons.play_arrow_outlined),
            ),
            child: selftest == null
                ? Text(
                    'Not run yet.',
                    style: Theme.of(context).textTheme.bodySmall,
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'ok ${summary?['ok'] ?? 0} · '
                        'drift ${summary?['drift'] ?? 0} · '
                        'unsupported ${summary?['unsupported'] ?? 0} · '
                        'idle ${summary?['idle'] ?? 0}',
                        style: TextStyle(color: palette.text),
                      ),
                      const SizedBox(height: 8),
                      for (final check
                          in (selftest['checks'] as List?) ?? const [])
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 3),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              SizedBox(
                                width: 140,
                                child: Text(
                                  (check as Map<String, dynamic>)['name']
                                          as String? ??
                                      '-',
                                  style: TextStyle(color: palette.text),
                                ),
                              ),
                              SizedBox(
                                width: 86,
                                child: Text(
                                  check['state'] as String? ?? '-',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: switch (check['state']) {
                                      'ok' => palette.accent,
                                      'drift' => palette.warn,
                                      _ => palette.muted,
                                    },
                                  ),
                                ),
                              ),
                              Expanded(
                                child: Text(
                                  check['detail'] as String? ?? '',
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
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
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(label, style: Theme.of(context).textTheme.bodySmall),
          ),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: TextStyle(color: DashPalette.of(context).text),
            ),
          ),
        ],
      ),
    );
  }
}
