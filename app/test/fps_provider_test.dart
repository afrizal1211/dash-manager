import 'dart:async';
import 'dart:convert';

import 'package:dash_manager/src/controller.dart';
import 'package:dash_manager/src/daemon_client.dart';
import 'package:dash_manager/src/screens/fps_meter_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _Transport implements DaemonTransport {
  final calls = <String>[];
  late Future<String> Function() presentation;

  @override
  Future<String> exchange(String line) async {
    calls.add(line);
    if (line == 'GET fps.presentation') return presentation();
    expect(line, 'GET fps');
    return 'OK ${jsonEncode({
      'layers': [
        {'name': 'SystemUI', 'fps': 120},
      ],
      'measurement': {'source': 'fpsgo_scheduler', 'status': 'available', 'package': 'com.game', 'fps': 60, 'readAtUnixMs': DateTime.now().millisecondsSinceEpoch},
    })}';
  }
}

void main() {
  late _Transport transport;
  late DashController controller;
  late Map<String, dynamic> sample;

  setUp(() {
    sample = {
      'source': 'surfaceflinger_presentation',
      'access': 'root_daemon',
      'status': 'available',
      'package': 'com.game',
      'fps': 120.4,
      'meanPresentIntervalMs': 8.30565,
      'frameAgeMs': 15,
      'frameCount': 126,
      'windowMs': 1038.2,
    };
    transport = _Transport()
      ..presentation = () async => 'OK ${jsonEncode(sample)}';
    controller = DashController(DaemonClient(transport));
  });
  tearDown(() => controller.dispose());

  Widget host({bool visible = true, Brightness brightness = Brightness.dark}) =>
      MaterialApp(
        theme: ThemeData(brightness: brightness),
        home: Scaffold(
          body: SingleChildScrollView(
            child: TickerMode(
              enabled: visible,
              child: FpsMeterCard(controller: controller),
            ),
          ),
        ),
      );

  Future<void> select(WidgetTester tester, bool presentation) async {
    await tester.ensureVisible(find.byKey(const ValueKey('fps-meter-source')));
    await tester.tap(find.byKey(const ValueKey('fps-meter-source')));
    await tester.pumpAndSettle();
    await tester.tap(
      find
          .text(presentation ? 'Presentation (root)' : 'Scheduler (FPSGO)')
          .last,
    );
    await tester.pumpAndSettle();
  }

  Future<void> tick(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
  }

  testWidgets('source selection is explicit and measurements stay separate', (
    tester,
  ) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(host());
    await tester.pumpAndSettle();
    expect(transport.calls, ['GET fps']);
    expect(find.text('60 FPS'), findsOneWidget);
    await select(tester, true);
    // Opening a route suspends measurement; only the chosen provider resumes.
    expect(transport.calls.last, 'GET fps.presentation');
    expect(find.text('120.4 FPS'), findsOneWidget);
    expect(find.text('8.31 ms'), findsOneWidget);
    expect(find.text('60 FPS'), findsNothing);
    expect(
      find.textContaining('Configure overlay and recording source in Games'),
      findsOneWidget,
    );
    expect(controller.foregroundFps, 60);
    final schedulerReads = transport.calls.where((s) => s == 'GET fps').length;
    await tick(tester);
    expect(
      transport.calls.where((s) => s == 'GET fps'),
      hasLength(schedulerReads),
    );
    await select(tester, false);
    expect(find.text('60 FPS'), findsOneWidget);
    expect(find.text('120.4 FPS'), findsNothing);
    final presentationReads = transport.calls
        .where((s) => s == 'GET fps.presentation')
        .length;
    await tick(tester);
    expect(
      transport.calls.where((s) => s == 'GET fps.presentation'),
      hasLength(presentationReads),
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('invalid or unavailable presentations never use scheduler FPS', (
    tester,
  ) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(host());
    await select(tester, true);
    final valid = {...sample};
    for (final change in <Map<String, dynamic>>[
      {'source': 'fpsgo_scheduler'},
      {'access': 'shizuku'},
      {'status': 'ambiguous_layers'},
      {'status': 'no_matching_layer'},
      {'status': 'access_denied'},
      {'package': null},
      {'package': ' '},
      {'fps': null},
      {'fps': 0},
      {'fps': -1},
      {'fps': 1001},
      {'meanPresentIntervalMs': null},
      {'meanPresentIntervalMs': 0},
      {'frameCount': 1},
      {'windowMs': 0},
      {'windowMs': 2001},
      {'frameAgeMs': null},
      {'frameAgeMs': -1},
      {'frameAgeMs': 2001},
    ]) {
      sample = {...valid, ...change};
      await tick(tester);
      expect(find.text('120.4 FPS'), findsNothing, reason: '$change');
      expect(find.text('60 FPS'), findsNothing, reason: '$change');
      expect(find.text('8.31 ms'), findsNothing, reason: '$change');
    }
    transport.presentation = () async => 'ERR unknown target';
    await tick(tester);
    expect(find.text('unknown target'), findsOneWidget);
    transport.presentation = () async => 'OK []';
    await tick(tester);
    expect(
      find.text('Daemon sent an invalid presentation snapshot.'),
      findsOneWidget,
    );
    transport.presentation = () async => throw StateError('offline');
    await tick(tester);
    expect(find.textContaining('offline'), findsOneWidget);
    transport.presentation = () async => 'OK ${jsonEncode(valid)}';
    await tick(tester);
    expect(find.text('120.4 FPS'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('pending reads coalesce and late replies cannot cross sources', (
    tester,
  ) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final pending = Completer<String>();
    transport.presentation = () => pending.future;
    await tester.pumpWidget(host());
    await select(tester, true);
    final count = transport.calls.length;
    await tester.pump(const Duration(seconds: 5));
    expect(transport.calls, hasLength(count));
    await select(tester, false);
    pending.complete('OK ${jsonEncode(sample)}');
    await tester.pumpAndSettle();
    await tick(tester);
    expect(find.text('60 FPS'), findsOneWidget);
    expect(find.text('120.4 FPS'), findsNothing);
    final disposed = Completer<String>();
    transport.presentation = () => disposed.future;
    await select(tester, true);
    await tester.pumpWidget(const SizedBox());
    disposed.complete('OK ${jsonEncode(sample)}');
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('hidden tabs routes and lifecycle stop reads and clear samples', (
    tester,
  ) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(host());
    await select(tester, true);
    expect(find.text('120.4 FPS'), findsOneWidget);
    await tester.pumpWidget(host(visible: false));
    await tester.pumpAndSettle();
    final count = transport.calls.length;
    await tester.pump(const Duration(seconds: 3));
    expect(transport.calls, hasLength(count));
    expect(find.text('120.4 FPS'), findsNothing);
    await tester.pumpWidget(host());
    await tester.pumpAndSettle();
    expect(find.text('120.4 FPS'), findsOneWidget);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pumpAndSettle();
    final pausedCount = transport.calls.length;
    await tester.pump(const Duration(seconds: 3));
    expect(transport.calls, hasLength(pausedCount));
    // Paused Flutter does not paint; polling has stopped before the next resume.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    final context = tester.element(find.byType(FpsMeterCard));
    unawaited(
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => const Scaffold(body: Text('Details')),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final routeCount = transport.calls.length;
    await tester.pump(const Duration(seconds: 3));
    expect(transport.calls, hasLength(routeCount));
    Navigator.of(context).pop();
    await tester.pumpAndSettle();
    expect(find.text('120.4 FPS'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('transport delay cannot make expired frames look fresh', (
    tester,
  ) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final pending = Completer<String>();
    transport.presentation = () => pending.future;
    await tester.pumpWidget(host());
    await select(tester, true);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 2050)),
    );
    pending.complete('OK ${jsonEncode(sample)}');
    await tester.pumpAndSettle();
    expect(find.text('120.4 FPS'), findsNothing);
    expect(
      find.text('Presentation timestamps expired or invalid.'),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('both providers fit 320 pixels in light and dark themes', (
    tester,
  ) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    sample['package'] =
        'com.example.very.long.application.package.with.a.long.identity';
    for (final brightness in Brightness.values) {
      await tester.pumpWidget(host(brightness: brightness));
      await tester.pumpAndSettle();
      await select(tester, true);
      expect(tester.takeException(), isNull);
      await select(tester, false);
      expect(tester.takeException(), isNull);
    }
    await tester.pumpWidget(const SizedBox());
  });
}
