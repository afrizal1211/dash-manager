// Dash Manager: native hardware control for Xiaomi Dash (MT6991).
//
// The app never runs as root. It talks to the privileged daemon over an
// authenticated abstract Unix socket; the daemon is the only writer of
// kernel and vendor nodes.
library;

import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'src/android_daemon_transport.dart';
import 'src/controller.dart';
import 'src/daemon_client.dart';
import 'src/screens/monitor_screen.dart';
import 'src/screens/overview_screen.dart';
import 'src/screens/per_app_screen.dart';
import 'src/screens/settings_screen.dart';
import 'src/screens/tuning_screen.dart';
import 'src/ui.dart';

class DashManagerApp extends StatefulWidget {
  const DashManagerApp({super.key, required this.controller});

  /// Injected in tests to replace the Android socket transport.
  final DashController controller;

  @override
  State<DashManagerApp> createState() => _DashManagerAppState();
}

class _DashManagerAppState extends State<DashManagerApp> {
  int _index = 0;
  final ThemePreference _preference = const ThemePreference();
  late final DashThemeController _theme = DashThemeController(
    onChanged: _preference.save,
  );
  StreamSubscription<dynamic>? _foreground;

  static const _labels = <String>[
    'Overview',
    'Tuning',
    'Monitor',
    'Per-App',
    'Settings',
  ];
  static const _icons = <IconData>[
    Icons.dashboard_rounded,
    Icons.speed_rounded,
    Icons.monitor_heart_rounded,
    Icons.apps_rounded,
    Icons.settings_rounded,
  ];
  static const _sectionColors = <Color>[
    Color(0xFF2563EB),
    Color(0xFF10B981),
    Color(0xFFF43F5E),
    Color(0xFF8B5CF6),
    Color(0xFFF59E0B),
  ];

  @override
  void initState() {
    super.initState();
    widget.controller.refresh();
    _preference.load().then((saved) {
      if (saved != null && mounted) _theme.select(saved);
    });
    _foreground = const EventChannel('dash_manager/foreground')
        .receiveBroadcastStream()
        .listen((event) {
          final package = event as String?;
          if (package != null && package.isNotEmpty) {
            widget.controller.foregroundApp(package);
          }
        }, onError: (_) {});
  }

  @override
  void dispose() {
    _foreground?.cancel();
    _theme.dispose();
    super.dispose();
  }

  Future<void> _pickTheme(BuildContext context) async {
    const options = <(DashThemeChoice, String)>[
      (DashThemeChoice.system, 'System'),
      (DashThemeChoice.light, 'Light'),
      (DashThemeChoice.dark, 'Dark'),
    ];
    final choice = await showDialog<DashThemeChoice>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('App theme'),
        children: [
          for (final (value, label) in options)
            ListTile(
              leading: Icon(
                _theme.choice == value
                    ? Icons.radio_button_checked
                    : Icons.radio_button_unchecked,
              ),
              title: Text(label),
              onTap: () => Navigator.of(context).pop(value),
            ),
        ],
      ),
    );
    if (choice != null) await _theme.select(choice);
  }

  @override
  Widget build(BuildContext context) {
    return DashThemeScope(
      controller: _theme,
      child: ListenableBuilder(
        listenable: _theme,
        builder: (context, _) {
          final mode = switch (_theme.choice) {
            DashThemeChoice.system => ThemeMode.system,
            DashThemeChoice.light => ThemeMode.light,
            DashThemeChoice.dark => ThemeMode.dark,
          };
          return MaterialApp(
            title: 'Dash Manager',
            debugShowCheckedModeBanner: false,
            theme: dashTheme(brightness: Brightness.light),
            darkTheme: dashTheme(brightness: Brightness.dark),
            themeMode: mode,
            home: DashScope(
              controller: widget.controller,
              child: Builder(
                builder: (context) {
                  final palette = DashPalette.of(context);
                  return Scaffold(
                    extendBody: true,
                    appBar: AppBar(
                      leading: Padding(
                        padding: const EdgeInsets.only(left: 16),
                        child: IconTile(
                          icon: Icons.memory,
                          accent: palette.accent,
                          size: 38,
                        ),
                      ),
                      leadingWidth: 58,
                      titleSpacing: 4,
                      title: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Text('Dash Manager'),
                          Text(
                            'Xiaomi Dash · MT6991',
                            style: TextStyle(
                              color: palette.muted,
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                              letterSpacing: 0,
                            ),
                          ),
                        ],
                      ),
                      actions: [
                        IconButton(
                          tooltip: 'App theme',
                          onPressed: () => _pickTheme(context),
                          icon: const Icon(Icons.palette_outlined),
                        ),
                        const SizedBox(width: 6),
                      ],
                    ),
                    body: IndexedStack(
                      index: _index,
                      children: [
                        for (final (index, screen) in const <Widget>[
                          OverviewScreen(),
                          TuningScreen(),
                          MonitorScreen(),
                          PerAppScreen(),
                          SettingsScreen(),
                        ].indexed)
                          // Hidden tabs keep their state but stop
                          // sampling: only the visible one polls.
                          TickerMode(enabled: index == _index, child: screen),
                      ],
                    ),
                    bottomNavigationBar: _DashDock(
                      selected: _index,
                      onSelect: (index) => setState(() => _index = index),
                    ),
                  );
                },
              ),
            ),
          );
        },
      ),
    );
  }
}

