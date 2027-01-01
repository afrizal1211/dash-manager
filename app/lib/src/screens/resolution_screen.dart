/// Canvas resolution and density override.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../ui.dart';

class ResolutionScreen extends StatelessWidget {
  const ResolutionScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return DashView(
      builder: (context, controller) {
        final detail = controller.resolutionDetail;
        final nativeWidth = (detail['nativeWidth'] as num?)?.toInt() ?? 1280;
        final nativeHeight = (detail['nativeHeight'] as num?)?.toInt() ?? 2772;
        final nativeDensity = (detail['nativeDensity'] as num?)?.toInt() ?? 520;
        final width = (detail['width'] as num?)?.toInt();
        final height = (detail['height'] as num?)?.toInt();
        final density = (detail['density'] as num?)?.toInt();
        final overridden = detail['overridden'] == true;
        final peak = (detail['peakHzX10'] as num?)?.toInt();

        return ScreenList(
          builder: (context, controller) {
            return [
              SurfaceCard(
                title: 'Canvas',
                subtitle: overridden ? 'Override active' : 'Native mode',
                leading: const Icon(Icons.aspect_ratio_outlined),
                trailing: OwnedBadge(owned: controller.owns('resolution')),
                child: MetricGrid(
                  children: [
                    MetricTile(
                      label: 'Live size',
                      icon: Icons.crop_free,
                      value: width == null ? '-' : '${width}x$height',
                    ),
                    MetricTile(
                      label: 'Live density',
                      icon: Icons.grid_on,
                      value: density?.toString() ?? '-',
                      unit: 'dpi',
                    ),
                    MetricTile(
                      label: 'Native size',
                      icon: Icons.smartphone,
                      value: '${nativeWidth}x$nativeHeight',
                    ),
                    MetricTile(
                      label: 'Native density',
                      icon: Icons.density_small,
                      value: '$nativeDensity',
                      unit: 'dpi',
                    ),
                    MetricTile(
                      label: 'Refresh',
                      icon: Icons.refresh,
                      value: peak == null
                          ? '-'
                          : (peak / 10).toStringAsFixed(2),
                      unit: 'Hz',
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              SurfaceCard(
                title: 'Presets',
                subtitle: 'Density 0 scales from the native density',
                leading: const Icon(Icons.grid_view_outlined),
                child: Column(
                  children: [
                    for (final (label, w, h, d) in [
                      ('Native', nativeWidth, nativeHeight, nativeDensity),
                      ('1080p', 1080, 2338, 440),
                      ('900p', 900, 1948, 366),
                      ('720p', 720, 1559, 293),
                    ])
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(label),
                        subtitle: Text(
                          '$w x $h · ${d == 0 ? 'auto' : '$d dpi'}',
                        ),
                        trailing: const Icon(Icons.chevron_right),
                        enabled: !controller.busy,
                        onTap: () => controller.setResolution(w, h, d),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              SurfaceCard(
                title: 'Custom',
                subtitle: 'The panel is $nativeWidth x $nativeHeight',
                leading: const Icon(Icons.edit_outlined),
                child: _CustomCanvas(
                  busy: controller.busy,
                  onApply: controller.setResolution,
                ),
              ),
              const SizedBox(height: 12),
              SurfaceCard(
                title: 'Refresh rate',
                subtitle:
                    'Needs the native canvas; the display service applies it',
                leading: const Icon(Icons.schedule_outlined),
                trailing: OwnedBadge(owned: controller.owns('refresh')),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final hz in controller.refreshRates)
                          ChoiceChip(
                            label: Text('$hz Hz'),
                            selected: controller.preferredRefresh == hz,
                            onSelected: controller.busy
                                ? null
                                : (_) => controller.setRefresh(hz),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            controller.preferredRefresh == null
                                ? 'The ROM picks the rate'
                                : 'Preferred: ${controller.preferredRefresh} Hz',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ),
                        TextButton.icon(
                          onPressed: controller.busy
                              ? null
                              : () => controller.resetRefresh(),
                          icon: const Icon(Icons.restart_alt, size: 18),
                          label: const Text('Auto'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: controller.busy ? null : controller.resetResolution,
                icon: const Icon(Icons.restart_alt),
                label: const Text('Reset to native'),
              ),
            ];
          },
        );
      },
    );
  }
}

class _CustomCanvas extends StatefulWidget {
  const _CustomCanvas({required this.busy, required this.onApply});

  final bool busy;
  final Future<bool> Function(int width, int height, int density) onApply;

  @override
  State<_CustomCanvas> createState() => _CustomCanvasState();
}

class _CustomCanvasState extends State<_CustomCanvas> {
  final _width = TextEditingController(text: '1080');
  final _height = TextEditingController(text: '2338');
  final _density = TextEditingController(text: '440');

  @override
  void dispose() {
    _width.dispose();
    _height.dispose();
    _density.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: _Field(controller: _width, label: 'Width'),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _Field(controller: _height, label: 'Height'),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _Field(controller: _density, label: 'Density'),
            ),
          ],
        ),
        const SizedBox(height: 10),
        FilledButton(
          onPressed: widget.busy
              ? null
              : () {
                  final width = int.tryParse(_width.text) ?? 0;
                  final height = int.tryParse(_height.text) ?? 0;
                  final density = int.tryParse(_density.text) ?? 0;
                  widget.onApply(width, height, density);
                },
          child: const Text('Apply'),
        ),
      ],
    );
  }
}

class _Field extends StatelessWidget {
  const _Field({required this.controller, required this.label});

  final TextEditingController controller;
  final String label;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      keyboardType: TextInputType.number,
      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
      decoration: InputDecoration(labelText: label, isDense: true),
    );
  }
}
