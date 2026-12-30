/// The Android transport: a MethodChannel to `DaemonChannel`, which owns the
/// abstract Unix socket. Nothing else in the app knows about Android.
library;

import 'package:flutter/services.dart';

import 'daemon_client.dart';

/// Talk to the daemon through the platform channel.
class AndroidDaemonTransport implements DaemonTransport {
  AndroidDaemonTransport([MethodChannel? channel])
    : _channel = channel ?? const MethodChannel('dash_manager/daemon');

  final MethodChannel _channel;

  @override
  Future<String> exchange(String line) async {
    final answer = await _channel.invokeMethod<String>('exchange', {
      'line': line,
    });
    return answer ?? 'ERR the platform channel returned nothing';
  }
}
