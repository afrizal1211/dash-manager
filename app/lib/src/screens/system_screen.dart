/// Display and memory controls, embedded in the Tuning tab.
library;

import 'package:flutter/material.dart';

import '../controller.dart';
import '../ui.dart';
import 'zram_screen.dart';

class SystemSection extends StatelessWidget {
  const SystemSection({super.key});

  @override
  Widget build(BuildContext context) {
    return DashView(
      builder: (context, controller) {
        final brightness = controller.brightness ?? 128;
        final swappiness = controller.swappiness ?? 100;
        final algorithms =
            (controller.memory['zramAlgorithms'] as List?)
                ?.map((value) => value.toString())
                .join(' ') ??
            '-';

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SectionHeader(title: 'DISPLAY & MEMORY'),
            SurfaceCard(
              title: 'Backlight',
              subtitle: '1..255 mapped onto the panel raw scale',
              leading: const Icon(Icons.brightness_6_outlined),
              trailing: OwnedBadge(
                owned: controller.owned.contains('brightness'),
              ),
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
              leading: const Icon(Icons.swap_vert),
              trailing: OwnedBadge(
                owned: controller.owned.contains('swappiness'),
              ),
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
              title: 'CPU cores online',
              subtitle: 'cpu1..cpu7, core 0 is always on',
              leading: const Icon(Icons.developer_board_outlined),
              trailing: OwnedBadge(
                owned: controller.owned.contains('cpuOnline'),
              ),
              child: _CoreSwitch(
                online: controller.coresOnline,
                enabled: !controller.busy,
                onChange: controller.setCpuOnline,
              ),
            ),
            const SizedBox(height: 12),
            SurfaceCard(
              title: 'UFS I/O scheduler',
              subtitle: 'sda, sdb and sdc share one choice',
              leading: const Icon(Icons.storage_outlined),
              trailing: OwnedBadge(
                owned: controller.owned.contains('ufsScheduler'),
              ),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final scheduler in controller.ufsChoices)
                    ChoiceChip(
                      label: Text(scheduler),
                      selected: controller.ufsScheduler == scheduler,
                      onSelected: controller.busy
                          ? null
                          : (_) => controller.setUfsScheduler(scheduler),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            SurfaceCard(
              title: 'ZRAM',
              subtitle: 'Read-only device facts',
              leading: const Icon(Icons.memory),
              trailing: IconButton(
                tooltip: 'Open ZRAM controls',
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => DashScope(
                      controller: controller,
                      child: Scaffold(
                        appBar: AppBar(title: const Text('ZRAM')),
                        body: const ZramScreen(),
                      ),
                    ),
                  ),
                ),
                icon: const Icon(Icons.tune),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Size: ${(controller.memory['zramSize'] as num?)?.toInt() ?? 0} bytes',
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Algorithm: ${controller.memory['zramAlgorithm'] ?? '-'}',
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Available: $algorithms',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

/// The core list after switching `core` on or off, kept sorted.
List<int> toggleCore(List<int> cores, int core) {
  final next = [...cores];
  if (next.contains(core)) {
    next.remove(core);
  } else {
    next.add(core);
  }
  next.sort();
  return next;
}

/// One switch per hotpluggable core, keeping at least one core online.
class _CoreSwitch extends StatelessWidget {
  const _CoreSwitch({
    required this.online,
    required this.enabled,
    required this.onChange,
  });

  /// The online state of cpu1..cpu7, in order.
  final List<bool> online;
  final bool enabled;
  final void Function(List<int> cores) onChange;

  @override
  Widget build(BuildContext context) {
    final cores = <int>[
      for (var index = 0; index < online.length; index++)
        if (online[index]) index + 1,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (var index = 0; index < online.length; index++)
              FilterChip(
                label: Text('cpu${index + 1}'),
                selected: online[index],
                // A policy with no online core loses its cpufreq directory,
                // so its last core cannot be switched off from here.
                onSelected:
                    !enabled ||
                        (online[index] && !canTakeCoreOffline(cores, index + 1))
                    ? null
                    : (_) => onChange(toggleCore(cores, index + 1)),
              ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          'Online: ${cores.isEmpty ? '-' : cores.map((core) => 'cpu$core').join(' ')}',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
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
        Text(
          _value.toString(),
          style: TextStyle(
            color: DashPalette.of(context).text,
            fontSize: 22,
            fontWeight: FontWeight.w700,
          ),
        ),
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
