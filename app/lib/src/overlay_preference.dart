/// The floating gaming overlay's configuration and Android status: style,
/// FPS options, granular metrics, colours, interval, chart history and
/// position — plus the four separate live facts (preference, permission,
/// service running, window attached) the UI must never collapse into one.
library;

import 'package:flutter/services.dart';

/// Overlay styles, in display order: (`key`, label, blurb).
const overlayStyles = <(String, String, String)>[
  ('default', 'Default', 'Compact grouped lines'),
  ('rtss', 'RTSS', 'Aligned hardware rows, Afterburner-style'),
  ('chart', 'Chart', 'FPS graph with CPU/GPU gauges'),
];

/// Overlay anchor positions: (`key`, label).
const overlayPositions = <(String, String)>[
  ('top_center', 'Top center'),
  ('top_left', 'Top left'),
  ('top_right', 'Top right'),
  ('bottom_center', 'Bottom center'),
  ('bottom_left', 'Bottom left'),
  ('bottom_right', 'Bottom right'),
  ('custom', 'Custom (drag the overlay)'),
];

/// Sampling intervals offered for the overlay, in milliseconds.
const overlayIntervalsMs = <int>[500, 1000, 2000];

/// Chart history durations offered, in seconds.
const overlayChartSeconds = <int>[15, 30, 60];

/// Colour swatches offered for the FPS value / frame-time estimate.
const overlayFpsColors = <String>[
  '#4ADE80',
  '#FF7A7A',
  '#59BCFF',
  '#FFD166',
  '#FFFFFF',
];
const overlayFrameColors = <String>['#FFA940', '#7DD7FC', '#FF7A7A', '#FFFFFF'];

/// Every granular metric the overlay can show, grouped by hardware:
/// (`category`, [(key, label, help)]).
const overlayMetricGroups = <(String, List<(String, String, String)>)>[
  (
    'CPU',
    [
      ('cpu_temp', 'CPU temperature', 'Hottest CPU thermal zone'),
      ('cpu_util', 'CPU utilization', 'Overall busy percentage'),
      ('cpu_freq', 'CPU frequency', 'Highest current cluster frequency'),
      ('cpu_cluster', 'CPU clusters', 'Current frequency per policy'),
    ],
  ),
  (
    'GPU',
    [
      ('gpu_temp', 'GPU temperature', 'Hottest GPU thermal zone'),
      ('gpu_util', 'GPU utilization', 'Mali busy percentage'),
      ('gpu_freq', 'GPU frequency', 'Current GPU clock'),
    ],
  ),
  ('NPU', [('npu_temp', 'NPU temperature', 'APU/NPU zone, when it reports')]),
  (
    'SoC',
    [
      ('soc_temp', 'SoC temperature', 'Hottest SoC thermal zone'),
      ('hottest', 'Hottest sensor', 'Hottest thermal zone overall'),
    ],
  ),
  (
    'Battery',
    [
      ('bat_temp', 'Battery temperature', 'Pack temperature'),
      ('bat_percent', 'Battery percentage', 'Charge level'),
      ('bat_power', 'Battery power', 'Signed watts (charging +)'),
      ('bat_current', 'Battery current', 'Signed milliamps (charging +)'),
    ],
  ),
  (
    'Memory',
    [
      ('ram_used', 'RAM used', 'Used memory, in GB'),
      ('ram_avail', 'RAM available', 'Available memory, in GB'),
      ('ram_percent', 'RAM percentage', 'Used share of total RAM'),
      ('swap_used', 'Swap / zRAM usage', 'Swap used, in GB and percent'),
    ],
  ),
];

/// All granular metric keys, in settings order.
final List<String> overlayMetricKeys = [
  for (final (_, entries) in overlayMetricGroups)
    for (final (key, _, _) in entries) key,
];

String overlayMetricGroup(String key) =>
    key == 'hottest' ? 'soc' : key.split('_').first;

/// What the overlay can show, in display order, with a label.
///
/// Kept for callers of the old coarse picker; the settings UI uses
/// [overlayMetricGroups].
const overlayMetrics = <(String, String)>[
  ('cpu_temp', 'CPU temperature'),
  ('cpu_util', 'CPU utilization'),
  ('cpu_freq', 'CPU frequency'),
  ('cpu_cluster', 'CPU clusters'),
  ('gpu_temp', 'GPU temperature'),
  ('gpu_util', 'GPU utilization'),
  ('gpu_freq', 'GPU frequency'),
  ('npu_temp', 'NPU temperature'),
  ('soc_temp', 'SoC temperature'),
  ('hottest', 'Hottest sensor'),
  ('bat_temp', 'Battery temperature'),
  ('bat_percent', 'Battery percentage'),
  ('bat_power', 'Battery power'),
  ('bat_current', 'Battery current'),
  ('ram_used', 'RAM used'),
  ('ram_avail', 'RAM available'),
  ('ram_percent', 'RAM percentage'),
  ('swap_used', 'Swap / zRAM usage'),
];

