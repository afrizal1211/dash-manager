import 'dart:async';

import 'package:dash_manager/src/screens/app_callback_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('dash_manager/app_frames');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late List<String> calls;
  late Map<String, Object> sample;

  setUp(() {
    calls = [];
    sample = {
      'source': 'choreographer_callback',
      'status': 'available',
      'callbackHz': 50.0,
      'meanIntervalMs': 20.0,
      'ageMs': 0,
    };
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      return call.method == 'read' ? sample : null;
    });
  });
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  Widget host({bool visible = true}) => MaterialApp(
    home: Scaffold(
      body: SingleChildScrollView(
        child: TickerMode(enabled: visible, child: const AppCallbackCard()),
      ),
    ),
  );

  testWidgets(
    'callback diagnostics are opt-in and stop across lifecycle and routes',
    (tester) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpWidget(host());
      await tester.pumpAndSettle();
      expect(calls, isEmpty);
      await tester.tap(find.text('Measure application callbacks'));
      await tester.pumpAndSettle();
      expect(calls, ['start', 'read']);
      expect(find.text('50.0 callbacks/s'), findsOneWidget);
      expect(find.text('20.00 ms mean callback interval'), findsOneWidget);
      expect(find.textContaining('does not measure game FPS'), findsOneWidget);
      await tester.pumpWidget(host(visible: false));
      await tester.pumpAndSettle();
      expect(calls.last, 'stop');
      expect(find.text('50.0 callbacks/s'), findsNothing);
      var count = calls.length;
      await tester.pump(const Duration(seconds: 5));
      expect(calls.length, count);
      await tester.pumpWidget(host());
      await tester.pumpAndSettle();
      expect(calls.last, 'read');
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pumpAndSettle();
      expect(calls.last, 'stop');
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      final context = tester.element(find.byType(AppCallbackCard));
      unawaited(
        Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => const Scaffold(body: Text('Details')),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(calls.last, 'stop');
      Navigator.of(context).pop();
      await tester.pumpAndSettle();
      expect(calls.last, 'read');
      await tester.tap(find.text('Measure application callbacks'));
      await tester.pumpAndSettle();
      expect(calls.last, 'stop');
      count = calls.length;
      await tester.pump(const Duration(seconds: 5));
      expect(calls.length, count);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'stale invalid and foreign readings never appear as callback rates',
    (tester) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      sample['ageMs'] = 3001;
      await tester.pumpWidget(host());
      await tester.tap(find.text('Measure application callbacks'));
      await tester.pumpAndSettle();
      expect(find.text('50.0 callbacks/s'), findsNothing);
      sample['ageMs'] = 0;
      sample['source'] = 'fpsgo_scheduler';
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(find.text('50.0 callbacks/s'), findsNothing);
      sample['source'] = 'choreographer_callback';
      sample['callbackHz'] = double.nan;
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(find.textContaining('NaN'), findsNothing);
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'read') throw PlatformException(code: 'unavailable');
        calls.add(call.method);
        return null;
      });
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(
        find.text('Application callback provider unavailable.'),
        findsOneWidget,
      );
      expect(calls.last, 'stop');
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    },
  );

  testWidgets(
    'late responses cannot restore readings after hiding or disposal',
    (tester) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      final pending = Completer<Map<String, Object>>();
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        return call.method == 'read' ? pending.future : null;
      });
      await tester.pumpWidget(host());
      await tester.tap(find.text('Measure application callbacks'));
      await tester.pumpAndSettle();
      await tester.pumpWidget(host(visible: false));
      await tester.pumpAndSettle();
      pending.complete(sample);
      await tester.pumpAndSettle();
      expect(find.text('50.0 callbacks/s'), findsNothing);
      await tester.pumpWidget(host());
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
      expect(calls.last, 'stop');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'missing provider stays explicit and narrow layouts fit both themes',
    (tester) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      tester.view.physicalSize = const Size(320, 720);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      messenger.setMockMethodCallHandler(channel, (_) async {
        throw MissingPluginException();
      });
      for (final brightness in Brightness.values) {
        await tester.pumpWidget(
          MaterialApp(
            key: ValueKey(brightness),
            theme: ThemeData(brightness: brightness),
            home: const Scaffold(
              body: SingleChildScrollView(child: AppCallbackCard()),
            ),
          ),
        );
        await tester.tap(find.text('Measure application callbacks'));
        await tester.pumpAndSettle();
        expect(
          find.text('Application callback provider unavailable.'),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      }
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    },
  );
}
