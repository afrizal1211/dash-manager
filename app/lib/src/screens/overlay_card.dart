/// The floating gaming overlay's settings: master switch, an honest account
/// of permission/service/window state, segmented FPS / Metrics / Style tabs,
/// and a clearly labelled preview of the three overlay styles.
library;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';

import '../overlay_preference.dart';
import '../ui.dart';

class OverlayCard extends StatefulWidget {
  const OverlayCard({super.key, this.preference = const OverlayPreference()});

  /// Injected in tests to replace the Android channel.
  final OverlayPreference preference;

  @override
  State<OverlayCard> createState() => _OverlayCardState();
}

class _OverlayCardState extends State<OverlayCard> with WidgetsBindingObserver {
  OverlayStatus _state = const OverlayStatus();
  OverlayConfig _config = const OverlayConfig();
  String _tab = 'fps';
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _reload();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // The overlay permission is granted in a system screen, so the state is
    // read again when the user comes back.
    if (state == AppLifecycleState.resumed) _reload();
  }

  Future<void> _reload() async {
    final state = await widget.preference.status();
    if (!mounted) return;
    setState(() {
      _state = state;
      _config = state.config;
      _loaded = true;
    });
  }

  Future<void> _apply(OverlayConfig config) async {
    setState(() => _config = config);
    final saved = await widget.preference.saveConfig(config);
    if (!mounted) return;
    if (saved == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not save overlay settings')),
      );
      return;
    }
    setState(() => _config = saved);
  }

  Future<void> _toggle(bool enabled) async {
    if (enabled) {
      if (!_state.canDraw) {
        await widget.preference.requestPermission();
        return;
      }
      final started = await widget.preference.start();
      if (!mounted) return;
      if (!started) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Overlay did not start — allow "display over other apps" first',
            ),
          ),
        );
        await _reload();
        return;
      }
      // The service start is dispatched asynchronously: its window is a few
      // frames behind this answer. Poll the live status until the window is
      // actually attached instead of freezing a stale snapshot that claims
      // "not running" while the pill is already on screen.
      await _reloadUntilSettled(wantRunning: true);
    } else {
      await widget.preference.stop();
      await _reloadUntilSettled(wantRunning: false);
    }
  }

  /// Reload until the live service state matches [wantRunning] (bounded).
  Future<void> _reloadUntilSettled({required bool wantRunning}) async {
    for (var attempt = 0; attempt < 8; attempt++) {
      await _reload();
      if (!mounted) return;
      final settled = _state.running && _state.windowAttached && _state.canDraw;
      if (settled == wantRunning) return;
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
  }

  Future<void> _toggleVisible() async {
    await widget.preference.setVisible(_state.hidden);
    await _reload();
  }

  void _toggleMetric(String key, bool enabled) {
    final metrics = {..._config.metrics};
    if (enabled) {
      metrics.add(key);
    } else {
      metrics.remove(key);
    }
    _apply(_config.copyWith(metrics: metrics));
  }

  @override
  Widget build(BuildContext context) {
    final palette = DashPalette.of(context);
    final running = _state.running && _state.windowAttached && _state.canDraw;
    final subtitle = !_state.canDraw
        ? 'Needs the "display over other apps" permission'
        : running && _state.hidden
        ? 'Temporarily hidden over other apps'
        : running
        ? 'Showing over other apps'
        : _state.enabled
        ? 'Enabled, but the overlay service is not running'
        : 'A small pill on top of other apps';
    return SurfaceCard(
      title: 'Floating overlay',
      subtitle: subtitle,
      leading: const Icon(Icons.picture_in_picture_alt_outlined),
      trailing: StatusPill(
        label: running ? 'ON' : 'OFF',
        color: running ? palette.accent : palette.muted,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Show overlay'),
            subtitle: Text(
              _state.canDraw
                  ? 'Runs a foreground service while it is on'
                  : 'Needs the "display over other apps" permission',
            ),
            value: _state.enabled && _state.canDraw,
            onChanged: _loaded ? _toggle : null,
          ),
          Text(
            'Preference ${_state.enabled ? 'on' : 'off'} · '
            'Permission ${_state.canDraw ? 'granted' : 'missing'} · '
            'Service ${_state.running ? 'running' : 'not running'} · '
            'Window ${_state.windowAttached ? 'attached' : 'detached'}'
            '${_state.hidden ? ' · Hidden' : ''}',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          if (!_state.canDraw)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: widget.preference.requestPermission,
                icon: const Icon(Icons.open_in_new, size: 16),
                label: const Text('Allow overlay permission'),
              ),
            ),
          if (_state.running)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: _toggleVisible,
                icon: const Icon(Icons.visibility_outlined, size: 16),
                label: Text(_state.hidden ? 'Unhide overlay' : 'Hide overlay'),
              ),
            ),
          const SizedBox(height: 8),
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'fps', label: Text('FPS')),
              ButtonSegment(value: 'metrics', label: Text('Metrics')),
              ButtonSegment(value: 'style', label: Text('Style')),
            ],
            selected: {_tab},
            onSelectionChanged: (selection) {
              if (selection.isNotEmpty) setState(() => _tab = selection.first);
            },
          ),
          const SizedBox(height: 10),
          switch (_tab) {
            'metrics' => _metricsTab(),
            'style' => _styleTab(),
            _ => _fpsTab(),
          },
          const SizedBox(height: 10),
          Row(
            children: [
              Text('Preview', style: Theme.of(context).textTheme.labelLarge),
              const Spacer(),
              StatusPill(label: 'PREVIEW', color: palette.warn),
            ],
          ),
          const SizedBox(height: 6),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: OverlayPreview(config: _config),
          ),
        ],
      ),
    );
  }

  Widget _fpsTab() {
    final body = Theme.of(context).textTheme.bodySmall;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('FPS counter'),
          subtitle: const Text('Frame rate in every style'),
          value: _config.fpsEnabled,
          onChanged: _loaded
              ? (value) => _apply(_config.copyWith(fpsEnabled: value))
              : null,
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Frame interval'),
          subtitle: const Text(
            'Mean presentation interval with SF root; 1000 / FPS estimate with FPSGO. Neither measures rendering time.',
          ),
          value: _config.showFrameTime,
          onChanged: _loaded
              ? (value) => _apply(_config.copyWith(showFrameTime: value))
              : null,
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Renderer / API'),
          subtitle: const Text(
            'Shown only when the daemon reports one; otherwise hidden',
          ),
          value: _config.showApi,
          onChanged: _loaded
              ? (value) => _apply(_config.copyWith(showApi: value))
              : null,
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Average FPS'),
          subtitle: const Text('Average of the recent FPS samples'),
          value: _config.showAvgFps,
          onChanged: _loaded
              ? (value) => _apply(_config.copyWith(showAvgFps: value))
              : null,
        ),
        _ColourRow(
          label: 'FPS colour',
          colours: overlayFpsColours,
          selected: _config.fpsColor,
          onPick: (colour) => _apply(_config.copyWith(fpsColor: colour)),
        ),
        _ColourRow(
          label: 'Frame-interval colour',
          colours: overlayFrameColours,
          selected: _config.frameColor,
          onPick: (colour) => _apply(_config.copyWith(frameColor: colour)),
        ),
        _DropdownRow<int>(
          label: 'Update interval',
          value: _config.intervalMs,
          items: overlayIntervalsMs,
          labelFor: (value) => '${value}ms',
          onChanged: _loaded
              ? (value) => _apply(_config.copyWith(intervalMs: value))
              : null,
        ),
        const SizedBox(height: 4),
        Text(
          'Choose the FPS source in Monitor → Games → Overlay & recording source. '
          'All styles identify FPSGO or SF root. Unavailable readings show --; '
          'presentation intervals are not rendering time.',
          style: body,
        ),
      ],
    );
  }

  void _reorderMetric(int oldIndex, int newIndex) {
    final order = _config.orderedMetricKeys;
    if (oldIndex == newIndex) return;
    order.insert(newIndex, order.removeAt(oldIndex));
    _apply(_config.copyWith(metricOrder: order));
  }

  Widget _metricsTab() {
    final order = _config.orderedMetricKeys;
    final entries = {
      for (final (_, metrics) in overlayMetricGroups)
        for (final entry in metrics) entry.$1: entry,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Drag handles or tap them for move actions. Disabled metrics keep their '
          'positions. FPS keeps its style position.',
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: _loaded && _config.metricOrder.isNotEmpty
                ? () => _apply(_config.copyWith(metricOrder: const []))
                : null,
            icon: const Icon(Icons.restart_alt, size: 18),
            label: const Text('Reset metric order'),
          ),
        ),
        ReorderableListView.builder(
          key: const ValueKey('overlay-metric-order'),
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          buildDefaultDragHandles: false,
          itemCount: order.length,
          onReorderItem: _reorderMetric,
          itemBuilder: (context, index) {
            final key = order[index];
            final (_, label, help) = entries[key]!;
            return Row(
              key: ValueKey('overlay-metric-$key'),
              children: [
                Expanded(
                  child: CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    controlAffinity: ListTileControlAffinity.leading,
                    title: Text(label),
                    subtitle: Text(help),
                    value: _config.metrics.contains(key),
                    onChanged: _loaded
                        ? (value) => _toggleMetric(key, value ?? false)
                        : null,
                  ),
                ),
                Semantics(
                  label: 'Reorder $label',
                  customSemanticsActions: {
                    if (_loaded && index > 0)
                      const CustomSemanticsAction(label: 'Move up'): () =>
                          _reorderMetric(index, index - 1),
                    if (_loaded && index < order.length - 1)
                      const CustomSemanticsAction(label: 'Move down'): () =>
                          _reorderMetric(index, index + 1),
                  },
                  child: ReorderableDragStartListener(
                    index: index,
                    enabled: _loaded,
                    child: PopupMenuButton<int>(
                      tooltip: 'Move $label',
                      enabled: _loaded,
                      icon: const Icon(Icons.drag_handle),
                      onSelected: (target) => _reorderMetric(index, target),
                      itemBuilder: (_) => [
                        PopupMenuItem(
                          value: 0,
                          enabled: index > 0,
                          child: const Text('Move to top'),
                        ),
                        PopupMenuItem(
                          value: index - 1,
                          enabled: index > 0,
                          child: const Text('Move up'),
                        ),
                        PopupMenuItem(
                          value: index + 1,
                          enabled: index < order.length - 1,
                          child: const Text('Move down'),
                        ),
                        PopupMenuItem(
                          value: order.length - 1,
                          enabled: index < order.length - 1,
                          child: const Text('Move to bottom'),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ],
    );
  }

  Widget _styleTab() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (key, label, blurb) in overlayStyles)
          RadioListTile<String>(
            contentPadding: EdgeInsets.zero,
            dense: true,
            value: key,
            // ignore: deprecated_member_use
            groupValue: _config.style,
            title: Text(label),
            subtitle: Text(blurb),
            // ignore: deprecated_member_use
            onChanged: _loaded
                ? (value) {
                    if (value != null) _apply(_config.copyWith(style: value));
                  }
                : null,
          ),
        Text('Text size · ${_config.textScalePercent}%'),
        Slider(
          key: const ValueKey('overlay-text-size'),
          min: 80,
          max: 140,
          divisions: 6,
          value: _config.textScalePercent.toDouble(),
          label: '${_config.textScalePercent}%',
          semanticFormatterCallback: (value) => '${value.round()} percent',
          onChanged: _loaded
              ? (value) => setState(() {
                  _config = _config.copyWith(textScalePercent: value.round());
                })
              : null,
          onChangeEnd: _loaded ? (_) => _apply(_config) : null,
        ),
        Text('Background opacity · ${_config.backgroundOpacityPercent}%'),
        Slider(
          key: const ValueKey('overlay-background-opacity'),
          min: 0,
          max: 100,
          divisions: 20,
          value: _config.backgroundOpacityPercent.toDouble(),
          label: '${_config.backgroundOpacityPercent}%',
          semanticFormatterCallback: (value) => '${value.round()} percent',
          onChanged: _loaded
              ? (value) => setState(() {
                  _config = _config.copyWith(
                    backgroundOpacityPercent: value.round(),
                  );
                })
              : null,
          onChangeEnd: _loaded ? (_) => _apply(_config) : null,
        ),
        _DropdownRow<String>(
          label: 'Position',
          value: overlayPositions.any((p) => p.$1 == _config.position)
              ? _config.position
              : 'top_center',
          items: [for (final (key, _) in overlayPositions) key],
          labelFor: (value) =>
              overlayPositions.firstWhere((p) => p.$1 == value).$2,
          onChanged: _loaded
              ? (value) => _apply(_config.copyWith(position: value))
              : null,
        ),
        _DropdownRow<int>(
          label: 'Chart history',
          value: _config.chartSeconds,
          items: overlayChartSeconds,
          labelFor: (value) => '${value}s',
          onChanged: _loaded
              ? (value) => _apply(_config.copyWith(chartSeconds: value))
              : null,
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Expanded'),
          subtitle: const Text(
            'Off shows only the compact FPS pill. Drag the overlay to '
            'reposition it, tap it to toggle, double-tap to open Dash Manager.',
          ),
          value: _config.expanded,
          onChanged: _loaded
              ? (value) => _apply(_config.copyWith(expanded: value))
              : null,
        ),
      ],
    );
  }
}

