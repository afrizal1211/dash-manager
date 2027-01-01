import 'dart:async';
import 'dart:convert';

import 'package:dash_manager/src/screens/app_identity.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _apps = MethodChannel('dash_manager/apps');

Widget identity(String package, {String? label}) => MaterialApp(
  home: Scaffold(
    body: AppIdentity(
      package: package,
      label: label,
      builder: (context, label, icon) =>
          ListTile(leading: icon, title: Text(label)),
    ),
  ),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_apps, null);
  });

  testWidgets('loads label and icon once across rebuilds', (tester) async {
    final calls = <MethodCall>[];
    final icon = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jRZkAAAAASUVORK5CYII=',
    );
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(_apps, (
      call,
    ) async {
      calls.add(call);
      return {'label': 'Game name', 'icon': icon};
    });
    await tester.pumpWidget(identity('com.game'));
    await tester.pumpAndSettle();
    expect(find.text('Game name'), findsOneWidget);
    final image = tester.widget<Image>(find.byType(Image));
    expect((image.image as MemoryImage).bytes, icon);
    await tester.pumpWidget(identity('com.game'));
    await tester.pumpAndSettle();
    expect(calls.length, 1);
    expect(calls.single.method, 'identity');
    expect(calls.single.arguments, {'package': 'com.game'});
  });

  testWidgets('package changes discard stale responses and visible identity', (
    tester,
  ) async {
    final first = Completer<Map<String, dynamic>>();
    final second = Completer<Map<String, dynamic>>();
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(_apps, (
      call,
    ) {
      return call.arguments['package'] == 'com.first'
          ? first.future
          : second.future;
    });
    await tester.pumpWidget(identity('com.first'));
    await tester.pump();
    await tester.pumpWidget(identity('com.second'));
    await tester.pump();
    first.complete({'label': 'Old game'});
    await tester.pumpAndSettle();
    expect(find.text('Old game'), findsNothing);
    expect(find.text('com.second'), findsOneWidget);
    second.complete({'label': 'New game'});
    await tester.pumpAndSettle();
    expect(find.text('New game'), findsOneWidget);
    await tester.pumpWidget(identity(''));
    await tester.pumpAndSettle();
    expect(find.text('New game'), findsNothing);
  });

  for (final mode in ['missing', 'denied', 'unavailable']) {
    testWidgets('uses fallback when package identity is $mode', (tester) async {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(_apps, (
        call,
      ) async {
        if (mode == 'denied') throw PlatformException(code: 'denied');
        if (mode == 'unavailable') throw MissingPluginException();
        return null;
      });
      await tester.pumpWidget(identity('com.missing'));
      await tester.pumpAndSettle();
      expect(find.text('com.missing'), findsOneWidget);
      expect(find.byIcon(Icons.apps_outlined), findsOneWidget);
      await tester.pumpWidget(identity('com.missing', label: 'Listed game'));
      await tester.pumpAndSettle();
      expect(find.text('Listed game'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
