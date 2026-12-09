import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:win_deck/main.dart';

Future<void> _openAppsPage(WidgetTester tester) async {
  await tester.drag(find.byType(PageView), const Offset(0, -500));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('home screen shows the deck apps', (tester) async {
    await tester.pumpWidget(const WinDeckApp());

    expect(find.text('Control Panel'), findsOneWidget);
    expect(find.text('Connected'), findsOneWidget);

    await _openAppsPage(tester);

    expect(find.text('Spotify'), findsOneWidget);
    expect(find.text('Chrome'), findsOneWidget);
    expect(find.text('VS Code'), findsOneWidget);
    expect(find.text('GitHub'), findsOneWidget);
    expect(find.text('Terminal'), findsOneWidget);
    expect(find.text('ChatGPT'), findsOneWidget);
    expect(find.text('Edge'), findsOneWidget);
    expect(find.text('Task Manager'), findsOneWidget);
  });

  testWidgets('portrait screen uses a two column app grid', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const WinDeckApp());
    await _openAppsPage(tester);

    final spotify = tester.getCenter(find.text('Spotify'));
    final chrome = tester.getCenter(find.text('Chrome'));
    final vsCode = tester.getCenter(find.text('VS Code'));

    expect(chrome.dy, closeTo(spotify.dy, 0.5));
    expect(chrome.dx, greaterThan(spotify.dx));
    expect(vsCode.dy, greaterThan(spotify.dy));
  });

  testWidgets('control panel shows the battery status', (tester) async {
    const channel = MethodChannel('win_deck/battery');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'getBatteryStatus') {
            return {'level': 87, 'charging': false, 'plugged': false};
          }
          return null;
        });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null),
    );

    await tester.pumpWidget(const WinDeckApp());
    await tester.pumpAndSettle();

    expect(find.text('87%'), findsOneWidget);
  });

  testWidgets('dock selection glides to the tapped item', (tester) async {
    await tester.pumpWidget(const WinDeckApp());

    AnimatedPositioned indicator() =>
        tester.widget<AnimatedPositioned>(find.byType(AnimatedPositioned));

    final initialLeft = indicator().left!;
    expect(indicator().duration, const Duration(milliseconds: 340));

    await tester.tap(find.byIcon(Icons.headphones_outlined));
    await tester.pump();

    expect(indicator().left, greaterThan(initialLeft));

    await tester.pumpAndSettle();
  });
}
