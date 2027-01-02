/// Controller for the whole app.
///
/// It never touches hardware: it reads live state from the daemon, sends
/// requests, and exposes the results to widgets. All mutations go through
/// [_send], which reports errors and re-reads state so the UI always shows
/// what the kernel actually holds.
library;

import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'daemon_client.dart';
import 'system_colors_writer.dart';

/// Bypass charging inside a stored profile.
@immutable
class BypassData {
  const BypassData({required this.enabled, required this.threshold});

  final bool enabled;
  final int threshold;

  factory BypassData.fromJson(Map<String, dynamic> json) => BypassData(
    enabled: json['enabled'] as bool? ?? false,
    threshold: (json['threshold'] as num?)?.toInt() ?? 80,
  );

  Map<String, dynamic> toJson() => {'enabled': enabled, 'threshold': threshold};
}

/// Expert calibration inside a stored profile.
@immutable
class ExpertData {
  const ExpertData({required this.gamut, required this.channels});

  final int gamut;
  final List<int> channels;

  factory ExpertData.fromJson(Map<String, dynamic> json) => ExpertData(
    gamut: (json['gamut'] as num?)?.toInt() ?? 1,
    channels:
        (json['channels'] as List?)
            ?.map((value) => (value as num).toInt())
            .toList() ??
        const [],
  );

  Map<String, dynamic> toJson() => {'gamut': gamut, 'channels': channels};
}

/// A canvas override inside a stored profile.
@immutable
class ResolutionData {
  const ResolutionData({
    required this.width,
    required this.height,
    required this.density,
  });

  final int width;
  final int height;
  final int density;

  factory ResolutionData.fromJson(Map<String, dynamic> json) => ResolutionData(
    width: (json['width'] as num?)?.toInt() ?? 0,
    height: (json['height'] as num?)?.toInt() ?? 0,
    density: (json['density'] as num?)?.toInt() ?? 0,
  );

  Map<String, dynamic> toJson() => {
    'width': width,
    'height': height,
    'density': density,
  };
}

/// A ZRAM configuration inside a stored profile.
@immutable
class ZramData {
  const ZramData({required this.sizeMB, required this.algorithm});

  final int sizeMB;
  final String algorithm;

  factory ZramData.fromJson(Map<String, dynamic> json) => ZramData(
    sizeMB: (json['size_mb'] as num?)?.toInt() ?? 0,
    algorithm: json['algorithm'] as String? ?? 'lz4',
  );

  Map<String, dynamic> toJson() => {'size_mb': sizeMB, 'algorithm': algorithm};
}

/// One CPU cluster inside a stored profile, matching `per_app::CpuCluster`.
@immutable
class CpuClusterData {
  const CpuClusterData({this.governor, this.range});

  final String? governor;
  final List<int>? range;

  factory CpuClusterData.fromJson(Map<String, dynamic> json) => CpuClusterData(
    governor: json['governor'] as String?,
    range: (json['range'] as List?)
        ?.map((value) => (value as num).toInt())
        .toList(),
  );

  Map<String, dynamic> toJson() => {
    if (governor != null) 'governor': governor,
    if (range != null) 'range': range,
  };
}

/// One stored per-app profile, matching `per_app::Profile` in the daemon.
@immutable
class AppProfileData {
  const AppProfileData({
    this.enabled = true,
    this.gpu,
    this.gpuRange,
    this.gpuGovernor,
    this.cpu = const {},
    this.cpuOnline,
    this.ufsScheduler,
    this.brightness,
    this.swappiness,
    this.charging,
    this.bypass,
    this.touch,
    this.displayColor,
    this.displayTemp,
    this.sunlight,
    this.silky,
    this.video,
    this.dolby,
    this.displayExpert,
    this.resolution,
    this.zram,
    this.memoryDvfs,
    this.refresh,
    this.fpsgo,
    this.chargeLimit,
  });

  final bool enabled;
  final int? gpu;
  final List<int>? gpuRange;
  final String? gpuGovernor;

  /// Per-cluster CPU settings keyed by policy ("0", "4", "7").
  final Map<String, CpuClusterData> cpu;
  final List<int>? cpuOnline;
  final String? ufsScheduler;
  final int? brightness;
  final int? swappiness;
  final int? charging;
  final BypassData? bypass;
  final int? touch;
  final int? displayColor;
  final int? displayTemp;
  final bool? sunlight;
  final bool? silky;
  final bool? video;
  final bool? dolby;
  final ExpertData? displayExpert;
  final ResolutionData? resolution;
  final ZramData? zram;

  /// Memory DVFS window in hertz.
  final List<int>? memoryDvfs;

