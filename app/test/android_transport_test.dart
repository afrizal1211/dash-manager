import 'package:dash_manager/src/android_daemon_transport.dart';
import 'package:dash_manager/src/daemon_client.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'the transport forwards the line and returns the daemon answer',
    () async {
      const channel = MethodChannel('dash_manager/daemon');
      final sent = <String>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            sent.add(call.arguments['line'] as String);
            return 'OK {"swappiness":120}';
          });

      final client = DaemonClient(AndroidDaemonTransport(channel));
      final answer = await client.request('SET', 'swappiness 120');

      expect(sent, ['SET swappiness 120']);
      expect((answer as DaemonOk).value, {'swappiness': 120});
    },
  );

  test('a missing platform answer is an error, not a success', () async {
    const channel = MethodChannel('dash_manager/daemon');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async => null);

    final answer = await DaemonClient(AndroidDaemonTransport(channel)).daemon();
    expect(answer, isA<DaemonError>());
  });
}
