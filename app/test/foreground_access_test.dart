import 'package:dash_manager/src/screens/foreground_access_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const channel = MethodChannel('dash_manager/apps');

  testWidgets('access state refreshes after settings and on resume', (
    tester,
  ) async {
    var enabled = false;
    var connected = false;
    final calls = <String>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      return call.method == 'detectionStatus'
          ? {'enabled': enabled, 'connected': connected}
          : null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: ForegroundAccessCard())),
    );
    await tester.pumpAndSettle();
    expect(find.text('Accessibility is off'), findsOneWidget);
    await tester.tap(find.byType(ExpansionTile));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Accessibility settings'));
    await tester.pumpAndSettle();
    expect(calls, contains('accessibilitySettings'));
    enabled = true;
    await tester.tap(find.text('Check status'));
    await tester.pumpAndSettle();
    expect(
      find.text('Accessibility enabled; waiting for service'),
      findsOneWidget,
    );
    connected = true;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('Detection service connected'), findsOneWidget);
    expect(
      calls.every(
        (call) => call == 'detectionStatus' || call == 'accessibilitySettings',
      ),
      isTrue,
    );
  });

  testWidgets(
    'platform failure keeps status unavailable and reports settings failure',
    (tester) async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        throw PlatformException(code: 'settings-unavailable');
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: ForegroundAccessCard())),
      );
      await tester.pumpAndSettle();
      expect(find.text('Accessibility status unavailable'), findsOneWidget);
      await tester.tap(find.byType(ExpansionTile));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Accessibility settings'));
      await tester.pumpAndSettle();
      expect(find.text('Could not open Android settings'), findsOneWidget);
    },
  );
}
