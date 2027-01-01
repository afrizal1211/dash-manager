// Touch report rate.
library;

import 'package:flutter/material.dart';

import '../ui.dart';

/// The label for one touch rate. 1000 Hz is a resampled output mode: the
/// panel itself stays at 240 Hz and the daemon interpolates to a 1 ms stream.
String touchRateLabel(int hz) => hz == 1000 ? '1000 Hz Output' : '$hz Hz';

class TouchScreen extends StatelessWidget {
  const TouchScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return DashView(
      builder: (context, controller) {
        final detail = controller.touchDetail;
        final live = (detail['rate'] as num?)?.toInt();
        final panel = (detail['panelRate'] as num?)?.toInt();
        final rates =
            (detail['rates'] as List?)?.map((value) => value as int).toList() ??
            const [120, 240, 1000];
        final resampled = detail['resampled'] == true;
        final boost = detail['boost'];
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: [
            if (controller.error != null) ...[
              ErrorBanner(message: controller.error!),
              const SizedBox(height: 12),
            ],
            SurfaceCard(
              title: 'Report rate',
              subtitle: 'Panel natively reports at 120 or 240 Hz',
              leading: const Icon(Icons.touch_app_outlined),
              trailing: OwnedBadge(owned: controller.owns('touch')),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final hz in rates)
                        ChoiceChip(
                          label: Text(touchRateLabel(hz)),
                          selected: live == hz,
                          onSelected: controller.busy
                              ? null
                              : (_) => controller.setTouchRate(hz),
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(
                    live == null
                        ? 'Live output: unreadable'
                        : 'Live output: $live Hz',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  if (resampled) ...[
                    const SizedBox(height: 4),
                    Text(
                      'Precise 1 ms Android output · native source remains '
                      '${panel ?? 240} Hz',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 12),
            SurfaceCard(
              title: 'Touch state',
              subtitle: 'Read from kernel nodes',
              leading: const Icon(Icons.sensors_outlined),
              child: MetricGrid(
                children: [
                  MetricTile(
                    label: 'Boost',
                    value: switch (boost) {
                      true => 'on',
                      false => 'off',
                      _ => '-',
                    },
                  ),
                  MetricTile(
                    label: 'Rate node',
                    value: detail['supported'] == true ? 'present' : 'missing',
                  ),
                  MetricTile(
                    label: 'Resampler',
                    value: resampled ? 'attached' : 'off',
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