  /// Panel refresh rate in hertz.
  final int? refresh;

  /// MediaTek FPSGO frame scheduler switch.
  final bool? fpsgo;

  /// Stop charging at this battery level; 0 clears the limit.
  final int? chargeLimit;

  factory AppProfileData.fromJson(Map<String, dynamic> json) {
    return AppProfileData(
      enabled: json['enabled'] as bool? ?? true,
      gpu: (json['gpu'] as num?)?.toInt(),
      gpuRange: (json['gpu_range'] as List?)
          ?.map((value) => (value as num).toInt())
          .toList(),
      gpuGovernor: json['gpu_governor'] as String?,
      cpu:
          (json['cpu'] as Map<String, dynamic>?)?.map(
            (policy, value) => MapEntry(
              policy,
              CpuClusterData.fromJson(value as Map<String, dynamic>),
            ),
          ) ??
          const {},
      cpuOnline: (json['cpu_online'] as List?)
          ?.map((value) => (value as num).toInt())
          .toList(),
      ufsScheduler: json['ufs_scheduler'] as String?,
      brightness: (json['brightness'] as num?)?.toInt(),
      swappiness: (json['swappiness'] as num?)?.toInt(),
      charging: (json['charging'] as num?)?.toInt(),
      bypass: (json['bypass'] as Map<String, dynamic>?) != null
          ? BypassData.fromJson(json['bypass'] as Map<String, dynamic>)
          : null,
      touch: (json['touch'] as num?)?.toInt(),
      displayColor: (json['display_color'] as num?)?.toInt(),
      displayTemp: (json['display_temp'] as num?)?.toInt(),
      sunlight: json['sunlight'] as bool?,
      silky: json['silky'] as bool?,
      video: json['video'] as bool?,
      dolby: json['dolby'] as bool?,
      displayExpert: (json['display_expert'] as Map<String, dynamic>?) != null
          ? ExpertData.fromJson(json['display_expert'] as Map<String, dynamic>)
          : null,
      resolution: (json['resolution'] as Map<String, dynamic>?) != null
          ? ResolutionData.fromJson(json['resolution'] as Map<String, dynamic>)
          : null,
      zram: (json['zram'] as Map<String, dynamic>?) != null
          ? ZramData.fromJson(json['zram'] as Map<String, dynamic>)
          : null,
      memoryDvfs: (json['memory_dvfs'] as List?)
          ?.map((value) => (value as num).toInt())
          .toList(),
      refresh: (json['refresh'] as num?)?.toInt(),
      fpsgo: json['fpsgo'] as bool?,
      chargeLimit: (json['charge_limit'] as num?)?.toInt(),
    );
  }

  Map<String, dynamic> toJson() {
    final map = <String, dynamic>{'enabled': enabled};
    if (gpu != null) map['gpu'] = gpu;
    if (gpuRange != null) map['gpu_range'] = gpuRange;
    if (gpuGovernor != null) map['gpu_governor'] = gpuGovernor;
    if (cpu.isNotEmpty) {
      map['cpu'] = cpu.map(
        (policy, cluster) => MapEntry(policy, cluster.toJson()),
      );
    }
    if (cpuOnline != null) map['cpu_online'] = cpuOnline;
    if (ufsScheduler != null) map['ufs_scheduler'] = ufsScheduler;
    if (brightness != null) map['brightness'] = brightness;
    if (swappiness != null) map['swappiness'] = swappiness;
    if (charging != null) map['charging'] = charging;
    if (bypass != null) map['bypass'] = bypass!.toJson();
    if (touch != null) map['touch'] = touch;
    if (displayColor != null) map['display_color'] = displayColor;
    if (displayTemp != null) map['display_temp'] = displayTemp;
    if (sunlight != null) map['sunlight'] = sunlight;
    if (silky != null) map['silky'] = silky;
    if (video != null) map['video'] = video;
    if (dolby != null) map['dolby'] = dolby;
    if (displayExpert != null) map['display_expert'] = displayExpert!.toJson();
    if (resolution != null) map['resolution'] = resolution!.toJson();
    if (zram != null) map['zram'] = zram!.toJson();
    if (memoryDvfs != null) map['memory_dvfs'] = memoryDvfs;
    if (refresh != null) map['refresh'] = refresh;
    if (fpsgo != null) map['fpsgo'] = fpsgo;
    if (chargeLimit != null) map['charge_limit'] = chargeLimit;
    return map;
  }

