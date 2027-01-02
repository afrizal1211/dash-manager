import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../ui.dart';

/// Optional diagnostics for this activity, separate from game FPS providers.
class AppCallbackCard extends StatefulWidget {
  const AppCallbackCard({super.key});

  @override
  State<AppCallbackCard> createState() => _AppCallbackCardState();
}

class _AppCallbackCardState extends State<AppCallbackCard>
    with WidgetsBindingObserver {
  static const _channel = MethodChannel('dash_manager/app_frames');
  bool _expanded = false;
  bool _active = false;
  bool _reading = false;
  int _generation = 0;
  Timer? _timer;
  Map<dynamic, dynamic>? _sample;
  String? _error;
  final _sampleAge = Stopwatch();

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
  void didChangeAppLifecycleState(AppLifecycleState state) => _sync();

  void _sync() {
    final active =
        _expanded &&
        TickerMode.valuesOf(context).enabled &&
        ModalRoute.isCurrentOf(context) != false &&
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    if (_active == active) return;
    _active = active;
    final generation = ++_generation;
    _timer?.cancel();
    _sample = null;
    _error = null;
    unawaited(_configure(active, generation));
    // Lifecycle notifications do not rebuild this widget automatically.
    if (mounted) setState(() {});
  }

  Future<void> _configure(bool active, int generation) async {
    try {
      await _channel.invokeMethod<void>(active ? 'start' : 'stop');
      if (!mounted || generation != _generation || !active) return;
      _timer = Timer.periodic(
        const Duration(seconds: 1),
        (_) => unawaited(_read(generation)),
      );
      await _read(generation);
    } on PlatformException {
      _failed(generation);
    } on MissingPluginException {
      _failed(generation);
    }
  }

  void _failed(int generation) {
    if (!mounted || generation != _generation) return;
    _timer?.cancel();
    unawaited(_stopAfterFailure());
    setState(() {
      _sample = null;
      _error = 'Application callback provider unavailable.';
    });
  }

  Future<void> _stopAfterFailure() async {
    try {
      await _channel.invokeMethod<void>('stop');
    } on PlatformException {
      // The provider error is already visible. Activity pause also stops it.
    } on MissingPluginException {
      // No native provider exists on this platform.
    }
  }

  Future<void> _read(int generation) async {
    if (mounted && _active) setState(() {});
    if (_reading || !_active || generation != _generation) return;
    _reading = true;
    try {
      final sample = await _channel.invokeMapMethod<dynamic, dynamic>('read');
      if (!mounted || generation != _generation) return;
      setState(() {
        _sample = sample;
        _sampleAge
          ..reset()
          ..start();
      });
    } on PlatformException {
      _failed(generation);
    } on MissingPluginException {
      _failed(generation);
    } finally {
      _reading = false;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    ++_generation;
    if (_active) unawaited(_configure(false, _generation));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final sample = _sample;
    final rate = sample?['callbackHz'];
    final interval = sample?['meanIntervalMs'];
    final nativeAge = sample?['ageMs'];
    final age = nativeAge is num
        ? nativeAge + _sampleAge.elapsedMilliseconds
        : null;
    final available =
        _active &&
        sample?['source'] == 'choreographer_callback' &&
        sample?['status'] == 'available' &&
        age is num &&
        age >= 0 &&
        age <= 3000 &&
        rate is num &&
        rate.isFinite &&
        rate > 0 &&
        interval is num &&
        interval.isFinite &&
        interval > 0;
    return SurfaceCard(
      title: 'Application callbacks',
      subtitle: 'Choreographer · Dash Manager only',
      leading: const Icon(Icons.timeline),
      child: ExpansionTile(
        tilePadding: EdgeInsets.zero,
        title: const Text('Measure application callbacks'),
        onExpansionChanged: (expanded) {
          _expanded = expanded;
          _sync();
        },
        children: [
          const Text(
            'Measures scheduled callbacks in Dash Manager. This can request '
            'display updates. It does not measure game FPS, presented frames, '
            'graphics API, or rendering time.',
          ),
          const SizedBox(height: 12),
          if (available) ...[
            Text('${rate.toStringAsFixed(1)} callbacks/s'),
            Text('${interval.toStringAsFixed(2)} ms mean callback interval'),
            Text('Sample age: ${age.toInt()} ms'),
          ] else
            Text(
              _error ??
                  (_active
                      ? 'Waiting for a complete callback window…'
                      : 'Measurement paused.'),
            ),
        ],
      ),
    );
  }
}