/// British-spelled aliases for the colour choices, kept next to the keys the
/// rest of the app uses.
const overlayFpsColours = overlayFpsColors;
const overlayFrameColours = overlayFrameColors;

/// One row of colour swatches for a setting.
class _ColourRow extends StatelessWidget {
  const _ColourRow({
    required this.label,
    required this.colours,
    required this.selected,
    required this.onPick,
  });

  final String label;
  final List<String> colours;
  final String selected;
  final ValueChanged<String> onPick;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Expanded(child: Text(label)),
          for (final colour in colours)
            Padding(
              padding: const EdgeInsets.only(left: 8),
              child: GestureDetector(
                onTap: () => onPick(colour),
                child: Container(
                  width: 26,
                  height: 26,
                  decoration: BoxDecoration(
                    color: _colourFromHex(colour),
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: colour.toUpperCase() == selected.toUpperCase()
                          ? Theme.of(context).colorScheme.onSurface
                          : Colors.white24,
                      width: colour.toUpperCase() == selected.toUpperCase()
                          ? 2.5
                          : 1,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// One labelled dropdown row (interval, position, chart history).
class _DropdownRow<T> extends StatelessWidget {
  const _DropdownRow({
    required this.label,
    required this.value,
    required this.items,
    required this.labelFor,
    required this.onChanged,
  });

  final String label;
  final T value;
  final List<T> items;
  final String Function(T value) labelFor;
  final ValueChanged<T>? onChanged;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(label),
          DropdownButton<T>(
            isExpanded: true,
            value: value,
            underline: const SizedBox.shrink(),
            items: [
              for (final item in items)
                DropdownMenuItem(
                  value: item,
                  child: Text(labelFor(item), maxLines: 2),
                ),
            ],
            onChanged: onChanged == null
                ? null
                : (picked) {
                    if (picked != null) onChanged!(picked);
                  },
          ),
        ],
      ),
    );
  }
}

Color _colourFromHex(String hex) {
  final digits = hex.startsWith('#') ? hex.substring(1) : hex;
  final value = int.tryParse(digits, radix: 16) ?? 0xFFFFFF;
  return Color(0xFF000000 | value);
}

/// Illustrative numbers never mixed with device telemetry.
const _sampleValues = <String, String>{
  'fps': '60 FPS',
  'api': 'VK',
  'frametime': '~16.7ms est',
  'avg': 'AVG 59',
  'cpu_temp': '42°C',
  'cpu_util': '52%',
  'cpu_freq': '1800MHz',
  'cpu_cluster': '0:1100 4:800 7:798 MHz',
  'gpu_temp': '38°C',
  'gpu_util': '45%',
  'gpu_freq': '1612MHz',
  'npu_temp': '44°C',
  'soc_temp': '45°C',
  'hottest': 'HOT 50°C',
  'bat_temp': '34.9°C',
  'bat_percent': '85%',
  'bat_power': '-2.4W',
  'bat_current': '-600mA',
  'ram_used': '1.8GB',
  'ram_avail': '2.2GB',
  'ram_percent': '45%',
  'swap_used': '1.0GB (25%)',
};

const _sampleHistory = <int>[60, 57, 60, 48, 60, 62, 59, 60, 60, 61, 58, 60];

/// A preview of an overlay style using illustrative data only.
///
/// It follows the chosen config (style, enabled metrics, colours) so the
/// user sees the layout they are about to get; the surrounding card labels
/// it PREVIEW and the values above are never device readings. The Kotlin
/// overlay renders the same three layouts for real.
class OverlayPreview extends StatelessWidget {
  const OverlayPreview({super.key, required this.config});

