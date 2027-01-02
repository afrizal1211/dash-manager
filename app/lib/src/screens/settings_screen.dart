/// Settings: appearance, monitoring, overlay and the access status the app
/// actually has, with nothing claimed that the device did not confirm.
library;

import 'package:flutter/material.dart';

import '../ui.dart';
import 'overlay_card.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = DashThemeScope.of(context);
    final palette = DashPalette.of(context);
    return ScreenList(
      builder: (context, controller) {
        final version = controller.daemonInfo['version'] as String? ?? '-';
        final device = controller.daemonInfo['device'] as String? ?? '-';
        return [
          const SectionHeader(title: 'APPEARANCE'),
          SurfaceCard(
            title: 'Theme',
            subtitle: 'Choose your preferred surfaces and colors',
            leading: const Icon(Icons.palette_outlined),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (choice, label, blurb) in dashThemeOptions)
                  RadioListTile<DashThemeChoice>(
                    contentPadding: EdgeInsets.zero,
                    value: choice,
                    // ignore: deprecated_member_use
                    groupValue: theme.choice,
                    title: Text(label),
                    subtitle: Text(blurb),
                    // ignore: deprecated_member_use
                    onChanged: (value) {
                      if (value != null) theme.select(value);
                    },
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          SurfaceCard(
            title: 'Interface',
            subtitle: 'Density and animation preferences',
            leading: const Icon(Icons.tune),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'UI density',
                  style: Theme.of(context).textTheme.labelLarge,
                ),
                const SizedBox(height: 8),
                SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment(value: false, label: Text('Comfortable')),
                    ButtonSegment(value: true, label: Text('Compact')),
                  ],
                  selected: {theme.compact},
                  onSelectionChanged: (selection) =>
                      theme.setCompact(selection.first),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Reduce motion'),
                  subtitle: const Text('Limit interface transitions'),
                  value: theme.reduceMotion,
                  onChanged: theme.setReduceMotion,
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          const SectionHeader(title: 'MONITORING'),
          SurfaceCard(
            title: 'Sample rate',
            subtitle: 'The monitors read once a second',
            leading: const Icon(Icons.timer_outlined),
            child: Text(
              'Each monitor takes one hardware snapshot per second while its '
              'screen is open, and the FPS meter does the same. Nothing is '
              'polled in the background, so a closed screen costs nothing.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
          const SizedBox(height: 12),
          const SectionHeader(title: 'OVERLAY'),
          const OverlayCard(),
          const SizedBox(height: 12),
          const SectionHeader(title: 'ACCESS'),
          SurfaceCard(
            title: 'Daemon',
            subtitle: controller.connected
                ? 'Connected to the privileged backend'
                : 'Not connected',
            leading: const Icon(Icons.terminal),
            trailing: StatusPill(
              label: controller.connected ? 'CONNECTED' : 'OFFLINE',
              color: controller.connected ? palette.accent : palette.warn,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _Field(label: 'Device', value: device),
                _Field(label: 'Protocol', value: version),
                _Field(
                  label: 'Owned controls',
                  value: '${controller.ownedEntries.length}',
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          const SectionHeader(title: 'APPLICATION'),
          SurfaceCard(
            title: 'Dash Manager',
            subtitle: 'Kernel and hardware manager for Xiaomi Dash',
            leading: const Icon(Icons.memory),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: const [
                _Field(label: 'Version', value: appVersion),
                _Field(label: 'Device family', value: 'Xiaomi Dash (MT6991)'),
                _Field(
                  label: 'Backend',
                  value: 'dashd, privileged over a Unix socket',
                ),
              ],
            ),
          ),
        ];
      },
    );
  }
}

/// The app version, kept in step with the module contract.
const appVersion = 'v0.1.6';

/// One label and value line inside a card.
class _Field extends StatelessWidget {
  const _Field({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final palette = DashPalette.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(color: palette.muted, fontSize: 12),
            ),
          ),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: TextStyle(color: palette.text, fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }
}