  bool get isEmpty =>
      gpu == null &&
      gpuRange == null &&
      gpuGovernor == null &&
      cpu.isEmpty &&
      cpuOnline == null &&
      ufsScheduler == null &&
      brightness == null &&
      swappiness == null &&
      charging == null &&
      bypass == null &&
      touch == null &&
      displayColor == null &&
      displayTemp == null &&
      sunlight == null &&
      silky == null &&
      video == null &&
      dolby == null &&
      displayExpert == null &&
      resolution == null &&
      zram == null &&
      memoryDvfs == null &&
      refresh == null &&
      fpsgo == null &&
      chargeLimit == null;
}

/// The cpufreq policy groups that lose their directory when every member is
/// offline. Policy0 always keeps core 0 online, so cpu1..cpu3 are free.
const cpuPolicyGroups = [
  [4, 5, 6],
  [7],
];

/// Whether taking [core] offline still leaves one core of every policy on.
bool canTakeCoreOffline(List<int> online, int core) {
  for (final group in cpuPolicyGroups) {
    if (!group.contains(core)) continue;
    final others = group.where(
      (other) => other != core && online.contains(other),
    );
    if (others.isEmpty) return false;
  }
  return true;
}

/// Shared state for all screens.
class DashController extends ChangeNotifier {
  DashController(this.client, {SystemColorsWriter? colors})
    : colors = colors ?? SystemColorsWriter();

  final DaemonClient client;

  /// The per-user palette writer; the daemon builds the value, this stores it.
  final SystemColorsWriter colors;

  Map<String, dynamic> settings = const {};
  Map<String, dynamic> cpu = const {};
  Map<String, dynamic> memory = const {};
  Map<String, dynamic> profiles = const {};
  Map<String, dynamic> presets = const {};
  String? foregroundPackage;
  String? error;
  bool busy = false;
  bool connected = false;

  List<String> get owned =>
      (settings['owned'] as List?)?.map((value) => value.toString()).toList() ??
      const [];

  String? get activeApp => settings['activeApp'] as String?;

  Map<String, dynamic> get gpu =>
      (settings['gpu'] as Map<String, dynamic>?) ?? const {};

  int? get brightness => (settings['brightness'] as num?)?.toInt();

  int? get swappiness => (settings['swappiness'] as num?)?.toInt();

  int? get fpsgo => (settings['fpsgo'] as num?)?.toInt();

  String? get gpuGovernor => settings['gpuGovernor'] as String?;

  String? get ufsScheduler => settings['ufsScheduler'] as String?;

  /// The live fast-charge current cap in microamps, when published.
  int? get fccUA => (chargingDetail['fccUA'] as num?)?.toInt();

  /// Battery current in microamps, positive while charging.
  int? get batteryCurrentUA => (chargingDetail['currentUA'] as num?)?.toInt();

  /// Battery terminal voltage in microvolts.
  int? get batteryVoltageUV => (chargingDetail['voltageUV'] as num?)?.toInt();

  /// The battery driver's charging state (`Charging`, `Discharging`, ...).
  String? get batteryStatus => chargingDetail['status'] as String?;

  /// Battery temperature in degrees Celsius.
  double? get batteryTemperatureC =>
      (chargingDetail['temperatureC'] as num?)?.toDouble();

  /// The memory DVFS steps in hertz, highest first.
  List<int> get memoryDvfsSteps =>
      (memory['dvfsSteps'] as List?)
          ?.map((value) => (value as num).toInt())
          .toList() ??
      const [];

  /// The live memory DVFS window in hertz, or null when unsupported.
  List<int>? get memoryDvfs {
    final pair = memory['dvfs'] as List?;
    if (pair == null || pair.length != 2) return null;
    return pair.map((value) => (value as num).toInt()).toList();
  }

  /// The refresh rates the panel advertises.
  List<int> get refreshRates =>
      (resolutionDetail['rates'] as List?)
          ?.map((value) => (value as num).toInt())
          .toList() ??
      const [];

  /// The user's preferred refresh rate, or null when the ROM decides.
  int? get preferredRefresh => (resolutionDetail['refresh'] as num?)?.toInt();

  bool get zramCompactionSupported => zramDetail['compactionSupported'] == true;

  /// The active charging tier, or null when the ROM's ceiling is restored.
  int? get chargingProfile =>
      (chargingDetail['profile'] as num?)?.toInt() ??
      (settings['chargingProfile'] as num?)?.toInt();

  /// Battery level 0..=100, when published.
  int? get capacity => (chargingDetail['capacity'] as num?)?.toInt();

  bool? get bypassActive => chargingDetail['bypassActive'] as bool?;

  bool get bypassSupported => chargingDetail['bypassSupported'] == true;

  /// Charge limit in percent, 0 when off, null when the kernel has no node.
  int? get chargeLimit => (chargingDetail['chargeLimit'] as num?)?.toInt();

