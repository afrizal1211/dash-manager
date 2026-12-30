/// The per-user secure-setting write: secure settings belong to the logged-in
/// user, so the daemon cannot do it even as root. The platform channel stores
/// the value the daemon built; nothing else here knows about Android.
library;

import 'package:flutter/services.dart';

/// Read and write Android's Material You palette setting.
class SystemColorsWriter {
  SystemColorsWriter([MethodChannel? channel])
    : _channel = channel ?? const MethodChannel('dash_manager/colors');

  final MethodChannel _channel;

  /// The stored setting, or null when it was never written.
  Future<String?> read() => _channel.invokeMethod<String>('read');

  /// Store [value] in the secure setting [setting].
  Future<bool> write({required String setting, required String value}) async {
    final written = await _channel.invokeMethod<bool>('write', {
      'setting': setting,
      'value': value,
    });
    return written ?? false;
  }
}
