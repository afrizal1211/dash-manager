import 'package:dash_manager/src/daemon_client.dart';
import 'package:flutter_test/flutter_test.dart';

class FakeTransport implements DaemonTransport {
  FakeTransport(this.answers);

  final Map<String, String> answers;
  final List<String> sent = [];

  @override
  Future<String> exchange(String line) async {
    sent.add(line);
    return answers[line] ?? 'ERR no fake answer for $line';
  }
}

void main() {
  test('an OK answer carries the decoded value', () {
    final answer = parseAnswer('OK {"device":"dash","version":"1"}');
    expect(answer, isA<DaemonOk>());
    expect((answer as DaemonOk).value, {'device': 'dash', 'version': '1'});
  });

  test('an ERR answer carries the message', () {
    final answer = parseAnswer('ERR brightness is outside 1..=255');
    expect(answer, isA<DaemonError>());
    expect((answer as DaemonError).message, 'brightness is outside 1..=255');
  });

  test('an unknown answer is an error, not a silent success', () {
    expect(parseAnswer('WHAT 1'), isA<DaemonError>());
    expect(parseAnswer('OK not-json'), isA<DaemonError>());
  });

  test('the client sends the verb and target the daemon parses', () async {
    final transport = FakeTransport({
      'GET gpu': 'OK {"minHz":0,"maxHz":1612000000}',
    });
    final client = DaemonClient(transport);
    final answer = await client.gpu();
    expect(transport.sent, ['GET gpu']);
    expect((answer as DaemonOk).value, {'minHz': 0, 'maxHz': 1612000000});
  });

  test('releaseAll is an ACTION', () async {
    final transport = FakeTransport({
      'ACTION release.all': 'OK {"released":true,"errors":[]}',
    });
    await DaemonClient(transport).releaseAll();
    expect(transport.sent, ['ACTION release.all']);
  });
}
