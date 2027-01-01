import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

const _appsChannel = MethodChannel('dash_manager/apps');

/// Resolves one visible package without loading every installed app icon.
class AppIdentity extends StatefulWidget {
  const AppIdentity({
    super.key,
    required this.package,
    required this.builder,
    this.label,
  });

  final String package;
  final String? label;
  final Widget Function(BuildContext context, String label, Widget icon)
  builder;

  @override
  State<AppIdentity> createState() => _AppIdentityState();
}

class _AppIdentityState extends State<AppIdentity> {
  late Future<Map<dynamic, dynamic>?> _identity;

  @override
  void initState() {
    super.initState();
    _identity = _load();
  }

  @override
  void didUpdateWidget(AppIdentity oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.package != widget.package) _identity = _load();
  }

  Future<Map<dynamic, dynamic>?> _load() async {
    if (widget.package.isEmpty) return null;
    try {
      return await _appsChannel.invokeMapMethod<dynamic, dynamic>('identity', {
        'package': widget.package,
      });
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Map<dynamic, dynamic>?>(
    key: ValueKey(('app-identity', widget.package)),
    future: _identity,
    builder: (context, snapshot) {
      final label = snapshot.data?['label'] as String?;
      final bytes = snapshot.data?['icon'] as Uint8List?;
      const fallback = Icon(Icons.apps_outlined, size: 28);
      return widget.builder(
        context,
        label?.trim().isNotEmpty == true
            ? label!
            : widget.label ?? widget.package,
        bytes == null
            ? fallback
            : Image.memory(
                bytes,
                width: 32,
                height: 32,
                excludeFromSemantics: true,
                errorBuilder: (context, error, stackTrace) => fallback,
              ),
      );
    },
  );
}
