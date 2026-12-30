/// Display and memory controls.
library;

import 'package:flutter/material.dart';

import '../ui.dart';

class SystemScreen extends StatelessWidget {
  const SystemScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return DashView(
      builder: (context, controller) {
        final brightness = controller.brightness ?? 128;
        final swappiness = controller.swappiness ?? 100;
        final algorithms = (controller.memory['zramAlgorithms'] as List?)
            ?.map((value) => value.toString())
            .join(' ') ?? '-';

        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (controller.error != null) ...[
              ErrorBanner(message: controller.error!),
              const SizedBox(height: 12),
            ],
            SurfaceCard(
              title: 'Backlight',
              subtitle: '1..255 mapped onto the panel raw scale',
              trailing: OwnedBadge(owned: controller.owned.contains('brightness')),
              child: _CommitSlider(
                value: brightness,
                min: 1,
                max: 255,
                label: 'Level $brightness / 255',
                enabled: !controller.busy,
                onCommit: controller.setBrightness,
              ),
            ),
            const SizedBox(height: 12),
            SurfaceCard(
              title: 'Kernel swappiness',
              subtitle: '0..200, does not resize or recompress ZRAM',
              trailing: OwnedBadge(owned: controller.owned.contains('swappiness')),
              child: _CommitSlider(
                value: swappiness,
                min: 0,
                max: 200,
                label: 'Swappiness $swappiness',
                enabled: !controller.busy,
                onCommit: controller.setSwappiness,
              ),
            ),
            const SizedBox(height: 12),
            SurfaceCard(
              title: 'ZRAM',
              subtitle: 'Read-only device facts',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Size: ${(controller.memory['zramSize'] as num?)?.toInt() ?? 0} bytes'),
                  const SizedBox(height: 6),
                  Text('Algorithm: ${controller.memory['zramAlgorithm'] ?? '-'}'),
                  const SizedBox(height: 6),
                  Text('Available: $algorithms',
                      style: Theme.of(context).textTheme.bodySmall),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

/// A slider that commits only when the user lets go, avoiding a write per tick.
class _CommitSlider extends StatefulWidget {
  const _CommitSlider({
    required this.value,
    required this.min,
    required this.max,
    required this.label,
    required this.enabled,
    required this.onCommit,
  });

  final int value;
  final int min;
  final int max;
  final String label;
  final bool enabled;
  final void Function(int value) onCommit;

  @override
  State<_CommitSlider> createState() => _CommitSliderState();
}

class _CommitSliderState extends State<_CommitSlider> {
  late int _value = widget.value;

  @override
  void didUpdateWidget(_CommitSlider oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value != widget.value) {
      _value = widget.value;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(_value.toString(), style: const TextStyle(
            color: DashColors.text, fontSize: 22, fontWeight: FontWeight.w600)),
        Slider(
          value: _value.toDouble(),
          min: widget.min.toDouble(),
          max: widget.max.toDouble(),
          divisions: widget.max - widget.min,
          label: '$_value',
          onChanged: widget.enabled
              ? (value) => setState(() => _value = value.toInt())
              : null,
          onChangeEnd: (_) => widget.onCommit(_value),
        ),
        Text(widget.label, style: Theme.of(context).textTheme.bodySmall),
      ],
    );
  }
}
