import 'dart:async';
import 'dart:convert';

import 'package:dash_manager/main.dart';
import 'package:dash_manager/src/android_daemon_transport.dart';
import 'package:dash_manager/src/controller.dart';
import 'package:dash_manager/src/daemon_client.dart';
import 'package:dash_manager/src/overlay_preference.dart';
import 'package:dash_manager/src/screens/diagnostics_screen.dart';
import 'package:dash_manager/src/screens/overlay_card.dart';
import 'package:dash_manager/src/screens/system_screen.dart';
import 'package:dash_manager/src/ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _daemon = MethodChannel('dash_manager/daemon');

Map<String, dynamic> _settings({
  int swappiness = 100,
  int brightness = 128,
  int minHz = 338000000,
  int maxHz = 1612000000,
  String? activeApp,
  List<String> owned = const [],
}) => {
  'swappiness': swappiness,
  'brightness': brightness,
  'gpu': {'minHz': minHz, 'maxHz': maxHz},
  'fpsgo': 1,
  'gpuGovernor': 'simple_ondemand',
  'ufsScheduler': 'none',
  'owned': owned,
  'activeApp': activeApp,
};

Map<String, dynamic> _cpu() => {
  'coresOnline': [true, true, true, true, true, true, true],
  'clusters': {
    '0': {
      'minKHz': 339000,
      'maxKHz': 2400000,
      'curKHz': 339000,
      'frequencies': [2400000, 1800000, 1200000, 339000],
      'governor': 'sugov_ext',
      'governors': ['sugov_ext', 'performance'],
    },
    '4': {
      'minKHz': 622000,
      'maxKHz': 3300000,
      'curKHz': 622000,
      'frequencies': [3300000, 2200000, 1500000, 622000],
      'governor': 'sugov_ext',
      'governors': ['sugov_ext', 'performance'],
    },
    '7': {
      'minKHz': 798000,
      'maxKHz': 3730000,
      'curKHz': 798000,
      'frequencies': [3730000, 2800000, 1900000, 798000],
      'governor': 'sugov_ext',
      'governors': ['sugov_ext', 'performance', 'powersave'],
    },
  },
};

Map<String, dynamic> _memory() => {
  'swappiness': 100,
  'zramSize': 12884901888,
  'zramAlgorithm': 'lz4',
  'zramAlgorithms': ['lzo', 'lz4', 'zstd'],
  'dvfsSteps': [9594000000, 6370000000, 2067000000, 754000000],
  'dvfs': [754000000, 9594000000],
};

Map<String, dynamic> _ufs() => {
  'schedulers': ['none', 'mq-deadline', 'kyber', 'bfq', 'cpq'],
  'active': 'none',
  'devices': {'sda': 'none', 'sdb': 'none', 'sdc': 'cpq'},
};

Map<String, dynamic> _charging() => {
  'supported': true,
  'fccUA': 22000000,
  'profile': 90,
  'capacity': 72,
  'bypassSupported': true,
  'bypassActive': false,
  'currentUA': -150000,
  'voltageUV': 4429000,
  'status': 'Charging',
  'temperatureC': 32.5,
  'chargeLimitSupported': true,
  'chargeLimit': 0,
};

Map<String, dynamic> _gpuDetail() => {
  'minHz': 338000000,
  'maxHz': 1612000000,
  'ladderHz': [1612000000, 1300000000, 988000000, 676000000, 338000000],
  'governor': 'simple_ondemand',
  'governors': ['simple_ondemand', 'performance', 'powersave'],
};

Map<String, dynamic> _touch() => {
  'supported': true,
  'halAvailable': true,
  'rate': 120,
  'panelRate': 120,
  'boost': true,
  'rates': [120, 240, 1000],
  'resampled': false,
  'resamplerReady': 0,
  'resamplerError': 0,
  'attachment': 0,
  'physicalFrames': 0,
  'injectedFrames': 0,
};

Map<String, dynamic> _selftest() => {
  'device': 'dash',
  'gpuLadderSteps': 6,
  'cpuPolicies': 3,
  'backlightMaxRaw': 4094,
  'checks': [
    {'name': 'daemon', 'state': 'ok', 'detail': 'version 2, pid 42'},
    {
      'name': 'charging',
      'state': 'ok',
      'detail': '/sys/class/.../constant_charge_current',
    },
    {'name': 'charge-limit', 'state': 'ok', 'detail': 'limit 0'},
  ],
  'summary': {'ok': 3, 'drift': 0, 'unsupported': 0, 'idle': 0, 'other': 0},
};

Map<String, dynamic> _displayStudio() => {
  'supported': true,
  'colorModes': [-1, 0, 1, 2],
  'temperatures': [-1, 1, 2, 3],
  'expertDefaults': [255, 255, 255, 0, 0, 0, 50, 262],
  'expertBounds': {
    '1': [0, 255],
    '5': [-40, 50],
  },
  'brightness': 128,
};

Map<String, dynamic> _resolution() => {
  'nativeWidth': 1280,
  'nativeHeight': 2772,
  'nativeDensity': 520,
  'width': 1280,
  'height': 2772,
  'density': 520,
  'overridden': false,
  'peakHzX10': 1200,
  'rates': [30, 60, 90, 120],
  'refresh': 120,
};

Map<String, dynamic> _systemColors() => {
  'supported': true,
  'seed': 0x6750a4,
  'source': 'home_wallpaper',
  'style': 'TONAL_SPOT',
  'styles': [
    'TONAL_SPOT',
    'VIBRANT',
    'EXPRESSIVE',
    'SPRITZ',
    'RAINBOW',
    'FRUIT_SALAD',
    'MONOCHROMATIC',
  ],
  'contrast': 0.0,
  'raw': '{}',
};

Map<String, dynamic> _diagnostics() => {
  'hottestC': 42,
  'hottestName': 'soc',
  'memTotalKB': 16000000,
  'memAvailableKB': 8000000,
  'batteryCapacity': 72,
  'kernel': '6.6.118-android15',
  'touchRate': 120,
  'thermalZones': [
    {'name': 'thermal_zone0', 'type': 'soc', 'celsius': 42},
  ],
  'log': [
    {'area': 'control', 'level': 'error', 'code': 'request', 'message': 'x'},
  ],
};

Map<String, dynamic> _zram() => {
  'sizeMB': 12288,
  'algorithms': ['lzo', 'lz4', 'zstd'],
  'algorithm': 'lz4',
  'swapActive': true,
  'usedMB': 512,
  'swappiness': 100,
  'compactionSupported': true,
};

Map<String, dynamic> _fps() => {
  'ceiling': 120,
  'measurement': {
    'source': 'fpsgo_scheduler',
    'status': 'available',
    'package': 'com.game',
    'fps': 60,
    'readAtUnixMs': DateTime.now().millisecondsSinceEpoch,
    'frameTimestampAvailable': false,
  },
  'layers': [
    {'name': 'com.game/com.game.MainActivity', 'fps': 60, 'targetFps': 120},
    {'name': 'ndroid.systemui', 'fps': 118, 'targetFps': 120},
  ],
  'processes': [
    {'pid': 4321, 'percent': 76},
  ],
  'gpuLoadPercent': 43,
};

Map<String, dynamic> _metrics() => {
  'cpuPercent': 37,
  'load1': 2.5,
  'threads': 900,
  'clusters': [
    {'policy': 0, 'curKHz': 1200000},
    {'policy': 4, 'curKHz': 2000000},
    {'policy': 7, 'curKHz': 2800000},
  ],
  'gpuHz': 754000000,
  'gpuLoadPercent': 21,
  'memTotalKB': 11076424,
  'memAvailableKB': 3048508,
  'memUsedPercent': 72,
  'zramMB': 2048,
  'batteryPercent': 72,
  'batteryTempC': 33.5,
  'batteryStatus': 'Charging',
  'hottestC': 42,
  'hottestName': 'soc',
};

Map<String, dynamic> _thermal() => {
  'supported': true,
  'guardC': 0,
  'limited': false,
  'hottestC': 42,
  'limits': 'cpu0 -1\ncpu4 -1\ncpu7 -1',
};

void mockDaemon({
  Map<String, dynamic> settings = const {},
  Map<String, dynamic> profiles = const {},
  List<String>? sent,
  String Function(String line)? override,
}) {
  final defaults = <String, String>{
    'GET settings': 'OK ${jsonEncode(_settings()..addAll(settings))}',
    'GET cpu': 'OK ${jsonEncode(_cpu())}',
    'GET memory': 'OK ${jsonEncode(_memory())}',
    'GET app.profiles': 'OK ${jsonEncode({'profiles': profiles})}',
    'GET ufs': 'OK ${jsonEncode(_ufs())}',
    'GET gpu': 'OK ${jsonEncode(_gpuDetail())}',
    'GET charging': 'OK ${jsonEncode(_charging())}',
    'SET charge.limit 80': 'OK {"limit":80}',
    'SET charge.limit 0': 'OK {"limit":0}',
    'GET touch': 'OK ${jsonEncode(_touch())}',
    'GET display.studio': 'OK ${jsonEncode(_displayStudio())}',
    'GET resolution': 'OK ${jsonEncode(_resolution())}',
    'GET zram': 'OK ${jsonEncode(_zram())}',
    'GET system.colors': 'OK ${jsonEncode(_systemColors())}',
    'GET thermal': 'OK ${jsonEncode(_thermal())}',
    'GET diagnostics': 'OK ${jsonEncode(_diagnostics())}',
    'GET daemon': 'OK {"device":"dash","version":"2"}',
    'GET fps': 'OK ${jsonEncode(_fps())}',
    'GET metrics': 'OK ${jsonEncode(_metrics())}',
    'ACTION diagnostics.clear': 'OK {"cleared": true}',
  };
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(_daemon, (call) async {
        final line = call.arguments['line'] as String;
        if (sent case final List<String> log) {
          log.add(line);
        }
        final custom = override?.call(line);
        if (custom != null && custom.isNotEmpty) return custom;
        return defaults[line] ?? 'ERR unexpected $line';
      });
}

Future<void> pumpApp(WidgetTester tester, DashController controller) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: dashTheme(),
      home: DashManagerApp(controller: controller),
    ),
  );
  await tester.pumpAndSettle();
}

const _prefs = MethodChannel('dash_manager/prefs');

Future<Map<String, String>> mockPrefs(
  WidgetTester tester, {
  String? saved,
}) async {
  final store = <String, String>{'theme_mode': ?saved};
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(_prefs, (
    call,
  ) async {
    final args = call.arguments as Map;
    final key = args['key'] as String;
    if (call.method == 'get') return store[key];
    if (call.method == 'set') {
      final value = args['value'] as String?;
      if (value == null) {
        store.remove(key);
      } else {
        store[key] = value;
      }
      return null;
    }
    return null;
  });
  return store;
}

const _overlay = MethodChannel('dash_manager/overlay');

/// A fake overlay channel: [canDraw] decides whether the permission exists,
/// and the calls it receives are recorded in the returned map. When
/// [configOut] is given, the last saved config map is copied into it.
Future<List<String>> mockOverlay(
  WidgetTester tester, {
  bool canDraw = true,
  Map<String, Object?>? configOut,
}) async {
  var enabled = false;
  var running = false;
  var windowAttached = false;
  var hidden = false;
  var metrics = <String>{'fps', 'cpu'};
  var config = const OverlayConfig().toMap();
  final calls = <String>[];
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(_overlay, (
    call,
  ) async {
    calls.add(call.method);
    switch (call.method) {
      case 'status':
        return {
          'canDraw': canDraw,
          'enabled': enabled,
          'running': running,
          'windowAttached': windowAttached,
          'hidden': hidden,
          'metrics': metrics.toList(),
          'config': config,
        };
      case 'start':
        if (!canDraw) return false;
        enabled = true;
        running = true;
        windowAttached = true;
        return true;
      case 'stop':
        enabled = false;
        running = false;
        windowAttached = false;
        return true;
      case 'visible':
        hidden = !((call.arguments as Map)['visible'] as bool);
        return !hidden;
      case 'config':
        config = ((call.arguments as Map)['config'] as Map)
            .cast<String, Object?>();
        configOut
          ?..clear()
          ..addAll(config);
        metrics = (config['metrics'] as List).cast<String>().toSet();
        return config;
      case 'metrics':
        metrics = (call.arguments as Map)['metrics'].map((v) => '$v').toSet();
        return metrics.toList();
      case 'permission':
        return null;
    }
    return null;
  });
  return calls;
}

DashController makeController() =>
    DashController(DaemonClient(AndroidDaemonTransport(_daemon)));