  final OverlayConfig config;

  Color get _background => const Color(
    0xFF12121A,
  ).withValues(alpha: config.backgroundOpacityPercent / 100);
  double get _textScale => config.textScalePercent / 100;
  static const _cyan = Color(0xFF7DD7FC);
  static const _white = Color(0xFFF2F2F7);
  static const _muted = Color(0xFF9B97AD);

  bool _enabled(String key) => config.metrics.contains(key);

  List<String> _fpsSegments() => [
    if (config.fpsEnabled) 'fps',
    if (config.showApi) 'api',
    if (config.showFrameTime) 'frametime',
    if (config.showAvgFps) 'avg',
  ];

  Color _segmentColour(String key) => switch (key) {
    'fps' => _colourFromHex(config.fpsColor),
    'frametime' => _colourFromHex(config.frameColor),
    'api' => _muted,
    _ => _white,
  };

  Widget _segment(String key, {double size = 11, bool bold = false}) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Text(
        _sampleValues[key] ?? '--',
        style: TextStyle(
          color: _segmentColour(key),
          fontSize: size * _textScale,
          fontWeight: bold ? FontWeight.w700 : FontWeight.w400,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
  }

  /// One labelled line, omitted when none of its metrics are enabled.
  Widget? _line(
    String label,
    Color labelColour,
    List<String> keys, {
    bool fixedLabel = false,
  }) {
    final present = keys.where(_enabled).toList();
    if (present.isEmpty) return null;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: (fixedLabel ? 48 : 34) * _textScale,
            child: Text(
              label,
              style: TextStyle(
                color: labelColour,
                fontSize: 11 * _textScale,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          for (final key in present) _segment(key),
        ],
      ),
    );
  }

