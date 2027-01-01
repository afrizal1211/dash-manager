import 'package:dash_manager/src/screens/tuning_screen.dart';
import 'package:dash_manager/src/ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('frequency steps use only positive published operating points', () {
    expect(frequencySteps([]), isEmpty);
    expect(frequencySteps([0, -1]), isEmpty);
    expect(frequencySteps([300, 100, 300, 0, 200]), [100, 200, 300]);
  });

  testWidgets('missing steps never offer a fallback slider or Apply', (
    tester,
  ) async {
    final writes = <(int, int)>[];
    final toggles = <bool>[];
    Future<void> show(bool enabled) => tester.pumpWidget(
      MaterialApp(
        theme: dashTheme(),
        home: Scaffold(
          body: FrequencyRangeField(
            title: 'GPU range',
            subtitle: 'Kernel steps',
            enabled: enabled,
            staged: true,
            stepsHz: const [0, -1],
            minHz: 100000000,
            maxHz: 300000000,
            onToggle: toggles.add,
            onChanged: (low, high) => writes.add((low, high)),
          ),
        ),
      ),
    );
    await show(false);
    expect(
      tester.widget<SwitchListTile>(find.byType(SwitchListTile)).onChanged,
      isNull,
    );
    expect(find.byType(Slider), findsNothing);
    expect(find.text('Apply'), findsNothing);
    expect(
      find.text('Frequency steps unavailable from kernel'),
      findsOneWidget,
    );
    await show(true);
    expect(find.text('Saved range: 100 MHz – 300 MHz'), findsOneWidget);
    await tester.tap(find.byType(SwitchListTile));
    expect(toggles, [false]);
    expect(writes, isEmpty);
  });

  testWidgets('unsupported requested bounds remain visible until adjusted', (
    tester,
  ) async {
    final writes = <(int, int)>[];
    await tester.pumpWidget(
      MaterialApp(
        theme: dashTheme(),
        home: Scaffold(
          body: FrequencyRangeField(
            title: 'GPU range',
            subtitle: 'Kernel steps',
            enabled: true,
            staged: true,
            stepsHz: const [100000000, 200000000, 300000000],
            minHz: 150000000,
            maxHz: 300000000,
            onChanged: (low, high) => writes.add((low, high)),
          ),
        ),
      ),
    );
    expect(
      find.textContaining('Requested range unavailable: 150 MHz'),
      findsOneWidget,
    );
    expect(
      tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
      isNull,
    );
    tester.widget<Slider>(find.byType(Slider).first).onChanged!(1);
    await tester.pump();
    expect(find.textContaining('Requested range unavailable'), findsNothing);
    await tester.tap(find.text('Apply'));
    expect(writes, [(200000000, 300000000)]);
  });

  testWidgets('staged range writes only on Apply and Reset discards edits', (
    tester,
  ) async {
    final writes = <(int, int)>[];
    await tester.pumpWidget(
      MaterialApp(
        theme: dashTheme(),
        home: Scaffold(
          body: FrequencyRangeField(
            title: 'GPU',
            subtitle: 'Kernel steps',
            enabled: true,
            staged: true,
            stepsHz: const [100000000, 200000000, 300000000],
            minHz: 100000000,
            maxHz: 300000000,
            onChanged: (low, high) => writes.add((low, high)),
          ),
        ),
      ),
    );
    tester.widget<Slider>(find.byType(Slider).first).onChanged!(1);
    await tester.pump();
    expect(writes, isEmpty);
    expect(find.text('Min 200 MHz'), findsOneWidget);
    await tester.tap(find.text('Reset'));
    await tester.pump();
    expect(find.text('Min 100 MHz'), findsOneWidget);
    expect(writes, isEmpty);
    tester.widget<Slider>(find.byType(Slider).first).onChanged!(1);
    await tester.pump();
    await tester.tap(find.text('Apply'));
    await tester.pump();
    expect(writes, [(200000000, 300000000)]);
  });
}
