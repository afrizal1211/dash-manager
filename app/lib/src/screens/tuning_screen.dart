/// GPU, CPU, memory and thermal controls, plus the FPS meter.
library;

import 'package:flutter/material.dart';

import '../controller.dart';
import '../ui.dart';
import 'fps_meter_card.dart';
import 'power_screen.dart';
import 'system_screen.dart';

class TuningScreen extends StatelessWidget {
  const TuningScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return ScreenList(
      builder: (context, controller) {
        final gpu = controller.gpu;
        final gpuMin = (gpu['minHz'] as num?)?.toInt() ?? 338000000;
        final gpuMax = (gpu['maxHz'] as num?)?.toInt() ?? 1612000000;

        return [
          const SectionHeader(title: 'GPU'),
          SurfaceCard(
            title: 'GPU profile',
            subtitle: '0 restores driver defaults',
            leading: const Icon(Icons.speed_outlined),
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
                if (controller.applied('gpu')['profile'] case final num profile)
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
            subtitle: 'Min and max on the Mali frequency ladder',
            leading: const Icon(Icons.tune),
            trailing: OwnedBadge(owned: controller.owned.contains('gpuRange')),
            child: FrequencyRangeField(
              title: 'Floor / ceiling',
              subtitle: '${controller.gpuLadder.length} kernel steps',
              enabled: !controller.busy,
              staged: true,
              stepsHz: controller.gpuLadder,
              minHz: gpuMin,
              maxHz: gpuMax,
              onChanged: (low, high) => controller.setGpuRange(low, high),
            ),
          ),
          const SizedBox(height: 12),
          SurfaceCard(
            title: 'GPU governor',
            subtitle: 'Mali devfreq policy',
            leading: const Icon(Icons.settings_suggest_outlined),
            trailing: OwnedBadge(
              owned: controller.owned.contains('gpuGovernor'),
            ),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final governor in controller.gpuGovernors)
                  ChoiceChip(
                    label: Text(governor),
                    selected: controller.gpuGovernor == governor,
                    onSelected: controller.busy
                        ? null
                        : (_) => controller.setGpuGovernor(governor),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          const SectionHeader(
            title: 'CPU',
            subtitle: 'Governor and frequency window',
          ),
          for (final policy in controller.cpuPolicies) ...[
            _CpuClusterCard(policy: policy, controller: controller),
            const SizedBox(height: 12),
          ],
          const SectionHeader(title: 'MEMORY & THERMAL'),
          _MemoryDvfsCard(controller: controller),
          const SizedBox(height: 12),
          SurfaceCard(
            title: 'Thermal guard',
            subtitle: controller.thermalLimited
                ? 'CPU capped: device is at or above the ceiling'
                : 'Caps CPU frequency above a temperature ceiling',
            leading: const Icon(Icons.thermostat),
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
          FpsMeterCard(controller: controller),
          const SizedBox(height: 12),
          SurfaceCard(
            title: 'MediaTek FPSGO',
            subtitle: 'Frame-aware scheduler',
            leading: const Icon(Icons.memory_outlined),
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
          const SystemSection(),
          const PowerSection(),
        ];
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

/// The published frequency steps closest to [hz], sorted ascending.
///
/// Sliders work in whole steps so a value the kernel does not offer can never
/// be sent. Missing operating points remain unavailable.
List<int> frequencySteps(List<int> publishedHz) {
  final steps = publishedHz.where((step) => step > 0).toSet().toList()..sort();
  return steps;
}

/// A toggle followed by independent minimum and maximum frequency sliders.
///
/// Both bounds move only along [steps] (ascending hertz), so the emitted
/// range is always one the kernel can satisfy, and minimum never passes
/// maximum.
class FrequencyRangeField extends StatefulWidget {
  const FrequencyRangeField({
    super.key,
    required this.title,
    required this.subtitle,
    required this.enabled,
    required this.stepsHz,
    required this.minHz,
    required this.maxHz,
    this.onToggle,
    required this.onChanged,
    this.unitDivisor = 1000000,
    this.unit = 'MHz',
    this.staged = false,
  });

  final String title;
  final String subtitle;
  final bool enabled;
  final List<int> stepsHz;
  final int minHz;
  final int maxHz;

  /// Null hides the switch and always shows the sliders.
  final void Function(bool)? onToggle;
  final void Function(int minHz, int maxHz) onChanged;
  final int unitDivisor;
  final String unit;
  final bool staged;

  @override
  State<FrequencyRangeField> createState() => _FrequencyRangeFieldState();
}

class _FrequencyRangeFieldState extends State<FrequencyRangeField> {
  int? _draftMin;
  int? _draftMax;

  @override
  void didUpdateWidget(FrequencyRangeField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.minHz != widget.minHz ||
        oldWidget.maxHz != widget.maxHz ||
        !widget.enabled) {
      _draftMin = null;
      _draftMax = null;
    }
  }

  void _change(int low, int high) {
    if (widget.staged) {
      setState(() {
        _draftMin = low;
        _draftMax = high;
      });
    } else {
      widget.onChanged(low, high);
    }
  }

  String _label(int hz) {
    final scaled = hz / widget.unitDivisor;
    final text = scaled == scaled.roundToDouble()
        ? scaled.toStringAsFixed(0)
        : scaled.toStringAsFixed(3);
    return '$text ${widget.unit}';
  }

  /// The index of the step closest to [target], clamped to [low]..[high].
  ///
  /// Resolving in index space keeps the two bounds from swapping when the
  /// daemon reports a value the ladder cannot express (0 for "no bound").
  int _nearestIndex(List<int> steps, int target, {int low = 0, int? high}) {
    final last = high ?? steps.length - 1;
    var best = low;
    for (var index = low; index <= last; index++) {
      if ((steps[index] - target).abs() < (steps[best] - target).abs()) {
        best = index;
      }
    }
    return best;
  }

  @override
  Widget build(BuildContext context) {
    final palette = DashPalette.of(context);
    final steps = frequencySteps(widget.stepsHz);
    if (steps.isEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.onToggle != null)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(widget.title),
              subtitle: const Text('Frequency steps unavailable from kernel'),
              value: widget.enabled,
              onChanged: widget.enabled ? widget.onToggle : null,
            )
          else
            const Text('Frequency steps unavailable from kernel'),
          if (widget.enabled && widget.onToggle != null)
            Text(
              'Saved range: ${_label(widget.minHz)} – ${_label(widget.maxHz)}',
            ),
        ],
      );
    }
    final minHz = _draftMin ?? widget.minHz;
    final maxHz = _draftMax ?? widget.maxHz;
    // A bound of 0 means "no bound": the widest range the ladder offers.
    final lowIndex = _nearestIndex(steps, minHz > 0 ? minHz : steps.first);
    final highIndex = _nearestIndex(
      steps,
      maxHz > 0 ? maxHz : steps.last,
      low: lowIndex,
    );
    final low = steps[lowIndex];
    final high = steps[highIndex];
    final divisions = steps.length > 1 ? steps.length - 1 : 1;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.onToggle != null)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(widget.title),
            subtitle: Text(widget.subtitle),
            value: widget.enabled,
            onChanged: widget.onToggle,
          ),
        if (widget.enabled) ...[
          if ((minHz != 0 && !steps.contains(minHz)) ||
              (maxHz != 0 && !steps.contains(maxHz)) ||
              minHz > maxHz)
            Text(
              'Requested range unavailable: ${_label(minHz)} – ${_label(maxHz)}. '
              'Adjust the range to supported steps.',
            ),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 12,
            runSpacing: 8,
            children: [
              for (final bound in [
                (Icons.arrow_downward, 'Min ${_label(low)}'),
                (Icons.arrow_upward, 'Max ${_label(high)}'),
              ])
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(bound.$1, size: 14, color: palette.muted),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        bound.$2,
                        style: TextStyle(
                          color: palette.text,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
            ],
          ),
          if (steps.length > 1) ...[
            Slider(
              value: lowIndex.toDouble(),
              min: 0,
              max: (steps.length - 1).toDouble(),
              divisions: divisions,
              label: 'Min ${_label(low)}',
              onChanged: (value) {
                final index = value.round().clamp(0, highIndex);
                _change(steps[index], steps[highIndex]);
              },
            ),
            Slider(
              value: highIndex.toDouble(),
              min: 0,
              max: (steps.length - 1).toDouble(),
              divisions: divisions,
              label: 'Max ${_label(high)}',
              onChanged: (value) {
                final index = value.round().clamp(lowIndex, steps.length - 1);
                _change(steps[lowIndex], steps[index]);
              },
            ),
          ],
          Text(
            '${steps.length} kernel steps · '
            '${lowIndex + 1}..${highIndex + 1}',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          if (widget.staged) ...[
            const SizedBox(height: 8),
            OverflowBar(
              spacing: 8,
              children: [
                TextButton(
                  onPressed: _draftMin == null
                      ? null
                      : () => setState(() {
                          _draftMin = null;
                          _draftMax = null;
                        }),
                  child: const Text('Reset'),
                ),
                FilledButton(
                  onPressed: _draftMin == null
                      ? null
                      : () {
                          final low = steps[lowIndex];
                          final high = steps[highIndex];
                          setState(() {
                            _draftMin = null;
                            _draftMax = null;
                          });
                          widget.onChanged(low, high);
                        },
                  child: const Text('Apply'),
                ),
              ],
            ),
          ],
        ],
      ],
    );
  }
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
          style: TextStyle(color: DashPalette.of(context).text),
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
    final appliedRange = controller.appliedRange(
      'cpuRange$policy',
      'minKHz',
      'maxKHz',
    );
    return SurfaceCard(
      title: 'CPU policy$policy',
      subtitle:
          '${mhzLabel(minKHz)} - ${mhzLabel(maxKHz)} MHz available, now ${mhzLabel(curKHz)} MHz',
      leading: const Icon(Icons.developer_board_outlined),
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
                  onSelected: controller.busy
                      ? null
                      : (_) => controller.setCpuGovernor(policy, name),
                ),
            ],
          ),
          const SizedBox(height: 8),
          if (floor > 0 && ceiling > floor)
            FrequencyRangeField(
              title: 'Min / max',
              subtitle:
                  '${controller.clusterFrequencies(policy).length} kernel steps',
              enabled: !controller.busy,
              staged: true,
              stepsHz: controller.clusterFrequencies(policy),
              minHz: appliedRange?[0] ?? minKHz,
              maxHz: appliedRange?[1] ?? maxKHz,
              unitDivisor: 1000,
              onChanged: (low, high) =>
                  controller.setCpuRange(policy, low, high),
            ),
        ],
      ),
    );
  }
}
