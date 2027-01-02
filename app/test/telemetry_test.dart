import 'dart:async';

import 'package:dash_manager/src/controller.dart';
import 'package:dash_manager/src/daemon_client.dart';
import 'package:flutter_test/flutter_test.dart';

class _Transport implements DaemonTransport {
  _Transport([this.line = 'GET metrics']);
  final String line;
  final requests = <Completer<String>>[];

  @override
  Future<String> exchange(String line) {
    expect(line, this.line);
    final request = Completer<String>();
    requests.add(request);
    return request.future;
  }
}

void main() {
  test('FPS sampling shares requests and clears failed readings', () async {
    final transport = _Transport('GET fps');
    final controller = DashController(DaemonClient(transport));
    controller.error = 'Unrelated operation failed';
    final first = controller.sampleFps();
    expect(identical(first, controller.sampleFps()), isTrue);
    expect(transport.requests, hasLength(1));
    transport.requests.last.complete('OK {"layers":[{"fps":60}]}');
    await first;
    expect(controller.fpsLayers, hasLength(1));
    final failed = controller.sampleFps();
    transport.requests.last.complete('ERR disconnected');
    await failed;
    expect(controller.fpsDetail, isEmpty);
    expect(controller.fpsError, 'disconnected');
    expect(controller.error, 'Unrelated operation failed');
    final recovered = controller.sampleFps();
    transport.requests.last.complete('OK {"layers":[]}');
    await recovered;
    expect(controller.fpsError, isNull);
    controller.dispose();
  });

  test(
    'FPS rejects invalid responses and ignores completion after disposal',
    () async {
      final transport = _Transport('GET fps');
      final controller = DashController(DaemonClient(transport));
      final invalid = controller.sampleFps();
      transport.requests.last.complete('OK []');
      await invalid;
      expect(controller.fpsDetail, isEmpty);
      expect(controller.fpsError, contains('invalid FPS snapshot'));
      final failed = controller.sampleFps();
      transport.requests.last.completeError(StateError('offline'));
      await failed;
      expect(controller.fpsDetail, isEmpty);
      expect(controller.fpsError, contains('offline'));
      var notifications = 0;
      controller.addListener(() => notifications++);
      final pending = controller.sampleFps();
      controller.dispose();
      transport.requests.last.complete('OK {"layers":[{"fps":60}]}');
      await pending;
      await controller.sampleFps();
      expect(notifications, 0);
      expect(transport.requests, hasLength(3));
      expect(controller.fpsDetail, isEmpty);
    },
  );

  test('foreground FPS never falls back to faster unrelated layers', () {
    final controller = DashController(DaemonClient(_Transport('GET fps')));
    final measurement = <String, dynamic>{
      'source': 'fpsgo_scheduler',
      'status': 'available',
      'package': 'com.game',
      'fps': 60,
      'readAtUnixMs': DateTime.now().millisecondsSinceEpoch,
    };
    void show(Map<String, dynamic> reading) {
      controller.fpsDetail = {
        'measurement': reading,
        'layers': [
          {'name': 'SystemUI', 'fps': 120},
        ],
      };
    }

    show(measurement);
    expect(controller.foregroundFps, 60);
    show({...measurement, 'fps': 0});
    expect(controller.foregroundFps, 0);
    for (final change in <Map<String, dynamic>>[
      {'source': 'choreographer'},
      {'status': 'ambiguous_layers'},
      {'package': null},
      {'package': ''},
      {'package': ' '},
      {'fps': null},
      {'fps': -1},
      {'fps': 1001},
      {'fps': 60.5},
      {'fps': double.nan},
      {'readAtUnixMs': null},
      {'readAtUnixMs': DateTime.now().millisecondsSinceEpoch - 8001},
      {'readAtUnixMs': DateTime.now().millisecondsSinceEpoch + 60000},
    ]) {
      show({...measurement, ...change});
      expect(controller.foregroundFps, isNull, reason: '$change');
    }
    show({});
    expect(controller.foregroundFps, isNull);
    controller.dispose();
  });

  test('telemetry shares pending request and recovers after failure', () async {
    final transport = _Transport();
    final controller = DashController(DaemonClient(transport));
    controller.error = 'Unrelated operation failed';
    final first = controller.sampleMetrics();
    expect(identical(first, controller.sampleMetrics()), isTrue);
    expect(transport.requests, hasLength(1));
    transport.requests.last.complete('OK {"cpuPercent":37}');
    await first;
    expect(controller.metric('cpuPercent'), 37);

    final failed = controller.sampleMetrics();
    transport.requests.last.complete('ERR disconnected');
    await failed;
    expect(controller.metrics, isEmpty);
    expect(controller.metricsError, 'disconnected');

    final recovered = controller.sampleMetrics();
    transport.requests.last.complete('OK {"cpuPercent":42}');
    await recovered;
    expect(controller.metric('cpuPercent'), 42);
    expect(controller.metricsError, isNull);
    expect(controller.error, 'Unrelated operation failed');
    controller.dispose();
  });

  test(
    'telemetry rejects invalid payload and handles transport failure',
    () async {
      final transport = _Transport();
      final controller = DashController(DaemonClient(transport));
      final invalid = controller.sampleMetrics();
      transport.requests.last.complete('OK []');
      await invalid;
      expect(controller.metricsError, contains('invalid hardware snapshot'));
      final failed = controller.sampleMetrics();
      transport.requests.last.completeError(StateError('offline'));
      await failed;
      expect(controller.metrics, isEmpty);
      expect(controller.metricsError, contains('offline'));
      controller.dispose();
    },
  );

  test('pending telemetry completes safely after disposal', () async {
    final transport = _Transport();
    final controller = DashController(DaemonClient(transport));
    var notifications = 0;
    controller.addListener(() => notifications++);
    final pending = controller.sampleMetrics();
    controller.dispose();
    transport.requests.last.complete('OK {"cpuPercent":37}');
    await pending;
    await controller.sampleMetrics();
    expect(notifications, 0);
    expect(transport.requests, hasLength(1));
    expect(controller.metrics, isEmpty);
  });
}