/// The legacy coarse keys and what each one turns into.
const _legacyMetricMap = <String, String>{
  'cpu': 'cpu_util',
  'gpu': 'gpu_util',
  'temp': 'hottest',
  'battery': 'bat_percent',
};

/// Map an old coarse metric set (`fps`, `cpu`, …) onto granular keys plus
/// the FPS switch, dropping anything unknown. A granular key passes through.
({Set<String> metrics, bool fpsEnabled}) normalizeLegacyMetrics(
  Set<String> legacy,
) {
  final metrics = <String>{};
  for (final key in legacy) {
    final mapped = _legacyMetricMap[key];
    if (mapped != null) {
      metrics.add(mapped);
    } else if (overlayMetricKeys.contains(key)) {
      metrics.add(key);
    }
  }
  return (metrics: metrics, fpsEnabled: legacy.contains('fps'));
}

/// The overlay configuration as saved on Android.
class OverlayConfig {
  const OverlayConfig({
    this.style = 'default',
    this.fpsEnabled = true,
    this.showFrameTime = true,
    this.showApi = true,
    this.showAvgFps = false,
    this.fpsColor = '#4ADE80',
    this.frameColor = '#FFA940',
    this.textScalePercent = 100,
    this.backgroundOpacityPercent = 80,
    this.intervalMs = 1000,
    this.chartSeconds = 30,
    this.position = 'top_center',
    this.posXpx = 0,
    this.posYpx = 0,
    this.expanded = true,
    this.metrics = defaultMetrics,
    this.metricOrder = const [],
  });

  /// Fresh-install default metrics (mirrors the Kotlin store).
  static const defaultMetrics = <String>{
    'cpu_temp',
    'cpu_util',
    'cpu_freq',
    'gpu_temp',
    'gpu_util',
    'gpu_freq',
    'npu_temp',
    'soc_temp',
    'hottest',
    'bat_temp',
    'bat_percent',
    'bat_power',
    'ram_used',
    'ram_percent',
    'swap_used',
  };

  final String style;
  final bool fpsEnabled;
  final bool showFrameTime;
  final bool showApi;
  final bool showAvgFps;
  final String fpsColor;
  final String frameColor;
  final int intervalMs;
  final int chartSeconds;
  final String position;
  final int posXpx;
  final int posYpx;
  final bool expanded;
  final Set<String> metrics;
  final List<String> metricOrder;

  /// An empty saved order preserves the original layout of each style.
  List<String> get orderedMetricKeys {
    final defaults = style == 'rtss'
        ? [
            ...overlayMetricKeys.where((key) => key.startsWith('gpu_')),
            'npu_temp',
            ...overlayMetricKeys.where(
              (key) => !key.startsWith('gpu_') && key != 'npu_temp',
            ),
          ]
        : overlayMetricKeys;
    return {
      ...metricOrder.where(overlayMetricKeys.contains),
      ...defaults,
    }.toList();
  }

  /// Combine only adjacent metrics from the same hardware group.
  List<List<String>> get metricRows {
    final rows = <List<String>>[];
    for (final key in orderedMetricKeys.where(metrics.contains)) {
      if (rows.isEmpty ||
          overlayMetricGroup(rows.last.first) != overlayMetricGroup(key)) {
        rows.add([]);
      }
      rows.last.add(key);
    }
    return rows;
  }

  final int textScalePercent;
  final int backgroundOpacityPercent;

  OverlayConfig copyWith({
    String? style,
    bool? fpsEnabled,
    bool? showFrameTime,
    bool? showApi,
    bool? showAvgFps,
    String? fpsColor,
    String? frameColor,
    int? textScalePercent,
    int? backgroundOpacityPercent,
    int? intervalMs,
    int? chartSeconds,
    String? position,
    int? posXpx,
    int? posYpx,
    bool? expanded,
    Set<String>? metrics,
    List<String>? metricOrder,
  }) => OverlayConfig(
    style: style ?? this.style,
    fpsEnabled: fpsEnabled ?? this.fpsEnabled,
    showFrameTime: showFrameTime ?? this.showFrameTime,
    showApi: showApi ?? this.showApi,
    showAvgFps: showAvgFps ?? this.showAvgFps,
    fpsColor: fpsColor ?? this.fpsColor,
    frameColor: frameColor ?? this.frameColor,
    textScalePercent: textScalePercent ?? this.textScalePercent,
    backgroundOpacityPercent:
        backgroundOpacityPercent ?? this.backgroundOpacityPercent,
    intervalMs: intervalMs ?? this.intervalMs,
    chartSeconds: chartSeconds ?? this.chartSeconds,
    position: position ?? this.position,
    posXpx: posXpx ?? this.posXpx,
    posYpx: posYpx ?? this.posYpx,
    expanded: expanded ?? this.expanded,
    metrics: metrics ?? this.metrics,
    metricOrder: metricOrder ?? this.metricOrder,
  );

