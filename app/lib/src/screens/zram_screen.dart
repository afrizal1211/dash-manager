/// ZRAM size and compression.
library;

import 'package:flutter/material.dart';

import '../ui.dart';

class ZramScreen extends StatelessWidget {
  const ZramScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return ScreenList(
      builder: (context, controller) {
        final detail = controller.zramDetail;
        final sizeMB = (detail['sizeMB'] as num?)?.toInt();
        final algorithm = detail['algorithm'] as String? ?? '-';
        final algorithms =
            (detail['algorithms'] as List?)
                ?.map((value) => value.toString())
                .toList() ??
            const <String>[];
        final swapActive = detail['swapActive'] == true;
        return [
          SurfaceCard(
            title: 'Compressed memory',
            subtitle: 'Rebuilding ZRAM drops swapped pages',
            leading: const Icon(Icons.memory),
            trailing: OwnedBadge(owned: controller.owns('zram')),
            child: MetricGrid(
              children: [
                MetricTile(
                  label: 'Size',
                  icon: Icons.sd_storage_outlined,
                  value: sizeMB == null ? '-' : '${sizeMB ~/ 1024}',
                  unit: 'GiB',
                ),
                MetricTile(
                  label: 'Compression',
                  icon: Icons.compress,
                  value: algorithm,
                ),
                MetricTile(
                  label: 'Swap',
                  icon: Icons.swap_horiz,
                  value: swapActive ? 'active' : 'off',
                ),
                MetricTile(
                  label: 'Used',
                  icon: Icons.data_usage,
                  value: '${detail['usedMB'] ?? '-'}',
                  unit: 'MiB',
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          SurfaceCard(
            title: 'Configuration',
            subtitle: 'Applied together: swapoff, reset, algorithm, size',
            leading: const Icon(Icons.tune),
            child: _ZramForm(
              busy: controller.busy,
              currentMB: sizeMB ?? 12288,
              algorithm: algorithm,
              algorithms: algorithms,
              onApply: controller.setZram,
            ),
          ),
          const SizedBox(height: 12),
          SurfaceCard(
            title: 'Housekeeping',
            subtitle: 'Compaction only repacks stored pages; no data is lost',
            leading: const Icon(Icons.cleaning_services_outlined),
            child: Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                onPressed:
                    controller.busy || !controller.zramCompactionSupported
                    ? null
                    : () => controller.compactZram(),
                icon: const Icon(Icons.compress),
                label: Text(
                  controller.zramCompactionSupported
                      ? 'Compact ZRAM'
                      : 'Compaction unsupported',
                ),
              ),
            ),
          ),
        ];
      },
    );
  }
}

class _ZramForm extends StatefulWidget {
  const _ZramForm({
    required this.busy,
    required this.currentMB,
    required this.algorithm,
    required this.algorithms,
    required this.onApply,
  });

  final bool busy;
  final int currentMB;
  final String algorithm;
  final List<String> algorithms;
  final Future<bool> Function(int sizeMB, String algorithm) onApply;

  @override
  State<_ZramForm> createState() => _ZramFormState();
}

class _ZramFormState extends State<_ZramForm> {
  late int _sizeMB = widget.currentMB;
  late String _algorithm = widget.algorithm;

  static const _steps = [4096, 6144, 8192, 12288, 16384, 24576];

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final mb in _steps)
              ChoiceChip(
                label: Text('${mb ~/ 1024} GiB'),
                selected: _sizeMB == mb,
                onSelected: (_) => setState(() => _sizeMB = mb),
              ),
          ],
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final name in widget.algorithms)
              ChoiceChip(
                label: Text(name),
                selected: _algorithm == name,
                onSelected: (_) => setState(() => _algorithm = name),
              ),
          ],
        ),
        const SizedBox(height: 12),
        FilledButton.icon(
          onPressed: widget.busy || widget.algorithms.isEmpty
              ? null
              : () => widget.onApply(_sizeMB, _algorithm),
          icon: const Icon(Icons.memory),
          label: const Text('Rebuild ZRAM'),
        ),
      ],
    );
  }
}
