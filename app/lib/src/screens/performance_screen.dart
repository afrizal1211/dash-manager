/// GPU and CPU performance controls.
library;

import 'package:flutter/material.dart';

import '../controller.dart';
import '../ui.dart';

class PerformanceScreen extends StatelessWidget {
  const PerformanceScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return DashView(
      builder: (context, controller) {
        final gpu = controller.gpu;
        final gpuMin = (gpu['minHz'] as num?)?.toInt() ?? 338000000;
        final gpuMax = (gpu['maxHz'] as num?)?.toInt() ?? 1612000000;

        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (controller.error != null) ...[
              ErrorBanner(message: controller.error!),
              const SizedBox(height: 12),
            ],
            SurfaceCard(
              title: 'GPU profile',
              subtitle: '0 restores driver defaults',
              trailing: OwnedBadge(owned: controller.owned.contains('gpu')),
              child: SegmentedButton<int>(
                emptySelectionAllowed: true,
                segments: const [
                  ButtonSegment(value: 0, label: Text('Default')),
                  ButtonSegment(value: 1, label: Text('Balanced')),
                  ButtonSegment(value: 2, label: Text('Max')),
                  ButtonSegment(value: 3, label: Text('Save')),
                ],
                selected: {
                  if (controller.applied('gpu')['profile']
                      case final num profile)
                    profile.toInt(),
                },
                onSelectionChanged: controller.busy
                    ? null
                    : (selection) => controller.setGpuProfile(selection.first),
              ),
            ),
            const SizedBox(height: 12),
            SurfaceCard(
              title: 'GPU range',
              subtitle: 'GED ladder bounds',
              trailing: OwnedBadge(
                owned: controller.owned.contains('gpuRange'),
              ),
              child: _RangeControl(
                label: 'Floor / ceiling',
                minValue: 338,
                maxValue: 1612,
                low: (gpuMin ~/ 1_000_000).clamp(338, 1612),
                high: (gpuMax ~/ 1_000_000).clamp(338, 1612),
                unit: 'MHz',
                enabled: !controller.busy,
                onChanged: (low, high) =>
                    controller.setGpuRange(low * 1_000_000, high * 1_000_000),
              ),
            ),
            const SizedBox(height: 12),
            SurfaceCard(
              title: 'GPU governor',
              subtitle: 'Mali devfreq policy',
              trailing: OwnedBadge(
                owned: controller.owned.contains('gpuGovernor'),
              ),
              child: Wrap(
                spacing: 8,
                children: [
                  for (final governor in controller.gpuGovernors)
                    ChoiceChip(
                      label: Text(governor),
                      selected: controller.gpuGovernor == governor,
                      disabledColor: DashColors.surfaceHigh,
                      onSelected: controller.busy
                          ? null
                          : (_) => controller.setGpuGovernor(governor),
                    ),
                ],
              ),
            ),
            for (final policy in controller.cpuPolicies) ...[
              const SizedBox(height: 12),
              _CpuClusterCard(policy: policy, controller: controller),
            ],
            const SizedBox(height: 12),
            _MemoryDvfsCard(controller: controller),
            const SizedBox(height: 12),
            SurfaceCard(
              title: 'Thermal guard',
              subtitle: controller.thermalLimited
                  ? 'CPU capped: device is at or above the ceiling'
                  : 'Caps CPU frequency above a temperature ceiling',
              trailing: OwnedBadge(owned: controller.thermalLimited),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final (celsius, label) in [
                    (0, 'Off'),
                    (45, '45 °C'),
                    (50, '50 °C'),
                    (55, '55 °C'),
                    (60, '60 °C'),
                  ])
                    ChoiceChip(
                      label: Text(label),
                      selected: controller.thermalGuardC == celsius,
                      onSelected: controller.busy
                          ? null
                          : (_) => controller.setThermalGuard(celsius),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            SurfaceCard(
              title: 'MediaTek FPSGO',
              subtitle: 'Frame-aware scheduler',
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  OwnedBadge(owned: controller.owns('fpsgo')),
                  const SizedBox(width: 8),
                  Switch(
                    value: controller.fpsgo == 1,
                    onChanged: controller.busy
                        ? null
                        : (enabled) => controller.setFpsgo(enabled),
                  ),
                  IconButton(
                    tooltip: 'Release fpsgo',
                    onPressed: controller.busy || !controller.owns('fpsgo')
                        ? null
                        : () => controller.releaseControl('fpsgo'),
                    icon: const Icon(Icons.restore, size: 18),
                  ),
                ],
              ),
              child: Text(
                controller.fpsgo == null
                    ? 'Node unavailable'
                    : 'Enabled: ${controller.fpsgo}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          ],
        );
      },
    );
  }
}

/// The memory (DDR) DVFS window: the floor and ceiling of the memory clock.
class _MemoryDvfsCard extends StatelessWidget {
  const _MemoryDvfsCard({required this.controller});

  final DashController controller;

