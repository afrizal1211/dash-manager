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
      bypass == null;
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
  DashController(this.client);

  final DaemonClient client;

  Map<String, dynamic> settings = const {};
  Map<String, dynamic> cpu = const {};
  Map<String, dynamic> memory = const {};
  Map<String, dynamic> profiles = const {};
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

  /// The active charging tier, or null when the ROM's ceiling is restored.
  int? get chargingProfile =>
      (chargingDetail['profile'] as num?)?.toInt() ??
      (settings['chargingProfile'] as num?)?.toInt();

  /// Battery level 0..=100, when published.
  int? get capacity => (chargingDetail['capacity'] as num?)?.toInt();

  bool? get bypassActive => chargingDetail['bypassActive'] as bool?;

  bool get bypassSupported => chargingDetail['bypassSupported'] == true;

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

  /// The GPU governors the Mali driver publishes.
  List<String> get gpuGovernors =>
      (gpuDetail['governors'] as List?)
          ?.map((value) => value.toString())
          .toList() ??
      const [];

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
    ufsSchedulers =
        (results[4] as DaemonOk).value as Map<String, dynamic>? ?? const {};
    gpuDetail =
        (results[5] as DaemonOk).value as Map<String, dynamic>? ?? const {};
    chargingDetail =
        (results[6] as DaemonOk).value as Map<String, dynamic>? ?? const {};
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
}
