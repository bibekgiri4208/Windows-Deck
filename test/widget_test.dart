import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:win_deck/main.dart';

void main() {
  testWidgets('home screen shows the profile bar and deck apps', (
    tester,
  ) async {
    await tester.pumpWidget(const WinDeckApp());

    expect(find.textContaining(RegExp(r'^\d{1,2}:\d{2}$')), findsOneWidget);

    final clockCenter = tester.getCenter(
      find.textContaining(RegExp(r'^\d{1,2}:\d{2}$')),
    );
    final barCenter = tester.getCenter(find.byTooltip('Productivity'));
    expect(clockCenter.dy, closeTo(barCenter.dy, 1.0));

    final spotifyCard = find.byWidgetPredicate(
      (widget) => widget is Semantics && widget.properties.label == 'Spotify',
    );
    final clockRect = tester.getRect(
      find.textContaining(RegExp(r'^\d{1,2}:\d{2}$')),
    );
    expect(clockRect.left, closeTo(tester.getTopLeft(spotifyCard).dx, 0.5));

    expect(find.byTooltip('Productivity'), findsOneWidget);
    expect(find.byTooltip('Entertainment'), findsOneWidget);
    expect(find.byTooltip('Multimedia'), findsOneWidget);
    expect(find.byTooltip('System controls'), findsOneWidget);
    expect(find.byTooltip('Custom profile'), findsOneWidget);
    expect(find.text('Connected'), findsOneWidget);

    expect(find.text('Spotify'), findsOneWidget);
    expect(find.text('Chrome'), findsOneWidget);
    expect(find.text('VS Code'), findsOneWidget);
    expect(find.text('GitHub'), findsOneWidget);
    expect(find.text('Terminal'), findsOneWidget);
    expect(find.text('ChatGPT'), findsOneWidget);
    expect(find.text('Edge'), findsOneWidget);
    expect(find.text('Task Manager'), findsOneWidget);
  });

  testWidgets('landscape screen uses a four column app grid', (tester) async {
    tester.view.physicalSize = const Size(900, 420);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const WinDeckApp());

    final spotify = tester.getCenter(find.text('Spotify'));
    final chrome = tester.getCenter(find.text('Chrome'));
    final vsCode = tester.getCenter(find.text('VS Code'));
    final github = tester.getCenter(find.text('GitHub'));
    final terminal = tester.getCenter(find.text('Terminal'));

    expect(chrome.dy, closeTo(spotify.dy, 0.5));
    expect(vsCode.dy, closeTo(spotify.dy, 0.5));
    expect(github.dy, closeTo(spotify.dy, 0.5));
    expect(chrome.dx, greaterThan(spotify.dx));
    expect(terminal.dy, greaterThan(spotify.dy));
  });

  testWidgets('top bar shows the battery status', (tester) async {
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

  testWidgets('tapping a profile selects it without hiding the apps', (
    tester,
  ) async {
    await tester.pumpWidget(const WinDeckApp());

    Color? iconColor(String label) => tester
        .widget<Icon>(
          find.descendant(
            of: find.byTooltip(label),
            matching: find.byType(Icon),
          ),
        )
        .color;

    expect(iconColor('Productivity'), Colors.white);

    AnimatedPositioned highlight() =>
        tester.widget<AnimatedPositioned>(find.byType(AnimatedPositioned));

    final initialLeft = highlight().left!;
    expect(highlight().duration, const Duration(milliseconds: 320));

    await tester.tap(find.byTooltip('Entertainment'));
    await tester.pumpAndSettle();

    expect(highlight().left, greaterThan(initialLeft));
    expect(iconColor('Entertainment'), Colors.white);
    expect(iconColor('Productivity'), isNot(Colors.white));
    expect(find.text('Spotify'), findsOneWidget);
  });
}
