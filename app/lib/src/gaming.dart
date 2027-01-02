import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/services.dart';

import 'daemon_client.dart';

/// Storage and Android access for gaming. No tuning commands are issued here.
class GamingRepository {
  GamingRepository(this.client);

  final DaemonClient client;
  static const channel = MethodChannel('dash_manager/gaming');

  Future<Map<String, dynamic>> request(String verb, String target) async {
    final answer = await client.request(verb, target);
    return switch (answer) {
      DaemonOk(:final value) when value is Map => Map<String, dynamic>.from(
        value,
      ),
      DaemonError(:final message) => throw StateError(message),
      _ => throw const FormatException('Invalid gaming response'),
    };
  }

  Future<Map<String, dynamic>> load() => request('GET', 'gaming');

  Future<void> configure(Map<String, dynamic> config) async {
    await request('SET', 'gaming.config ${jsonEncode(config)}');
    await channel.invokeMethod<void>('refresh');
  }

  Future<List<GameApp>> apps() async {
    final rows = await channel.invokeListMethod<dynamic>('apps');
    return (rows ?? const [])
        .map((row) => GameApp.fromJson(Map<String, dynamic>.from(row as Map)))
        .toList();
  }

  Future<Map<String, dynamic>> status() async => Map<String, dynamic>.from(
    await channel.invokeMapMethod<String, dynamic>('status') ?? const {},
  );

  Future<void> launch(String package, {bool record = false}) async {
    final launched = await channel.invokeMethod<bool>('launch', {
      'package': package,
      'record': record,
    });
    if (launched != true) throw StateError('Game did not launch');
  }

  Future<GameSession> session(String id) async =>
      GameSession(await request('GET', 'gaming.session $id'));

  Future<void> stop() async {
    await request('ACTION', 'gaming.stop');
  }

  Future<void> delete(String id) async {
    await request('ACTION', 'gaming.delete $id');
  }

  Future<void> clear([String? package]) async {
    await request(
      'ACTION',
      package == null ? 'gaming.clear' : 'gaming.clear $package',
    );
  }

  Future<bool> export(List<GameSession> sessions) async =>
      await channel.invokeMethod<bool>('export', {
        'name': 'dash-gaming-${DateTime.now().millisecondsSinceEpoch}.json',
        'json': const JsonEncoder.withIndent('  ').convert({
          'version': 1,
          'source': sessions.map((s) => s.source).toSet().length == 1
              ? sessions.first.source
              : 'mixed',
          'note':
              'Each session identifies its source. Presentation intervals are not rendering durations. Reciprocal FPS is not measured frame time.',
          'sessions': sessions.map((session) => session.json).toList(),
        }),
      }) ??
      false;
}

class GameApp {
  const GameApp({
    required this.package,
    required this.label,
    this.game = false,
    this.system = false,
  });
  factory GameApp.fromJson(Map<String, dynamic> json) => GameApp(
    package: json['package'] as String,
    label: json['label'] as String? ?? json['package'] as String,
    game: json['game'] == true,
    system: json['system'] == true,
  );
  final String package;
  final String label;
  final bool game;
  final bool system;
}

/// Missing or non-finite measurements never become zero.
double? gamingNumber(Object? value) =>
    value is num && value.isFinite ? value.toDouble() : null;

class GameSession {
  GameSession(this.json);
  final Map<String, dynamic> json;
  String get id => json['id'] as String;
  String get package => json['package'] as String;
  String get label => json['label'] as String? ?? package;
  int get startedMs => (json['startedMs'] as num?)?.toInt() ?? 0;
  int get durationMs => (json['durationMs'] as num?)?.toInt() ?? 0;
  String get reason => json['reason'] as String? ?? 'unknown';
  String get source => json['source'] as String? ?? 'unknown';
  int get sampleCount =>
      (json['sampleCount'] as num?)?.toInt() ?? samples.length;
  int get fpsCount =>
      (json['fpsCount'] as num?)?.toInt() ??
      samples.where((s) => gamingNumber(s['fps']) != null).length;
  double? get avgFps => gamingNumber(json['avgFps']);
  double? get minFps => gamingNumber(json['minFps']);
  double? get maxFps => gamingNumber(json['maxFps']);
  List<Map<String, dynamic>> get samples =>
      (json['samples'] as List? ?? const [])
          .map((row) => Map<String, dynamic>.from(row as Map))
          .toList();
}

String gamingSourceLabel(String? source) => switch (source) {
  'fpsgo_scheduler' => 'FPSGO scheduler estimates',
  'surfaceflinger_presentation' => 'SurfaceFlinger presentation · root',
  _ => 'Unknown measurement source',
};

/// Statistics of periodic samples, never per-frame statistics.
class GamingStatistics {
  GamingStatistics(Iterable<Map<String, dynamic>> source)
    : samples = source.toList();
  final List<Map<String, dynamic>> samples;
  List<double> values(String key) =>
      samples.map((s) => gamingNumber(s[key])).nonNulls.toList();
  double? average(String key) {
    final data = values(key);
    return data.isEmpty ? null : data.reduce((a, b) => a + b) / data.length;
  }

  double? maximum(String key) {
    final data = values(key);
    return data.isEmpty ? null : data.reduce(math.max);
  }

  double? get minFps {
    final data = values('fps');
    return data.isEmpty ? null : data.reduce(math.min);
  }

  double? get variance {
    final data = values('fps');
    if (data.isEmpty) return null;
    final mean = average('fps')!;
    return data.fold<double>(0, (sum, n) => sum + math.pow(n - mean, 2)) /
        data.length;
  }

  double? get fifthPercentile {
    final data = values('fps')..sort();
    if (data.isEmpty) return null;
    // Linear interpolation on the sorted sample distribution.
    final index = (data.length - 1) * .05;
    return data[index.floor()] +
        (data[index.ceil()] - data[index.floor()]) * (index - index.floor());
  }

  double? get above45 {
    final data = values('fps');
    return data.isEmpty
        ? null
        : 100 * data.where((fps) => fps >= 45).length / data.length;
  }

  double? get coverage =>
      samples.isEmpty ? null : 100 * values('fps').length / samples.length;
  List<double?> get frameIntervals => samples.map((sample) {
    final fps = gamingNumber(sample['fps']);
    return fps == null || fps <= 0 ? null : 1000 / fps;
  }).toList();
}

String gamingValue(num? value, [String unit = '']) => value == null
    ? '--'
    : '${value.toStringAsFixed(value == value.roundToDouble() ? 0 : 1)}$unit';

String gamingDuration(int milliseconds) {
  final seconds = milliseconds ~/ 1000;
  return seconds >= 3600
      ? '${seconds ~/ 3600}h ${(seconds % 3600) ~/ 60}m'
      : '${seconds ~/ 60}m ${seconds % 60}s';
}

String gamingDate(int milliseconds) {
  final time = DateTime.fromMillisecondsSinceEpoch(milliseconds).toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${time.year}-${two(time.month)}-${two(time.day)} ${two(time.hour)}:${two(time.minute)}';
}