void main() {
  for (final format in ['JSON', 'base64', 'prefixed', 'wrapped']) {
    testWidgets('profile export imports losslessly as $format', (tester) async {
      final original = <String, dynamic>{
        'profiles': {
          'com.game': {
            'enabled': false,
            'gpu_range': [338000000, 988000000],
            'cpu': {
              '0': {
                'governor': 'performance',
                'range': [339000, 1800000],
              },
            },
            'display_expert': {
              'gamut': 1,
              'channels': [200, 210, 220],
            },
            'resolution': {'width': 1280, 'height': 2772, 'density': 452},
            'zram': {'size_mb': 4096, 'algorithm': 'lz4'},
          },
        },
        'presets': {
          'balanced': {'enabled': true, 'swappiness': 60},
        },
      };
      var stored = original;
      final sent = <String>[];
      mockDaemon(
        sent: sent,
        override: (line) {
          if (line == 'GET app.profiles') return 'OK ${jsonEncode(stored)}';
          const prefix = 'SET app.profiles.import base64:';
          if (line.startsWith(prefix)) {
            expect(line, isNot(contains('\n')));
            stored =
                jsonDecode(
                      utf8.decode(base64Decode(line.substring(prefix.length))),
                    )
                    as Map<String, dynamic>;
            return 'OK {"profiles":1,"presets":1}';
          }
          return '';
        },
      );
      final controller = makeController();
      await pumpApp(tester, controller);
      await tester.tap(find.text('Per-App'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byTooltip('Export profiles'),
        180,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.byTooltip('Export profiles'));
      await tester.pumpAndSettle();
      final exported = tester
          .widget<SelectableText>(find.byType(SelectableText))
          .data!;
      expect(jsonDecode(exported), original);
      expect(exported, contains('\n'));
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      stored = {
        'profiles': <String, dynamic>{},
        'presets': <String, dynamic>{},
      };
      await controller.refresh();
      await tester.pumpAndSettle();
      expect(controller.profiles, isEmpty);
      final encoded = base64Encode(utf8.encode(exported));
      final input = switch (format) {
        'JSON' => exported,
        'base64' => encoded,
        'prefixed' => 'base64:$encoded',
        _ => 'base64:\n${encoded.substring(0, 20)}\n${encoded.substring(20)}',
      };
      await tester.tap(find.byTooltip('Import profiles'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(TextField),
        ),
        input,
      );
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Import'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(stored, original);
      expect(controller.profiles, original['profiles']);
      expect(controller.presets, original['presets']);
      expect(
        sent.where((line) => line.startsWith('SET app.profiles.import ')),
        hasLength(1),
      );
      expect(sent.where((line) => line.startsWith('ACTION ')), isEmpty);
      expect(tester.takeException(), isNull);
      controller.dispose();
    });
  }

  test('invalid profile documents never reach the daemon', () async {
    final sent = <String>[];
    mockDaemon(sent: sent);
    final controller = makeController();
    for (final document in [
      '',
      '{',
      'not base64',
      'base64:e30=',
      '{"profiles":[]}',
    ]) {
      expect(await controller.importProfiles(document), isFalse);
      expect(controller.error, startsWith('Invalid profiles document:'));
    }
    expect(sent, isEmpty);
    controller.dispose();
  });

  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('navigation adapts without losing the selected tab', (
    tester,
  ) async {
    mockDaemon();
    final controller = makeController();
    addTearDown(controller.dispose);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(400, 900);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await pumpApp(tester, controller);
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.byType(NavigationRail), findsNothing);
    await tester.tap(find.text('Settings').last);
    await tester.pumpAndSettle();
    expect(
      tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
      4,
    );
    final bar = tester.getRect(find.byType(NavigationBar));
    final stack = tester.getRect(find.byType(IndexedStack).first);
    expect(stack.bottom, lessThanOrEqualTo(bar.top));
    tester.view.physicalSize = const Size(1000, 900);
    await tester.pumpAndSettle();
    expect(find.byType(NavigationBar), findsNothing);
    expect(
      tester.widget<NavigationRail>(find.byType(NavigationRail)).selectedIndex,
      4,
    );
    tester.view.physicalSize = const Size(400, 900);
    await tester.pumpAndSettle();
    expect(
      tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
      4,
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('overview shows live daemon state', (tester) async {
    mockDaemon(settings: {'brightness': 200, 'activeApp': 'com.game'});
    final controller = makeController();
    await pumpApp(tester, controller);

    expect(find.text('Dash Manager'), findsOneWidget);
    expect(find.text('Connected'), findsOneWidget);
    expect(find.text('com.game'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Brightness'), 250);
    expect(find.textContaining('200'), findsWidgets);
    expect(find.text('lz4'), findsOneWidget);
    controller.dispose();
  });

  testWidgets('one owned control can be released from the overview', (
    tester,
  ) async {
    final sent = <String>[];
    mockDaemon(
      sent: sent,
      settings: {
        'owned': ['fpsgo', 'swappiness'],
        'entries': [
          {
            'control': 'fpsgo',
            'owner': 'global',
            'original': '1',
            'applied': {'enabled': true},
          },
          {
            'control': 'swappiness',
            'owner': 'app',
            'original': '100',
            'applied': {'value': 60},
          },
        ],
      },
    );
    final controller = makeController();
    await pumpApp(tester, controller);

    await tester.scrollUntilVisible(find.text('fpsgo (global)'), 250);
    expect(find.text('fpsgo (global)'), findsOneWidget);
    expect(find.text('swappiness (app)'), findsOneWidget);
    await tester.ensureVisible(find.byTooltip('Release fpsgo'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Release fpsgo'));
    await tester.pumpAndSettle();
    expect(sent, contains('ACTION release fpsgo'));
    controller.dispose();
  });

  testWidgets('daemon errors are surfaced in the UI', (tester) async {
    mockDaemon(
      override: (line) =>
          line.startsWith('GET') ? 'ERR daemon offline' : 'OK {}',
    );
    final controller = makeController();
    await pumpApp(tester, controller);

    expect(find.text('daemon offline'), findsOneWidget);
    controller.dispose();
  });

  testWidgets('per-app tab lists stored profiles and saves an update', (
    tester,
  ) async {
    final sent = <String>[];
    mockDaemon(
      sent: sent,
      profiles: {
        'com.game': {
          'enabled': true,
          'gpu': 2,
          'swappiness': 60,
          'memory_dvfs': [754000000, 6370000000],
          'display_expert': {
            'gamut': 1,
            'channels': [255, 240, 230],
          },
          'resolution': {'width': 1080, 'height': 2340, 'density': 420},
          'zram': {'size_mb': 4096, 'algorithm': 'lz4'},
          'cpu': {
            '99': {
              'governor': 'powersave',
              'range': [300000, 900000],
            },
          },
        },
      },
    );
    final controller = makeController();
    await pumpApp(tester, controller);

    await tester.tap(find.text('Per-App'));
    await tester.pumpAndSettle();
    expect(find.text('com.game'), findsWidgets);
    expect(find.textContaining('Swappiness 60'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('Edit'),
      180,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();
    expect(find.text('Edit com.game'), findsOneWidget);

    await tester.tap(find.text('Save Profile'));
    await tester.pumpAndSettle();

    final profileWrite = sent.where(
      (line) => line.startsWith('SET app.profile '),
    );
    expect(profileWrite, hasLength(1));
    final payload =
        jsonDecode(profileWrite.first.substring('SET app.profile '.length))
            as Map<String, dynamic>;
    expect(payload['package'], 'com.game');
    expect((payload['profile'] as Map<String, dynamic>)['gpu'], 2);
    expect((payload['profile'] as Map<String, dynamic>)['swappiness'], 60);
    expect((payload['profile'] as Map<String, dynamic>)['memory_dvfs'], [
      754000000,
      6370000000,
    ]);
    expect((payload['profile'] as Map<String, dynamic>)['display_expert'], {
      'gamut': 1,
      'channels': [255, 240, 230],
    });
    expect((payload['profile'] as Map<String, dynamic>)['resolution'], {
      'width': 1080,
      'height': 2340,
      'density': 420,
    });
    expect((payload['profile'] as Map<String, dynamic>)['zram'], {
      'size_mb': 4096,
      'algorithm': 'lz4',
    });
    expect((payload['profile'] as Map<String, dynamic>)['cpu']['99'], {
      'governor': 'powersave',
      'range': [300000, 900000],
    });
    expect(
      sent.where((line) => line.startsWith('ACTION app.foreground ')),
      isEmpty,
    );
    controller.dispose();
  });

  testWidgets(
    'app picker shows loading errors empty and filtered states without writes',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 1800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      const apps = MethodChannel('dash_manager/apps');
      final pending = Completer<List<Map<String, String>>>();
      var lists = 0;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(apps, (
        call,
      ) async {
        if (call.method == 'list') {
          lists++;
          if (lists == 1) return pending.future;
          if (lists == 2) return <Map<String, String>>[];
          return [
            {'package': 'com.game', 'label': 'Game name'},
          ];
        }
        return null;
      });
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          apps,
          null,
        ),
      );
      final sent = <String>[];
      mockDaemon(sent: sent);
      final controller = makeController();
      await pumpApp(tester, controller);
      await tester.tap(find.text('Per-App'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Add'));
      await tester.tap(find.text('Add'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Choose installed app'));
      await tester.pump();
      expect(find.text('Loading apps…'), findsOneWidget);
      expect(
        tester
            .widget<TextButton>(
              find.widgetWithText(TextButton, 'Loading apps…'),
            )
            .onPressed,
        isNull,
      );
      pending.completeError(PlatformException(code: 'denied'));
      await tester.pumpAndSettle();
      expect(
        find.text('Installed apps unavailable. Try again.'),
        findsOneWidget,
      );
      await tester.tap(find.text('Choose installed app'));
      await tester.pumpAndSettle();
      expect(find.text('No installed apps available'), findsOneWidget);
      expect(find.text('Installed apps unavailable. Try again.'), findsNothing);
      await tester.tap(find.byIcon(Icons.arrow_back));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Choose installed app'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, 'no-match');
      await tester.pumpAndSettle();
      expect(find.text('No matching apps'), findsOneWidget);
      await tester.enterText(find.byType(TextField).last, 'GAME NAME');
      await tester.pumpAndSettle();
      expect(find.widgetWithText(ListTile, 'Game name'), findsOneWidget);
      await tester.tap(find.widgetWithText(ListTile, 'Game name'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<TextField>(find.widgetWithText(TextField, 'Package'))
            .controller!
            .text,
        'com.game',
      );
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(
        sent.where(
          (line) =>
              line.startsWith('SET ') ||
              line.startsWith('ACTION app.foreground'),
        ),
        isEmpty,
      );
      expect(tester.takeException(), isNull);
      controller.dispose();
    },
  );

  testWidgets('profile search and sort preserve state without kernel writes', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(800, 1800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final sent = <String>[];
    mockDaemon(
      sent: sent,
      profiles: {
        'com.z': {'enabled': true},
        'com.a': {'enabled': false},
        'com.m': <String, dynamic>{},
      },
    );
    final controller = makeController();
    await pumpApp(tester, controller);
    await tester.tap(find.text('Per-App'));
    await tester.pumpAndSettle();
    double position(String package) =>
        tester.getTopLeft(find.byKey(ValueKey(package))).dy;
    expect(position('com.a'), lessThan(position('com.m')));
    expect(position('com.m'), lessThan(position('com.z')));
    await tester.tap(find.byTooltip('Sort profiles'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.widgetWithText(CheckedPopupMenuItem<bool>, 'Enabled first'),
    );
    await tester.pumpAndSettle();
    expect(position('com.m'), lessThan(position('com.z')));
    expect(position('com.z'), lessThan(position('com.a')));
    await tester.enterText(
      find.widgetWithText(TextField, 'Search profiles'),
      ' COM.Z ',
    );
    await tester.pumpAndSettle();
    expect(find.text('Profiles (1/3)'), findsOneWidget);
    expect(find.byKey(const ValueKey('com.a')), findsNothing);
    expect(find.byKey(const ValueKey('com.z')), findsOneWidget);
    await tester.tap(find.text('Overview'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Per-App'));
    await tester.pumpAndSettle();
    expect(find.text('Profiles (1/3)'), findsOneWidget);
    await controller.refresh();
    await tester.pumpAndSettle();
    expect(find.text('Profiles (1/3)'), findsOneWidget);
    await tester.enterText(
      find.widgetWithText(TextField, 'Search profiles'),
      'missing',
    );
    await tester.pumpAndSettle();
    expect(find.text('No matching profiles'), findsOneWidget);
    expect(find.text('No profiles yet'), findsNothing);
    await tester.tap(find.byTooltip('Clear profile search'));
    await tester.pumpAndSettle();
    expect(find.text('Profiles (3)'), findsOneWidget);
    expect(position('com.z'), lessThan(position('com.a')));
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Sort profiles'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.widgetWithText(CheckedPopupMenuItem<bool>, 'Package A–Z'),
    );
    await tester.pumpAndSettle();
    expect(position('com.a'), lessThan(position('com.m')));
    expect(
      sent.where(
        (line) => line.startsWith('SET ') || line.startsWith('ACTION '),
      ),
      isEmpty,
    );
    await tester.binding.setSurfaceSize(const Size(320, 1800));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    controller.dispose();
  });

  testWidgets(
    'duplicate uses app picker and preserves settings without overwriting profiles',
    (tester) async {
      const apps = MethodChannel('dash_manager/apps');
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        apps,
        (call) async => switch (call.method) {
          'list' => [
            {'package': 'com.new', 'label': 'New Game'},
          ],
          'detectionStatus' => {'enabled': false, 'connected': false},
          _ => null,
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          apps,
          null,
        ),
      );
      final sent = <String>[];
      final original = <String, dynamic>{
        'enabled': false,
        'gpu': 2,
        'swappiness': 60,
        'display_expert': {
          'gamut': 1,
          'channels': [255, 240, 230],
        },
        'resolution': {'width': 1080, 'height': 2340, 'density': 420},
        'zram': {'size_mb': 4096, 'algorithm': 'lz4'},
        'cpu': {
          '99': {
            'governor': 'powersave',
            'range': [300000, 900000],
          },
        },
      };
      mockDaemon(sent: sent, profiles: {'com.game': original});
      final controller = makeController();
      await pumpApp(tester, controller);
      await tester.tap(find.text('Per-App'));
      await tester.pumpAndSettle();
      Future<void> duplicate() async {
        await tester.scrollUntilVisible(
          find.byTooltip('Duplicate profile'),
          180,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Duplicate profile'));
        await tester.pumpAndSettle();
      }

      await duplicate();
      expect(find.text('Duplicate profile'), findsOneWidget);
      expect(find.textContaining('Copied from com.game'), findsOneWidget);
      expect(
        tester.widget<TextField>(find.byType(TextField).first).controller!.text,
        isEmpty,
      );
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(sent.where((line) => line.startsWith('SET ')), isEmpty);
      await duplicate();
      await tester.tap(find.text('Save Profile'));
      await tester.pumpAndSettle();
      expect(find.text('Enter a package name with no spaces'), findsOneWidget);
      await tester.enterText(find.byType(TextField).first, 'com.game');
      await tester.tap(find.text('Save Profile'));
      await tester.pumpAndSettle();
      expect(find.textContaining('A profile already exists'), findsOneWidget);
      expect(sent.where((line) => line.startsWith('SET ')), isEmpty);
      await tester.ensureVisible(find.text('Choose installed app'));
      await tester.tap(find.text('Choose installed app'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'New Game');
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ListTile, 'New Game'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(find.byType(TextField).first).controller!.text,
        'com.new',
      );
      await tester.tap(find.text('Save Profile'));
      await tester.pumpAndSettle();
      final writes = sent.where((line) => line.startsWith('SET app.profile '));
      expect(writes, hasLength(1));
      final payload =
          jsonDecode(writes.single.substring('SET app.profile '.length))
              as Map<String, dynamic>;
      expect(payload['package'], 'com.new');
      expect(payload['profile'], original);
      expect(controller.profiles['com.game'], original);
      expect(
        sent.where((line) => line.startsWith('ACTION app.foreground ')),
        isEmpty,
      );
      controller.dispose();
    },
  );

  for (final (name, gpuMax, cpuMax) in [
    ('Balanced', 988000000, 1800000),
    ('Performance', 1612000000, 2400000),
    ('Battery Friendly', 676000000, 1200000),
  ]) {
    testWidgets(
      '$name preset previews and stages published ranges without losing other overrides',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(800, 1800));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final original = <String, dynamic>{
          'enabled': false,
          'gpu': 2,
          'gpu_governor': 'simple_ondemand',
          'memory_dvfs': [754000000, 6370000000],
          'swappiness': 60,
          'display_expert': {
            'gamut': 1,
            'channels': [255, 240, 230],
          },
          'resolution': {'width': 1080, 'height': 2340, 'density': 420},
          'zram': {'size_mb': 4096, 'algorithm': 'lz4'},
          'cpu': {
            '11': {
              'governor': 'sugov_ext',
              'range': [339000, 2400000],
            },
            '99': {
              'governor': 'powersave',
              'range': [300000, 900000],
            },
          },
        };
        final sent = <String>[];
        mockDaemon(
          sent: sent,
          profiles: {'com.game': original},
          override: (line) => line == 'GET cpu'
              ? 'OK ${jsonEncode({
                  'clusters': {'11': (_cpu()['clusters'] as Map)['0']},
                })}'
              : '',
        );
        final controller = makeController();
        await pumpApp(tester, controller);
        await tester.tap(find.text('Per-App'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Edit'));
        await tester.tap(find.text('Edit'));
        await tester.pumpAndSettle();
        Future<void> preview(String label) async {
          await tester.ensureVisible(
            find.byTooltip('Preview frequency preset'),
          );
          await tester.tap(find.byTooltip('Preview frequency preset'));
          await tester.pumpAndSettle();
          await tester.tap(find.text(label));
          await tester.pumpAndSettle();
        }

        await preview('Custom');
        expect(
          find.textContaining('Custom keeps your current draft'),
          findsOneWidget,
        );
        expect(find.text('Use in draft'), findsNothing);
        await tester.tap(find.text('Close'));
        await tester.pumpAndSettle();
        await preview(name);
        expect(find.text('$name preview'), findsOneWidget);
        expect(find.text('CPU policy11'), findsOneWidget);
        expect(
          find.textContaining('GPU profile override will be removed.'),
          findsOneWidget,
        );
        expect(
          sent.where(
            (line) => line.startsWith('SET ') || line.startsWith('ACTION '),
          ),
          isEmpty,
        );
        await tester.tap(
          find.descendant(
            of: find.byType(AlertDialog),
            matching: find.text('Cancel'),
          ),
        );
        await tester.pumpAndSettle();
        final gpuToggle = tester.widget<SwitchListTile>(
          find.widgetWithText(SwitchListTile, 'GPU profile'),
        );
        expect(gpuToggle.value, isTrue);
        await preview(name);
        await tester.tap(find.text('Use in draft'));
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<SwitchListTile>(
                find.widgetWithText(SwitchListTile, 'GPU profile'),
              )
              .value,
          isFalse,
        );
        expect(
          sent.where(
            (line) => line.startsWith('SET ') || line.startsWith('ACTION '),
          ),
          isEmpty,
        );
        await tester.tap(find.text('Save Profile'));
        await tester.pumpAndSettle();
        final writes = sent.where(
          (line) => line.startsWith('SET app.profile '),
        );
        expect(writes, hasLength(1));
        final payload =
            jsonDecode(writes.single.substring('SET app.profile '.length))
                as Map;
        final expected = {...original}..remove('gpu');
        expected['gpu_range'] = [338000000, gpuMax];
        expected['cpu'] = {
          '11': {
            'governor': 'sugov_ext',
            'range': [339000, cpuMax],
          },
          '99': (original['cpu'] as Map)['99'],
        };
        expect(payload['profile'], expected);
        expect(controller.profiles['com.game'], original);
        expect(sent.where((line) => line.startsWith('ACTION ')), isEmpty);
        controller.dispose();
      },
    );
  }

  testWidgets(
    'preset preview skips missing frequency tables and disables staging when all are absent',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 1800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final sent = <String>[];
      mockDaemon(
        sent: sent,
        override: (line) => switch (line) {
          'GET cpu' =>
            'OK ${jsonEncode({
              'clusters': {
                '12': {
                  'frequencies': [0, -1],
                },
              },
            })}',
          'GET gpu' => 'OK {"ladderHz":[]}',
          _ => '',
        },
      );
      final controller = makeController();
      await pumpApp(tester, controller);
      await tester.tap(find.text('Per-App'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Add'));
      await tester.tap(find.text('Add'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byTooltip('Preview frequency preset'));
      await tester.tap(find.byTooltip('Preview frequency preset'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Balanced'));
      await tester.pumpAndSettle();
      expect(find.text('CPU policy12'), findsOneWidget);
      expect(
        find.textContaining('Skipped: frequency steps unavailable.'),
        findsNWidgets(2),
      );
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Use in draft'),
            )
            .onPressed,
        isNull,
      );
      expect(
        sent.where(
          (line) => line.startsWith('SET ') || line.startsWith('ACTION '),
        ),
        isEmpty,
      );
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('Cancel'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      controller.dispose();
    },
  );

  testWidgets('import dialog fits a small screen with keyboard', (
    tester,
  ) async {
    mockDaemon();
    final controller = makeController();
    await pumpApp(tester, controller);
    await tester.tap(find.text('Per-App'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byTooltip('Import profiles'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Import profiles'));
    await tester.pumpAndSettle();
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 640);
    tester.view.viewInsets = const FakeViewPadding(bottom: 280);
    addTearDown(tester.view.reset);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Cancel').hitTestable(), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    controller.dispose();
  });

  for (final entry in <String, Map<String, dynamic>>{
    'Touch report rate': {'touch': 480},
    'Refresh rate': {'refresh': 144},
    'Memory DVFS range': {
      'memory_dvfs': [754000000, 9990000000],
    },
    'GPU range': {
      'gpu_range': [338000000, 999000000],
    },
    'CPU policy0 range': {
      'cpu': {
        '0': {
          'range': [1800000, 339000],
        },
      },
    },
    'GPU governor': {'gpu_governor': 'retired'},
    'UFS scheduler': {'ufs_scheduler': 'retired'},
    'CPU policy0 governor': {
      'cpu': {
        '0': {'governor': 'retired'},
      },
    },
  }.entries) {
    testWidgets('profile rejects unsupported ${entry.key} before any write', (
      tester,
    ) async {
      final sent = <String>[];
      mockDaemon(
        sent: sent,
        profiles: {
          'com.game': {'enabled': true, ...entry.value},
        },
      );
      final controller = makeController();
      await pumpApp(tester, controller);
      await tester.tap(find.text('Per-App'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Edit'),
        180,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save Profile'));
      await tester.pumpAndSettle();
      expect(
        find
            .text('Select a supported ${entry.key} or disable its override')
            .hitTestable(),
        findsOneWidget,
      );
      await tester.tap(find.text('Save as preset'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(
        sent.where(
          (line) =>
              line.startsWith('SET app.profile ') ||
              line.startsWith('ACTION preset.save '),
        ),
        isEmpty,
      );
      expect(tester.takeException(), isNull);
      final override = find.widgetWithText(SwitchListTile, switch (entry.key) {
        'UFS scheduler' => 'UFS I/O scheduler',
        'Memory DVFS range' => 'Memory DVFS',
        _ => entry.key,
      });
      await tester.ensureVisible(override);
      await tester.pumpAndSettle();
      await tester.tap(override);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save Profile'));
      await tester.pumpAndSettle();
      final write = sent.singleWhere(
        (line) => line.startsWith('SET app.profile '),
      );
      expect(
        jsonDecode(write.substring('SET app.profile '.length))['profile'],
        {'enabled': true},
      );
      controller.dispose();
    });
  }

  for (final existing in [false, true]) {
    testWidgets('profile uses published touch and refresh rates: $existing', (
      tester,
    ) async {
      final sent = <String>[];
      mockDaemon(
        sent: sent,
        profiles: existing
            ? {
                'com.game': {'enabled': true, 'touch': 165, 'refresh': 48},
              }
            : {},
        override: (line) => switch (line) {
          'GET touch' =>
            'OK ${jsonEncode({
              ..._touch(),
              'rates': [165, 75, 75, 0],
            })}',
          'GET resolution' =>
            'OK ${jsonEncode({
              ..._resolution(),
              'rates': [144, 48, 48, -1],
            })}',
          _ => '',
        },
      );
      final controller = makeController();
      await pumpApp(tester, controller);
      await tester.tap(find.text('Per-App'));
      await tester.pumpAndSettle();
      final action = find.text(existing ? 'Edit' : 'Add');
      await tester.ensureVisible(action);
      await tester.pumpAndSettle();
      await tester.tap(action);
      await tester.pumpAndSettle();
      if (!existing) {
        await tester.enterText(find.byType(TextField).first, 'com.game');
        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pumpAndSettle();
      }
      for (final title in ['Touch report rate', 'Refresh rate']) {
        final tile = find.widgetWithText(SwitchListTile, title);
        final toggle = find.descendant(of: tile, matching: find.byType(Switch));
        await tester.scrollUntilVisible(
          toggle,
          200,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.ensureVisible(toggle);
        await tester.pumpAndSettle();
        if (!existing) {
          await tester.tap(toggle);
          await tester.pumpAndSettle();
        }
        final touch = title == 'Touch report rate';
        for (final hz in touch ? [75, 165] : [48, 144]) {
          final chip = find.widgetWithText(ChoiceChip, '$hz Hz');
          expect(chip, findsOneWidget);
          expect(
            tester.widget<ChoiceChip>(chip).selected,
            hz == (touch ? (existing ? 165 : 75) : (existing ? 48 : 144)),
          );
        }
      }
      await tester.tap(find.text('Save Profile'));
      await tester.pumpAndSettle();
      final write = sent.singleWhere(
        (line) => line.startsWith('SET app.profile '),
      );
      expect(
        jsonDecode(write.substring('SET app.profile '.length))['profile'],
        {
          'enabled': true,
          'touch': existing ? 165 : 75,
          'refresh': existing ? 48 : 144,
        },
      );
      expect(tester.takeException(), isNull);
      controller.dispose();
    });
  }

  for (final states in <List<Object?>?>[
    null,
    [true, true],
    [true, true, true, true, true, true, null],
  ]) {
    testWidgets('CPU hotplug disables unavailable bitmap $states', (
      tester,
    ) async {
      mockDaemon(
        override: (line) => line == 'GET cpu'
            ? 'OK ${jsonEncode({..._cpu(), 'coresOnline': states})}'
            : '',
      );
      final controller = makeController();
      await pumpApp(tester, controller);
      await tester.tap(find.text('Per-App'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Add'));
      await tester.tap(find.text('Add'));
      await tester.pumpAndSettle();
      final tile = find.widgetWithText(SwitchListTile, 'CPU cores online');
      await tester.ensureVisible(tile);
      await tester.pumpAndSettle();
      expect(tester.widget<SwitchListTile>(tile).onChanged, isNull);
      expect(find.widgetWithText(FilterChip, 'cpu1'), findsNothing);
      expect(
        find.text('CPU hotplug state unavailable from daemon'),
        findsOneWidget,
      );
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      controller.dispose();
    });
  }

  for (final cores in <List<int>>[
    [],
    [1, 4],
    [1, 4, 4, 7],
    [1, 4, 7, 8],
  ]) {
    testWidgets('CPU hotplug rejects invalid saved selection $cores', (
      tester,
    ) async {
      final sent = <String>[];
      mockDaemon(
        sent: sent,
        profiles: {
          'com.game': {'enabled': true, 'cpu_online': cores, 'brightness': 111},
        },
      );
      final controller = makeController();
      await pumpApp(tester, controller);
      await tester.tap(find.text('Per-App'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Edit'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();
      for (final action in ['Save Profile', 'Save as preset']) {
        await tester.tap(find.text(action));
        await tester.pumpAndSettle();
        expect(
          find.textContaining('Select available CPU cores'),
          findsOneWidget,
        );
      }
      expect(sent.where((line) => line.startsWith('SET ')), isEmpty);
      final tile = find.widgetWithText(SwitchListTile, 'CPU cores online');
      await tester.ensureVisible(tile);
      await tester.pumpAndSettle();
      await tester.tap(tile);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save Profile'));
      await tester.pumpAndSettle();
      final write = sent.singleWhere(
        (line) => line.startsWith('SET app.profile '),
      );
      expect(
        jsonDecode(write.substring('SET app.profile '.length))['profile'],
        {'enabled': true, 'brightness': 111},
      );
      controller.dispose();
    });
  }

  testWidgets('CPU hotplug starts from live state and protects each policy', (
    tester,
  ) async {
    final sent = <String>[];
    mockDaemon(
      sent: sent,
      override: (line) => line == 'GET cpu'
          ? 'OK ${jsonEncode({
              ..._cpu(),
              'coresOnline': [true, false, true, true, false, false, true],
            })}'
          : '',
    );
    final controller = makeController();
    await pumpApp(tester, controller);
    await tester.tap(find.text('Per-App'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Add'));
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'com.game');
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    final tile = find.widgetWithText(SwitchListTile, 'CPU cores online');
    await tester.ensureVisible(tile);
    await tester.pumpAndSettle();
    await tester.tap(tile);
    await tester.pumpAndSettle();
    for (var core = 1; core <= 7; core++) {
      final chip = tester.widget<FilterChip>(
        find.widgetWithText(FilterChip, 'cpu$core'),
      );
      expect(chip.selected, [1, 3, 4, 7].contains(core));
      expect(chip.onSelected == null, [4, 7].contains(core));
    }
    await tester.ensureVisible(find.widgetWithText(FilterChip, 'cpu5'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilterChip, 'cpu5'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilterChip, 'cpu4'));
    await tester.pumpAndSettle();
    expect(sent.where((line) => line.startsWith('SET ')), isEmpty);
    await tester.tap(find.text('Save Profile'));
    await tester.pumpAndSettle();
    final write = sent.singleWhere(
      (line) => line.startsWith('SET app.profile '),
    );
    expect(jsonDecode(write.substring('SET app.profile '.length))['profile'], {
      'enabled': true,
      'cpu_online': [1, 3, 5, 7],
    });
    controller.dispose();
  });

  for (final support in [false, null]) {
    testWidgets('display overrides disable unavailable support $support', (
      tester,
    ) async {
      mockDaemon(
        override: (line) => line == 'GET display.studio'
            ? 'OK ${jsonEncode({..._displayStudio(), 'supported': support})}'
            : '',
      );
      final controller = makeController();
      await pumpApp(tester, controller);
      await tester.tap(find.text('Per-App'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Add'));
      await tester.tap(find.text('Add'));
      await tester.pumpAndSettle();
      for (final title in [
        'Display colour',
        'White balance',
        'Sunlight readability',
        'Silky rendering',
        'Video enhancement',
        'Dolby Vision',
      ]) {
        final tile = find.widgetWithText(SwitchListTile, title);
        await tester.ensureVisible(tile);
        await tester.pumpAndSettle();
        expect(tester.widget<SwitchListTile>(tile).onChanged, isNull);
      }
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      controller.dispose();
    });
  }

  for (final (title, field) in [
    ('Display colour', 'display_color'),
    ('White balance', 'display_temp'),
    ('Sunlight readability', 'sunlight'),
    ('Silky rendering', 'silky'),
    ('Video enhancement', 'video'),
    ('Dolby Vision', 'dolby'),
  ]) {
    testWidgets('display rejects unavailable saved $field', (tester) async {
      final sent = <String>[];
      mockDaemon(
        sent: sent,
        profiles: {
          'com.game': {
            'enabled': true,
            'brightness': 111,
            field: field.startsWith('display_') ? 1 : false,
          },
        },
        override: (line) => line == 'GET display.studio'
            ? 'OK ${jsonEncode({..._displayStudio(), 'supported': false})}'
            : '',
      );
      final controller = makeController();
      await pumpApp(tester, controller);
      await tester.tap(find.text('Per-App'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Edit'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();
      for (final action in ['Save Profile', 'Save as preset']) {
        await tester.tap(find.text(action));
        await tester.pumpAndSettle();
        expect(
          find.textContaining('Select a supported $title'),
          findsOneWidget,
        );
      }
      expect(sent.where((line) => line.startsWith('SET ')), isEmpty);
      final tile = find.widgetWithText(SwitchListTile, title);
      await tester.ensureVisible(tile);
      await tester.pumpAndSettle();
      await tester.tap(tile);
      await tester.pumpAndSettle();
      expect(tester.widget<SwitchListTile>(tile).onChanged, isNull);
      await tester.tap(find.text('Save Profile'));
      await tester.pumpAndSettle();
      final write = sent.singleWhere(
        (line) => line.startsWith('SET app.profile '),
      );
      expect(
        jsonDecode(write.substring('SET app.profile '.length))['profile'],
        {'enabled': true, 'brightness': 111},
      );
      controller.dispose();
    });
  }

  for (final (title, field, key, published, label) in [
    ('Display colour', 'display_color', 'colorModes', 2, 'Saturated'),
    ('White balance', 'display_temp', 'temperatures', 3, 'Warm'),
  ]) {
    for (final missing in [false, true]) {
      testWidgets('display validates published $field missing=$missing', (
        tester,
      ) async {
        final sent = <String>[];
        mockDaemon(
          sent: sent,
          profiles: {
            'com.game': {'enabled': true, field: 1},
          },
          override: (line) => line == 'GET display.studio'
              ? 'OK ${jsonEncode({
                  ..._displayStudio(),
                  key: missing ? null : [published, published],
                })}'
              : '',
        );
        final controller = makeController();
        await pumpApp(tester, controller);
        await tester.tap(find.text('Per-App'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Edit'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Edit'));
        await tester.pumpAndSettle();
        for (final action in ['Save Profile', 'Save as preset']) {
          await tester.tap(find.text(action));
          await tester.pumpAndSettle();
          expect(
            find.textContaining('Select a supported $title'),
            findsOneWidget,
          );
        }
        expect(sent.where((line) => line.startsWith('SET ')), isEmpty);
        final tile = find.widgetWithText(SwitchListTile, title);
        await tester.ensureVisible(tile);
        await tester.pumpAndSettle();
        if (missing) {
          await tester.tap(tile);
        } else {
          final choice = find.widgetWithText(ChoiceChip, label);
          await tester.ensureVisible(choice);
          await tester.pumpAndSettle();
          expect(choice, findsOneWidget);
          await tester.tap(choice);
        }
        await tester.pumpAndSettle();
        await tester.tap(find.text('Save Profile'));
        await tester.pumpAndSettle();
        final write = sent.singleWhere(
          (line) => line.startsWith('SET app.profile '),
        );
        expect(
          jsonDecode(write.substring('SET app.profile '.length))['profile'],
          {'enabled': true, if (!missing) field: published},
        );
        controller.dispose();
      });
    }
  }

  for (final (title, field) in [
    ('Sunlight readability', 'sunlight'),
    ('Silky rendering', 'silky'),
    ('Video enhancement', 'video'),
    ('Dolby Vision', 'dolby'),
  ]) {
    testWidgets('display feature $field selects On and Off', (tester) async {
      final sent = <String>[];
      mockDaemon(
        sent: sent,
        profiles: {
          'com.game': {'enabled': true, field: false},
        },
      );
      final controller = makeController();
      await pumpApp(tester, controller);
      await tester.tap(find.text('Per-App'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Edit'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpAndSettle();
      final section = find.byKey(ValueKey('profile-$title'));
      for (final label in ['Off', 'On', 'Off']) {
        final choice = find.descendant(
          of: section,
          matching: find.widgetWithText(ChoiceChip, label),
        );
        await tester.ensureVisible(choice);
        await tester.pumpAndSettle();
        await tester.tap(choice);
        await tester.pumpAndSettle();
        expect(tester.widget<ChoiceChip>(choice).selected, isTrue);
      }
      await tester.tap(find.text('Save Profile'));
      await tester.pumpAndSettle();
      final write = sent.singleWhere(
        (line) => line.startsWith('SET app.profile '),
      );
      expect(
        jsonDecode(write.substring('SET app.profile '.length))['profile'],
        {'enabled': true, field: false},
      );
      controller.dispose();
    });
  }

  for (final (color, temperature, enabled) in [(0, 2, false), (-1, -1, true)]) {
    testWidgets('display preserves saved modes $color and features $enabled', (
      tester,
    ) async {
      final sent = <String>[];
      final profile = {
        'enabled': true,
        'display_color': color,
        'display_temp': temperature,
        'sunlight': enabled,
        'silky': enabled,
        'video': enabled,
        'dolby': enabled,
      };
      mockDaemon(sent: sent, profiles: {'com.game': profile});
      final controller = makeController();
      await pumpApp(tester, controller);
      await tester.tap(find.text('Per-App'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Edit'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save Profile'));
      await tester.pumpAndSettle();
      final write = sent.singleWhere(
        (line) => line.startsWith('SET app.profile '),
      );
      expect(
        jsonDecode(write.substring('SET app.profile '.length))['profile'],
        profile,
      );
      controller.dispose();
    });
  }

  testWidgets('display new overrides start from published modes', (
    tester,
  ) async {
    final sent = <String>[];
    mockDaemon(
      sent: sent,
      override: (line) => line == 'GET display.studio'
          ? 'OK ${jsonEncode({
              ..._displayStudio(),
              'colorModes': [2],
              'temperatures': [3],
            })}'
          : '',
    );
    final controller = makeController();
    await pumpApp(tester, controller);
    await tester.tap(find.text('Per-App'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Add'));
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Package'),
      'com.game',
    );
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    for (final (title, label) in [
      ('Display colour', 'Saturated'),
      ('White balance', 'Warm'),
    ]) {
      final tile = find.widgetWithText(SwitchListTile, title);
      await tester.ensureVisible(tile);
      await tester.pumpAndSettle();
      await tester.tap(tile);
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, label))
            .selected,
        isTrue,
      );
    }
    await tester.tap(find.text('Save Profile'));
    await tester.pumpAndSettle();
    final write = sent.singleWhere(
      (line) => line.startsWith('SET app.profile '),
    );
    expect(jsonDecode(write.substring('SET app.profile '.length))['profile'], {
      'enabled': true,
      'display_color': 2,
      'display_temp': 3,
    });
    controller.dispose();
  });

  for (final support in [false, null]) {
    testWidgets('charging overrides disable unavailable support $support', (
      tester,
    ) async {
      mockDaemon(
        override: (line) => line == 'GET charging'
            ? 'OK ${jsonEncode({..._charging(), 'supported': support, 'bypassSupported': support, 'chargeLimitSupported': support})}'
            : '',
      );
      final controller = makeController();
      await pumpApp(tester, controller);
      await tester.tap(find.text('Per-App'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Add'));
      await tester.tap(find.text('Add'));
      await tester.pumpAndSettle();
      for (final title in [
        'Fast-charge limit',
        'Charge limit',
        'Bypass charging',
      ]) {
        final tile = find.widgetWithText(SwitchListTile, title);
        await tester.ensureVisible(tile);
        await tester.pumpAndSettle();
        expect(tester.widget<SwitchListTile>(tile).onChanged, isNull);
        expect(tester.widget<SwitchListTile>(tile).value, isFalse);
      }
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      controller.dispose();
    });
  }

  for (final entry in <String, Map<String, dynamic>>{
    'Fast-charge limit': {'charging': 90},
    'Charge limit': {'charge_limit': 80},
    'Bypass charging': {
      'bypass': {'enabled': false, 'threshold': 80},
    },
  }.entries) {
    for (final supported in [false, true]) {
      testWidgets(
        'charging rejects unsupported saved ${entry.key} support=$supported',
        (tester) async {
          final sent = <String>[];
          final invalid = switch (entry.key) {
            'Fast-charge limit' => {'charging': 77},
            'Charge limit' => {'charge_limit': 49},
            _ => {
              'bypass': {'enabled': false, 'threshold': 75},
            },
          };
          final supportKey = switch (entry.key) {
            'Fast-charge limit' => 'supported',
            'Charge limit' => 'chargeLimitSupported',
            _ => 'bypassSupported',
          };
          mockDaemon(
            sent: sent,
            profiles: {
              'com.game': {
                'enabled': true,
                'brightness': 111,
                ...(supported ? invalid : entry.value),
              },
            },
            override: (line) => line == 'GET charging'
                ? 'OK ${jsonEncode({..._charging(), supportKey: supported})}'
                : '',
          );
          final controller = makeController();
          await pumpApp(tester, controller);
          await tester.tap(find.text('Per-App'));
          await tester.pumpAndSettle();
          await tester.ensureVisible(find.text('Edit'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Edit'));
          await tester.pumpAndSettle();
          for (final action in ['Save Profile', 'Save as preset']) {
            await tester.tap(find.text(action));
            await tester.pumpAndSettle();
            expect(
              find.textContaining('Select a supported ${entry.key}'),
              findsOneWidget,
            );
          }
          expect(sent.where((line) => line.startsWith('SET ')), isEmpty);
          final tile = find.widgetWithText(SwitchListTile, entry.key);
          await tester.ensureVisible(tile);
          await tester.pumpAndSettle();
          expect(tester.widget<SwitchListTile>(tile).value, isTrue);
          await tester.tap(tile);
          await tester.pumpAndSettle();
          expect(
            tester.widget<SwitchListTile>(tile).onChanged == null,
            !supported,
          );
          await tester.tap(find.text('Save Profile'));
          await tester.pumpAndSettle();
          final write = sent.singleWhere(
            (line) => line.startsWith('SET app.profile '),
          );
          expect(
            jsonDecode(write.substring('SET app.profile '.length))['profile'],
            {'enabled': true, 'brightness': 111},
          );
          controller.dispose();
        },
      );
    }
  }

  testWidgets(
    'charging preserves supported saved values including custom limit',
    (tester) async {
      final sent = <String>[];
      final profile = {
        'enabled': true,
        'charging': 65,
        'charge_limit': 55,
        'bypass': {'enabled': true, 'threshold': 40},
      };
      mockDaemon(sent: sent, profiles: {'com.game': profile});
      final controller = makeController();
      await pumpApp(tester, controller);
      await tester.tap(find.text('Per-App'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Edit'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(
        find.widgetWithText(SwitchListTile, 'Charge limit'),
      );
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, '55%'))
            .selected,
        isTrue,
      );
      await tester.tap(find.text('Save Profile'));
      await tester.pumpAndSettle();
      final write = sent.singleWhere(
        (line) => line.startsWith('SET app.profile '),
      );
      expect(
        jsonDecode(write.substring('SET app.profile '.length))['profile'],
        profile,
      );
      controller.dispose();
    },
  );

  testWidgets('unsupported touch hardware blocks a stored override', (
    tester,
  ) async {
    final sent = <String>[];
    mockDaemon(
      sent: sent,
      profiles: {
        'com.game': {'enabled': true, 'touch': 120},
      },
      override: (line) => line == 'GET touch'
          ? 'OK ${jsonEncode({..._touch(), 'supported': false})}'
          : '',
    );
    final controller = makeController();
    await pumpApp(tester, controller);
    await tester.tap(find.text('Per-App'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Edit'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save Profile'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Select a supported Touch report rate'),
      findsOneWidget,
    );
    expect(sent.where((line) => line.startsWith('SET app.profile ')), isEmpty);
    final tile = find.widgetWithText(SwitchListTile, 'Touch report rate');
    await tester.ensureVisible(tile);
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(tile).onChanged, isNotNull);
    await tester.tap(tile);
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(tile).onChanged, isNull);
    await tester.tap(find.text('Save Profile'));
    await tester.pumpAndSettle();
    final write = sent.singleWhere(
      (line) => line.startsWith('SET app.profile '),
    );
    expect(jsonDecode(write.substring('SET app.profile '.length))['profile'], {
      'enabled': true,
    });
    controller.dispose();
  });

  testWidgets('profile disables overrides when kernel publishes no choices', (
    tester,
  ) async {
    mockDaemon(
      override: (line) {
        if (line == 'GET touch') {
          return 'OK ${jsonEncode({
            ..._touch(),
            'rates': [0, -1],
          })}';
        }
        if (line == 'GET resolution') {
          return 'OK ${jsonEncode({..._resolution(), 'rates': []})}';
        }
        if (line == 'GET memory') {
          return 'OK ${jsonEncode({..._memory(), 'dvfsSteps': []})}';
        }
        if (line == 'GET gpu') {
          return 'OK ${jsonEncode({
            ..._gpuDetail(),
            'governors': [],
            'ladderHz': [0, -1],
          })}';
        }
        if (line == 'GET ufs') {
          return 'OK ${jsonEncode({..._ufs(), 'schedulers': []})}';
        }
        if (line == 'GET cpu') {
          final cpu = _cpu();
          for (final cluster in (cpu['clusters'] as Map).values) {
            cluster['governors'] = [];
            cluster['frequencies'] = [];
          }
          return 'OK ${jsonEncode(cpu)}';
        }
        return '';
      },
    );
    final controller = makeController();
    await pumpApp(tester, controller);
    await tester.tap(find.text('Per-App'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Add'),
      180,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    for (final title in [
      'GPU governor',
      'GPU range',
      'CPU policy0 governor',
      'CPU policy0 range',
      'CPU policy4 governor',
      'CPU policy4 range',
      'CPU policy7 governor',
      'CPU policy7 range',
      'UFS I/O scheduler',
      'Memory DVFS',
      'Touch report rate',
      'Refresh rate',
    ]) {
      final tile = find.widgetWithText(SwitchListTile, title);
      expect(tester.widget<SwitchListTile>(tile).onChanged, isNull);
    }
    expect(tester.takeException(), isNull);
    controller.dispose();
  });

  testWidgets('profile page keeps actions visible and cancel writes nothing', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final sent = <String>[];
    mockDaemon(sent: sent);
    final controller = makeController();
    await pumpApp(tester, controller);
    await tester.tap(find.text('Per-App'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Add'),
      180,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('General'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, 'com.game');
    await tester.tap(find.byTooltip('Clear selected app'));
    await tester.pumpAndSettle();
    expect(find.text('com.game'), findsNothing);
    await tester.tap(find.text('General'));
    await tester.pumpAndSettle();
    expect(find.text('Package').hitTestable(), findsNothing);
    expect(find.text('Save Profile').hitTestable(), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(sent.where((line) => line.startsWith('SET app.profile ')), isEmpty);
    controller.dispose();
  });

  testWidgets('a preset is listed, applied and deleted from the Per-App tab', (
    tester,
  ) async {
    final sent = <String>[];
    var gpuProfile = 2;
    mockDaemon(
      sent: sent,
      override: (line) => line == 'GET app.profiles'
          ? 'OK ${jsonEncode({
              'profiles': {},
              'presets': {
                'gaming': {'enabled': true, 'gpu': gpuProfile, 'fpsgo': false},
              },
            })}'
          : '',
    );
    final controller = makeController();
    await pumpApp(tester, controller);

    await tester.tap(find.text('Per-App'));
    await tester.pumpAndSettle();
    expect(find.text('Global presets (1)'), findsOneWidget);
    expect(find.textContaining('FPSGO off'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.widgetWithText(TextButton, 'Preview'),
      180,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Preview'));
    await tester.pumpAndSettle();
    expect(find.text('gaming preset preview'), findsOneWidget);
    expect(
      sent.where((line) => line.startsWith('ACTION preset.apply')),
      isEmpty,
    );
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(
      sent.where((line) => line.startsWith('ACTION preset.apply')),
      isEmpty,
    );
    await tester.tap(find.widgetWithText(TextButton, 'Preview'));
    await tester.pumpAndSettle();
    gpuProfile = 1;
    await controller.refresh();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Apply globally'));
    await tester.pumpAndSettle();
    expect(
      find.text('Preset changed. Preview it again before applying.'),
      findsOneWidget,
    );
    expect(
      sent.where((line) => line.startsWith('ACTION preset.apply')),
      isEmpty,
    );
    await tester.tap(find.widgetWithText(TextButton, 'Preview'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('All saved settings'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<SelectableText>(find.byType(SelectableText)).data,
      contains('"fpsgo": false'),
    );
    await tester.tap(find.text('Apply globally'));
    await tester.pumpAndSettle();
    expect(sent, contains('ACTION preset.apply gaming'));

    await tester.scrollUntilVisible(
      find.text('Release preset controls'),
      180,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Release preset controls'));
    await tester.pumpAndSettle();
    expect(sent, contains('ACTION preset.release'));

    await tester.tap(find.byTooltip('Remove preset'));
    await tester.pumpAndSettle();
    expect(sent, contains('ACTION preset.delete gaming'));
    controller.dispose();
  });

  testWidgets('the per-app editor saves its contents as a preset', (
    tester,
  ) async {
    final sent = <String>[];
    mockDaemon(sent: sent);
    final controller = makeController();
    await pumpApp(tester, controller);

    await tester.tap(find.text('Per-App'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Add'),
      180,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'com.game');
    await tester.tap(find.text('Save as preset'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.descendant(
        of: find.byType(AlertDialog).last,
        matching: find.byType(TextField),
      ),
      'gaming',
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
    expect(sent, contains('ACTION preset.save gaming {"enabled":true}'));
    controller.dispose();
  });

  testWidgets('native foreground event refreshes without applying again', (
    tester,
  ) async {
    const channel = MethodChannel('dash_manager/foreground');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (_) async => null);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final sent = <String>[];
    mockDaemon(sent: sent);
    final controller = makeController();
    await pumpApp(tester, controller);
    sent.clear();
    tester.binding.channelBuffers.push(
      channel.name,
      const StandardMethodCodec().encodeSuccessEnvelope('com.game'),
      (_) {},
    );
    await tester.pumpAndSettle();
    expect(controller.foregroundPackage, 'com.game');
    expect(sent, contains('GET settings'));
    expect(sent.where((line) => line.startsWith('ACTION ')), isEmpty);
    expect(controller.busy, isFalse);
    await tester.tap(find.text('Per-App'));
    await tester.pumpAndSettle();
    expect(find.text('com.game'), findsOneWidget);
    expect(find.text('DETECTED'), findsOneWidget);
    expect(
      find.textContaining('profiles activate automatically'),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });

  testWidgets('Apply now sends the foreground action only when requested', (
    tester,
  ) async {
    final sent = <String>[];
    mockDaemon(
      sent: sent,
      profiles: {
        'com.game': {'enabled': true, 'swappiness': 60},
      },
    );
    final controller = makeController();
    await pumpApp(tester, controller);

    await tester.tap(find.text('Per-App'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Apply now'),
      180,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Apply now'));
    await tester.pumpAndSettle();
    expect(sent, contains('ACTION app.foreground com.game'));
    controller.dispose();
  });

  testWidgets('GPU range and GPU profile are mutually exclusive in the editor', (
    tester,
  ) async {
    final sent = <String>[];
    mockDaemon(sent: sent);
    final controller = makeController();
    await pumpApp(tester, controller);

    await tester.tap(find.text('Per-App'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Add'),
      180,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).first, 'com.game');
    final switches = find.byType(Switch);
    // Editor order: enable, GPU profile, GPU range, GPU governor, CPU governor,
    // CPU range, cores online, UFS scheduler, brightness, swappiness.
    await tester.ensureVisible(switches.at(1));
    await tester.tap(switches.at(1)); // GPU profile
    await tester.pumpAndSettle();
    await tester.ensureVisible(switches.at(2));
    await tester.tap(switches.at(2)); // GPU range clears GPU profile
    await tester.pumpAndSettle();

    await tester.tap(find.text('Save Profile'));
    await tester.pumpAndSettle();

    final writes = sent.where((line) => line.startsWith('SET app.profile '));
    expect(writes, hasLength(1));
    final payload =
        jsonDecode(writes.first.substring('SET app.profile '.length))
            as Map<String, dynamic>;
    final profile = payload['profile'] as Map<String, dynamic>;
    expect(profile.containsKey('gpu'), isFalse);
    expect(profile.containsKey('gpu_range'), isTrue);
    controller.dispose();
  });

  test('a profile carries one CPU cluster per policy', () {
    final data = AppProfileData.fromJson({
      'enabled': true,
      'cpu': {
        '0': {'governor': 'performance'},
        '7': {
          'range': [1000000, 3000000],
        },
      },
    });
    expect(data.cpu.keys, ['0', '7']);
    expect(data.toJson()['cpu'], {
      '0': {'governor': 'performance'},
      '7': {
        'range': [1000000, 3000000],
      },
    });
    expect(data.isEmpty, isFalse);
  });

  testWidgets('every CPU cluster gets its own performance card', (
    tester,
  ) async {
    final sent = <String>[];
    mockDaemon(sent: sent);
    final controller = makeController();
    await pumpApp(tester, controller);

    await tester.tap(find.text('Tuning'));
    await tester.pumpAndSettle();

    for (final policy in [0, 4, 7]) {
      await tester.scrollUntilVisible(
        find.text('CPU policy$policy'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('CPU policy$policy'), findsOneWidget);
    }

    // The governor chip of policy4 acts on policy4, not the big cluster.
    final card = find.ancestor(
      of: find.text('CPU policy4'),
      matching: find.byType(SurfaceCard),
    );
    final chip = find.descendant(
      of: card,
      matching: find.widgetWithText(ChoiceChip, 'performance'),
    );
    await tester.ensureVisible(chip);
    await tester.pumpAndSettle();
    await tester.tap(chip);
    await tester.pumpAndSettle();
    expect(sent, contains('SET cpu.governor 4 performance'));
    controller.dispose();
  });

  testWidgets('the per-app editor saves each CPU cluster separately', (
    tester,
  ) async {
    final sent = <String>[];
    mockDaemon(sent: sent);
    final controller = makeController();
    await pumpApp(tester, controller);

    await tester.tap(find.text('Per-App'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Add'),
      180,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).first, 'com.game');
    // The dialog is long, so the CPU cluster switch has to be scrolled into
    // view before it can be tapped.
    final cpu0 = find.text('CPU policy0 governor');
    await tester.scrollUntilVisible(
      cpu0,
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();
    final cpu0Switch = find.descendant(
      of: find.ancestor(of: cpu0, matching: find.byType(SwitchListTile)),
      matching: find.byType(Switch),
    );
    await tester.ensureVisible(cpu0Switch);
    await tester.pumpAndSettle();
    await tester.tap(cpu0Switch);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Save Profile'));
    await tester.pumpAndSettle();

    final writes = sent.where((line) => line.startsWith('SET app.profile '));
    expect(writes, hasLength(1));
    final payload =
        jsonDecode(writes.first.substring('SET app.profile '.length))
            as Map<String, dynamic>;
    final cpu =
        (payload['profile'] as Map<String, dynamic>)['cpu']
            as Map<String, dynamic>;
    expect(cpu.keys, ['0']);
    expect((cpu['0'] as Map<String, dynamic>)['governor'], 'performance');
    controller.dispose();
  });

  testWidgets('the Power tab sends charging and bypass commands', (
    tester,
  ) async {
    final sent = <String>[];
    mockDaemon(sent: sent);
    final controller = makeController();
    await pumpApp(tester, controller);

    await tester.tap(find.text('Tuning'));
    await tester.pumpAndSettle();
    final tuningList = find.byType(Scrollable).first;
    final fastCharge = find.text('Fast-charge limit');
    await tester.scrollUntilVisible(fastCharge, 200, scrollable: tuningList);
    expect(fastCharge, findsOneWidget);
    expect(find.textContaining('Battery: 72%'), findsOneWidget);

    // The charge-limit card has a 65% chip too, so stay inside this card.
    final fastChargeCard = find.ancestor(
      of: fastCharge,
      matching: find.byType(SurfaceCard),
    );
    final profile = find.descendant(
      of: fastChargeCard,
      matching: find.widgetWithText(ChoiceChip, '65%'),
    );
    await tester.ensureVisible(profile);
    await tester.pumpAndSettle();
    await tester.tap(profile);
    await tester.pumpAndSettle();
    expect(sent, contains('SET charging.profile 65'));

    final bypass = find.text('Pause above threshold');
    await tester.scrollUntilVisible(
      bypass,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(bypass);
    await tester.pumpAndSettle();
    await tester.tap(bypass);
    await tester.pumpAndSettle();
    expect(sent, contains('SET bypass 1 80'));
    final flow = find.text('Battery flow');
    await tester.scrollUntilVisible(
      flow,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(flow, findsOneWidget);
    expect(find.text('Charging'), findsOneWidget);
    expect(find.text('-150 mA'), findsOneWidget);
    controller.dispose();
  });

  testWidgets('the System Colors screen plans a palette and stores it', (
    tester,
  ) async {
    final sent = <String>[];
    final written = <String?>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('dash_manager/colors'), (
          call,
        ) async {
          if (call.method == 'write') {
            written.add(call.arguments['value'] as String?);
            return true;
          }
          return null;
        });
    mockDaemon(
      sent: sent,
      override: (line) => line.startsWith('SET system.colors')
          ? 'OK ${jsonEncode({
              'value': jsonEncode({'seed': 1}),
              'seed': 6750372,
              'source': 'preset',
              'style': 'TONAL_SPOT',
            })}'
          : 'ERR unexpected $line',
    );
    final controller = makeController();
    await pumpApp(tester, controller);

    final tile = find.widgetWithText(ListTile, 'System Colors');
    await tester.scrollUntilVisible(
      tile,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(tile);
    await tester.pumpAndSettle();
    await tester.tap(tile);
    await tester.pumpAndSettle();
    final chip = find.text('Ocean');
    await tester.ensureVisible(chip);
    await tester.pumpAndSettle();
    await tester.tap(chip);
    await tester.pumpAndSettle();
    expect(sent, contains('SET system.colors 61a4 0'));
    expect(written, isNotEmpty);
    controller.dispose();
  });

  testWidgets(
    'the ZRAM screen compacts and the resolution screen sets a rate',
    (tester) async {
      final sent = <String>[];
      mockDaemon(sent: sent);
      final controller = makeController();
      await pumpApp(tester, controller);

      final zramTile = find.widgetWithText(ListTile, 'ZRAM');
      await tester.scrollUntilVisible(
        zramTile,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(zramTile);
      await tester.pumpAndSettle();
      await tester.tap(zramTile);
      await tester.pumpAndSettle();
      final compact = find.text('Compact ZRAM');
      await tester.scrollUntilVisible(
        compact,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(compact);
      await tester.pumpAndSettle();
      await tester.tap(compact);
      await tester.pumpAndSettle();
      expect(sent, contains('ACTION zram.compact'));
      await tester.pageBack();
      await tester.pumpAndSettle();

      final resolutionTile = find.widgetWithText(ListTile, 'Resolution');
      await tester.scrollUntilVisible(
        resolutionTile,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(resolutionTile);
      await tester.pumpAndSettle();
      await tester.tap(resolutionTile);
      await tester.pumpAndSettle();
      final rate = find.widgetWithText(ChoiceChip, '90 Hz');
      await tester.scrollUntilVisible(
        rate,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(rate);
      await tester.pumpAndSettle();
      await tester.tap(rate);
      await tester.pumpAndSettle();
      expect(sent, contains('SET refresh 90'));
      controller.dispose();
    },
  );

  test('a profile carries charging and bypass settings', () {
    final data = AppProfileData.fromJson({
      'enabled': true,
      'charging': 85,
      'bypass': {'enabled': true, 'threshold': 90},
    });
    expect(data.charging, 85);
    expect(data.bypass?.enabled, isTrue);
    expect(data.bypass?.threshold, 90);
    expect(data.toJson(), {
      'enabled': true,
      'charging': 85,
      'bypass': {'enabled': true, 'threshold': 90},
    });
  });

  test('a profile carries the fpsgo switch', () {
    final on = AppProfileData.fromJson({'enabled': true, 'fpsgo': true});
    expect(on.fpsgo, isTrue);
    expect(on.isEmpty, isFalse);
    final off = AppProfileData.fromJson({'enabled': true, 'fpsgo': false});
    expect(off.toJson(), {'enabled': true, 'fpsgo': false});
    expect(AppProfileData.fromJson(off.toJson()).fpsgo, isFalse);
  });

  for (final control in [
    (key: 'brightness', title: 'Brightness', min: 1, max: 255, live: 37),
    (key: 'swappiness', title: 'Swappiness', min: 0, max: 200, live: 73),
  ]) {
    for (final state in ['missing', null, -1, control.max + 1, 1.5]) {
      testWidgets('${control.title} disables unavailable live state $state', (
        tester,
      ) async {
        mockDaemon(
          override: (line) {
            if (line != 'GET settings') return '';
            final settings = _settings();
            if (state == 'missing') {
              settings.remove(control.key);
            } else {
              settings[control.key] = state;
            }
            return 'OK ${jsonEncode(settings)}';
          },
        );
        final controller = makeController();
        await pumpApp(tester, controller);
        await tester.tap(find.text('Per-App'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Add'));
        await tester.tap(find.text('Add'));
        await tester.pumpAndSettle();
        final tile = find.widgetWithText(SwitchListTile, control.title);
        await tester.ensureVisible(tile);
        await tester.pumpAndSettle();
        expect(tester.widget<SwitchListTile>(tile).onChanged, isNull);
        expect(
          find.text('${control.title} state unavailable from daemon'),
          findsOneWidget,
        );
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        controller.dispose();
      });
    }

    for (final saved in [null, control.min - 1, control.max + 1]) {
      testWidgets(
        '${control.title} rejects unavailable or invalid override $saved',
        (tester) async {
          final sent = <String>[];
          mockDaemon(
            sent: sent,
            settings: {control.key: saved == null ? null : control.live},
            profiles: {
              'com.game': {'enabled': true, control.key: saved ?? control.live},
            },
            override: (line) =>
                line.startsWith('SET app.profile ') ? 'OK {}' : '',
          );
          final controller = makeController();
          await pumpApp(tester, controller);
          await tester.tap(find.text('Per-App'));
          await tester.pumpAndSettle();
          await tester.ensureVisible(find.text('Edit'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Edit'));
          await tester.pumpAndSettle();
          for (final action in ['Save Profile', 'Save as preset']) {
            await tester.tap(find.text(action));
            await tester.pumpAndSettle();
            expect(
              find.text(
                'Select a supported ${control.title} value or disable its override',
              ),
              findsOneWidget,
            );
          }
          expect(sent.where((line) => line.startsWith('SET ')), isEmpty);
          final tile = find.widgetWithText(SwitchListTile, control.title);
          await tester.ensureVisible(tile);
          await tester.pumpAndSettle();
          final group = find.byKey(ValueKey('profile-${control.key}'));
          expect(
            find.descendant(of: group, matching: find.byType(Slider)),
            findsNothing,
          );
          await tester.tap(tile);
          await tester.pumpAndSettle();
          await tester.tap(find.text('Save Profile'));
          await tester.pumpAndSettle();
          final write = sent.singleWhere(
            (line) => line.startsWith('SET app.profile '),
          );
          expect(
            jsonDecode(write.substring('SET app.profile '.length))['profile'],
            {'enabled': true},
          );
          controller.dispose();
        },
      );
    }

    for (final live in [control.min, control.max]) {
      testWidgets('${control.title} initializes from live value $live', (
        tester,
      ) async {
        final sent = <String>[];
        mockDaemon(
          sent: sent,
          settings: {control.key: live},
          override: (line) =>
              line.startsWith('SET app.profile ') ? 'OK {}' : '',
        );
        final controller = makeController();
        await pumpApp(tester, controller);
        await tester.tap(find.text('Per-App'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Add'));
        await tester.tap(find.text('Add'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField).first, 'com.game');
        FocusManager.instance.primaryFocus?.unfocus();
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.pumpAndSettle();
        final tile = find.widgetWithText(SwitchListTile, control.title);
        await tester.ensureVisible(tile);
        await tester.pumpAndSettle();
        await tester.tap(tile);
        await tester.pumpAndSettle();
        final slider = find.descendant(
          of: find.byKey(ValueKey('profile-${control.key}')),
          matching: find.byType(Slider),
        );
        expect(tester.widget<Slider>(slider).value, live.toDouble());
        expect(tester.widget<Slider>(slider).onChanged, isNotNull);
        expect(sent.where((line) => line.startsWith('SET ')), isEmpty);
        await tester.tap(find.text('Save Profile'));
        await tester.pumpAndSettle();
        final write = sent.singleWhere(
          (line) => line.startsWith('SET app.profile '),
        );
        expect(
          jsonDecode(write.substring('SET app.profile '.length))['profile'],
          {'enabled': true, control.key: live},
        );
        expect(tester.takeException(), isNull);
        controller.dispose();
      });
    }
  }

  for (final state in ['missing', null, -1, 2]) {
    testWidgets('FPSGO disables unavailable live state $state', (tester) async {
      mockDaemon(
        override: (line) {
          if (line != 'GET settings') return '';
          final settings = _settings();
          if (state == 'missing') {
            settings.remove('fpsgo');
          } else {
            settings['fpsgo'] = state;
          }
          return 'OK ${jsonEncode(settings)}';
        },
      );
      final controller = makeController();
      await pumpApp(tester, controller);
      await tester.tap(find.text('Per-App'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Add'));
      await tester.tap(find.text('Add'));
      await tester.pumpAndSettle();
      final tile = find.widgetWithText(SwitchListTile, 'FPSGO');
      await tester.ensureVisible(tile);
      await tester.pumpAndSettle();
      expect(tester.widget<SwitchListTile>(tile).onChanged, isNull);
      expect(find.text('FPSGO switch unavailable from daemon'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      controller.dispose();
    });
  }

  for (final enabled in [false, true]) {
    testWidgets('FPSGO rejects unavailable saved override $enabled', (
      tester,
    ) async {
      final sent = <String>[];
      mockDaemon(
        sent: sent,
        settings: {'fpsgo': null},
        profiles: {
          'com.game': {'enabled': true, 'brightness': 111, 'fpsgo': enabled},
        },
      );
      final controller = makeController();
      await pumpApp(tester, controller);
      await tester.tap(find.text('Per-App'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Edit'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();
      for (final action in ['Save Profile', 'Save as preset']) {
        await tester.tap(find.text(action));
        await tester.pumpAndSettle();
        expect(
          find.text('Select a supported FPSGO switch or disable its override'),
          findsOneWidget,
        );
      }
      expect(sent.where((line) => line.startsWith('SET ')), isEmpty);
      final tile = find.widgetWithText(SwitchListTile, 'FPSGO');
      await tester.ensureVisible(tile);
      await tester.pumpAndSettle();
      final choices = find.descendant(
        of: find.byKey(const ValueKey('profile-fpsgo')),
        matching: find.byType(ChoiceChip),
      );
      expect(choices, findsNWidgets(2));
      for (final chip in tester.widgetList<ChoiceChip>(choices)) {
        expect(chip.onSelected, isNull);
      }
      await tester.tap(tile);
      await tester.pumpAndSettle();
      expect(tester.widget<SwitchListTile>(tile).onChanged, isNull);
      await tester.tap(find.text('Save Profile'));
      await tester.pumpAndSettle();
      final write = sent.singleWhere(
        (line) => line.startsWith('SET app.profile '),
      );
      expect(
        jsonDecode(write.substring('SET app.profile '.length))['profile'],
        {'enabled': true, 'brightness': 111},
      );
      controller.dispose();
    });

    testWidgets(
      'FPSGO initializes from live switch $enabled and saves choice',
      (tester) async {
        final sent = <String>[];
        mockDaemon(sent: sent, settings: {'fpsgo': enabled ? 1 : 0});
        final controller = makeController();
        await pumpApp(tester, controller);
        await tester.tap(find.text('Per-App'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Add'));
        await tester.tap(find.text('Add'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField).first, 'com.game');
        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pumpAndSettle();
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.pumpAndSettle();
        final tile = find.widgetWithText(SwitchListTile, 'FPSGO');
        await tester.ensureVisible(tile);
        await tester.pumpAndSettle();
        await tester.tap(tile);
        await tester.pumpAndSettle();
        final group = find.byKey(const ValueKey('profile-fpsgo'));
        final initial = find.descendant(
          of: group,
          matching: find.widgetWithText(ChoiceChip, enabled ? 'On' : 'Off'),
        );
        expect(tester.widget<ChoiceChip>(initial).selected, isTrue);
        final opposite = find.descendant(
          of: group,
          matching: find.widgetWithText(ChoiceChip, enabled ? 'Off' : 'On'),
        );
        await tester.ensureVisible(opposite);
        await tester.pumpAndSettle();
        await tester.tap(opposite);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Save Profile'));
        await tester.pumpAndSettle();
        final write = sent.singleWhere(
          (line) => line.startsWith('SET app.profile '),
        );
        expect(
          jsonDecode(write.substring('SET app.profile '.length))['profile'],
          {'enabled': true, 'fpsgo': !enabled},
        );
        expect(tester.takeException(), isNull);
        controller.dispose();
      },
    );
  }

  testWidgets('the per-app editor saves the fpsgo switch', (tester) async {
    final sent = <String>[];
    mockDaemon(sent: sent);
    final controller = makeController();
    await pumpApp(tester, controller);

    await tester.tap(find.text('Per-App'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Add'),
      180,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).first, 'com.game');
    final fpsgo = find.text('FPSGO');
    await tester.scrollUntilVisible(
      fpsgo,
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();
    final fpsgoSwitch = find.descendant(
      of: find.ancestor(of: fpsgo, matching: find.byType(SwitchListTile)),
      matching: find.byType(Switch),
    );
    await tester.ensureVisible(fpsgoSwitch);
    await tester.pumpAndSettle();
    await tester.tap(fpsgoSwitch);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, 'Off'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Save Profile'));
    await tester.pumpAndSettle();

    final writes = sent.where((line) => line.startsWith('SET app.profile '));
    expect(writes, hasLength(1));
    final payload =
        jsonDecode(writes.first.substring('SET app.profile '.length))
            as Map<String, dynamic>;
    expect((payload['profile'] as Map<String, dynamic>)['fpsgo'], isFalse);
    controller.dispose();
  });

  testWidgets('the core switch keeps at least one core online', (tester) async {
    expect(toggleCore([1, 2, 3], 2), [1, 3]);
    expect(toggleCore([1, 3], 2), [1, 2, 3]);
  });

  test('the last online core of a policy cannot be switched off', () {
    // Policy7 is only cpu7, policy4 is cpu4..cpu6.
    expect(canTakeCoreOffline([1, 4, 7], 7), isFalse);
    expect(canTakeCoreOffline([1, 4, 5, 7], 4), isTrue);
    expect(canTakeCoreOffline([1, 4, 7], 5), isTrue);
    expect(canTakeCoreOffline([1, 4, 7], 4), isFalse);
    // Policy0 keeps core 0, so any of cpu1..cpu3 may go offline.
    expect(canTakeCoreOffline([1], 1), isTrue);
  });

  testWidgets('the hardware studio reaches the daemon', (tester) async {
    final sent = <String>[];
    mockDaemon(sent: sent);
    final controller = makeController();
    await pumpApp(tester, controller);

    Future<void> open(String label) async {
      final tile = find.widgetWithText(ListTile, label);
      await tester.scrollUntilVisible(
        tile,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(tile);
      await tester.pumpAndSettle();
      await tester.tap(tile);
      await tester.pumpAndSettle();
    }

    await open('Touch');
    await tester.tap(find.widgetWithText(ChoiceChip, '240 Hz'));
    await tester.pumpAndSettle();
    expect(sent, contains('SET touch.profile 240'));
    await tester.tap(find.widgetWithText(ChoiceChip, '1000 Hz Output'));
    await tester.pumpAndSettle();
    expect(sent, contains('SET touch.profile 1000'));
    await tester.pageBack();
    await tester.pumpAndSettle();

    await open('Display Studio');
    await tester.tap(find.widgetWithText(ChoiceChip, 'Vivid'));
    await tester.pumpAndSettle();
    expect(sent, contains('SET display.color 1'));
    await tester.pageBack();
    await tester.pumpAndSettle();

    await open('Resolution');
    final preset = find.widgetWithText(ListTile, '1080p');
    await tester.scrollUntilVisible(
      preset,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(preset);
    await tester.pumpAndSettle();
    await tester.tap(preset);
    await tester.pumpAndSettle();
    expect(sent, contains('SET resolution 1080 2338 440'));
    await tester.pageBack();
    await tester.pumpAndSettle();

    await open('ZRAM');
    expect(find.text('Compressed memory'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await open('Diagnostics');
    await tester.pumpAndSettle();
    expect(find.text('Health'), findsOneWidget);
    expect(find.text('6.6.118-android15'), findsOneWidget);
    final log = find.text('Daemon log');
    await tester.scrollUntilVisible(
      log,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(log, findsOneWidget);
    controller.dispose();
  });

  testWidgets('performance and system tabs reach the daemon', (tester) async {
    final sent = <String>[];
    mockDaemon(sent: sent);
    final controller = makeController();
    await pumpApp(tester, controller);

    await tester.tap(find.text('Tuning'));
    await tester.pumpAndSettle();
    expect(find.text('GPU profile'), findsOneWidget);
    await tester.tap(find.text('Max'));
    await tester.pumpAndSettle();
    expect(sent, contains('SET gpu.profile 2'));

    final governorChip = find.widgetWithText(ChoiceChip, 'simple_ondemand');
    await tester.scrollUntilVisible(
      governorChip,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(governorChip);
    await tester.pumpAndSettle();
    await tester.tap(governorChip);
    await tester.pumpAndSettle();
    expect(sent, contains('SET gpu.governor simple_ondemand'));

    final thermal = find.widgetWithText(ChoiceChip, '50 °C');
    await tester.scrollUntilVisible(
      thermal,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(thermal);
    await tester.pumpAndSettle();
    await tester.tap(thermal);
    await tester.pumpAndSettle();
    expect(sent, contains('SET thermal.guard 50'));

    final swappiness = find.text('Kernel swappiness');
    await tester.scrollUntilVisible(
      swappiness,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(swappiness, findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('ZRAM'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('ZRAM'), findsOneWidget);
    controller.dispose();
  });

  testWidgets('the Power tab sets and clears the charge limit', (tester) async {
    final sent = <String>[];
    mockDaemon(sent: sent);
    final controller = makeController();
    await pumpApp(tester, controller);

    await tester.tap(find.text('Tuning'));
    await tester.pumpAndSettle();
    final powerList = find.byType(Scrollable).first;
    final charge = find.text('Charge limit');
    await tester.scrollUntilVisible(charge, 200, scrollable: powerList);
    expect(charge, findsOneWidget);
    final chip = find.widgetWithText(ChoiceChip, '80%').first;
    await tester.scrollUntilVisible(chip, 200, scrollable: powerList);
    await tester.ensureVisible(chip);
    await tester.pumpAndSettle();
    await tester.tap(chip);
    await tester.pumpAndSettle();
    expect(sent, contains('SET charge.limit 80'));

    final off = find.widgetWithText(ChoiceChip, 'Off').first;
    await tester.scrollUntilVisible(off, 200, scrollable: powerList);
    await tester.ensureVisible(off);
    await tester.pumpAndSettle();
    await tester.tap(off);
    await tester.pumpAndSettle();
    expect(sent, contains('SET charge.limit 0'));
    controller.dispose();
  });

  testWidgets('a profile carries the charge limit', (tester) async {
    final sent = <String>[];
    mockDaemon(sent: sent);
    final controller = makeController();
    await pumpApp(tester, controller);

    await tester.tap(find.text('Per-App'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Add'),
      180,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'com.game');
    final label = find.text('Charge limit');
    await tester.scrollUntilVisible(
      label,
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();
    final switchTile = find.descendant(
      of: find.ancestor(of: label, matching: find.byType(SwitchListTile)),
      matching: find.byType(Switch),
    );
    await tester.ensureVisible(switchTile);
    await tester.pumpAndSettle();
    await tester.tap(switchTile);
    await tester.pumpAndSettle();
    final chip = find.widgetWithText(ChoiceChip, '70%');
    await tester.scrollUntilVisible(
      chip,
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.ensureVisible(chip);
    await tester.pumpAndSettle();
    await tester.tap(chip);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save Profile'));
    await tester.pumpAndSettle();

    final write = sent.firstWhere(
      (line) => line.startsWith('SET app.profile '),
    );
    final payload =
        jsonDecode(write.substring('SET app.profile '.length))
            as Map<String, dynamic>;
    expect((payload['profile'] as Map<String, dynamic>)['charge_limit'], 70);
    controller.dispose();
  });

  testWidgets(
    'the Diagnostics screen runs the self-test and shows resampler metrics',
    (tester) async {
      final sent = <String>[];
      mockDaemon(
        sent: sent,
        override: (line) =>
            line == 'ACTION selftest' ? 'OK ${jsonEncode(_selftest())}' : '',
      );
      final controller = makeController();
      await pumpApp(tester, controller);

      final tile = find.widgetWithText(ListTile, 'Diagnostics');
      await tester.scrollUntilVisible(
        tile,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(tile);
      await tester.pumpAndSettle();
      await tester.tap(tile);
      await tester.pumpAndSettle();

      // The list builds lazily, so the lower cards are reached by scrolling.
      final inner = find
          .descendant(
            of: find.byType(DiagnosticsScreen),
            matching: find.byType(Scrollable),
          )
          .first;
      final run = find.byTooltip('Run self-test');
      await tester.scrollUntilVisible(run, 200, scrollable: inner);
      await tester.ensureVisible(run);
      await tester.pumpAndSettle();
      await tester.tap(run);
      await tester.pumpAndSettle();
      expect(sent, contains('ACTION selftest'));
      expect(find.text('daemon'), findsOneWidget);
      expect(find.text('charge-limit'), findsOneWidget);
      expect(find.textContaining('ok'), findsWidgets);

      final metrics = find.text('Touch output');
      await tester.scrollUntilVisible(metrics, 200, scrollable: inner);
      expect(find.text('Physical frames'), findsOneWidget);
      expect(find.text('Injected frames'), findsOneWidget);

      final copy = find.byTooltip('Copy diagnostics report');
      await tester.scrollUntilVisible(copy, 200, scrollable: inner);
      await tester.ensureVisible(copy);
      await tester.pumpAndSettle();
      await tester.tap(copy);
      await tester.pumpAndSettle();
      expect(controller.diagnosticsDetail['selftest'], isNotNull);
      expect(controller.diagnosticsReport, contains('charge-limit: ok'));
      expect(controller.diagnosticsReport, contains('thermal zones (1):'));
      expect(controller.diagnosticsReport, contains('daemon: ok'));
      controller.dispose();
    },
  );

  testWidgets('the Daemon screen shows version and runs the self-test', (
    tester,
  ) async {
    final sent = <String>[];
    mockDaemon(
      sent: sent,
      override: (line) =>
          line == 'ACTION selftest' ? 'OK ${jsonEncode(_selftest())}' : '',
    );
    final controller = makeController();
    await pumpApp(tester, controller);

    await tester.scrollUntilVisible(find.text('Daemon version'), 250);
    expect(find.text('Daemon version'), findsOneWidget);
    expect(find.text('2'), findsWidgets);

    final tile = find.widgetWithText(ListTile, 'Daemon');
    await tester.scrollUntilVisible(
      tile,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(tile);
    await tester.pumpAndSettle();
    await tester.tap(tile);
    await tester.pumpAndSettle();

    expect(find.text('Protocol version'), findsOneWidget);
    expect(find.text('@dash-manager-dashd'), findsOneWidget);
    await tester.tap(find.text('Run self-test'));
    await tester.pumpAndSettle();
    expect(sent, contains('ACTION selftest'));
    expect(find.text('daemon'), findsOneWidget);
    controller.dispose();
  });

  testWidgets('the touch screen reports a 1000 Hz output session', (
    tester,
  ) async {
    mockDaemon(
      override: (line) => line == 'GET touch'
          ? 'OK ${jsonEncode({..._touch(), 'rate': 1000, 'panelRate': 240, 'resampled': true, 'resamplerReady': 1000, 'physicalFrames': 240, 'injectedFrames': 1000})}'
          : '',
    );
    final controller = makeController();
    await pumpApp(tester, controller);

    final tile = find.widgetWithText(ListTile, 'Touch');
    await tester.scrollUntilVisible(
      tile,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(tile);
    await tester.pumpAndSettle();
    await tester.tap(tile);
    await tester.pumpAndSettle();

    expect(find.text('1000 Hz Output'), findsWidgets);
    expect(find.textContaining('Precise 1 ms Android output'), findsOneWidget);
    controller.dispose();
  });

  testWidgets('per-app editor writes GPU min/max and CPU min/max ranges', (
    tester,
  ) async {
    final sent = <String>[];
    mockDaemon(sent: sent);
    final controller = makeController();
    await pumpApp(tester, controller);

    await tester.tap(find.text('Per-App'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Add'),
      180,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).first, 'com.game');

    final gpuRange = find.text('GPU range');
    await tester.scrollUntilVisible(
      gpuRange,
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();
    final gpuSwitch = find.descendant(
      of: find.ancestor(of: gpuRange, matching: find.byType(SwitchListTile)),
      matching: find.byType(Switch),
    );
    await tester.tap(gpuSwitch);
    await tester.pumpAndSettle();
    expect(find.text('Min 338 MHz'), findsOneWidget);
    expect(find.text('Max 1612 MHz'), findsOneWidget);

    final cpuRange = find.text('CPU policy0 range');
    await tester.scrollUntilVisible(
      cpuRange,
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();
    final cpuSwitch = find.descendant(
      of: find.ancestor(of: cpuRange, matching: find.byType(SwitchListTile)),
      matching: find.byType(Switch),
    );
    await tester.tap(cpuSwitch);
    await tester.pumpAndSettle();
    expect(find.text('Min 339 MHz'), findsOneWidget);
    expect(find.text('Max 2400 MHz'), findsOneWidget);

    // Drag the CPU policy0 max slider to the slowest step.
    final cpuSliders = find.descendant(
      of: find.ancestor(
        of: find.text('CPU policy0 range'),
        matching: find.byType(Column),
      ),
      matching: find.byType(Slider),
    );
    await tester.ensureVisible(cpuSliders.at(1));
    await tester.pumpAndSettle();
    await tester.drag(cpuSliders.at(1), const Offset(-600, 0));
    await tester.pumpAndSettle();
    expect(find.text('Max 339 MHz'), findsOneWidget);

    await tester.tap(find.text('Save Profile'));
    await tester.pumpAndSettle();

    final writes = sent.where((line) => line.startsWith('SET app.profile '));
    expect(writes, hasLength(1));
    final payload =
        jsonDecode(writes.first.substring('SET app.profile '.length))
            as Map<String, dynamic>;
    final profile = payload['profile'] as Map<String, dynamic>;
    expect(profile['gpu_range'], [338000000, 1612000000]);
    final cpu = profile['cpu'] as Map<String, dynamic>;
    expect((cpu['0'] as Map<String, dynamic>)['range'], [339000, 339000]);
    controller.dispose();
  });

  testWidgets('profile summaries show both min and max frequencies', (
    tester,
  ) async {
    mockDaemon(
      profiles: {
        'com.game': {
          'enabled': true,
          'gpu_range': [416000000, 1196000000],
          'cpu': {
            '7': {
              'range': [1000000, 2800000],
            },
          },
        },
      },
    );
    final controller = makeController();
    await pumpApp(tester, controller);

    await tester.tap(find.text('Per-App'));
    await tester.pumpAndSettle();
    expect(find.textContaining('GPU 416-1196 MHz'), findsOneWidget);
    expect(find.textContaining('cpu7 1000-2800 MHz'), findsOneWidget);
    controller.dispose();
  });

  testWidgets('per-app editor snaps ranges to the kernel OPP steps', (
    tester,
  ) async {
    final sent = <String>[];
    mockDaemon(
      sent: sent,
      profiles: {
        'com.game': {
          'enabled': true,
          'gpu_range': [1000000000, 1400000000],
        },
      },
    );
    final controller = makeController();
    await pumpApp(tester, controller);

    await tester.tap(find.text('Per-App'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Edit'),
      180,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();

    final gpuRange = find.text('GPU range');
    await tester.scrollUntilVisible(
      gpuRange,
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();
    expect(find.text('Min 988 MHz'), findsOneWidget);
    expect(find.text('Max 1300 MHz'), findsOneWidget);
    controller.dispose();
  });

  testWidgets('the FPS meter samples the daemon and shows its layers', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final sent = <String>[];
    var response = '';
    mockDaemon(
      sent: sent,
      override: (line) => line == 'GET fps' ? response : '',
    );
    final controller = makeController();
    await pumpApp(tester, controller);

    await tester.tap(find.text('Monitor'));
    await tester.pumpAndSettle();

    final meter = find.text('FPS meter');
    await tester.scrollUntilVisible(
      meter,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();

    expect(sent, contains('GET fps'));
    // SystemUI is faster, but only the attributed foreground rate leads.
    expect(find.text('com.game/com.game.MainActivity'), findsWidgets);
    expect(find.text('60 FPS'), findsOneWidget);
    expect(find.text('43%'), findsOneWidget);
    expect(find.text('pid 4321'), findsOneWidget);
    expect(find.textContaining('FPSGO scheduler'), findsOneWidget);
    expect(find.textContaining('Frame timestamps unavailable'), findsOneWidget);
    response = 'OK {"layers":[],"measurement":{"status":"no_matching_layer"}}';
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text('com.game/com.game.MainActivity'), findsNothing);
    expect(find.text('60 FPS'), findsNothing);
    expect(
      find.text('No rendering thread matches the detected app.'),
      findsOneWidget,
    );
    response = 'ERR device disconnected';
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text('device disconnected'), findsOneWidget);
    expect(controller.fpsDetail, isEmpty);
    final count = sent.where((line) => line == 'GET fps').length;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump(const Duration(seconds: 2));
    expect(sent.where((line) => line == 'GET fps'), hasLength(count));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    response = 'OK ${jsonEncode(_fps())}';
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text('60 FPS'), findsOneWidget);
    expect(controller.fpsError, isNull);
    controller.dispose();
  });

  testWidgets('performance screen uses the GPU ladder and CPU OPP table', (
    tester,
  ) async {
    final sent = <String>[];
    mockDaemon(sent: sent);
    final controller = makeController();
    await pumpApp(tester, controller);

    await tester.tap(find.text('Tuning'));
    await tester.pumpAndSettle();
    expect(find.text('Min 338 MHz'), findsWidgets);
    expect(find.text('Max 1612 MHz'), findsWidgets);

    // Drag the minimum GPU slider to its fastest step.
    final gpuCard = find.ancestor(
      of: find.text('GPU range'),
      matching: find.byType(SurfaceCard),
    );
    final gpuMinSlider = find.descendant(
      of: gpuCard,
      matching: find.byType(Slider),
    );
    await tester.ensureVisible(gpuMinSlider.first);
    await tester.pumpAndSettle();
    await tester.drag(gpuMinSlider.first, const Offset(600, 0));
    await tester.pumpAndSettle();
    expect(sent.where((line) => line.startsWith('SET gpu.range')), isEmpty);
    final apply = find.descendant(of: gpuCard, matching: find.text('Apply'));
    await tester.ensureVisible(apply);
    await tester.pumpAndSettle();
    await tester.tap(apply);
    await tester.pumpAndSettle();
    expect(sent, contains('SET gpu.range 1612000000 1612000000'));
    controller.dispose();
  });

  testWidgets('a zero GPU bound widens the range instead of pinning it', (
    tester,
  ) async {
    final sent = <String>[];
    mockDaemon(
      sent: sent,
      override: (line) => line == 'GET settings'
          ? 'OK ${jsonEncode(_settings(minHz: 0, maxHz: 1612000000))}'
          : '',
    );
    final controller = makeController();
    await pumpApp(tester, controller);

    await tester.tap(find.text('Tuning'));
    await tester.pumpAndSettle();
    // minHz 0 is "no floor": the slowest step, not the fastest one.
    expect(find.text('Min 338 MHz'), findsWidgets);
    expect(find.text('Max 1612 MHz'), findsWidgets);
    controller.dispose();
  });

  testWidgets('the app theme dialog switches between system, light and dark', (
    tester,
  ) async {
    mockDaemon();
    final controller = makeController();
    await pumpApp(tester, controller);

    expect(
      Theme.of(tester.element(find.text('Dash Manager'))).brightness,
      Brightness.dark,
    );
    final saved = await mockPrefs(tester);
    await tester.tap(find.byTooltip('App theme'));
    await tester.pumpAndSettle();
    final dialog = find.byType(SimpleDialog);
    expect(
      find.descendant(of: dialog, matching: find.text('System')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: dialog, matching: find.text('Light')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: dialog, matching: find.text('Dark')),
      findsOneWidget,
    );
    await tester.tap(find.descendant(of: dialog, matching: find.text('Dark')));
    await tester.pumpAndSettle();
    expect(
      Theme.of(tester.element(find.text('Dash Manager'))).brightness,
      Brightness.dark,
    );
    expect(saved['theme_mode'], 'dark');
    await tester.tap(find.byTooltip('App theme'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(SimpleDialog),
        matching: find.text('System'),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      Theme.of(tester.element(find.text('Dash Manager'))).brightness,
      WidgetsBinding.instance.platformDispatcher.platformBrightness,
    );
    expect(saved['theme_mode'], 'system');
    controller.dispose();
  });

  testWidgets('the saved theme choice is restored on launch', (tester) async {
    mockDaemon();
    await mockPrefs(tester, saved: 'light');
    final controller = makeController();
    await pumpApp(tester, controller);
    expect(
      Theme.of(tester.element(find.text('Dash Manager'))).brightness,
      Brightness.light,
    );
    controller.dispose();
  });

  testWidgets('a dark theme choice survives a restart', (tester) async {
    mockDaemon();
    await mockPrefs(tester, saved: 'dark');
    final controller = makeController();
    await pumpApp(tester, controller);
    expect(
      Theme.of(tester.element(find.text('Dash Manager'))).brightness,
      Brightness.dark,
    );
    controller.dispose();
  });

  testWidgets('the Monitor tab samples metrics and draws its history', (
    tester,
  ) async {
    final sent = <String>[];
    mockDaemon(sent: sent);
    final controller = makeController();
    await pumpApp(tester, controller);

    await tester.tap(find.text('Monitor'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();

    expect(sent, contains('GET metrics'));
    await tester.scrollUntilVisible(
      find.text('LIVE'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('37 %'), findsOneWidget);
    expect(find.text('754 MHz'), findsOneWidget);
    expect(find.text('72 %'), findsWidgets);
    final loadTile = tester.widget<MetricTile>(
      find.byWidgetPredicate(
        (widget) =>
            widget is MetricTile && widget.label == 'Load average · 1 min',
      ),
    );
    expect(loadTile.value, '2.50');
    expect(loadTile.unit, isNull);
    // The history graph is painted once there are two samples.
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    final history = find.text('History');
    await tester.scrollUntilVisible(
      history,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(history, findsOneWidget);
    controller.dispose();
  });

  testWidgets('the overlay card reports the permission and starts the pill', (
    tester,
  ) async {
    mockDaemon();
    final calls = await mockOverlay(tester);
    final controller = makeController();
    await pumpApp(tester, controller);

    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    final toggle = find.widgetWithText(SwitchListTile, 'Show overlay');
    await tester.scrollUntilVisible(
      toggle,
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.ensureVisible(toggle);
    await tester.pumpAndSettle();
    expect(find.text('Metrics'), findsOneWidget);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(calls, contains('start'));
    expect(find.text('ON'), findsOneWidget);

    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(calls, contains('stop'));
    expect(find.text('OFF'), findsOneWidget);
    controller.dispose();
  });

  testWidgets('a missing overlay permission opens the system setting', (
    tester,
  ) async {
    mockDaemon();
    final calls = await mockOverlay(tester, canDraw: false);
    final controller = makeController();
    await pumpApp(tester, controller);

    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    final allow = find.text('Allow overlay permission');
    await tester.scrollUntilVisible(
      allow,
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.ensureVisible(allow);
    await tester.pumpAndSettle();
    await tester.tap(allow);
    await tester.pumpAndSettle();
    expect(calls, contains('permission'));
    controller.dispose();
  });

  test('CPU frequencies show in MHz', () {
    expect(mhzLabel(2400000), '2400');
    expect(mhzLabel(339000), '339');
    expect(mhzLabel(339500), '339.5');
  });

  test('overlay config maps legacy choices and rejects bad values', () {
    final legacy = OverlayConfig.fromLegacy({'fps', 'cpu', 'temp'});
    expect(legacy.fpsEnabled, isTrue);
    expect(legacy.metrics, {'cpu_util', 'hottest'});
    expect(legacy.position, 'top_left');
    expect(const OverlayConfig().position, 'top_center');
    expect(const OverlayConfig().metrics, OverlayConfig.defaultMetrics);

    final normalized = normalizeLegacyMetrics({'gpu', 'battery', 'bogus'});
    expect(normalized.metrics, {'gpu_util', 'bat_percent'});
    expect(normalized.fpsEnabled, isFalse);

    final bad = OverlayConfig.fromMap({
      'style': 'bogus',
      'fpsColor': 'not-a-colour',
      'frameColor': '#ffa940',
      'intervalMs': 777,
      'chartSeconds': 45,
      'position': 'nowhere',
      'metrics': ['cpu_util', 'nope'],
    });
    expect(bad.style, 'default');
    expect(bad.fpsColor, '#4ADE80');
    expect(bad.frameColor, '#FFA940');
    expect(bad.intervalMs, 1000);
    expect(bad.chartSeconds, 30);
    expect(bad.position, 'top_center');
    expect(bad.metrics, {'cpu_util'});
  });

  testWidgets('overlay previews render all three styles', (tester) async {
    for (final style in ['default', 'rtss', 'chart']) {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: OverlayPreview(config: OverlayConfig(style: style)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('60 FPS'), findsWidgets, reason: style);
      if (style == 'rtss') {
        expect(find.text('MT6991'), findsOneWidget);
      }
      if (style == 'chart') {
        // Gauges carry the utilization sample values.
        expect(find.text('52%'), findsWidgets);
        expect(find.text('45%'), findsWidgets);
      }
    }
  });

  test(
    'overlay metric order preserves defaults and rejects unknown entries',
    () {
      final old = OverlayConfig.fromMap({});
      expect(old.metricOrder, isEmpty);
      expect(old.orderedMetricKeys, overlayMetricKeys);
      expect(old.copyWith(style: 'rtss').orderedMetricKeys.take(5), [
        'gpu_temp',
        'gpu_util',
        'gpu_freq',
        'npu_temp',
        'cpu_temp',
      ]);
      final config = OverlayConfig.fromMap({
        'metricOrder': [
          'bat_percent',
          'cpu_freq',
          'gpu_util',
          'cpu_temp',
          'cpu_temp',
          7,
          'invalid',
        ],
        'metrics': ['bat_percent', 'cpu_temp', 'gpu_util', 'cpu_freq'],
      });
      expect(config.metricOrder, [
        'bat_percent',
        'cpu_freq',
        'gpu_util',
        'cpu_temp',
      ]);
      expect(OverlayConfig.fromMap(config.toMap()), config);
      expect(OverlayConfig.fromMap(config.toMap()).hashCode, config.hashCode);
      expect(config.orderedMetricKeys.length, overlayMetricKeys.length);
      for (final style in ['default', 'rtss', 'chart']) {
        expect(config.copyWith(style: style).metricRows, [
          ['bat_percent'],
          ['cpu_freq'],
          ['gpu_util'],
          ['cpu_temp'],
        ]);
      }
      final reversed = config.copyWith(
        metricOrder: config.metricOrder.reversed.toList(),
      );
      expect(reversed, isNot(config));
      expect(reversed.hashCode, isNot(config.hashCode));
      expect(config.copyWith(metrics: {}).metricOrder, config.metricOrder);
      expect(config.copyWith(metrics: {}).metricRows, isEmpty);
      expect(
        OverlayConfig.fromMap({'metricOrder': 'invalid'}).metricOrder,
        isEmpty,
      );
      expect(
        config
            .copyWith(
              metricOrder: ['hottest', 'soc_temp'],
              metrics: {'hottest', 'soc_temp'},
            )
            .metricRows,
        [
          ['hottest', 'soc_temp'],
        ],
      );
    },
  );

  testWidgets('overlay previews honor custom metric order in every style', (
    tester,
  ) async {
    for (final style in ['default', 'rtss', 'chart']) {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: OverlayPreview(
              config: OverlayConfig(
                style: style,
                metrics: const {
                  'bat_percent',
                  'cpu_freq',
                  'gpu_util',
                  'cpu_temp',
                },
                metricOrder: const [
                  'bat_percent',
                  'cpu_freq',
                  'gpu_util',
                  'cpu_temp',
                ],
              ),
            ),
          ),
        ),
      );
      final positions = [
        for (final text in ['85%', '1800MHz', '45%', '42°C'])
          tester.getTopLeft(find.text(text).first).dy,
      ];
      expect(positions, orderedEquals([...positions]..sort()));
      expect(positions.toSet(), hasLength(4));
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets(
    'overlay metric drag persists order and reset preserves visibility',
    (tester) async {
      tester.view.physicalSize = const Size(320, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final saved = <String, Object?>{};
      final calls = await mockOverlay(tester, configOut: saved);
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: SingleChildScrollView(child: OverlayCard())),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Metrics'));
      await tester.pumpAndSettle();
      final first = find.byKey(const ValueKey('overlay-metric-cpu_temp'));
      final second = find.byKey(const ValueKey('overlay-metric-cpu_util'));
      await tester.ensureVisible(first);
      await tester.pumpAndSettle();
      final handle = find.descendant(
        of: second,
        matching: find.byType(ReorderableDragStartListener),
      );
      final gesture = await tester.startGesture(tester.getCenter(handle));
      await tester.pump(const Duration(milliseconds: 100));
      await gesture.moveBy(const Offset(0, -20));
      await tester.pump();
      await gesture.moveBy(const Offset(0, -70));
      await tester.pump();
      await gesture.moveBy(const Offset(0, -70));
      await tester.pump(const Duration(milliseconds: 400));
      await gesture.up();
      await tester.pumpAndSettle();
      expect((saved['metricOrder'] as List).take(2), ['cpu_util', 'cpu_temp']);
      expect(calls.where((call) => call == 'config'), hasLength(1));
      final metrics = Set<String>.from(saved['metrics'] as List);
      final tile = find.widgetWithText(CheckboxListTile, 'CPU utilization');
      await tester.tap(tile);
      await tester.pumpAndSettle();
      expect(saved['metrics'], isNot(contains('cpu_util')));
      expect((saved['metricOrder'] as List).first, 'cpu_util');
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<OverlayPreview>(find.byType(OverlayPreview))
            .config
            .metricOrder
            .first,
        'cpu_util',
      );
      await tester.tap(tile);
      await tester.pumpAndSettle();
      expect(Set<String>.from(saved['metrics'] as List), metrics);
      await tester.ensureVisible(find.text('Reset metric order'));
      await tester.tap(find.text('Reset metric order'));
      await tester.pumpAndSettle();
      expect(saved['metricOrder'], isEmpty);
      expect(Set<String>.from(saved['metrics'] as List), metrics);
      final move = find.byTooltip('Move CPU temperature');
      await tester.ensureVisible(move);
      await tester.tap(move);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Move to bottom'));
      await tester.pumpAndSettle();
      expect((saved['metricOrder'] as List).last, 'cpu_temp');
      await tester.ensureVisible(move);
      await tester.tap(move);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Move to top'));
      await tester.pumpAndSettle();
      expect((saved['metricOrder'] as List).first, 'cpu_temp');
      expect(Set<String>.from(saved['metrics'] as List), metrics);
      expect(tester.takeException(), isNull);
    },
  );

  test('overlay appearance defaults and percentages round trip safely', () {
    final old = OverlayConfig.fromMap({});
    expect(old.textScalePercent, 100);
    expect(old.backgroundOpacityPercent, 80);
    final custom = old.copyWith(
      textScalePercent: 140,
      backgroundOpacityPercent: 25,
    );
    expect(OverlayConfig.fromMap(custom.toMap()), custom);
    expect(custom, isNot(old));
    expect({old, custom}.length, 2);
    final bounded = OverlayConfig.fromMap({
      'textScalePercent': -50,
      'backgroundOpacityPercent': 150,
    });
    expect(bounded.textScalePercent, 80);
    expect(bounded.backgroundOpacityPercent, 100);
    expect(
      OverlayConfig.fromMap({'textScalePercent': 500}).textScalePercent,
      140,
    );
    expect(
      OverlayConfig.fromMap({
        'backgroundOpacityPercent': -5,
      }).backgroundOpacityPercent,
      0,
    );
    expect(
      OverlayConfig.fromMap({
        'textScalePercent': double.nan,
        'backgroundOpacityPercent': double.infinity,
      }),
      old,
    );
  });

  testWidgets('overlay previews apply appearance to every style and pill', (
    tester,
  ) async {
    for (final style in ['default', 'rtss', 'chart']) {
      for (final expanded in [true, false]) {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: OverlayPreview(
                config: OverlayConfig(
                  style: style,
                  expanded: expanded,
                  textScalePercent: 140,
                  backgroundOpacityPercent: 25,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final fps = tester.widget<Text>(find.text('60 FPS').first);
        final baseSize = !expanded
            ? 12
            : (style == 'chart' ? 18 : (style == 'rtss' ? 11 : 13));
        expect(fps.style!.fontSize, closeTo(baseSize * 1.4, 0.001));
        final panel = tester.widget<Container>(
          find
              .descendant(
                of: find.byType(OverlayPreview),
                matching: find.byType(Container),
              )
              .first,
        );
        expect(
          (panel.decoration as BoxDecoration).color!.a,
          closeTo(0.25, 0.001),
        );
        expect(tester.takeException(), isNull);
      }
    }
  });

  testWidgets('overlay settings persist style, FPS toggles and metrics', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    mockDaemon();
    final savedConfig = <String, Object?>{};
    final calls = await mockOverlay(tester, configOut: savedConfig);
    final controller = makeController();
    await pumpApp(tester, controller);

    Finder segment(String label) => find.descendant(
      of: find.byType(SegmentedButton<String>),
      matching: find.text(label),
    );

    Future<void> scrollTo(Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.pumpAndSettle();
    }

    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    await scrollTo(find.text('PREVIEW'));
    expect(find.text('PREVIEW'), findsOneWidget);

    // FPS tab (the default): the interval switch persists its off state.
    final frameTile = find.widgetWithText(SwitchListTile, 'Frame interval');
    expect(
      find.textContaining('Mean presentation interval with SF root'),
      findsOneWidget,
    );
    await scrollTo(frameTile);
    await tester.tap(frameTile);
    await tester.pumpAndSettle();
    expect(savedConfig['showFrameTime'], isFalse);

    // Style tab: switching to RTSS saves the config and the preview follows.
    await scrollTo(segment('Style'));
    await tester.tap(segment('Style'));
    await tester.pumpAndSettle();
    await scrollTo(find.text('RTSS'));
    await tester.tap(find.text('RTSS'));
    await tester.pumpAndSettle();
    expect(calls, contains('config'));
    expect(savedConfig['style'], 'rtss');
    await scrollTo(find.text('MT6991'));
    expect(find.text('MT6991'), findsOneWidget);

    // Slider movement updates the preview; release persists only once.
    final sizeSlider = find.byKey(const ValueKey('overlay-text-size'));
    await scrollTo(sizeSlider);
    final rect = tester.getRect(sizeSlider);
    final beforeDrag = calls.where((call) => call == 'config').length;
    final gesture = await tester.startGesture(
      Offset(rect.left + 24 + (rect.width - 48) / 3, rect.center.dy),
    );
    await gesture.moveTo(Offset(rect.right - 24, rect.center.dy));
    await tester.pump();
    expect(
      tester
          .widget<OverlayPreview>(find.byType(OverlayPreview))
          .config
          .textScalePercent,
      140,
    );
    expect(calls.where((call) => call == 'config').length, beforeDrag);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(savedConfig['textScalePercent'], 140);
    expect(calls.where((call) => call == 'config').length, beforeDrag + 1);
    final opacitySlider = find.byKey(
      const ValueKey('overlay-background-opacity'),
    );
    await scrollTo(opacitySlider);
    await tester.tapAt(tester.getRect(opacitySlider).center);
    await tester.pumpAndSettle();
    expect(savedConfig['backgroundOpacityPercent'], 50);
    expect(savedConfig['textScalePercent'], 140);
    tester.view.physicalSize = const Size(320, 1800);
    await tester.pumpAndSettle();
    await scrollTo(find.byType(OverlayPreview));
    expect(tester.takeException(), isNull);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    final reloaded = tester.widget<OverlayPreview>(find.byType(OverlayPreview));
    expect(reloaded.config.textScalePercent, 140);
    expect(reloaded.config.backgroundOpacityPercent, 50);
    tester.view.physicalSize = const Size(1080, 2400);
    await tester.pumpAndSettle();

    // Metrics tab: disabling CPU utilization removes it from the save.
    await scrollTo(segment('Metrics'));
    await tester.tap(segment('Metrics'));
    await tester.pumpAndSettle();
    final cpuTile = find.widgetWithText(CheckboxListTile, 'CPU utilization');
    await scrollTo(cpuTile);
    await tester.tap(cpuTile);
    await tester.pumpAndSettle();
    final savedMetrics = (savedConfig['metrics'] as List).cast<String>();
    expect(savedMetrics, isNot(contains('cpu_util')));
    expect(savedMetrics, contains('gpu_util'));
    controller.dispose();
  });
}
