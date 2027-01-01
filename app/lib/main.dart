// Dash Manager: native hardware control for Xiaomi Dash (MT6991).
//
// The app never runs as root. It talks to the privileged daemon over an
// authenticated abstract Unix socket; the daemon is the only writer of
// kernel and vendor nodes.
library;

import 'dart:async';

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
  Map<String, Object?>? _systemPalette;

  Future<void> _loadAppearance() async {
    try {
      final palette = await const MethodChannel(
        'dash_manager/appearance',
      ).invokeMapMethod<String, Object?>('palette');
      if (mounted) setState(() => _systemPalette = palette);
    } on PlatformException {
      // Use the fixed palette when Android cannot provide dynamic colors.
    } on MissingPluginException {
      // Dynamic colors are optional on non-Android platforms.
    }
  }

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

  @override
  void initState() {
    super.initState();
    widget.controller.refresh();
    _theme.restoreOptions();
    _loadAppearance();
    _preference.load().then((saved) {
      if (saved != null && mounted) _theme.select(saved);
    });
    _foreground = const EventChannel('dash_manager/foreground')
        .receiveBroadcastStream()
        .listen((event) {
          final package = event as String?;
          if (package != null && package.isNotEmpty) {
            // Android handles profile activation before publishing this event.
            widget.controller.foregroundPackage = package;
            widget.controller.refresh();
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
    final choice = await showDialog<DashThemeChoice>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('App theme'),
        children: [
          for (final (value, label, _) in dashThemeOptions)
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
            DashThemeChoice.system ||
            DashThemeChoice.dynamic => ThemeMode.system,
            DashThemeChoice.light => ThemeMode.light,
            DashThemeChoice.dark || DashThemeChoice.amoled => ThemeMode.dark,
          };
          Color? dynamicColor(String key) {
            final value = _systemPalette?[key];
            return _theme.choice == DashThemeChoice.dynamic && value is int
                ? Color(value)
                : null;
          }

          return MaterialApp(
            title: 'Dash Manager',
            debugShowCheckedModeBanner: false,
            theme: dashTheme(
              brightness: Brightness.light,
              primary: dynamicColor('lightPrimary'),
              secondary: dynamicColor('lightSecondary'),
              compact: _theme.compact,
            ),
            darkTheme: dashTheme(
              brightness: Brightness.dark,
              amoled: _theme.choice == DashThemeChoice.amoled,
              primary: dynamicColor('darkPrimary'),
              secondary: dynamicColor('darkSecondary'),
              compact: _theme.compact,
            ),
            themeMode: mode,
            themeAnimationDuration: _theme.reduceMotion
                ? Duration.zero
                : const Duration(milliseconds: 200),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                disableAnimations:
                    _theme.reduceMotion ||
                    MediaQuery.of(context).disableAnimations,
              ),
              child: child!,
            ),
            home: DashScope(
              controller: widget.controller,
              child: Builder(
                builder: (context) {
                  final palette = DashPalette.of(context);
                  return Scaffold(
                    extendBody: false,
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
                    body: Row(
                      children: [
                        if (MediaQuery.sizeOf(context).width >= 840)
                          SafeArea(
                            child: NavigationRail(
                              selectedIndex: _index,
                              onDestinationSelected: (index) =>
                                  setState(() => _index = index),
                              labelType: NavigationRailLabelType.all,
                              destinations: [
                                for (var i = 0; i < _labels.length; i++)
                                  NavigationRailDestination(
                                    icon: Icon(_icons[i]),
                                    label: Text(_labels[i]),
                                  ),
                              ],
                            ),
                          ),
                        Expanded(
                          child: SafeArea(
                            top: false,
                            child: IndexedStack(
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
                                  TickerMode(
                                    enabled: index == _index,
                                    child: screen,
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                    bottomNavigationBar: MediaQuery.sizeOf(context).width >= 840
                        ? null
                        : _DashDock(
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

/// Inset-aware Material navigation; the scaffold reserves its content space.
class _DashDock extends StatelessWidget {
  const _DashDock({required this.selected, required this.onSelect});
  final int selected;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) => NavigationBar(
    selectedIndex: selected,
    onDestinationSelected: onSelect,
    animationDuration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 200),
    destinations: [
      for (var i = 0; i < _DashManagerAppState._labels.length; i++)
        NavigationDestination(
          icon: Icon(_DashManagerAppState._icons[i]),
          label: _DashManagerAppState._labels[i],
        ),
    ],
  );
}

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final controller = DashController(DaemonClient(AndroidDaemonTransport()));
  runApp(DashManagerApp(controller: controller));
}
