/// Display Studio: colour, white balance, feature toggles, calibration.
library;

import 'package:flutter/material.dart';

import '../ui.dart';

const _colorLabels = {-1: 'ROM', 0: 'Original PRO', 1: 'Vivid', 2: 'Saturated'};
const _tempLabels = {-1: 'ROM', 1: 'Cool', 2: 'Neutral', 3: 'Warm'};
const _features = [
  ('sunlight', 'Sunlight readability'),
  ('silky', 'Silky rendering'),
  ('video', 'Video enhancement'),
  ('dolby', 'Dolby Vision'),
];

class DisplayStudioScreen extends StatefulWidget {
  const DisplayStudioScreen({super.key});

  @override
  State<DisplayStudioScreen> createState() => _DisplayStudioScreenState();
}

class _DisplayStudioScreenState extends State<DisplayStudioScreen> {
  final _channels = <TextEditingController>[
    for (var index = 0; index < 8; index++) TextEditingController(),
  ];
  int _gamut = 1;
  bool _seeded = false;

  @override
  void dispose() {
    for (final channel in _channels) {
      channel.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return DashView(
      builder: (context, controller) {
        final studio = controller.displayStudio;
        final defaults =
            (studio['expertDefaults'] as List?)
                ?.map((value) => (value as num).toInt())
                .toList() ??
            const [255, 255, 255, 0, 0, 0, 50, 262];
        if (!_seeded && defaults.length == 8) {
          _seeded = true;
          for (var index = 0; index < 8; index++) {
            _channels[index].text = '${defaults[index]}';
          }
        }
        final bounds = studio['expertBounds'] as Map<String, dynamic>? ?? {};
        final supported = studio['supported'] == true;
        final color = controller.displayColor;
        final temp = controller.displayTemp;
        final originalPro = color == 0;
        return ScreenList(
          builder: (context, controller) {
            return [
              if (!supported)
                SurfaceCard(
                  title: 'Vendor HAL missing',
                  subtitle: 'Colour controls need the Xiaomi display service',
                  leading: const Icon(Icons.warning_amber_outlined),
                  child: Text(
                    'Brightness still works from the kernel backlight node.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              SurfaceCard(
                title: 'Colour mode',
                subtitle: 'ROM gives the mode back to the system',
                leading: const Icon(Icons.palette_outlined),
                trailing: OwnedBadge(owned: controller.owns('displayColor')),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final entry in _colorLabels.entries)
                      ChoiceChip(
                        label: Text(entry.value),
                        selected: color == entry.key,
                        onSelected: controller.busy || !supported
                            ? null
                            : (_) => controller.setDisplayColor(entry.key),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              SurfaceCard(
                title: 'White balance',
                subtitle: 'Panel colour temperature',
                leading: const Icon(Icons.thermostat_outlined),
                trailing: OwnedBadge(owned: controller.owns('displayTemp')),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final entry in _tempLabels.entries)
                      ChoiceChip(
                        label: Text(entry.value),
                        selected: temp == entry.key,
                        onSelected: controller.busy || !supported
                            ? null
                            : (_) => controller.setDisplayTemp(entry.key),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              SurfaceCard(
                title: 'Features',
                subtitle: 'HAL enhancement switches',
                leading: const Icon(Icons.tune),
                child: Column(
                  children: [
                    for (final (feature, label) in _features)
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(label),
                        value:
                            controller.applied(feature)['enabled'] as bool? ??
                            false,
                        onChanged: controller.busy || !supported
                            ? null
                            : (value) =>
                                  controller.setDisplayToggle(feature, value),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              SurfaceCard(
                title: 'Expert calibration',
                subtitle: originalPro
                    ? 'Eight channels, applied to the panel'
                    : 'Requires Original PRO colour mode',
                leading: const Icon(Icons.gradient_outlined),
                trailing: OwnedBadge(owned: controller.owns('displayExpert')),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        const Text('Gamut'),
                        const SizedBox(width: 12),
                        for (final gamut in [1, 2, 3])
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: ChoiceChip(
                              label: Text('$gamut'),
                              selected: _gamut == gamut,
                              onSelected: (_) => setState(() => _gamut = gamut),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    for (var index = 0; index < 8; index++)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Row(
                          children: [
                            SizedBox(
                              width: 64,
                              child: Text(
                                'Ch ${index + 1}',
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ),
                            Expanded(
                              child: TextField(
                                controller: _channels[index],
                                keyboardType: TextInputType.number,
                                decoration: InputDecoration(
                                  isDense: true,
                                  helperText: bounds['${index + 1}'] == null
                                      ? null
                                      : (bounds['${index + 1}'] as List).join(
                                          '..',
                                        ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    const SizedBox(height: 8),
                    FilledButton(
                      onPressed: controller.busy || !supported || !originalPro
                          ? null
                          : () => controller.setDisplayExpert(_gamut, [
                              for (final channel in _channels)
                                int.tryParse(channel.text) ?? 0,
                            ]),
                      child: const Text('Apply calibration'),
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