  Map<String, Object?> toMap() => {
    'style': style,
    'fpsEnabled': fpsEnabled,
    'showFrameTime': showFrameTime,
    'showApi': showApi,
    'showAvgFps': showAvgFps,
    'fpsColor': fpsColor,
    'frameColor': frameColor,
    'textScalePercent': textScalePercent,
    'backgroundOpacityPercent': backgroundOpacityPercent,
    'intervalMs': intervalMs,
    'chartSeconds': chartSeconds,
    'position': position,
    'posXpx': posXpx,
    'posYpx': posYpx,
    'expanded': expanded,
    'metrics': metrics.toList(),
    'metricOrder': metricOrder,
  };

  static final _colorPattern = RegExp(r'^#[0-9A-Fa-f]{6}$');

  static String _color(Object? value, String fallback) {
    if (value is String && _colorPattern.hasMatch(value)) {
      return value.toUpperCase();
    }
    return fallback;
  }

  static int _nearestInt(Object? value, List<int> options, int fallback) {
    if (value is! num) return fallback;
    var best = fallback;
    var bestDistance = 1 << 62;
    for (final option in options) {
      final distance = (option - value.toInt()).abs();
      if (distance < bestDistance) {
        bestDistance = distance;
        best = option;
      }
    }
    return best;
  }

  static int _percent(Object? value, int fallback, int min, int max) =>
      value is num && value.isFinite ? value.clamp(min, max).toInt() : fallback;

  /// A config built from channel data; anything unknown falls back safely.
  factory OverlayConfig.fromMap(Map<dynamic, dynamic> raw) {
    final style = raw['style'];
    final position = raw['position'];
    final rawMetrics = raw['metrics'];
    return OverlayConfig(
      style: style is String && overlayStyles.any((s) => s.$1 == style)
          ? style
          : 'default',
      fpsEnabled: raw['fpsEnabled'] as bool? ?? true,
      showFrameTime: raw['showFrameTime'] as bool? ?? true,
      showApi: raw['showApi'] as bool? ?? true,
      showAvgFps: raw['showAvgFps'] as bool? ?? false,
      fpsColor: _color(raw['fpsColor'], '#4ADE80'),
      frameColor: _color(raw['frameColor'], '#FFA940'),
      textScalePercent: _percent(raw['textScalePercent'], 100, 80, 140),
      backgroundOpacityPercent: _percent(
        raw['backgroundOpacityPercent'],
        80,
        0,
        100,
      ),
      intervalMs: _nearestInt(raw['intervalMs'], overlayIntervalsMs, 1000),
      chartSeconds: _nearestInt(raw['chartSeconds'], overlayChartSeconds, 30),
      position:
          position is String && overlayPositions.any((p) => p.$1 == position)
          ? position
          : 'top_center',
      posXpx: raw['posXpx'] is num
          ? (raw['posXpx'] as num).toInt().clamp(0, 1 << 30)
          : 0,
      posYpx: raw['posYpx'] is num
          ? (raw['posYpx'] as num).toInt().clamp(0, 1 << 30)
          : 0,
      expanded: raw['expanded'] as bool? ?? true,
      metrics: rawMetrics is List
          ? rawMetrics
                .whereType<String>()
                .where(overlayMetricKeys.contains)
                .toSet()
          : defaultMetrics,
      metricOrder: raw['metricOrder'] is List
          ? (raw['metricOrder'] as List)
                .whereType<String>()
                .where(overlayMetricKeys.contains)
                .toSet()
                .toList()
          : const [],
    );
  }

