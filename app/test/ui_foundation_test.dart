import 'dart:async';

import 'package:dash_manager/src/ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const preferences = MethodChannel('dash_manager/prefs');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() => messenger.setMockMethodCallHandler(preferences, null));

  test('AMOLED and Dark retain distinct page surfaces', () {
    final dark = dashTheme(brightness: Brightness.dark);
    final amoled = dashTheme(brightness: Brightness.dark, amoled: true);
    expect(dark.scaffoldBackgroundColor, const Color(0xFF080A0D));
    expect(amoled.scaffoldBackgroundColor, Colors.black);
    expect(amoled.colorScheme.surface, dark.colorScheme.surface);
    expect(dashTheme(compact: true).visualDensity, VisualDensity.compact);
    expect(
      dashTheme(compact: true).materialTapTargetSize,
      MaterialTapTargetSize.padded,
    );
  });

  testWidgets('shared palette resolves selected system accents', (
    tester,
  ) async {
    const primary = Color(0xFFABCDEF);
    const secondary = Color(0xFFADBECD);
    late DashPalette palette;
    await tester.pumpWidget(
      MaterialApp(
        theme: dashTheme(primary: primary, secondary: secondary),
        home: Builder(
          builder: (context) {
            palette = DashPalette.of(context);
            return const SizedBox();
          },
        ),
      ),
    );
    expect(palette.accent, primary);
    expect(palette.secondary, secondary);
  });

  test('density and reduced motion persist and restore', () async {
    final values = <String, String>{};
    messenger.setMockMethodCallHandler(preferences, (call) async {
      final args = Map<String, Object?>.from(call.arguments as Map);
      final key = args['key']! as String;
      if (call.method == 'get') return values[key];
      values[key] = args['value']! as String;
      return null;
    });
    final first = DashThemeController();
    await first.setCompact(true);
    await first.setReduceMotion(true);
    first.dispose();
    final restored = DashThemeController();
    await restored.restoreOptions();
    expect(restored.compact, isTrue);
    expect(restored.reduceMotion, isTrue);
    restored.dispose();
  });

  test('restoring preferences never overwrites new selections', () async {
    final pending = Completer<String?>();
    messenger.setMockMethodCallHandler(preferences, (call) async {
      if (call.method == 'get') return pending.future;
      return null;
    });
    final controller = DashThemeController();
    final restore = controller.restoreOptions();
    await controller.setCompact(true);
    await controller.setReduceMotion(true);
    pending.complete('false');
    await restore;
    expect(controller.compact, isTrue);
    expect(controller.reduceMotion, isTrue);
    controller.dispose();
  });

  test('restoration can finish after controller disposal', () async {
    final pending = Completer<String?>();
    messenger.setMockMethodCallHandler(preferences, (_) => pending.future);
    final controller = DashThemeController();
    final restore = controller.restoreOptions();
    controller.dispose();
    pending.complete('true');
    await expectLater(restore, completes);
  });

  for (final (width, scale, columns) in [
    (320.0, 1.0, 1),
    (320.0, 2.0, 1),
    (1000.0, 1.0, 4),
  ]) {
    testWidgets('metric grid fits width $width and text scale $scale', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(Size(width, 1000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          theme: dashTheme(brightness: Brightness.dark),
          home: MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(scale)),
            child: const Scaffold(
              body: SingleChildScrollView(
                child: MetricGrid(
                  children: [
                    MetricTile(
                      label: 'CPU temperature',
                      value: '42.5',
                      unit: '°C',
                    ),
                    MetricTile(
                      label: 'GPU frequency',
                      value: '1300',
                      unit: 'MHz',
                    ),
                    MetricTile(
                      label: 'Battery current',
                      value: '-2400',
                      unit: 'mA',
                    ),
                    MetricTile(
                      label: 'Memory usage',
                      value: '12.5',
                      unit: 'GB',
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      final tiles = find.byType(MetricTile);
      final first = tester.getTopLeft(tiles.at(0));
      final second = tester.getTopLeft(tiles.at(1));
      expect(
        columns == 1 ? second.dy > first.dy : second.dy == first.dy,
        isTrue,
      );
      for (var i = 0; i < 4; i++) {
        final rect = tester.getRect(tiles.at(i));
        expect(rect.left, greaterThanOrEqualTo(0));
        expect(rect.right, lessThanOrEqualTo(width));
      }
    });
  }
}