  Widget _defaultLines({required bool includeFps}) {
    final fpsSegments = _fpsSegments();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (includeFps && config.fpsEnabled)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 1),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: 34 * _textScale,
                  child: Text(
                    'FPS',
                    style: TextStyle(
                      color: _cyan,
                      fontSize: 11 * _textScale,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                for (final key in fpsSegments)
                  _segment(
                    key,
                    size: key == 'fps' ? 13 : 11,
                    bold: key == 'fps',
                  ),
              ],
            ),
          ),
        ..._metricLines(),
      ],
    );
  }

  List<Widget> _metricLines({bool rtss = false}) => [
    for (final keys in config.metricRows)
      _line(
        overlayMetricGroup(keys.first) == 'swap'
            ? 'SWP'
            : overlayMetricGroup(keys.first).toUpperCase(),
        rtss
            ? switch (overlayMetricGroup(keys.first)) {
                'gpu' => const Color(0xFF7CE38B),
                'npu' => const Color(0xFFC39BFF),
                'bat' => const Color(0xFFFFD166),
                'ram' || 'swap' => const Color(0xFFFF7AD9),
                _ => const Color(0xFF59BCFF),
              }
            : _cyan,
        keys,
        fixedLabel: rtss,
      )!,
  ];

  Widget _rtss() {
    final fpsRow = config.fpsEnabled
        ? Padding(
            padding: const EdgeInsets.symmetric(vertical: 1),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: 48 * _textScale,
                  child: Text(
                    'FPS',
                    style: TextStyle(
                      color: Color(0xFFFF7A7A),
                      fontSize: 11 * _textScale,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                for (final key in _fpsSegments()) _segment(key),
              ],
            ),
          )
        : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Text(
            'MT6991',
            style: TextStyle(
              color: _white,
              fontSize: 11 * _textScale,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        ..._metricLines(rtss: true),
        ?fpsRow,
      ],
    );
  }

  Widget _gauge(String label, String value, double fraction, Color colour) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: 64 * _textScale,
          height: 64 * _textScale,
          child: Stack(
            alignment: Alignment.center,
            children: [
              CircularProgressIndicator(
                value: fraction,
                strokeWidth: 5,
                color: colour,
                backgroundColor: _muted.withValues(alpha: 0.35),
              ),
              Text(
                value,
                style: TextStyle(
                  color: _white,
                  fontSize: 13 * _textScale,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
        Text(
          label,
          style: TextStyle(color: _muted, fontSize: 10 * _textScale),
        ),
      ],
    );
  }

  Widget _chart() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (config.fpsEnabled) _segment('fps', size: 18, bold: true),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final key in _fpsSegments().where((k) => k != 'fps'))
                  _segment(key),
              ],
            ),
          ],
        ),
        const SizedBox(height: 4),
        CustomPaint(
          size: const Size(220, 56),
          painter: _PreviewChartPainter(
            samples: _sampleHistory,
            ceiling: 120,
            colour: _colourFromHex(config.fpsColor),
          ),
        ),
        const SizedBox(height: 4),
        _defaultLines(includeFps: false),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_enabled('cpu_util'))
              _gauge(
                'CPU',
                _sampleValues['cpu_util']!,
                0.52,
                const Color(0xFF59BCFF),
              ),
            if (_enabled('gpu_util'))
              _gauge(
                'GPU',
                _sampleValues['gpu_util']!,
                0.45,
                const Color(0xFF7CE38B),
              ),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!config.expanded) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: _background,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: const Color(0xFF4A4458)),
        ),
        child: Text(
          config.fpsEnabled ? _sampleValues['fps']! : 'DM',
          style: TextStyle(
            color: config.fpsEnabled ? _colourFromHex(config.fpsColor) : _white,
            fontSize: 12 * _textScale,
            fontWeight: FontWeight.w700,
          ),
        ),
      );
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: _background,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFF4A4458)),
      ),
      child: switch (config.style) {
        'rtss' => _rtss(),
        'chart' => _chart(),
        _ => _defaultLines(includeFps: true),
      },
    );
  }
}

/// The preview chart line: recent samples, newest on the right.
class _PreviewChartPainter extends CustomPainter {
  const _PreviewChartPainter({
    required this.samples,
    required this.ceiling,
    required this.colour,
  });

  final List<int> samples;
  final int ceiling;
  final Color colour;

  @override
  void paint(Canvas canvas, Size size) {
    final grid = Paint()
      ..color = const Color(0xFF554A63)
      ..strokeWidth = 1;
    canvas.drawLine(
      Offset(0, size.height - 1),
      Offset(size.width, size.height - 1),
      grid,
    );
    if (ceiling > 0) {
      final y = size.height - (ceiling / 120) * size.height * 0.92;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }
    if (samples.length < 2) return;
    final maxY = samples.reduce((a, b) => a > b ? a : b) > ceiling
        ? samples.reduce((a, b) => a > b ? a : b)
        : ceiling;
    final path = Path();
    for (var i = 0; i < samples.length; i++) {
      final x = i / (samples.length - 1) * size.width;
      final y = size.height - (samples[i] / maxY) * size.height * 0.92 - 2;
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = colour
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_PreviewChartPainter old) =>
      old.samples != samples || old.ceiling != ceiling || old.colour != colour;
}
