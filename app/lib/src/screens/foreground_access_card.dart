import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Reads Android detection access without changing the user's permission.
class ForegroundAccessCard extends StatefulWidget {
  const ForegroundAccessCard({super.key});

  @override
  State<ForegroundAccessCard> createState() => _ForegroundAccessCardState();
}

class _ForegroundAccessCardState extends State<ForegroundAccessCard>
    with WidgetsBindingObserver {
  static const _channel = MethodChannel('dash_manager/apps');
  bool? _enabled;
  bool _connected = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refresh();
  }

  Future<void> _refresh() async {
    bool? enabled;
    var connected = false;
    try {
      final status = await _channel.invokeMapMethod<String, dynamic>(
        'detectionStatus',
      );
      enabled = status?['enabled'] as bool?;
      connected = enabled == true && status?['connected'] == true;
    } on PlatformException {
      // Missing access must never appear as a successful connection.
    } on MissingPluginException {
      // Older APKs and non-Android hosts cannot report detection status.
    }
    if (!mounted) return;
    setState(() {
      _enabled = enabled;
      _connected = connected;
      _error = null;
    });
  }

  Future<void> _openSettings() async {
    try {
      await _channel.invokeMethod<void>('accessibilitySettings');
    } on PlatformException {
      if (mounted) setState(() => _error = 'Could not open Android settings');
    } on MissingPluginException {
      if (mounted) setState(() => _error = 'Android settings unavailable');
    }
  }

  @override
  Widget build(BuildContext context) {
    final status = _enabled == null
        ? 'Accessibility status unavailable'
        : !_enabled!
        ? 'Accessibility is off'
        : _connected
        ? 'Detection service connected'
        : 'Accessibility enabled; waiting for service';
    return ExpansionTile(
      title: Text(status),
      subtitle: const Text('Automatic activation access'),
      leading: const Icon(Icons.accessibility_new),
      childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      children: [
        const Text(
          'Enable Dash Manager in Android Accessibility settings. A running daemon and an enabled profile are also required.',
        ),
        if (_error != null) Text(_error!),
        Wrap(
          spacing: 8,
          children: [
            TextButton(
              onPressed: _openSettings,
              child: const Text('Accessibility settings'),
            ),
            TextButton(onPressed: _refresh, child: const Text('Check status')),
          ],
        ),
      ],
    );
  }
}