  bool get chargeLimitSupported =>
      chargingDetail['chargeLimitSupported'] == true;

  /// Self-test result of the last run, null before the first run.
  Map<String, dynamic>? get selfTest =>
      diagnosticsDetail['selftest'] as Map<String, dynamic>?;

  /// The renderable text of the last diagnostics report, for sharing or
  /// copying off-device.
  String get diagnosticsReport {
    final detail = diagnosticsDetail;
    final buffer = StringBuffer()
      ..writeln('Dash Manager diagnostics')
      ..writeln('kernel: ${detail['kernel'] ?? '-'}')
      ..writeln(
        'hottest: ${detail['hottestC'] ?? '-'} C (${detail['hottestName'] ?? '-'})',
      )
      ..writeln(
        'memory: ${detail['memAvailableKB'] ?? '-'} / ${detail['memTotalKB'] ?? '-'} KiB available',
      )
      ..writeln(
        'battery: ${detail['batteryCapacity'] ?? '-'}% fcc ${detail['fccUA'] ?? '-'} uA',
      )
      ..writeln('swappiness: ${detail['swappiness'] ?? '-'}')
      ..writeln('touchRate: ${detail['touchRate'] ?? '-'} Hz')
      ..writeln('zramMB: ${detail['zramMB'] ?? '-'}');
    final touch = touchDetail;
    buffer.writeln(
      'touch: rate=${touch['rate']} panelRate=${touch['panelRate']} '
      'resampled=${touch['resampled']} resamplerReady=${touch['resamplerReady']} '
      'resamplerError=${touch['resamplerError']} '
      'physicalFrames=${touch['physicalFrames']} '
      'injectedFrames=${touch['injectedFrames']}',
    );
    final selftest = selfTest;
    if (selftest != null) {
      buffer.writeln('selftest summary: ${selftest['summary']}');
      for (final check in (selftest['checks'] as List?) ?? const []) {
        final map = check as Map<String, dynamic>;
        buffer.writeln('  ${map['name']}: ${map['state']} - ${map['detail']}');
      }
    }
    final zones = (detail['thermalZones'] as List?) ?? const [];
    buffer.writeln('thermal zones (${zones.length}):');
    for (final zone in zones) {
      final map = zone as Map<String, dynamic>;
      buffer.writeln('  ${map['type']}: ${map['celsius']} C');
    }
    final log = (detail['log'] as List?) ?? const [];
    buffer.writeln('log (${log.length}):');
    for (final entry in log) {
      final map = entry as Map<String, dynamic>;
      buffer.writeln(
        '  [${map['level']}] ${map['area']}·${map['code']}: ${map['message']}',
      );
    }
    return buffer.toString();
  }

  bool get touchSupported => touchDetail['supported'] == true;

  bool get displayStudioSupported => displayStudio['supported'] == true;

  /// The live colour mode, or null when the daemon owns none.
  int? get displayColor {
    final applied = settings['applied'] as Map<String, dynamic>?;
    return (applied?['displayColor'] as Map<String, dynamic>?)?['mode'] as int?;
  }

  /// The live white-balance mode, or null when the daemon owns none.
  int? get displayTemp {
    final applied = settings['applied'] as Map<String, dynamic>?;
    return (applied?['displayTemp'] as Map<String, dynamic>?)?['mode'] as int?;
  }

  /// Whether the daemon currently owns a named control.
  bool owns(String control) => owned.contains(control);

  /// GPU frequency ladder in hertz, fastest first, as the kernel publishes it.
  List<int> get gpuLadder =>
      (gpuDetail['ladderHz'] as List?)
          ?.map((value) => (value as num).toInt())
          .toList() ??
      const [];

  /// One CPU cluster's published operating points in kHz, fastest first.
  List<int> clusterFrequencies(int policy) =>
      (cluster(policy)['frequencies'] as List?)
          ?.map((value) => (value as num).toInt())
          .toList() ??
      const [];

  /// The daemon-owned min/max targets of one control, in its native unit.
  List<int>? appliedRange(String control, String minKey, String maxKey) {
    final target = applied(control);
    final min = (target[minKey] as num?)?.toInt();
    final max = (target[maxKey] as num?)?.toInt();
    if (min == null || max == null) return null;
    return [min, max];
  }

  /// Every owned control with its owner and the vendor value it replaced.
  List<Map<String, dynamic>> get ownedEntries =>
      ((settings['entries'] as List?) ?? const [])
          .whereType<Map<String, dynamic>>()
          .toList();

  /// The applied target of a named control, if any.
  Map<String, dynamic> applied(String control) {
    final applied = settings['applied'] as Map<String, dynamic>?;
    return (applied?[control] as Map<String, dynamic>?) ?? const {};
  }

