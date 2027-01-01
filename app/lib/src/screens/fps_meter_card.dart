/// A live frame-rate meter: the current FPS of the rendering layers, the GPU
/// load, and the busiest processes, sampled while this card is visible.
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../controller.dart';
import '../ui.dart';

class FpsMeterCard extends StatefulWidget {
  const FpsMeterCard({super.key, required this.controller});

  final DashController controller;

  @override
  State<FpsMeterCard> createState() => _FpsMeterCardState();
}

class _FpsMeterCardState extends State<FpsMeterCard> {
  /// How often the meter samples. Once a second is enough to see a dip
  /// without waking the daemon more than the screen redraws.
  static const _period = Duration(seconds: 1);

  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _start() {
    _timer?.cancel();
    _timer = Timer.periodic(_period, (_) => widget.controller.sampleFps());
    // The first sample lands immediately so the card is never blank.
    unawaited(widget.controller.sampleFps());
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final palette = DashPalette.of(context);
    final layers = controller.fpsLayers;
    final ceiling = controller.fpsCeiling;
    final load = controller.gpuLoadPercent;
    final processes = controller.fpsProcesses.take(3).toList();
    return SurfaceCard(
      title: 'FPS meter',
      subtitle: ceiling == null
          ? 'Live frame rate from the FPSGO scheduler'
          : 'Live frame rate · panel ceiling $ceiling Hz',
      leading: const Icon(Icons.monitor_heart_outlined),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MetricGrid(
            children: [
              for (final layer in layers.take(2))
                MetricTile(
                  label: layer['name'] as String? ?? 'layer',
                  value: '${(layer['fps'] as num?)?.toInt() ?? 0}',
                  unit: 'FPS',
                  icon: Icons.speed,
                  color: palette.accent,
                ),
              MetricTile(
                label: 'GPU load',
                value: load == null ? '--' : '$load%',
                icon: Icons.memory,
              ),
            ],
          ),
          if (layers.isEmpty) ...[
            const SizedBox(height: 10),
            Text(
              'No rendering layer is reporting yet. Open a game or a video '
              'and the meter picks it up.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
          if (processes.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              'Busiest processes',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 4),
            for (final (pid, percent) in processes)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'pid $pid',
                        style: TextStyle(color: palette.text, fontSize: 12),
                      ),
                    ),
                    Text(
                      '$percent%',
                      style: TextStyle(
                        color: palette.muted,
                        fontSize: 12,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }
}
