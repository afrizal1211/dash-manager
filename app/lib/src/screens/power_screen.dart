/// Charging limits and bypass charging.
library;

import 'package:flutter/material.dart';

import '../ui.dart';

const _chargeLabels = ['Default', '25%', '33%', '65%', '85%', '90%'];
const _chargeProfiles = [0, 25, 33, 65, 85, 90];
const _bypassThresholds = [0, 20, 40, 80, 90];

class PowerScreen extends StatefulWidget {
  const PowerScreen({super.key});

  @override
  State<PowerScreen> createState() => _PowerScreenState();
}

class _PowerScreenState extends State<PowerScreen> {
  int _threshold = 80;

  @override
  Widget build(BuildContext context) {
    return DashView(
      builder: (context, controller) {
        final capacity = controller.capacity;
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (controller.error != null) ...[
              ErrorBanner(message: controller.error!),
              const SizedBox(height: 12),
            ],
            SurfaceCard(
              title: 'Fast-charge limit',
              subtitle: 'Caps charging current; 0 returns to the ROM ceiling',
              trailing: OwnedBadge(
                owned: controller.owned.contains('charging'),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    spacing: 8,
                    children: [
                      for (var i = 0; i < _chargeProfiles.length; i++)
                        ChoiceChip(
                          label: Text(_chargeLabels[i]),
                          selected:
                              controller.chargingProfile == _chargeProfiles[i],
                          disabledColor: DashColors.surfaceHigh,
                          onSelected: controller.busy
                              ? null
                              : (_) => controller.setChargingProfile(
                                  _chargeProfiles[i],
                                ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Current cap: ${controller.fccUA == null ? '-' : '${controller.fccUA! ~/ 1_000_000} mA'}'
                    ' · Level: ${capacity == null ? '-' : '$capacity%'}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            SurfaceCard(
              title: 'Charge limit',
              subtitle: controller.chargeLimitSupported
                  ? 'Stops charging at this level; Off clears the limit'
                  : 'Not supported by this kernel',
              trailing: OwnedBadge(
                owned: controller.owned.contains('chargeLimit'),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final (percent, label) in [
                        (0, 'Off'),
                        (60, '60%'),
                        (70, '70%'),
                        (80, '80%'),
                        (90, '90%'),
                        (100, '100%'),
                      ])
                        ChoiceChip(
                          label: Text(label),
                          selected: controller.chargeLimit == percent,
                          disabledColor: DashColors.surfaceHigh,
                          onSelected:
                              controller.busy ||
                                  !controller.chargeLimitSupported
                              ? null
                              : (_) => controller.setChargeLimit(percent),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Live limit: ${controller.chargeLimit == null
                        ? '-'
                        : controller.chargeLimit == 0
                        ? 'Off'
                        : '${controller.chargeLimit}%'}'
                    ' · Battery: ${capacity == null ? '-' : '$capacity%'}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            SurfaceCard(
              title: 'Bypass charging',
              subtitle: 'Power the device without charging the battery',
              trailing: OwnedBadge(owned: controller.owned.contains('bypass')),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      controller.bypassSupported
                          ? 'Pause above threshold'
                          : 'Not supported by this kernel',
                    ),
                    value: controller.bypassActive == true,
                    onChanged: !controller.bypassSupported || controller.busy
                        ? null
                        : (enabled) =>
                              controller.setBypass(enabled, _threshold),
                  ),
                  if (controller.bypassSupported) ...[
                    Text('Level', style: Theme.of(context).textTheme.bodySmall),
                    Wrap(
                      spacing: 8,
                      children: [
                        for (final threshold in _bypassThresholds)
                          ChoiceChip(
                            label: Text(
                              threshold == 0 ? 'Always' : '$threshold%',
                            ),
                            selected:
                                controller.bypassActive == true &&
                                _threshold == threshold,
                            disabledColor: DashColors.surfaceHigh,
                            onSelected: controller.busy
                                ? null
                                : (_) => setState(() {
                                    _threshold = threshold;
                                    controller.setBypass(true, threshold);
                                  }),
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 12),
            SurfaceCard(
              title: 'Battery flow',
              subtitle: 'Live current, voltage and temperature',
              child: GridView.count(
                crossAxisCount: 2,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 10,
                crossAxisSpacing: 10,
                childAspectRatio: 1.7,
                children: [
                  MetricTile(
                    label: 'Current',
                    value: controller.batteryCurrentUA == null
                        ? '-'
                        : (controller.batteryCurrentUA! / 1000).toStringAsFixed(
                            0,
                          ),
                    unit: 'mA',
                  ),
                  MetricTile(
                    label: 'Voltage',
                    value: controller.batteryVoltageUV == null
                        ? '-'
                        : (controller.batteryVoltageUV! / 1_000_000)
                              .toStringAsFixed(3),
                    unit: 'V',
                  ),
                  MetricTile(
                    label: 'Status',
                    value: controller.batteryStatus ?? '-',
                  ),
                  MetricTile(
                    label: 'Temperature',
                    value: controller.batteryTemperatureC == null
                        ? '-'
                        : controller.batteryTemperatureC!.toStringAsFixed(1),
                    unit: '°C',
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
