/// Charging limits and bypass charging, embedded in the Tuning tab.
library;

import 'package:flutter/material.dart';

import '../ui.dart';

const _chargeLabels = ['Default', '25%', '33%', '65%', '85%', '90%'];
const _chargeProfiles = [0, 25, 33, 65, 85, 90];
const _bypassThresholds = [0, 20, 40, 80, 90];

class PowerSection extends StatefulWidget {
  const PowerSection({super.key});

  @override
  State<PowerSection> createState() => _PowerSectionState();
}

class _PowerSectionState extends State<PowerSection> {
  int _threshold = 80;

  @override
  Widget build(BuildContext context) {
    return DashView(
      builder: (context, controller) {
        final palette = DashPalette.of(context);
        final capacity = controller.capacity;
        final temperature = controller.batteryTemperatureC;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SectionHeader(title: 'CHARGING'),
            SurfaceCard(
              title: 'Fast-charge limit',
              subtitle: 'Caps charging current; 0 returns to the ROM ceiling',
              leading: const Icon(Icons.speed_outlined),
              trailing: OwnedBadge(
                owned: controller.owned.contains('charging'),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (var i = 0; i < _chargeProfiles.length; i++)
                        ChoiceChip(
                          label: Text(_chargeLabels[i]),
                          selected:
                              controller.chargingProfile == _chargeProfiles[i],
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
              leading: const Icon(Icons.battery_alert_outlined),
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
              leading: const Icon(Icons.power_outlined),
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
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final threshold in _bypassThresholds)
                          ChoiceChip(
                            label: Text(
                              threshold == 0 ? 'Always' : '$threshold%',
                            ),
                            selected:
                                controller.bypassActive == true &&
                                _threshold == threshold,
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
              leading: const Icon(Icons.electric_meter_outlined),
              child: MetricGrid(
                children: [
                  MetricTile(
                    label: 'Current',
                    icon: Icons.electric_meter,
                    value: controller.batteryCurrentUA == null
                        ? '-'
                        : (controller.batteryCurrentUA! / 1000).toStringAsFixed(
                            0,
                          ),
                    unit: 'mA',
                  ),
                  MetricTile(
                    label: 'Voltage',
                    icon: Icons.electric_bolt,
                    value: controller.batteryVoltageUV == null
                        ? '-'
                        : (controller.batteryVoltageUV! / 1_000_000)
                              .toStringAsFixed(3),
                    unit: 'V',
                  ),
                  MetricTile(
                    label: 'Status',
                    icon: Icons.bolt,
                    value: controller.batteryStatus ?? '-',
                  ),
                  MetricTile(
                    label: 'Temperature',
                    icon: Icons.thermostat,
                    value: temperature == null
                        ? '-'
                        : temperature.toStringAsFixed(1),
                    unit: '°C',
                    color: temperature != null && temperature >= 40
                        ? palette.danger
                        : null,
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
