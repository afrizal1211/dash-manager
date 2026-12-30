/// Dash Manager: native hardware control for Xiaomi Dash (MT6991).
///
/// The app never runs as root. It talks to the privileged daemon over an
/// authenticated abstract Unix socket; the daemon is the only writer of
/// kernel and vendor nodes.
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
  StreamSubscription<dynamic>? _foreground;

  static const _titles = [
    'Overview',
    'Performance',
    'System',
    'Power',
    'Per-App',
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
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Dash Manager'),
          actions: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Center(
                child: Text(
                  _titles[_index],
                  style: const TextStyle(color: DashColors.muted, fontSize: 12),
                ),
              ),
            ),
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
          onDestinationSelected: (index) => setState(() => _index = index),
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.dashboard_outlined),
              label: 'Overview',
            ),
            NavigationDestination(
              icon: Icon(Icons.speed_outlined),
              label: 'Performance',
            ),
            NavigationDestination(
              icon: Icon(Icons.tune_outlined),
              label: 'System',
            ),
            NavigationDestination(
              icon: Icon(Icons.bolt_outlined),
              label: 'Power',
            ),
            NavigationDestination(
              icon: Icon(Icons.apps_outlined),
              label: 'Per-App',
            ),
          ],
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
      home: DashManagerApp(controller: controller),
    ),
  );
}
