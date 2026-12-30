/// Touch report rate.
library;

import 'package:flutter/material.dart';

import '../ui.dart';

class TouchScreen extends StatelessWidget {
  const TouchScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return DashView(
      builder: (context, controller) {
        final detail = controller.touchDetail;
        final live = (detail['rate'] as num?)?.toInt();
        final rates =
            (detail['rates'] as List?)?.map((value) => value as int).toList() ??
            const [120, 240];
        final boost = detail['boost'];
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (controller.error != null) ...[
              ErrorBanner(message: controller.error!),
              const SizedBox(height: 12),
            ],
            SurfaceCard(
              title: 'Report rate',
              subtitle: 'The panel clamps above 240 Hz',
              trailing: OwnedBadge(owned: controller.owns('touch')),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final hz in rates)
                        ChoiceChip(
                          label: Text('$hz Hz'),
                          selected: live == hz,
                          disabledColor: DashColors.surfaceHigh,
                          onSelected: controller.busy
                              ? null
                              : (_) => controller.setTouchRate(hz),
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(
                    live == null
                        ? 'Live rate: unreadable'
                        : 'Live rate: $live Hz',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            SurfaceCard(
              title: 'Touch state',
              subtitle: 'Read from kernel nodes',
              child: Wrap(
                spacing: 12,
                runSpacing: 12,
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
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}
