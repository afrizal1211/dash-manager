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
import 'src/screens/overview_screen.dart';
import 'src/screens/per_app_screen.dart';
import 'src/screens/power_screen.dart';
import 'src/screens/performance_screen.dart';
import 'src/screens/system_screen.dart';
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
  bool _dark = true;
  StreamSubscription<dynamic>? _foreground;

  static const _destinations = <(String, IconData, IconData)>[
    ('Overview', Icons.dashboard_outlined, Icons.dashboard),
    ('Performance', Icons.speed_outlined, Icons.speed),
    ('System', Icons.tune_outlined, Icons.tune),
    ('Power', Icons.bolt_outlined, Icons.bolt),
    ('Per-App', Icons.apps_outlined, Icons.apps),
  ];

  @override
  void initState() {
    super.initState();
    widget.controller.refresh();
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
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return DashScope(
      controller: widget.controller,
      child: Theme(
        data: dashTheme(brightness: _dark ? Brightness.dark : Brightness.light),
        child: Builder(
          builder: (context) {
            final palette = DashPalette.of(context);
            return Scaffold(
              appBar: AppBar(
                leading: Padding(
                  padding: const EdgeInsets.only(left: 16),
                  child: Icon(Icons.memory, color: palette.accent),
                ),
                leadingWidth: 44,
                title: const Text('Dash Manager'),
                actions: [
                  IconButton(
                    tooltip: _dark
                        ? 'Switch to light theme'
                        : 'Switch to dark theme',
                    onPressed: () => setState(() => _dark = !_dark),
                    icon: Icon(
                      _dark
                          ? Icons.light_mode_outlined
                          : Icons.dark_mode_outlined,
                    ),
                  ),
                  const SizedBox(width: 6),
                ],
              ),
              body: IndexedStack(
                index: _index,
                children: const [
                  OverviewScreen(),
                  PerformanceScreen(),
                  SystemScreen(),
                  PowerScreen(),
                  PerAppScreen(),
                ],
              ),
              bottomNavigationBar: NavigationBar(
                selectedIndex: _index,
                onDestinationSelected: (index) =>
                    setState(() => _index = index),
                destinations: [
                  for (final (label, icon, selectedIcon) in _destinations)
                    NavigationDestination(
                      icon: Icon(icon),
                      selectedIcon: Icon(selectedIcon),
                      label: label,
                    ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final controller = DashController(DaemonClient(AndroidDaemonTransport()));
  runApp(
    MaterialApp(
      title: 'Dash Manager',
      theme: dashTheme(),
      darkTheme: dashTheme(),
      themeMode: ThemeMode.dark,
      home: DashManagerApp(controller: controller),
    ),
  );
}