  /// The cpufreq policies this board publishes, smallest first.
  List<int> get cpuPolicies {
    final clusters = cpu['clusters'] as Map<String, dynamic>?;
    if (clusters == null) return const [];
    final policies = clusters.keys.map(int.tryParse).nonNulls.toList()..sort();
    return policies;
  }

  /// One cluster's live state, keyed by policy number.
  Map<String, dynamic> cluster(int policy) =>
      (cpu['clusters'] as Map<String, dynamic>?)?[policy.toString()]
          as Map<String, dynamic>? ??
      const {};

  /// The cores the kernel reports online, for cpu1..cpu7, in order.
  List<bool> get coresOnline =>
      (cpu['coresOnline'] as List?)?.map((value) => value == true).toList() ??
      const [];

  /// The UFS schedulers the kernel publishes.
  List<String> get ufsChoices =>
      (ufsSchedulers['schedulers'] as List?)
          ?.map((value) => value.toString())
          .toList() ??
      const [];

  Map<String, dynamic> ufsSchedulers = const {};
  Map<String, dynamic> gpuDetail = const {};
  Map<String, dynamic> chargingDetail = const {};
  Map<String, dynamic> touchDetail = const {};
  Map<String, dynamic> displayStudio = const {};
  Map<String, dynamic> resolutionDetail = const {};
  Map<String, dynamic> zramDetail = const {};
  Map<String, dynamic> thermalDetail = const {};
  Map<String, dynamic> daemonInfo = const {};

  /// The Material You palette as the daemon sees it.
  Map<String, dynamic> systemColors = const {};
  Map<String, dynamic> diagnosticsDetail = const {};

  /// The last frame-rate sample, refreshed on demand by the FPS meter.
  Map<String, dynamic> fpsDetail = const {};
  String? fpsError;
  Future<void>? _fpsRequest;

  /// The last hardware snapshot, refreshed on demand by the monitors.
  Map<String, dynamic> metricsDetail = const {};
  String? metricsError;
  Future<void>? _metricsRequest;
  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  /// The GPU governors the Mali driver publishes.
  List<String> get gpuGovernors =>
      (gpuDetail['governors'] as List?)
          ?.map((value) => value.toString())
          .toList() ??
      const [];

  /// One rendering layer from the FPS meter: a name and its frame rate.
  List<Map<String, dynamic>> get fpsLayers =>
      ((fpsDetail['layers'] as List?) ?? const [])
          .whereType<Map<String, dynamic>>()
          .toList();

  Map<String, dynamic> get fpsMeasurement =>
      fpsDetail['measurement'] is Map<String, dynamic>
      ? fpsDetail['measurement'] as Map<String, dynamic>
      : const {};

  /// Age of the daemon read, not the age of the scheduler's underlying frames.
  int? get fpsReadAgeMs {
    final timestamp = fpsMeasurement['readAtUnixMs'];
    if (timestamp is! int || timestamp <= 0) return null;
    final age = DateTime.now().millisecondsSinceEpoch - timestamp;
    return age >= 0 ? age : null;
  }

  /// Only a recent, package-attributed scheduler rate can lead the meter.
  int? get foregroundFps {
    final reading = fpsMeasurement;
    final package = reading['package'];
    final rate = reading['fps'];
    final age = fpsReadAgeMs;
    if (reading['source'] != 'fpsgo_scheduler' ||
        reading['status'] != 'available' ||
        package is! String ||
        package.trim().isEmpty ||
        rate is! num ||
        !rate.isFinite ||
        rate < 0 ||
        rate > 1000 ||
        rate != rate.toInt() ||
        age == null ||
        age > 8000) {
      return null;
    }
    return rate.toInt();
  }

  /// The panel frame-rate ceiling FPSGO reports, when it states one.
  int? get fpsCeiling => (fpsDetail['ceiling'] as num?)?.toInt();

  /// GPU busy percentage at the last sample.
  int? get gpuLoadPercent => (fpsDetail['gpuLoadPercent'] as num?)?.toInt();

