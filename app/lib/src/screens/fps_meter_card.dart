/// A live frame-rate meter: the current FPS of the rendering layers, the GPU
/// load, and the busiest processes, sampled while this card is visible.
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../controller.dart';
import '../daemon_client.dart';
import '../ui.dart';

/// One rendering layer as the meter remembers it.
typedef _Layer = ({String name, int fps, int target});

class FpsMeterCard extends StatefulWidget {
  const FpsMeterCard({super.key, required this.controller});

  final DashController controller;

  @override
  State<FpsMeterCard> createState() => _FpsMeterCardState();
}

class _FpsMeterCardState extends State<FpsMeterCard>
    with WidgetsBindingObserver {
  /// How often the meter samples. Once a second is enough to see a dip
  /// without waking the daemon more than the screen redraws.
  static const _period = Duration(seconds: 1);

  /// How many layers the card lists before it summarises the rest.
  static const _shown = 5;

  Timer? _timer;
  bool _presentation = false;
  bool _active = false;
  bool _reading = false;
  bool _schedulerReady = false;
  int _generation = 0;
  Map<String, dynamic> _presented = const {};
  String? _presentationError;
  final _clock = Stopwatch()..start();
  int _receivedAtMs = 0;
  int _roundTripMs = 0;

  /// Diagnostic rows from the latest response; empty/error responses clear them.
  List<_Layer> _layers = const [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _sync();
    setState(() {});
  }

  void _clear() {
    ++_generation;
    _schedulerReady = false;
    _layers = const [];
    _presented = const {};
    _presentationError = null;
  }

  void _sync() {
    final active =
        TickerMode.valuesOf(context).enabled &&
        ModalRoute.isCurrentOf(context) != false &&
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    if (_active == active) return;
    _active = active;
    _clear();
    _timer?.cancel();
    if (active) _start();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    ++_generation;
    _clock.stop();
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
    if (!mounted || !_active) return;
    // Refresh read age even while an earlier request is still pending.
    setState(() {});
    if (_reading) return;
    _reading = true;
    final generation = _generation;
    try {
      if (_presentation) {
        final started = _clock.elapsedMilliseconds;
        final answer = await widget.controller.client.request(
          'GET',
          'fps.presentation',
        );
        if (!mounted || generation != _generation) return;
        setState(() {
          _receivedAtMs = _clock.elapsedMilliseconds;
          // Conservatively include transport time in the frame age.
          _roundTripMs = _receivedAtMs - started;
          if (answer case DaemonOk(value: final Map<String, dynamic> value)) {
            _presented = value;
            _presentationError = null;
          } else {
            _presented = const {};
            _presentationError = answer is DaemonError
                ? answer.message
                : 'Daemon sent an invalid presentation snapshot.';
          }
        });
        return;
      }
      await widget.controller.sampleFps();
      if (!mounted || generation != _generation) return;
      final fresh = widget.controller.fpsLayers
          .map(
            (row) => (
              name: row['name'] as String? ?? 'layer',
              fps: (row['fps'] as num?)?.toInt() ?? 0,
              target: (row['targetFps'] as num?)?.toInt() ?? 0,
            ),
          )
          .toList();
      setState(() {
        _layers = fresh;
        _schedulerReady = true;
      });
    } catch (error) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _presented = const {};
        _presentationError = 'Presentation monitoring unavailable: $error';
      });
    } finally {
      _reading = false;
    }
  }

  num? get _frameAgeMs {
    final age = _presented['frameAgeMs'];
    return age is num && age.isFinite && age >= 0
        ? age + _roundTripMs + _clock.elapsedMilliseconds - _receivedAtMs
        : null;
  }

  num? get _presentationFps {
    final rate = _presented['fps'];
    final interval = _presented['meanPresentIntervalMs'];
    final package = _presented['package'];
    final count = _presented['frameCount'];
    final window = _presented['windowMs'];
    final age = _frameAgeMs;
    if (!_active ||
        _presented['source'] != 'surfaceflinger_presentation' ||
        _presented['access'] != 'root_daemon' ||
        _presented['status'] != 'available' ||
        package is! String ||
        package.trim().isEmpty ||
        rate is! num ||
        !rate.isFinite ||
        rate <= 0 ||
        rate > 1000 ||
        interval is! num ||
        !interval.isFinite ||
        interval <= 0 ||
        count is! int ||
        count < 2 ||
        window is! num ||
        !window.isFinite ||
        window <= 0 ||
        window > 2000 ||
        age == null ||
        age > 2000) {
      return null;
    }
    return rate;
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final palette = DashPalette.of(context);
    final ceiling = controller.fpsCeiling;
    final load = controller.gpuLoadPercent;
    final processes = controller.fpsProcesses.take(3).toList();
    final rate = _active && _schedulerReady ? controller.foregroundFps : null;
    final age = controller.fpsReadAgeMs;
    final package = controller.fpsMeasurement['package'];
    final unavailable =
        controller.fpsError ??
        switch (controller.fpsMeasurement['status']) {
          'disabled' => 'FPSGO is disabled.',
          'state_unavailable' => 'FPSGO state is unavailable.',
          'node_unavailable' => 'FPSGO data is unreadable.',
          'foreground_unavailable' =>
            'Foreground app unavailable. Check Accessibility access.',
          'no_matching_layer' =>
            'No rendering thread matches the detected app.',
          'ambiguous_layers' => 'Matching layers report conflicting FPS.',
          'available' => 'Scheduler read expired or invalid.',
          _ => 'Attributed FPS unavailable. Check daemon compatibility.',
        };
    final layers = _layers;
    // Sorting diagnostics never determines the foreground measurement.
    final ranked = [...layers]..sort((a, b) => b.fps.compareTo(a.fps));
    return SurfaceCard(
      title: 'FPS meter',
      subtitle: _presentation
          ? 'SurfaceFlinger · root daemon'
          : ceiling == null
          ? 'FPSGO scheduler · not presentation timing'
          : 'FPSGO scheduler · panel ceiling $ceiling Hz',
      leading: const Icon(Icons.monitor_heart_outlined),
      trailing: StatusPill(
        label: (_presentation ? _presentationFps : rate) == null
            ? 'NO FPS'
            : _presentation
            ? 'PRESENT'
            : 'SCHEDULER',
        color: (_presentation ? _presentationFps : rate) == null
            ? palette.warn
            : palette.accent,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DropdownButtonFormField<bool>(
            key: const ValueKey('fps-meter-source'),
            initialValue: _presentation,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Measurement source'),
            items: const [
              DropdownMenuItem(value: false, child: Text('Scheduler (FPSGO)')),
              DropdownMenuItem(value: true, child: Text('Presentation (root)')),
            ],
            onChanged: (value) {
              if (value == null || value == _presentation) return;
              setState(() {
                _presentation = value;
                _clear();
              });
              unawaited(_sample());
            },
          ),
          const SizedBox(height: 8),
          Text(
            'Source selection affects this meter only. Configure overlay and recording source in Games.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 12),
          if (!_active)
            const Text('Measurement paused.')
          else if (_presentation)
            _presentationView(context)
          else ...[
            MetricGrid(
              children: [
                MetricTile(
                  label: 'Foreground FPS',
                  value: rate == null ? '--' : '$rate',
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
            if (package is String && package.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(package, style: Theme.of(context).textTheme.bodySmall),
            ],
            const SizedBox(height: 8),
            Text(
              age == null
                  ? 'Scheduler read time unavailable. Frame timestamps unavailable.'
                  : 'Scheduler read $age ms ago. Frame timestamps unavailable.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            if (rate == null) ...[
              const SizedBox(height: 8),
              Text(unavailable, style: TextStyle(color: palette.warn)),
            ],
            if (layers.isEmpty) ...[
              const SizedBox(height: 10),
              Text(
                'No diagnostic rendering layers in the latest response.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ] else ...[
              const SizedBox(height: 12),
              Text(
                'Diagnostic layers · not foreground identity',
                style: Theme.of(context).textTheme.bodySmall,
              ),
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
                          color: layer.fps == 0
                              ? palette.muted
                              : palette.accent,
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
        ],
      ),
    );
  }

  Widget _presentationView(BuildContext context) {
    final rate = _presentationFps;
    final interval = _presented['meanPresentIntervalMs'];
    final package = _presented['package'];
    final age = _frameAgeMs;
    final status = _presented['status'];
    final reason =
        _presentationError ??
        switch (status) {
          null => 'Waiting for presentation timestamps…',
          'foreground_unavailable' =>
            'Foreground app unavailable. Check Accessibility access.',
          'no_matching_layer' => 'No SurfaceView matches the detected app.',
          'ambiguous_layers' =>
            'Multiple live SurfaceViews match. Presentation FPS unavailable.',
          'available' => 'Presentation timestamps expired or invalid.',
          _ => 'SurfaceFlinger unavailable ($status).',
        };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MetricGrid(
          children: [
            MetricTile(
              label: 'Presented FPS',
              value: rate?.toStringAsFixed(1) ?? '--',
              unit: 'FPS',
              icon: Icons.speed,
              color: DashPalette.of(context).accent,
            ),
            MetricTile(
              label: 'Mean present interval',
              value: rate != null && interval is num
                  ? interval.toStringAsFixed(2)
                  : '--',
              unit: 'ms',
              icon: Icons.timer_outlined,
            ),
          ],
        ),
        if (package is String && package.trim().isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(package, style: Theme.of(context).textTheme.bodySmall),
        ],
        const SizedBox(height: 8),
        if (rate == null)
          Text(reason, style: TextStyle(color: DashPalette.of(context).warn))
        else ...[
          Text('Last presented frame: ${age!.toInt()} ms ago'),
          Text(
            '${_presented['frameCount']} frames · ${(_presented['windowMs'] as num).toStringAsFixed(0)} ms window',
          ),
        ],
        const SizedBox(height: 8),
        Text(
          'Mean presentation interval is not rendering time. Graphics API unavailable.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }
}
