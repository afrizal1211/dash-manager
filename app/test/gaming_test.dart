import 'dart:convert';

import 'package:dash_manager/src/daemon_client.dart';
import 'package:dash_manager/src/gaming.dart';
import 'package:dash_manager/src/screens/gaming_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class _Transport implements DaemonTransport {
  _Transport(this.reply);
  final String Function(String) reply;
  final List<String> sent = [];
  @override
  Future<String> exchange(String line) async {
    sent.add(line);
    return reply(line);
  }
}

Map<String, dynamic> _config() => {
  'autoOverlay': false,
  'autoRecordAll': false,
  'games': <String, dynamic>{},
};
Map<String, dynamic> _snapshot({
  Map<String, dynamic>? config,
  List<Map<String, dynamic>> sessions = const [],
  Map<String, dynamic>? active,
}) => {
  'config': config ?? _config(),
  'sessions': sessions,
  'active': active,
  'armed': null,
  'error': null,
};
Map<String, dynamic> _session(
  String id, {
  List<Map<String, dynamic>> samples = const [],
}) => {
  'id': id,
  'package': 'com.game',
  'label': 'A long game title for responsive layouts',
  'startedMs': 1798840000000,
  'durationMs': 4000,
  'reason': 'left_game',
  'source': 'fpsgo_scheduler',
  'sampleCount': 2,
  'fpsCount': 1,
  'avgFps': 60,
  'minFps': 60,
  'maxFps': 60,
  'samples': samples,
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const native = MethodChannel('dash_manager/gaming');
  final calls = <MethodCall>[];
  setUp(() {
    calls.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(native, (call) async {
          calls.add(call);
          return switch (call.method) {
            'apps' => [
              {
                'package': 'com.game',
                'label': 'A long game title for responsive layouts',
                'game': true,
                'system': false,
              },
            ],
            'status' => {
              'connected': true,
              'overlayAllowed': true,
              'overlayError': null,
            },
            'export' => true,
            _ => null,
          };
        });
  });
  tearDown(
    () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(native, null),
  );

  test(
    'statistics exclude unavailable samples and preserve genuine zero FPS',
    () {
      final stats = GamingStatistics([
        {'fps': 60, 'cpuTempC': 45, 'gpuTempC': null, 'batteryPowerW': -2},
        {'fps': null, 'cpuTempC': 47, 'batteryPowerW': -4},
        {'fps': 0, 'cpuTempC': 43},
        {'fps': 30},
      ]);
      expect(stats.average('fps'), 30);
      expect(stats.minFps, 0);
      expect(stats.maximum('fps'), 60);
      expect(stats.variance, 600);
      expect(stats.fifthPercentile, closeTo(3, .0001));
      expect(stats.above45, closeTo(100 / 3, .0001));
      expect(stats.coverage, 75);
      expect(stats.average('batteryPowerW'), -3);
      expect(stats.maximum('cpuTempC'), 47);
      expect(stats.maximum('gpuTempC'), isNull);
      expect(stats.frameIntervals, [1000 / 60, null, null, 1000 / 30]);
    },
  );

  test('empty and non-finite measurements remain unavailable', () {
    final empty = GamingStatistics([]);
    expect(empty.coverage, isNull);
    expect(empty.variance, isNull);
    expect(empty.fifthPercentile, isNull);
    expect(empty.above45, isNull);
    expect(empty.average('fps'), isNull);
    expect(
      GamingStatistics([
        {'fps': double.nan},
        {'fps': double.infinity},
      ]).values('fps'),
      isEmpty,
    );
    expect(gamingValue(null, ' FPS'), '--');
  });

  test('singleton statistics and duration labels remain exact', () {
    final stats = GamingStatistics([
      {'fps': 45},
    ]);
    expect(stats.variance, 0);
    expect(stats.fifthPercentile, 45);
    expect(stats.above45, 100);
    expect(stats.coverage, 100);
    expect(gamingDuration(184000), '3m 4s');
    expect(gamingDuration(7200000), '2h 0m');
    expect(gamingValue(60), '60');
    expect(gamingValue(16.66, ' ms'), '16.7 ms');
  });

  test(
    'repository reports daemon failures without treating them as empty history',
    () async {
      final repository = GamingRepository(
        DaemonClient(_Transport((_) => 'ERR storage unavailable')),
      );
      await expectLater(repository.load(), throwsA(isA<StateError>()));
    },
  );

  for (final brightness in Brightness.values) {
    testWidgets('games and empty history fit narrow $brightness theme', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final transport = _Transport((_) => 'OK ${jsonEncode(_snapshot())}');
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(brightness: brightness),
          home: GamingScreen(client: DaemonClient(transport)),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Auto-start on target apps'), findsOneWidget);
      final switches = tester.widgetList<SwitchListTile>(
        find.byType(SwitchListTile),
      );
      expect(switches.map((s) => s.value), everyElement(isFalse));
      await tester.tap(find.text('History'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('No recorded sessions'),
        250,
        scrollable: find.byType(Scrollable).last,
      );
      expect(find.text('No recorded sessions'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets(
    'automatic recording saves config and refreshes native automation',
    (tester) async {
      var config = _config();
      final transport = _Transport((line) {
        if (line.startsWith('SET gaming.config ')) {
          config = jsonDecode(line.substring('SET gaming.config '.length));
          return 'OK {}';
        }
        return 'OK ${jsonEncode(_snapshot(config: config))}';
      });
      await tester.pumpWidget(
        MaterialApp(home: GamingScreen(client: DaemonClient(transport))),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(SwitchListTile, 'Auto-record all games'),
      );
      await tester.pumpAndSettle();
      expect(config, {
        'autoOverlay': false,
        'autoRecordAll': true,
        'games': {},
      });
      expect(calls.where((c) => c.method == 'refresh'), hasLength(1));
      expect(
        transport.sent.where(
          (s) => s.startsWith('SET ') && !s.startsWith('SET gaming.config '),
        ),
        isEmpty,
      );
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('per-game overlay choice persists independently of recording', (
    tester,
  ) async {
    var config = _config();
    final transport = _Transport((line) {
      if (line.startsWith('SET gaming.config ')) {
        config = jsonDecode(line.substring('SET gaming.config '.length));
        return 'OK {}';
      }
      return 'OK ${jsonEncode(_snapshot(config: config))}';
    });
    await tester.pumpWidget(
      MaterialApp(home: GamingScreen(client: DaemonClient(transport))),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.widgetWithText(FilterChip, 'Auto overlay'),
      200,
      scrollable: find
          .descendant(
            of: find.byKey(const ValueKey('gaming-app-list')),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.ensureVisible(find.widgetWithText(FilterChip, 'Auto overlay'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilterChip, 'Auto overlay'));
    await tester.pumpAndSettle();
    expect((config['games'] as Map)['com.game'], {
      'label': 'A long game title for responsive layouts',
      'overlay': true,
      'record': false,
    });
    await tester.tap(find.widgetWithText(FilterChip, 'Auto overlay'));
    await tester.pumpAndSettle();
    expect(config['games'], isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'analytics identifies estimates, gaps, and exports exact sessions',
    (tester) async {
      final session = _session(
        's1',
        samples: [
          {'tMs': 2000, 'fps': 60, 'cpuTempC': 40},
          {'tMs': 4000, 'fps': null, 'gpuTempC': null},
        ],
      );
      final transport = _Transport((_) => 'OK ${jsonEncode(session)}');
      await tester.pumpWidget(
        MaterialApp(
          home: GameAnalyticsScreen(
            repository: GamingRepository(DaemonClient(transport)),
            sessions: [GameSession(session)],
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('FPSGO scheduler estimates'), findsOneWidget);
      expect(find.text('50%'), findsOneWidget);
      await tester.tap(find.byTooltip('Export selected sessions'));
      await tester.pumpAndSettle();
      final export = calls.singleWhere((call) => call.method == 'export');
      final document = jsonDecode((export.arguments as Map)['json'] as String);
      expect(document['source'], 'fpsgo_scheduler');
      expect(document['sessions'], [session]);
      expect(document['note'], contains('not measured frame time'));
      await tester.scrollUntilVisible(
        find.text('Estimated frame interval'),
        300,
        scrollable: find.byType(Scrollable).last,
      );
      expect(
        find.textContaining('not a measured frame-time trace'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('gaming provider persists and locks while recording', (
    tester,
  ) async {
    var config = _config();
    Map<String, dynamic>? active;
    final transport = _Transport((line) {
      if (line.startsWith('SET gaming.config ')) {
        config = jsonDecode(line.substring('SET gaming.config '.length));
        return 'OK {}';
      }
      return 'OK ${jsonEncode(_snapshot(config: config, active: active))}';
    });
    await tester.pumpWidget(
      MaterialApp(home: GamingScreen(client: DaemonClient(transport))),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Scheduler (FPSGO)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Presentation (root)').last);
    await tester.pumpAndSettle();
    expect(config['fpsSource'], 'surfaceflinger_presentation');
    expect(calls.where((c) => c.method == 'refresh'), hasLength(1));
    active = {..._session('s1'), 'source': 'surfaceflinger_presentation'};
    await tester.tap(find.byTooltip('Refresh games'));
    await tester.pumpAndSettle();
    final field = tester.widget<DropdownButtonFormField<String>>(
      find.byKey(const ValueKey('gaming-source-surfaceflinger_presentation')),
    );
    expect(field.onChanged, isNull);
    expect(find.textContaining('SurfaceFlinger presentation'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'history filters providers before analytics and exports presentation identity',
    (tester) async {
      final scheduler = _session('scheduler');
      final presented = {
        ..._session(
          'presented',
          samples: [
            {'tMs': 2000, 'fps': 120.4, 'meanPresentIntervalMs': 8.3},
            {'tMs': 4000, 'fps': null, 'meanPresentIntervalMs': null},
          ],
        ),
        'source': 'surfaceflinger_presentation',
        'avgFps': 120.4,
      };
      final transport = _Transport(
        (line) =>
            'OK ${jsonEncode(line.startsWith('GET gaming.session ') ? presented : _snapshot(sessions: [scheduler, presented]))}',
      );
      await tester.pumpWidget(
        MaterialApp(
          home: GamingScreen(client: DaemonClient(transport), initialTab: 1),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('60'), findsWidgets);
      await tester.tap(find.text('FPSGO scheduler estimates'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('SurfaceFlinger presentation · root').last);
      await tester.pumpAndSettle();
      expect(find.text('120.4'), findsWidgets);
      await tester.scrollUntilVisible(
        find.text('View analytics'),
        200,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.ensureVisible(find.text('View analytics'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('View analytics'));
      await tester.pumpAndSettle();
      expect(transport.sent.where((s) => s.startsWith('GET gaming.session ')), [
        'GET gaming.session presented',
      ]);
      await tester.tap(find.byTooltip('Export selected sessions'));
      await tester.pumpAndSettle();
      final document = jsonDecode(
        (calls.singleWhere((c) => c.method == 'export').arguments
                as Map)['json']
            as String,
      );
      expect(document['source'], 'surfaceflinger_presentation');
      expect(document['sessions'], [presented]);
      await tester.scrollUntilVisible(
        find.text('Mean presentation interval'),
        300,
        scrollable: find.byType(Scrollable).last,
      );
      expect(find.textContaining('not rendering time'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'history deletion requires confirmation and preserves active recording',
    (tester) async {
      final transport = _Transport(
        (line) => line.startsWith('ACTION ')
            ? 'OK {}'
            : 'OK ${jsonEncode(_snapshot(sessions: [_session('s1')]))}',
      );
      await tester.pumpWidget(
        MaterialApp(
          home: GamingScreen(client: DaemonClient(transport), initialTab: 1),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Clear all history'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Active recording is preserved'),
        findsOneWidget,
      );
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(
        transport.sent.where((line) => line.startsWith('ACTION gaming.clear')),
        isEmpty,
      );
      await tester.tap(find.text('Clear all history'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      expect(transport.sent, contains('ACTION gaming.clear'));
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