  /// The busiest processes at the last sample: `(pid, share percent)`.
  List<(int, int)> get fpsProcesses =>
      ((fpsDetail['processes'] as List?) ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(
            (row) => (
              (row['pid'] as num?)?.toInt() ?? 0,
              (row['percent'] as num?)?.toInt() ?? 0,
            ),
          )
          .where((row) => row.$1 > 0)
          .toList();

  /// Read one frame-rate sample without touching the rest of the state.
  ///
  /// The meter polls this, so it deliberately skips [refresh]: re-reading a
  /// dozen hardware nodes every second would cost more than the meter needs.
  Future<void> sampleFps() {
    if (_disposed) return Future.value();
    return _fpsRequest ??= _readFps().whenComplete(() {
      _fpsRequest = null;
    });
  }

  Future<void> _readFps() async {
    try {
      final answer = await client.request('GET', 'fps');
      if (_disposed) return;
      if (answer case DaemonOk(value: final Map<String, dynamic> value)) {
        fpsDetail = value;
        fpsError = null;
      } else {
        fpsDetail = const {};
        fpsError = answer is DaemonError
            ? answer.message
            : 'Daemon sent an invalid FPS snapshot';
      }
    } catch (failure) {
      if (_disposed) return;
      fpsDetail = const {};
      fpsError = 'FPS monitoring unavailable: $failure';
    }
    if (!_disposed) notifyListeners();
  }

  /// Whether FPSGO is scheduling frames at the last sample.
  bool? get fpsgoEnabled => switch (fpsDetail['fpsgoEnabled']) {
    final num value => value != 0,
    _ => null,
  };

  /// The last hardware snapshot, as the daemon reported it.
  Map<String, dynamic> get metrics => metricsDetail;

  /// One number from the last snapshot, or null when the kernel has no such node.
  int? metric(String key) => (metricsDetail[key] as num?)?.toInt();

  /// One decimal number from the last snapshot.
  double? metricDouble(String key) => (metricsDetail[key] as num?)?.toDouble();

  /// Read one hardware snapshot without touching the rest of the state.
  ///
  /// Monitors poll this once a second, so it intentionally skips [refresh]:
  /// re-reading a dozen hardware nodes per tick would cost more than the
  /// snapshot itself.
  Future<void> sampleMetrics() {
    if (_disposed) return Future.value();
    return _metricsRequest ??= _readMetrics().whenComplete(() {
      _metricsRequest = null;
    });
  }

  Future<void> _readMetrics() async {
    try {
      final answer = await client.request('GET', 'metrics');
      if (_disposed) return;
      if (answer case DaemonOk(value: final Map<String, dynamic> value)) {
        metricsDetail = value;
        metricsError = null;
      } else {
        metricsDetail = const {};
        metricsError = answer is DaemonError
            ? answer.message
            : 'Daemon sent an invalid hardware snapshot';
      }
    } catch (error) {
      if (_disposed) return;
      metricsDetail = const {};
      metricsError = 'Hardware monitoring unavailable: $error';
    }
    if (!_disposed) notifyListeners();
  }

  /// Read all live state in parallel.
  Future<void> refresh() async {
    final results = await Future.wait([
      client.request('GET', 'settings'),
      client.request('GET', 'cpu'),
      client.request('GET', 'memory'),
      client.request('GET', 'app.profiles'),
      client.request('GET', 'ufs'),
      client.request('GET', 'gpu'),
      client.request('GET', 'charging'),
      client.request('GET', 'touch'),
      client.request('GET', 'display.studio'),
      client.request('GET', 'resolution'),
      client.request('GET', 'zram'),
      client.request('GET', 'system.colors'),
      client.request('GET', 'thermal'),
      client.request('GET', 'daemon'),
    ]);
    for (final result in results) {
      if (result case DaemonError(:final message)) {
        error = message;
        connected = false;
        notifyListeners();
        return;
      }
    }
    settings =
        (results[0] as DaemonOk).value as Map<String, dynamic>? ?? const {};
    cpu = (results[1] as DaemonOk).value as Map<String, dynamic>? ?? const {};
    memory =
        (results[2] as DaemonOk).value as Map<String, dynamic>? ?? const {};
    final stored =
        (results[3] as DaemonOk).value as Map<String, dynamic>? ?? const {};
    profiles = (stored['profiles'] as Map<String, dynamic>?) ?? const {};
    presets = (stored['presets'] as Map<String, dynamic>?) ?? const {};
    ufsSchedulers =
        (results[4] as DaemonOk).value as Map<String, dynamic>? ?? const {};
    gpuDetail =
        (results[5] as DaemonOk).value as Map<String, dynamic>? ?? const {};
    chargingDetail =
        (results[6] as DaemonOk).value as Map<String, dynamic>? ?? const {};
    touchDetail =
        (results[7] as DaemonOk).value as Map<String, dynamic>? ?? const {};
    displayStudio =
        (results[8] as DaemonOk).value as Map<String, dynamic>? ?? const {};
    resolutionDetail =
        (results[9] as DaemonOk).value as Map<String, dynamic>? ?? const {};
    zramDetail =
        (results[10] as DaemonOk).value as Map<String, dynamic>? ?? const {};
    systemColors =
        (results[11] as DaemonOk).value as Map<String, dynamic>? ?? const {};
    thermalDetail =
        (results[12] as DaemonOk).value as Map<String, dynamic>? ?? const {};
    daemonInfo =
        (results[13] as DaemonOk).value as Map<String, dynamic>? ?? const {};
    connected = true;
    error = null;
    notifyListeners();
  }

  /// Send one request, then re-read live state.
  Future<bool> _send(String verb, String target) async {
    busy = true;
    notifyListeners();
    try {
      final answer = await client.request(verb, target);
      if (answer case DaemonError(:final message)) {
        error = message;
        notifyListeners();
        return false;
      }
      error = null;
      await refresh();
      return true;
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  Future<bool> releaseAll() => _send('ACTION', 'release.all');

  /// Ask the daemon to replace itself with a fresh process.
  Future<bool> restartDaemon() => _send('ACTION', 'daemon.restart');

  Future<bool> setBrightness(int level) => _send('SET', 'brightness $level');

  Future<bool> setSwappiness(int value) => _send('SET', 'swappiness $value');

  Future<bool> setGpuProfile(int profile) =>
      _send('SET', 'gpu.profile $profile');

  Future<bool> setFpsgo(bool enabled) =>
      _send('SET', 'fpsgo ${enabled ? '1' : '0'}');

  Future<bool> setGpuRange(int minHz, int maxHz) =>
      _send('SET', 'gpu.range $minHz $maxHz');

  Future<bool> setCpuGovernor(int policy, String governor) =>
      _send('SET', 'cpu.governor $policy $governor');

  Future<bool> setCpuRange(int policy, int minKHz, int maxKHz) =>
      _send('SET', 'cpu.range $policy $minKHz $maxKHz');

  Future<bool> setGpuGovernor(String name) =>
      _send('SET', 'gpu.governor $name');

  Future<bool> setUfsScheduler(String name) =>
      _send('SET', 'ufs.scheduler $name');

  Future<bool> setChargingProfile(int profile) =>
      _send('SET', 'charging.profile $profile');

  Future<bool> setBypass(bool enabled, int threshold) =>
      _send('SET', 'bypass ${enabled ? 1 : 0} $threshold');

  Future<bool> setChargeLimit(int percent) =>
      _send('SET', 'charge.limit $percent');

  Future<bool> setTouchRate(int hz) => _send('SET', 'touch.profile $hz');

  Future<bool> setDisplayColor(int mode) => _send('SET', 'display.color $mode');

  /// Follow the wallpaper palette again.
  Future<bool> setSystemColorsWallpaper() => _writeSystemColors('wallpaper');

  /// Pick a Material You seed colour (24-bit) and style index.
  ///
  /// The daemon validates the choice and returns the whole setting to store;
  /// the app writes it because secure settings belong to this user.
  Future<bool> setSystemColors(int seed, int style) =>
      _writeSystemColors('${seed.toRadixString(16)} $style');

  /// Set Android's contrast level, -1.0..=1.0.
  Future<bool> setContrast(double level) =>
      _writeSecure('system.contrast', 'contrast_level', '$level');

  /// Ask the daemon for a palette plan, then store it as this user.
  Future<bool> _writeSystemColors(String choice) => _writeSecure(
    'system.colors',
    'theme_customization_overlay_packages',
    choice,
  );

  /// One daemon-built secure setting: the daemon validates and returns the
  /// value, the app writes it, then the daemon's read is refreshed.
  Future<bool> _writeSecure(
    String target,
    String setting,
    String argument,
  ) async {
    busy = true;
    notifyListeners();
    try {
      final answer = await client.request('SET', '$target $argument');
      if (answer case DaemonError(:final message)) {
        error = message;
        notifyListeners();
        return false;
      }
      final value = answer is DaemonOk
          ? ((answer.value as Map<String, dynamic>?)?['value'] as String?)
          : null;
      if (value == null) {
        error = 'the daemon returned no value for $setting';
        notifyListeners();
        return false;
      }
      if (!await colors.write(setting: setting, value: value)) {
        error = 'the $setting setting was not stored';
        notifyListeners();
        return false;
      }
      error = null;
      await refresh();
      return true;
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  Future<bool> setDisplayTemp(int mode) => _send('SET', 'display.temp $mode');

  Future<bool> setDisplayToggle(String feature, bool enabled) =>
      _send('SET', 'display.$feature ${enabled ? 1 : 0}');

  Future<bool> setDisplayExpert(int gamut, List<int> channels) =>
      _send('SET', 'display.expert $gamut ${channels.join(' ')}');

  Future<bool> setResolution(int width, int height, int density) =>
      _send('SET', 'resolution $width $height $density');

  Future<bool> resetResolution() => _send('ACTION', 'resolution.reset');

  Future<bool> setZram(int sizeMB, String algorithm) =>
      _send('SET', 'zram $sizeMB $algorithm');

  Future<bool> compactZram() => _send('ACTION', 'zram.compact');

  Future<bool> setMemoryDvfs(int minHz, int maxHz) =>
      _send('SET', 'memory.dvfs $minHz $maxHz');

  Future<bool> setRefresh(int hz) => _send('SET', 'refresh $hz');

  Future<bool> resetRefresh() => _send('ACTION', 'refresh.reset');

  /// Thermal guard ceiling in Celsius, 0 when off.
  int get thermalGuardC => (thermalDetail['guardC'] as num?)?.toInt() ?? 0;

  bool get thermalLimited => thermalDetail['limited'] == true;

  bool get thermalSupported => thermalDetail['supported'] == true;

  /// The daemon's protocol version and device name from `GET daemon`.
  String? get daemonVersion => daemonInfo['version']?.toString();

  String? get daemonDevice => daemonInfo['device']?.toString();

  Future<bool> setThermalGuard(int celsius) =>
      _send('SET', 'thermal.guard $celsius');

  /// Diagnostics are read on demand; loading them refreshes nothing else.
  Future<void> loadDiagnostics() async {
    final result = await client.request('GET', 'diagnostics');
    if (result case DaemonOk(:final value)) {
      diagnosticsDetail = value as Map<String, dynamic>? ?? const {};
      notifyListeners();
    } else if (result case DaemonError(:final message)) {
      error = message;
      notifyListeners();
    }
  }

  /// Run the daemon self-test and merge its answer into the diagnostics view.
  Future<void> runSelfTest() async {
    final result = await client.request('ACTION', 'selftest');
    if (result case DaemonOk(:final value)) {
      diagnosticsDetail = {
        ...diagnosticsDetail,
        'selftest': value is Map<String, dynamic> ? value : const {},
      };
      error = null;
      notifyListeners();
    } else if (result case DaemonError(:final message)) {
      error = message;
      notifyListeners();
    }
  }

  Future<void> clearDiagnostics() async {
    final result = await client.request('ACTION', 'diagnostics.clear');
    if (result case DaemonError(:final message)) {
      error = message;
      notifyListeners();
      return;
    }
    await loadDiagnostics();
  }

  /// Set the hotpluggable cores that stay online.
  Future<bool> setCpuOnline(List<int> cores) =>
      _send('SET', 'cpu.online ${cores.join(' ')}');

  /// Tell the daemon which app is in the foreground.
  Future<bool> foregroundApp(String package) =>
      _send('ACTION', 'app.foreground $package');

  /// Save a profile and apply it immediately when its app is foreground.
  Future<bool> saveProfile(String package, AppProfileData profile) {
    final payload = jsonEncode({
      'package': package,
      'profile': profile.toJson(),
    });
    return _send('SET', 'app.profile $payload');
  }

  Future<bool> clearProfile(String package) =>
      _send('ACTION', 'app.clear $package');

  /// Give one owned control back to the device.
  Future<bool> releaseControl(String control) =>
      _send('ACTION', 'release $control');

  /// Save a named global preset.
  Future<bool> savePreset(String name, AppProfileData profile) =>
      _send('ACTION', 'preset.save $name ${jsonEncode(profile.toJson())}');

  Future<bool> applyPreset(String name) =>
      _send('ACTION', 'preset.apply $name');

  Future<bool> deletePreset(String name) =>
      _send('ACTION', 'preset.delete $name');

  /// Release every control a preset applied.
  Future<bool> releasePresetControls() => _send('ACTION', 'preset.release');

  /// Import JSON or base64 as one line, including pretty-printed exports.
  Future<bool> importProfiles(String document) async {
    try {
      var raw = document.trim();
      if (!raw.startsWith('{')) {
        final encoded = raw.startsWith('base64:') ? raw.substring(7) : raw;
        raw = utf8.decode(base64Decode(encoded.replaceAll(RegExp(r'\s'), '')));
      }
      final decoded = jsonDecode(raw);
      if (decoded is! Map || decoded['profiles'] is! Map) {
        throw const FormatException('A profiles object is required');
      }
      final encoded = base64Encode(utf8.encode(jsonEncode(decoded)));
      return await _send('SET', 'app.profiles.import base64:$encoded');
    } on FormatException catch (failure) {
      error = 'Invalid profiles document: ${failure.message}';
      notifyListeners();
      return false;
    }
  }
}
