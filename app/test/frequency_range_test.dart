import 'package:dash_manager/src/screens/tuning_screen.dart';
import 'package:dash_manager/src/ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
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