  @override
  Widget build(BuildContext context) {
    final steps = controller.memoryDvfsSteps;
    final live = controller.memoryDvfs;
    // The slider works in MHz; the steps are exact hertz values.
    final lowest = (steps.isEmpty ? 0 : steps.last) ~/ 1_000_000;
    final highest = (steps.isEmpty ? 0 : steps.first) ~/ 1_000_000;
    final window = live == null
        ? null
        : [
            (live[0] ~/ 1_000_000).clamp(lowest, highest),
            (live[1] ~/ 1_000_000).clamp(lowest, highest),
          ];
    return SurfaceCard(
      title: 'Memory DVFS',
      subtitle: steps.isEmpty
          ? 'The DDR controller is not published'
          : 'Kernel steps: ${steps.length} · floor keeps latency down',
      trailing: OwnedBadge(owned: controller.owns('memoryDvfs')),
      child: window != null
          ? _RangeControl(
              label: 'Memory clock',
              minValue: lowest,
              maxValue: highest,
              low: window[0],
              high: window[1],
              unit: 'MHz',
              enabled: !controller.busy,
              onChanged: (low, high) => controller.setMemoryDvfs(
                _nearestStep(steps, low * 1_000_000),
                _nearestStep(steps, high * 1_000_000),
              ),
            )
          : Text(
              'No memory DVFS controller',
              style: Theme.of(context).textTheme.bodySmall,
            ),
    );
  }
}

/// The published step closest to [hz].
int _nearestStep(List<int> steps, int hz) {
  var best = steps.first;
  for (final step in steps) {
    if ((step - hz).abs() < (best - hz).abs()) best = step;
  }
  return best;
}

/// Two bound sliders that always keep low <= high and commit on release.
class _RangeControl extends StatefulWidget {
  const _RangeControl({
    required this.label,
    required this.minValue,
    required this.maxValue,
    required this.low,
    required this.high,
    required this.unit,
    required this.enabled,
    required this.onChanged,
  });

  final String label;
  final int minValue;
  final int maxValue;
  final int low;
  final int high;
  final String unit;
  final bool enabled;
  final void Function(int low, int high) onChanged;

  @override
  State<_RangeControl> createState() => _RangeControlState();
}

class _RangeControlState extends State<_RangeControl> {
  late int _low = widget.low;
  late int _high = widget.high;

  @override
  void didUpdateWidget(_RangeControl oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.low != widget.low || oldWidget.high != widget.high) {
      _low = widget.low;
      _high = widget.high;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          '${widget.label}: $_low - $_high ${widget.unit}',
          style: const TextStyle(color: DashColors.text),
        ),
        Slider(
          value: _low.toDouble(),
          min: widget.minValue.toDouble(),
          max: widget.maxValue.toDouble(),
          divisions: widget.maxValue - widget.minValue,
          onChanged: widget.enabled
              ? (value) => setState(
                  () => _low = value.toInt().clamp(widget.minValue, _high),
                )
              : null,
          onChangeEnd: (_) => widget.onChanged(_low, _high),
        ),
        Slider(
          value: _high.toDouble(),
          min: widget.minValue.toDouble(),
          max: widget.maxValue.toDouble(),
          divisions: widget.maxValue - widget.minValue,
          onChanged: widget.enabled
              ? (value) => setState(
                  () => _high = value.toInt().clamp(_low, widget.maxValue),
                )
              : null,
          onChangeEnd: (_) => widget.onChanged(_low, _high),
        ),
      ],
    );
  }
}

/// Governor and frequency range for one CPU cluster.
class _CpuClusterCard extends StatelessWidget {
  const _CpuClusterCard({required this.policy, required this.controller});

  final int policy;
  final DashController controller;

  @override
  Widget build(BuildContext context) {
    final cluster = controller.cluster(policy);
    final governors =
        (cluster['governors'] as List?)
            ?.map((value) => value.toString())
            .toList() ??
        const <String>[];
    final governor = cluster['governor'] as String?;
    final minKHz = (cluster['minKHz'] as num?)?.toInt() ?? 0;
    final maxKHz = (cluster['maxKHz'] as num?)?.toInt() ?? 0;
    final curKHz = (cluster['curKHz'] as num?)?.toInt() ?? 0;
    final floor = minKHz ~/ 1000;
    final ceiling = maxKHz ~/ 1000;
    return SurfaceCard(
      title: 'CPU policy$policy',
      subtitle: '$floor - $ceiling kHz available, now $curKHz kHz',
      trailing: OwnedBadge(
        owned:
            controller.owned.contains('cpuGovernor$policy') ||
            controller.owned.contains('cpuRange$policy'),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 8,
            children: [
              for (final name in governors)
                ChoiceChip(
                  label: Text(name),
                  selected: governor == name,
                  disabledColor: DashColors.surfaceHigh,
                  onSelected: controller.busy
                      ? null
                      : (_) => controller.setCpuGovernor(policy, name),
                ),
            ],
          ),
          const SizedBox(height: 8),
          if (floor > 0 && ceiling > floor)
            _RangeControl(
              label: 'Min / max',
              minValue: floor,
              maxValue: ceiling,
              low: floor,
              high: ceiling,
              unit: 'MHz',
              enabled: !controller.busy,
              onChanged: (low, high) =>
                  controller.setCpuRange(policy, low * 1000, high * 1000),
            ),
        ],
      ),
    );
  }
}
