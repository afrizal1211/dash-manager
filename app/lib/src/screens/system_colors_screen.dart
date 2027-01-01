/// Material You palette: seed colour, style, contrast, or the wallpaper.
library;

import 'package:flutter/material.dart';

import '../ui.dart';

class SystemColorsScreen extends StatefulWidget {
  const SystemColorsScreen({super.key});

  @override
  State<SystemColorsScreen> createState() => _SystemColorsScreenState();
}

class _SystemColorsScreenState extends State<SystemColorsScreen> {
  static const _presets = <(String, int)>[
    ('Mauve', 0x6750A4),
    ('Ocean', 0x0061A4),
    ('Forest', 0x2E6B3A),
    ('Ember', 0xA4421F),
    ('Gold', 0xA47B00),
    ('Rose', 0xA4306B),
  ];
  late double _contrast = 0;

  @override
  Widget build(BuildContext context) {
    return DashView(
      builder: (context, controller) {
        final palette = controller.systemColors;
        final seed = (palette['seed'] as num?)?.toInt();
        final source = palette['source'] as String?;
        final style = palette['style'] as String?;
        final styles =
            (palette['styles'] as List?)?.map((v) => v.toString()).toList() ??
            const <String>[];
        final contrast = (palette['contrast'] as num?)?.toDouble();
        if (contrast != null && _contrast == 0) {
          _contrast = contrast;
        }
        final following =
            source == 'home_wallpaper' || source == 'lock_wallpaper';
        return ScreenList(
          builder: (context, controller) {
            return [
              SurfaceCard(
                title: 'Palette source',
                subtitle: following
                    ? 'Following the wallpaper'
                    : 'Fixed preset${style == null ? '' : ' · $style'}',
                leading: const Icon(Icons.palette_outlined),
                child: Row(
                  children: [
                    _Swatch(seed: seed),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        seed == null
                            ? 'No seed colour yet'
                            : 'Seed #${seed.toRadixString(16).padLeft(6, '0').toUpperCase()}',
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                    ),
                    TextButton.icon(
                      onPressed: controller.busy
                          ? null
                          : () => controller.setSystemColorsWallpaper(),
                      icon: const Icon(Icons.wallpaper, size: 18),
                      label: const Text('Wallpaper'),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              SurfaceCard(
                title: 'Seed colour',
                subtitle: 'Material You rebuilds the whole palette from it',
                leading: const Icon(Icons.colorize_outlined),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final (name, value) in _presets)
                      ChoiceChip(
                        label: Text(name),
                        selected: seed == value,
                        onSelected: controller.busy
                            ? null
                            : (_) => controller.setSystemColors(
                                value,
                                styles
                                    .indexOf(style ?? '')
                                    .clamp(
                                      0,
                                      styles.isEmpty ? 0 : styles.length - 1,
                                    ),
                              ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              SurfaceCard(
                title: 'Style',
                subtitle: 'The shape Material You gives the palette',
                leading: const Icon(Icons.auto_awesome_outlined),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final (index, name) in styles.indexed)
                      ChoiceChip(
                        label: Text(name.toLowerCase().replaceAll('_', ' ')),
                        selected: style == name,
                        onSelected: controller.busy || seed == null
                            ? null
                            : (_) => controller.setSystemColors(seed, index),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              SurfaceCard(
                title: 'Contrast',
                subtitle: 'Android\'s own contrast level, -1 to 1',
                leading: const Icon(Icons.contrast),
                child: Column(
                  children: [
                    Slider(
                      value: _contrast,
                      min: -1,
                      max: 1,
                      divisions: 20,
                      label: _contrast.toStringAsFixed(2),
                      onChanged: controller.busy
                          ? null
                          : (value) => setState(() => _contrast = value),
                      onChangeEnd: (value) => controller.setContrast(value),
                    ),
                  ],
                ),
              ),
            ];
          },
        );
      },
    );
  }
}

/// A round colour chip, muted when there is no seed.
class _Swatch extends StatelessWidget {
  const _Swatch({required this.seed});

  final int? seed;

  @override
  Widget build(BuildContext context) {
    final palette = DashPalette.of(context);
    final seed = this.seed;
    return Container(
      width: 28,
      height: 28,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: seed == null ? palette.surfaceHigh : Color(0xff000000 | seed),
        border: Border.all(color: palette.line),
      ),
    );
  }
}
