import 'dart:async';

import 'package:dash_manager/src/controller.dart';
import 'package:dash_manager/src/daemon_client.dart';
import 'package:flutter_test/flutter_test.dart';

class _Transport implements DaemonTransport {
  final requests = <Completer<String>>[];

  @override
  Future<String> exchange(String line) {
    expect(line, 'GET metrics');
    final request = Completer<String>();
    requests.add(request);
    return request.future;
  }
}

void main() {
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