  /// Effective config for a user who only ever had the legacy pill.
  factory OverlayConfig.fromLegacy(Set<String>? legacy) {
    if (legacy == null) return const OverlayConfig();
    final normalized = normalizeLegacyMetrics(legacy);
    return OverlayConfig(
      fpsEnabled: normalized.fpsEnabled,
      showFrameTime: false,
      position: 'top_left',
      metrics: normalized.metrics,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is OverlayConfig &&
      other.style == style &&
      other.fpsEnabled == fpsEnabled &&
      other.showFrameTime == showFrameTime &&
      other.showApi == showApi &&
      other.showAvgFps == showAvgFps &&
      other.fpsColor == fpsColor &&
      other.frameColor == frameColor &&
      other.textScalePercent == textScalePercent &&
      other.backgroundOpacityPercent == backgroundOpacityPercent &&
      other.intervalMs == intervalMs &&
      other.chartSeconds == chartSeconds &&
      other.position == position &&
      other.posXpx == posXpx &&
      other.posYpx == posYpx &&
      other.expanded == expanded &&
      other.metricOrder.length == metricOrder.length &&
      Iterable<int>.generate(
        metricOrder.length,
      ).every((index) => other.metricOrder[index] == metricOrder[index]) &&
      other.metrics.length == metrics.length &&
      other.metrics.containsAll(metrics);

  @override
  int get hashCode => Object.hashAll([
    style,
    fpsEnabled,
    showFrameTime,
    showApi,
    showAvgFps,
    fpsColor,
    frameColor,
    textScalePercent,
    backgroundOpacityPercent,
    intervalMs,
    chartSeconds,
    position,
    posXpx,
    posYpx,
    expanded,
    Object.hashAll(metricOrder),
    Object.hashAllUnordered(metrics),
  ]);
}

/// The overlay state as Android reports it — four facts, never one guess.
class OverlayStatus {
  const OverlayStatus({
    this.canDraw = false,
    this.enabled = false,
    this.running = false,
    this.windowAttached = false,
    this.hidden = false,
    this.config = const OverlayConfig(),
  });

  /// Whether the app holds SYSTEM_ALERT_WINDOW.
  final bool canDraw;

  /// Whether the saved user preference asks the overlay to run.
  final bool enabled;

  /// Whether the foreground service is actually running right now.
  final bool running;

  /// Whether the overlay window is attached to the window manager.
  final bool windowAttached;

  /// Whether the running overlay is temporarily hidden.
  final bool hidden;

  /// The saved configuration.
  final OverlayConfig config;

  /// The granular metrics the overlay shows.
  Set<String> get metrics => config.metrics;

  /// The overlay is visibly on screen only when every fact lines up.
  bool get active => running && windowAttached && canDraw && !hidden;
}

/// Talks to `dash_manager/overlay` on Android.
///
/// Every call is guarded: on a platform without the channel (tests, desktop)
/// the overlay simply reports itself as unavailable instead of throwing.
class OverlayPreference {
  const OverlayPreference();

  static const _channel = MethodChannel('dash_manager/overlay');

  Future<OverlayStatus> status() async {
    try {
      final answer = await _channel.invokeMapMethod<String, Object?>('status');
      if (answer == null) return const OverlayStatus();
      final rawConfig = answer['config'];
      final OverlayConfig config;
      if (rawConfig is Map) {
        config = OverlayConfig.fromMap(rawConfig);
      } else {
        final rawMetrics = answer['metrics'];
        config = OverlayConfig.fromLegacy(
          rawMetrics is List
              ? rawMetrics.map((value) => value.toString()).toSet()
              : null,
        );
      }
      return OverlayStatus(
        canDraw: answer['canDraw'] as bool? ?? false,
        enabled: answer['enabled'] as bool? ?? false,
        running: answer['running'] as bool? ?? false,
        windowAttached: answer['windowAttached'] as bool? ?? false,
        hidden: answer['hidden'] as bool? ?? false,
        config: config,
      );
    } on MissingPluginException {
      return const OverlayStatus();
    } on PlatformException {
      return const OverlayStatus();
    }
  }

  /// Start the overlay, returning whether the start was dispatched.
  Future<bool> start() async {
    try {
      return await _channel.invokeMethod<bool>('start') ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// Stop the overlay, returning whether the stop was dispatched.
  Future<bool> stop() async {
    try {
      return await _channel.invokeMethod<bool>('stop') ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// Temporarily hide/show the running overlay without stopping it.
  Future<bool> setVisible(bool visible) async {
    try {
      return await _channel.invokeMethod<bool>('visible', {
            'visible': visible,
          }) ??
          false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// Persist [config]; returns what Android saved, or null on failure.
  Future<OverlayConfig?> saveConfig(OverlayConfig config) async {
    try {
      final answer = await _channel.invokeMapMethod<String, Object?>('config', {
        'config': config.toMap(),
      });
      if (answer == null) return config;
      return OverlayConfig.fromMap(answer);
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  /// Store the (legacy coarse) metrics the pill shows.
  Future<void> saveMetrics(Set<String> metrics) async {
    try {
      await _channel.invokeMethod<void>('metrics', {
        'metrics': metrics.toList(),
      });
    } on MissingPluginException {
      return;
    } on PlatformException {
      return;
    }
  }

  /// Open the system's "display over other apps" screen for this app.
  Future<void> requestPermission() async {
    try {
      await _channel.invokeMethod<void>('permission');
    } on MissingPluginException {
      return;
    } on PlatformException {
      return;
    }
  }
}