/// A floating glass dock, the Rodin Essential bottom-bar look, with one
/// accent colour per tab and the active tab scaled up.
class _DashDock extends StatelessWidget {
  const _DashDock({required this.selected, required this.onSelect});

  final int selected;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        10 + MediaQuery.viewPaddingOf(context).left,
        0,
        10 + MediaQuery.viewPaddingOf(context).right,
        MediaQuery.viewPaddingOf(context).bottom + 10,
      ),
      child: RepaintBoundary(
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: dark ? 0.34 : 0.16),
                blurRadius: 30,
                spreadRadius: -10,
                offset: const Offset(0, 11),
              ),
              BoxShadow(
                color: colors.primary.withValues(alpha: dark ? 0.06 : 0.04),
                blurRadius: 18,
                spreadRadius: -10,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(22),
            child: BackdropFilter(
              filter: ui.ImageFilter.blur(
                sigmaX: 12,
                sigmaY: 12,
                tileMode: TileMode.clamp,
              ),
              child: Container(
                height: 68,
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      Colors.white.withValues(alpha: dark ? 0.13 : 0.80),
                      colors.surface.withValues(alpha: dark ? 0.66 : 0.64),
                      colors.surfaceContainerHighest.withValues(
                        alpha: dark ? 0.50 : 0.42,
                      ),
                    ],
                    stops: const [0, 0.50, 1],
                  ),
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(
                    color: dark
                        ? Colors.white.withValues(alpha: 0.19)
                        : Colors.white.withValues(alpha: 0.88),
                    width: 0.9,
                  ),
                ),
                child: Row(
                  children: [
                    for (
                      var index = 0;
                      index < _DashManagerAppState._labels.length;
                      index++
                    )
                      Expanded(
                        child: _DockItem(
                          label: _DashManagerAppState._labels[index],
                          icon: _DashManagerAppState._icons[index],
                          color: _DashManagerAppState._sectionColors[index],
                          selected: index == selected,
                          onTap: () => onSelect(index),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DockItem extends StatelessWidget {
  const _DockItem({
    required this.label,
    required this.icon,
    required this.color,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final Color color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final foreground = Color.lerp(
      colors.onSurfaceVariant.withValues(alpha: 0.72),
      color,
      selected ? 1 : 0,
    );
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: SizedBox(
        height: 56,
        child: Center(
          child: Transform.scale(
            scale: selected ? 1 : 0.96,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 21, color: foreground),
                const SizedBox(height: 2),
                Text(
                  label,
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.fade,
                  style: TextStyle(
                    fontSize: 9.5,
                    height: 1,
                    fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                    letterSpacing: -0.08,
                    color: foreground,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final controller = DashController(DaemonClient(AndroidDaemonTransport()));
  runApp(DashManagerApp(controller: controller));
}
