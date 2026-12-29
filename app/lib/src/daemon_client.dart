/// One line-protocol client for the Dash Manager daemon.
///
/// The daemon owns every hardware node; this class only sends a request
/// line and parses the one answer line. It never writes hardware itself.
library;

import 'dart:convert';

/// The answer to one request: either a decoded value or an error message.
sealed class DaemonAnswer {
  const DaemonAnswer();
}

/// The daemon accepted the request and returned a JSON value.
final class DaemonOk extends DaemonAnswer {
  const DaemonOk(this.value);

  final Object? value;
}

/// The daemon refused the request.
final class DaemonError extends DaemonAnswer {
  const DaemonError(this.message);

  final String message;
}

/// Parse one answer line: `OK <json>` or `ERR <message>`.
DaemonAnswer parseAnswer(String line) {
  final text = line.trimRight();
  if (text.startsWith('OK ')) {
    final body = text.substring(3);
    try {
      return DaemonOk(jsonDecode(body));
    } on FormatException {
      return DaemonError('daemon sent invalid JSON: $body');
    }
  }
  if (text.startsWith('ERR ')) {
    return DaemonError(text.substring(4));
  }
  return DaemonError('unexpected daemon answer: $text');
}

/// Render a request line from a verb and its target.
String requestLine(String verb, String target) => '$verb $target';

/// The transport the app uses to reach the daemon. On Android it is the
/// abstract Unix socket; tests substitute a fake.
abstract interface class DaemonTransport {
  /// Send one request line and return the one answer line.
  Future<String> exchange(String line);
}

/// A client over any transport.
class DaemonClient {
  DaemonClient(this.transport);

  final DaemonTransport transport;

  /// Run one request and return its parsed answer.
  Future<DaemonAnswer> request(String verb, String target) async {
    final line = await transport.exchange(requestLine(verb, target));
    return parseAnswer(line);
  }

  /// The daemon's identity and protocol version.
  Future<DaemonAnswer> daemon() => request('GET', 'daemon');

  /// The live GPU floor and ceiling.
  Future<DaemonAnswer> gpu() => request('GET', 'gpu');

  /// The three CPU clusters with their governors.
  Future<DaemonAnswer> cpu() => request('GET', 'cpu');

  /// Swappiness and ZRAM facts.
  Future<DaemonAnswer> memory() => request('GET', 'memory');

  /// The current backlight level.
  Future<DaemonAnswer> display() => request('GET', 'display');

  /// Which controls are owned and by which app.
  Future<DaemonAnswer> status() => request('GET', 'status');

  /// Give every owned control back to the device.
  Future<DaemonAnswer> releaseAll() => request('ACTION', 'release.all');
}
