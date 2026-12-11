import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:win_deck/home/home_screen.dart';
import 'package:win_deck/main.dart';
import 'package:win_deck/pc/pc_service.dart';

Map<String, String> _mockStorage() {
  const channel = MethodChannel('win_deck/storage');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final values = <String, String>{};
  messenger.setMockMethodCallHandler(channel, (call) async {
    final arguments = call.arguments as Map<Object?, Object?>;
    final key = arguments['key'] as String;
    if (call.method == 'getString') return values[key];
    if (call.method == 'remove') {
      values.remove(key);
    } else {
      values[key] = arguments['value'] as String;
    }
    return null;
  });
  addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
  return values;
}

Finder _presetOption(String label) => find.ancestor(
  of: find.text(label),
  matching: find.byWidgetPredicate((widget) => widget is CheckedPopupMenuItem),
);

class _ShortcutTestService extends PcService {
  final launchedIds = <String>[];
  final selectedProfiles = <String>[];

  @override
  Future<bool> launchShortcut(String id) async {
    launchedIds.add(id);
    return true;
  }

  @override
  Future<bool> selectGridProfile(String id) async {
    selectedProfiles.add(id);
    return true;
  }
}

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

    final chromeCard = find.byWidgetPredicate(
      (widget) => widget is Semantics && widget.properties.label == 'Chrome',
    );
    final clockRect = tester.getRect(
      find.textContaining(RegExp(r'^\d{1,2}:\d{2}$')),
    );
    expect(clockRect.left, closeTo(tester.getTopLeft(chromeCard).dx, 0.5));

    expect(find.byTooltip('Productivity'), findsOneWidget);
    expect(find.byTooltip('Multimedia'), findsOneWidget);
    expect(find.byTooltip('System'), findsOneWidget);
    expect(find.text('Connected'), findsNothing);
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is Semantics && widget.properties.label == 'PC connection',
      ),
      findsOneWidget,
    );

    expect(find.text('Chrome'), findsOneWidget);
    expect(find.text('GitHub'), findsOneWidget);
    expect(find.text('VS Code'), findsOneWidget);
    expect(find.text('ChatGPT'), findsOneWidget);
    expect(find.text('Gemini'), findsOneWidget);
    expect(find.text('Unity Hub'), findsOneWidget);
    expect(find.text('File Explorer'), findsOneWidget);
    expect(find.text('Claude'), findsOneWidget);
    expect(find.text('Spotify'), findsNothing);
  });

  testWidgets('Connect button opens the PC connection panel', (tester) async {
    await tester.pumpWidget(const WinDeckApp());

    final dot = find.byWidgetPredicate(
      (widget) =>
          widget is Semantics && widget.properties.label == 'PC connection',
    );
    expect(dot, findsOneWidget);

    await tester.tap(dot);
    await tester.pumpAndSettle();

    expect(find.text('PC CONNECTION'), findsOneWidget);
    expect(find.text('Find my PC'), findsOneWidget);
    expect(find.text('CONNECT BY ADDRESS'), findsOneWidget);

    await tester.tap(find.byTooltip('Close PC panel'));
    await tester.pumpAndSettle();

    expect(find.text('PC CONNECTION'), findsNothing);
  });

  testWidgets(
    'successful connection returns to the deck with Connected in the bar',
    (tester) async {
      final service = PcService();
      addTearDown(service.dispose);
      await tester.pumpWidget(
        MaterialApp(home: HomeScreen(pcService: service)),
      );
      await tester.tap(find.byTooltip('Multimedia'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('PC connection'));
      await tester.pumpAndSettle();
      expect(find.text('Find my PC'), findsOneWidget);

      service.debugApplyTelemetry(PcTelemetry.fromJson({}));
      await tester.pumpAndSettle();
      expect(find.text('Connected'), findsOneWidget);
      expect(find.text('PC CONNECTION'), findsNothing);
      expect(find.text('Task Manager'), findsNothing);
      expect(find.text('Lock PC'), findsNothing);
      expect(find.text('Previous'), findsOneWidget);

      await tester.tap(find.byTooltip('PC connection'));
      await tester.pumpAndSettle();
      expect(find.text('Disconnect'), findsOneWidget);
      await tester.tap(find.text('Disconnect'));
      await tester.pumpAndSettle();
      expect(service.isConnected, isFalse);
      expect(find.text('Connect'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('landscape screen uses a four column app grid', (tester) async {
    tester.view.physicalSize = const Size(900, 420);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const WinDeckApp());

    final chrome = tester.getCenter(find.text('Chrome'));
    final github = tester.getCenter(find.text('GitHub'));
    final vsCode = tester.getCenter(find.text('VS Code'));
    final chatGpt = tester.getCenter(find.text('ChatGPT'));
    final gemini = tester.getCenter(find.text('Gemini'));

    expect(github.dy, closeTo(chrome.dy, 0.5));
    expect(vsCode.dy, closeTo(chrome.dy, 0.5));
    expect(chatGpt.dy, closeTo(chrome.dy, 0.5));
    expect(github.dx, greaterThan(chrome.dx));
    expect(gemini.dy, greaterThan(chrome.dy));
  });

  testWidgets(
    'PC grid sizes fill their slots and restore offline after restart',
    (tester) async {
      tester.view.physicalSize = const Size(640, 360);
      tester.view.devicePixelRatio = 1.0;
      tester.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      final values = _mockStorage();
      final service = PcService();
      addTearDown(service.dispose);
      final app = MaterialApp(home: HomeScreen(pcService: service));
      final emptySlots = find.byKey(const ValueKey('empty-app-slot'));
      await tester.pumpWidget(app);
      await tester.pumpAndSettle();
      expect(emptySlots, findsNothing);

      for (final (rows, columns, emptyCount) in [
        (2, 5, 2),
        (3, 4, 4),
        (2, 4, 0),
        (3, 5, 7),
      ]) {
        final saved = '${rows}x$columns';
        service.debugApplyTelemetry(
          PcTelemetry.fromJson({
            'appGrid': {'rows': rows, 'columns': columns, 'revision': saved},
          }),
        );
        await tester.pumpAndSettle();

        final chrome = tester.getCenter(find.text('Chrome'));
        final gemini = tester.getCenter(find.text('Gemini'));
        if (columns == 5) {
          expect(gemini.dy, closeTo(chrome.dy, 1));
          expect(gemini.dx, greaterThan(chrome.dx));
        } else {
          expect(gemini.dy, greaterThan(chrome.dy));
        }
        expect(emptySlots, findsNWidgets(emptyCount));
        expect(values['grid.layout'], saved);
        expect(tester.takeException(), isNull);
      }

      await tester.tap(find.byTooltip('Multimedia'));
      await tester.pumpAndSettle();
      expect(emptySlots, findsNothing);
      expect(find.text('Previous'), findsOneWidget);

      await service.disconnect();
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(app);
      await tester.pumpAndSettle();
      expect(emptySlots, findsNWidgets(7));

      tester.view.physicalSize = const Size(480, 240);
      await tester.pumpAndSettle();
      expect(emptySlots, findsNWidgets(7));
      expect(
        tester.getCenter(find.text('Gemini')).dy,
        closeTo(tester.getCenter(find.text('Chrome')).dy, 1),
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'the PC grid replaces a legacy phone override even on the same revision',
    (tester) async {
      final values = _mockStorage()..['grid.layout'] = '2x5|first';
      final service = PcService();
      addTearDown(service.dispose);
      final app = MaterialApp(home: HomeScreen(pcService: service));
      final emptySlots = find.byKey(const ValueKey('empty-app-slot'));

      void update(int rows, int columns, String revision) {
        service.debugApplyTelemetry(
          PcTelemetry.fromJson({
            'appGrid': {'rows': rows, 'columns': columns, 'revision': revision},
          }),
        );
      }

      await tester.pumpWidget(app);
      await tester.pumpAndSettle();
      expect(emptySlots, findsNWidgets(2));

      await tester.tap(find.byTooltip('Multimedia'));
      await tester.pumpAndSettle();
      update(3, 5, 'first');
      await tester.pumpAndSettle();
      expect(find.text('Previous'), findsOneWidget);
      expect(values['grid.layout'], '3x5');

      await tester.tap(find.byTooltip('Productivity'));
      await tester.pumpAndSettle();
      expect(emptySlots, findsNWidgets(7));
      update(3, 5, 'first');
      await tester.pumpAndSettle();
      expect(emptySlots, findsNWidgets(7));

      update(9, 9, 'invalid');
      await tester.pumpAndSettle();
      expect(emptySlots, findsNWidgets(7));

      service.debugApplyTelemetry(
        PcTelemetry.fromJson({'activeProfileId': 'default'}),
      );
      await tester.pumpAndSettle();
      expect(emptySlots, findsNothing);
      expect(values['grid.layout'], '2x4');

      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('synced shortcuts page in grid order and launch by ID', (
    tester,
  ) async {
    final values = _mockStorage();
    final service = _ShortcutTestService();
    addTearDown(service.dispose);
    final screen = MaterialApp(home: HomeScreen(pcService: service));
    await tester.pumpWidget(screen);
    await tester.pumpAndSettle();

    service.debugApplyTelemetry(
      PcTelemetry.fromJson({
        'shortcuts': [
          {'id': 'web-youtube', 'name': 'YouTube', 'icon': 'youtube'},
          for (var i = 1; i <= 8; i++)
            {'id': 'app-$i', 'name': 'Windows App $i', 'icon': 'app'},
        ],
      }),
    );
    await tester.pumpAndSettle();
    expect(values['grid.shortcuts'], contains('web-youtube'));
    expect(find.text('YouTube'), findsOneWidget);
    expect(find.text('Windows App 8'), findsNothing);

    await tester.tap(find.text('YouTube'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Next grid page'));
    await tester.pumpAndSettle();
    expect(find.text('YouTube'), findsNothing);
    await tester.tap(find.text('Windows App 8'));
    await tester.pumpAndSettle();
    expect(service.launchedIds, ['web-youtube', 'app-8']);

    await service.disconnect();
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(screen);
    await tester.pumpAndSettle();
    expect(find.text('YouTube'), findsOneWidget);
    await tester.tap(find.text('YouTube'));
    await tester.pumpAndSettle();
    expect(service.launchedIds, hasLength(2));
    expect(find.text('Find my PC'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'grid menu switches named profiles and receives their own grids',
    (tester) async {
      _mockStorage();
      final service = _ShortcutTestService();
      addTearDown(service.dispose);
      await tester.pumpWidget(
        MaterialApp(home: HomeScreen(pcService: service)),
      );
      await tester.pumpAndSettle();

      void profile(String id, String name, int rows, int columns) {
        service.debugApplyTelemetry(
          PcTelemetry.fromJson({
            'activeProfileId': id,
            'profiles': [
              {'id': 'work', 'name': 'Work'},
              {'id': 'play', 'name': 'Play'},
            ],
            'appGrid': {'rows': rows, 'columns': columns, 'revision': id},
            'shortcuts': [
              {'id': id, 'name': name, 'icon': 'app'},
            ],
          }),
        );
      }

      profile('work', 'VS Code', 2, 4);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('App grid presets'));
      await tester.pumpAndSettle();
      expect(find.text('Rows × columns'), findsNothing);
      expect(find.text('2 × 4'), findsNothing);
      expect(
        tester.widget<CheckedPopupMenuItem>(_presetOption('Work')).checked,
        isTrue,
      );
      await tester.tap(_presetOption('Play'));
      await tester.pumpAndSettle();
      expect(service.selectedProfiles, ['play']);

      profile('play', 'Steam', 3, 5);
      await tester.pumpAndSettle();
      expect(find.text('Steam'), findsOneWidget);
      expect(find.text('VS Code'), findsNothing);
      expect(find.byKey(const ValueKey('empty-app-slot')), findsNWidgets(14));

      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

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

  testWidgets('PC panel fits above the keyboard on a small phone', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(640, 360);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const WinDeckApp());

    await tester.tap(find.byTooltip('PC connection'));
    await tester.pumpAndSettle();

    // Simulate the soft keyboard opening while the address field is focused.
    tester.view.viewInsets = const FakeViewPadding(bottom: 160);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpAndSettle();

    expect(find.text('Find my PC'), findsOneWidget);

    await tester.enterText(find.byType(TextField).last, '192.168.1.25');
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
  });

  testWidgets('deck stays responsive on a narrow phone', (tester) async {
    tester.view.physicalSize = const Size(480, 300);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const WinDeckApp());
    await tester.pumpAndSettle();

    expect(find.byTooltip('Productivity'), findsOneWidget);
    expect(find.text('Chrome'), findsOneWidget);
    expect(tester.takeException(), isNull);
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

    await tester.tap(find.byTooltip('Multimedia'));
    await tester.pump();

    final mediaCard = find.byWidgetPredicate(
      (widget) => widget is Semantics && widget.properties.label == 'Previous',
    );
    final buttonCenter = tester.getCenter(find.byTooltip('Multimedia'));
    final enteringCard = tester.getCenter(mediaCard);
    expect((enteringCard - buttonCenter).distance, lessThan(2.0));

    await tester.pumpAndSettle();
    final restingCard = tester.getCenter(mediaCard);
    expect((restingCard - buttonCenter).distance, greaterThan(40));

    expect(highlight().left, greaterThan(initialLeft));
    expect(iconColor('Multimedia'), Colors.white);
    expect(iconColor('Productivity'), isNot(Colors.white));
    expect(find.text('Previous'), findsOneWidget);
    expect(find.text('Play / Pause'), findsOneWidget);
    expect(find.text('Next'), findsOneWidget);
    expect(find.text('Gemini'), findsNothing);
  });

  testWidgets('system profile shows live PC metrics', (tester) async {
    await tester.pumpWidget(const WinDeckApp());

    await tester.tap(find.byTooltip('System'));
    await tester.pumpAndSettle();

    expect(find.text('CPU'), findsOneWidget);
    expect(find.text('GPU'), findsOneWidget);
    expect(find.text('MEMORY'), findsOneWidget);
    expect(find.text('UPTIME'), findsOneWidget);
    expect(find.text('STORAGE'), findsOneWidget);
    expect(find.text('POWER'), findsNothing);
    expect(find.text('Connect to your PC'), findsWidgets);
    expect(tester.takeException(), isNull);
  });
}
