/// A live frame-rate meter: the current FPS of the rendering layers, the GPU
/// load, and the busiest processes, sampled while this card is visible.
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../controller.dart';
import '../ui.dart';

/// One rendering layer as the meter remembers it.
typedef _Layer = ({String name, int fps, int target});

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

  /// How many layers the card lists before it summarises the rest.
  static const _shown = 5;

  Timer? _timer;

  /// The last non-empty layer list. FPSGO drops rows for a frame or two when
  /// a layer goes idle, and a list that blinks away is worse than one that
  /// holds its last reading.
  List<_Layer> _layers = const [];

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
    _timer = Timer.periodic(_period, (_) => _sample());
    // The first sample lands as soon as the card is on screen, so it is never
    // blank; it waits one frame because the ticker state is only readable
    // once the element is mounted.
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_sample()));
  }

  Future<void> _sample() async {
    // A hidden tab keeps its last reading but stops polling.
    if (!mounted || !TickerMode.valuesOf(context).enabled) return;
    await widget.controller.sampleFps();
    if (!mounted) return;
    final fresh = widget.controller.fpsLayers
        .map(
          (row) => (
            name: row['name'] as String? ?? 'layer',
            fps: (row['fps'] as num?)?.toInt() ?? 0,
            target: (row['targetFps'] as num?)?.toInt() ?? 0,
          ),
        )
        .toList();
    if (fresh.isNotEmpty) setState(() => _layers = fresh);
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final palette = DashPalette.of(context);
    final ceiling = controller.fpsCeiling;
    final load = controller.gpuLoadPercent;
    final processes = controller.fpsProcesses.take(3).toList();
    final scheduler = controller.fpsgoEnabled;
    final layers = _layers;
    // The busiest layer leads: it is the app the user is watching.
    final ranked = [...layers]..sort((a, b) => b.fps.compareTo(a.fps));
    return SurfaceCard(
      title: 'FPS meter',
      subtitle: ceiling == null
          ? 'Live frame rate from the FPSGO scheduler'
          : 'Live frame rate · panel ceiling $ceiling Hz',
      leading: const Icon(Icons.monitor_heart_outlined),
      trailing: StatusPill(
        label: scheduler == null ? 'OFF' : (scheduler ? 'LIVE' : 'PAUSED'),
        color: scheduler == false ? palette.warn : palette.accent,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MetricGrid(
            children: [
              MetricTile(
                label: ranked.isEmpty ? 'FPS' : ranked.first.name,
                value: ranked.isEmpty ? '--' : '${ranked.first.fps}',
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
          ] else ...[
            const SizedBox(height: 12),
            Text('Layers', style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 4),
            for (final layer in ranked.take(_shown))
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        layer.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: palette.text, fontSize: 12),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '${layer.fps}',
                      style: TextStyle(
                        color: layer.fps == 0 ? palette.muted : palette.accent,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    Text(
                      layer.target == 0 ? ' FPS' : ' / ${layer.target}',
                      style: TextStyle(
                        color: palette.muted,
                        fontSize: 11,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
            if (ranked.length > _shown)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  '+${ranked.length - _shown} more',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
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
