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

/// One stored per-app profile, matching `per_app::Profile` in the daemon.
@immutable
class AppProfileData {
  const AppProfileData({
    this.enabled = true,
    this.gpu,
    this.gpuRange,
    this.cpu7Governor,
    this.cpu7Range,
    this.brightness,
    this.swappiness,
  });

  final bool enabled;
  final int? gpu;
  final List<int>? gpuRange;
  final String? cpu7Governor;
  final List<int>? cpu7Range;
  final int? brightness;
  final int? swappiness;

  factory AppProfileData.fromJson(Map<String, dynamic> json) {
    final cpu = json['cpu_7'] as Map<String, dynamic>?;
    return AppProfileData(
      enabled: json['enabled'] as bool? ?? true,
      gpu: (json['gpu'] as num?)?.toInt(),
      gpuRange: (json['gpu_range'] as List?)
          ?.map((value) => (value as num).toInt())
          .toList(),
      cpu7Governor: cpu?['governor'] as String?,
      cpu7Range: (cpu?['range'] as List?)
          ?.map((value) => (value as num).toInt())
          .toList(),
      brightness: (json['brightness'] as num?)?.toInt(),
      swappiness: (json['swappiness'] as num?)?.toInt(),
    );
  }

  Map<String, dynamic> toJson() {
    final map = <String, dynamic>{'enabled': enabled};
    if (gpu != null) map['gpu'] = gpu;
    if (gpuRange != null) map['gpu_range'] = gpuRange;
    if (cpu7Governor != null || cpu7Range != null) {
      map['cpu_7'] = <String, dynamic>{
        if (cpu7Governor != null) 'governor': cpu7Governor,
        if (cpu7Range != null) 'range': cpu7Range,
      };
    }
    if (brightness != null) map['brightness'] = brightness;
    if (swappiness != null) map['swappiness'] = swappiness;
    return map;
  }

  bool get isEmpty =>
      gpu == null &&
      gpuRange == null &&
      cpu7Governor == null &&
      cpu7Range == null &&
      brightness == null &&
      swappiness == null;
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

  List<String> get owned => (settings['owned'] as List?)
          ?.map((value) => value.toString())
          .toList() ??
      const [];

  String? get activeApp => settings['activeApp'] as String?;

  Map<String, dynamic> get gpu =>
      (settings['gpu'] as Map<String, dynamic>?) ?? const {};

  int? get brightness => (settings['brightness'] as num?)?.toInt();

  int? get swappiness => (settings['swappiness'] as num?)?.toInt();

  int? get fpsgo => (settings['fpsgo'] as num?)?.toInt();

  /// Read all live state in parallel.
  Future<void> refresh() async {
    final results = await Future.wait([
      client.request('GET', 'settings'),
      client.request('GET', 'cpu'),
      client.request('GET', 'memory'),
      client.request('GET', 'app.profiles'),
    ]);
    for (final result in results) {
      if (result case DaemonError(:final message)) {
        error = message;
        connected = false;
        notifyListeners();
        return;
      }
    }
    settings = (results[0] as DaemonOk).value as Map<String, dynamic>? ?? const {};
    cpu = (results[1] as DaemonOk).value as Map<String, dynamic>? ?? const {};
    memory = (results[2] as DaemonOk).value as Map<String, dynamic>? ?? const {};
    final stored = (results[3] as DaemonOk).value as Map<String, dynamic>? ?? const {};
    profiles = (stored['profiles'] as Map<String, dynamic>?) ?? const {};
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

  Future<bool> setBrightness(int level) =>
      _send('SET', 'brightness $level');

  Future<bool> setSwappiness(int value) =>
      _send('SET', 'swappiness $value');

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
