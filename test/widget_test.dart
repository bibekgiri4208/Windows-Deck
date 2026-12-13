import 'dart:async';
import 'dart:convert';
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:win_deck/home/home_screen.dart';
import 'package:win_deck/home/pc_panel.dart';
import 'package:win_deck/main.dart';
import 'package:win_deck/pc/pc_service.dart';

const _testShortcutPng =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGNkYPj/HwADBwIA73jVcQAAAABJRU5ErkJggg==';

Future<void> _pumpSplashFrames(WidgetTester tester, int milliseconds) async {
  for (var remaining = milliseconds; remaining > 0; remaining -= 16) {
    await tester.pump(Duration(milliseconds: remaining.clamp(0, 16)));
  }
}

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
  final icons = <String, Uint8List>{};
  bool launchSucceeds = true;

  @override
  Uint8List? shortcutIcon(String id) => icons[id];

  @override
  Future<bool> launchShortcut(String id) async {
    launchedIds.add(id);
    return launchSucceeds;
  }

  @override
  Future<bool> selectGridProfile(String id) async {
    selectedProfiles.add(id);
    return true;
  }
}

class _PairingTestService extends PcService {
  @override
  PcConnectionState get state => PcConnectionState.pairing;
}

void main() {
  testWidgets(
    'launch keeps the stagger after a slow frame and lifts the title',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(480, 200);
      tester.view.padding = const FakeViewPadding(left: 38, right: 26);
      tester.platformDispatcher.textScaleFactorTestValue = 2.0;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetPadding);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      final firstFrame = Completer<void>();
      await tester.pumpWidget(
        WinDeckApp(firstFrameRendered: firstFrame.future),
      );
      final title = find.text('Win Deck');
      final titleFade = find.byWidgetPredicate(
        (widget) =>
            widget is FadeTransition &&
            widget.child is Text &&
            (widget.child! as Text).data == 'Win Deck',
      );
      final logoAndTitle = find
          .ancestor(of: titleFade, matching: find.byType(Column))
          .first;
      final cubeFades = find.descendant(
        of: logoAndTitle,
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is FadeTransition && widget.child is MatrixTransition,
        ),
      );
      final firstCube = find.descendant(
        of: cubeFades.first,
        matching: find.byType(Container),
      );
      final lastCube = find.descendant(
        of: cubeFades.last,
        matching: find.byType(Container),
      );
      final splashFade = find.ancestor(
        of: logoAndTitle,
        matching: find.byWidgetPredicate(
          (widget) => widget is FadeTransition && widget.child is Material,
        ),
      );
      List<double> cubeOpacities() => tester
          .widgetList<FadeTransition>(cubeFades)
          .map((tile) => tile.opacity.value)
          .toList();

      expect(cubeOpacities(), [0.28, 0, 0, 0]);
      expect(find.byType(HomeScreen), findsNothing);
      await tester.pump(const Duration(seconds: 2));
      expect(cubeOpacities(), [0.28, 0, 0, 0]);

      firstFrame.complete();
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      expect(cubeOpacities(), [0.28, 0, 0, 0]);
      expect(tester.widget<FadeTransition>(titleFade).opacity.value, 0);
      expect(find.byType(HomeScreen), findsNothing);

      // The stalled frame counts as 40 ms, not the full two seconds.
      await _pumpSplashFrames(tester, 195);
      expect(cubeOpacities(), [inExclusiveRange(0.28, 1), 0, 0, 0]);
      final earlyCubeWidth = tester.getRect(firstCube).width;
      await _pumpSplashFrames(tester, 140);
      expect(cubeOpacities().take(2), everyElement(greaterThan(0)));
      expect(cubeOpacities().skip(2), [0, 0]);
      expect(
        tester.getRect(firstCube).width,
        greaterThan(earlyCubeWidth * 1.35),
      );

      await _pumpSplashFrames(tester, 60);
      final squash = tester.getRect(firstCube);
      expect(squash.width / squash.height, inExclusiveRange(1.035, 1.08));
      expect(cubeOpacities().skip(2), [0, 0]);

      await _pumpSplashFrames(tester, 80);
      expect(cubeOpacities().take(3), everyElement(greaterThan(0)));
      expect(cubeOpacities().last, 0);
      await _pumpSplashFrames(tester, 140);
      expect(cubeOpacities(), everyElement(greaterThan(0)));
      expect(tester.widget<FadeTransition>(titleFade).opacity.value, 0);

      await _pumpSplashFrames(tester, 145);
      expect(
        tester.widget<FadeTransition>(titleFade).opacity.value,
        inExclusiveRange(0, 1),
      );
      final titleDuringEntrance = tester.getTopLeft(title);

      await _pumpSplashFrames(tester, 440);
      final settled = tester.getRect(firstCube);
      expect(settled.width, closeTo(settled.height, 0.01));
      expect(squash.height, lessThan(settled.height));
      expect(squash.width / settled.width, inExclusiveRange(1.02, 1.05));
      expect(squash.bottom, closeTo(settled.bottom, 0.01));
      expect(tester.getRect(lastCube).width, closeTo(settled.width, 0.01));
      expect(tester.widget<FadeTransition>(titleFade).opacity.value, 1);
      expect(tester.getTopLeft(title).dy, lessThan(titleDuringEntrance.dy));
      expect(
        tester.getTopLeft(title).dy,
        greaterThan(tester.getBottomLeft(lastCube).dy),
      );
      expect(tester.takeException(), isNull);

      await tester.pump(const Duration(milliseconds: 1910));
      expect(tester.widget<FadeTransition>(splashFade).opacity.value, 1);
      expect(tester.getRect(firstCube), settled);
      expect(find.byType(HomeScreen), findsOneWidget);
      expect(find.byTooltip('Productivity').hitTestable(), findsNothing);

      await tester.pump(const Duration(milliseconds: 250));
      expect(
        tester.widget<FadeTransition>(splashFade).opacity.value,
        closeTo(0.5, 0.01),
      );
      await tester.pump(const Duration(milliseconds: 220));
      expect(title, findsNothing);
      expect(find.byTooltip('Productivity').hitTestable(), findsOneWidget);
    },
  );

  testWidgets('reduced motion reveals the logo without scaling or sliding', (
    tester,
  ) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);

    await tester.pumpWidget(const WinDeckApp());
    final title = find.text('Win Deck');
    final initialPosition = tester.getTopLeft(title);
    expect(find.byTooltip('Productivity').hitTestable(), findsNothing);
    await tester.pump();
    await _pumpSplashFrames(tester, 260);
    final cubeFadeFinder = find.descendant(
      of: find.ancestor(of: title, matching: find.byType(Column)).first,
      matching: find.byWidgetPredicate(
        (widget) =>
            widget is FadeTransition && widget.child is MatrixTransition,
      ),
    );
    final cubeFades = tester.widgetList<FadeTransition>(cubeFadeFinder);
    expect(cubeFades.map((cube) => cube.opacity.value), [
      inExclusiveRange(0.28, 1),
      0,
      0,
      0,
    ]);
    final firstCube = find.descendant(
      of: cubeFadeFinder.first,
      matching: find.byType(Container),
    );
    final cubeBounds = tester.getRect(firstCube);
    expect(cubeBounds.width, closeTo(cubeBounds.height, 0.01));
    await _pumpSplashFrames(tester, 175);
    expect(tester.getRect(firstCube), cubeBounds);
    await _pumpSplashFrames(tester, 965);
    expect(tester.getTopLeft(title), initialPosition);
    final fade = find.byWidgetPredicate(
      (widget) =>
          widget is FadeTransition &&
          widget.child is Text &&
          (widget.child! as Text).data == 'Win Deck',
    );
    expect(tester.widget<FadeTransition>(fade).opacity.value, 1);
    await tester.pump(const Duration(milliseconds: 2220));
    expect(title, findsNothing);
    expect(find.byTooltip('Productivity').hitTestable(), findsOneWidget);
  });

  testWidgets('top bar and app cards use the compact sizing', (tester) async {
    _mockStorage();
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 400);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(const MaterialApp(home: HomeScreen()));
    await tester.pumpAndSettle();

    final bar = find.ancestor(
      of: find.byTooltip('Productivity'),
      matching: find.byWidgetPredicate(
        (widget) => widget is Container && widget.child is Row,
      ),
    );
    final card = find.byWidgetPredicate(
      (widget) => widget is Semantics && widget.properties.label == 'Chrome',
    );
    expect(tester.getSize(bar).height, lessThanOrEqualTo(48));
    expect(tester.getSize(card).width, inExclusiveRange(140, 150));
    expect(tester.getSize(card).height, inExclusiveRange(110, 120));
    expect(find.byTooltip('App grid presets').hitTestable(), findsOneWidget);
    expect(find.byTooltip('PC connection').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('home screen shows the profile bar and deck apps', (
    tester,
  ) async {
    await tester.pumpWidget(const WinDeckApp());
    await tester.pumpAndSettle();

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
    await tester.pumpAndSettle();

    final dot = find.byWidgetPredicate(
      (widget) =>
          widget is Semantics && widget.properties.label == 'PC connection',
    );
    expect(dot, findsOneWidget);

    await tester.tap(dot);
    await tester.pumpAndSettle();

    expect(find.text('PC CONNECTION'), findsOneWidget);
    expect(find.text('Find my PC'), findsOneWidget);
    expect(find.text('CONNECT BY ADDRESS'), findsNothing);
    expect(find.byType(TextField), findsNothing);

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
      await tester.pump();
      expect(find.byType(PcPanel), findsOneWidget);
      expect(find.text("You're connected"), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(PcPanel), findsOneWidget);
      await tester.pumpAndSettle();
      expect(find.byType(PcPanel), findsNothing);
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

  for (final size in const [Size(900, 420), Size(600, 900), Size(1600, 900)]) {
    for (final columns in [4, 5]) {
      testWidgets(
        'all profile edges align at $size with $columns app columns',
        (tester) async {
          _mockStorage();
          tester.view.devicePixelRatio = 1;
          tester.view.physicalSize = size;
          addTearDown(tester.view.resetDevicePixelRatio);
          addTearDown(tester.view.resetPhysicalSize);
          final service = PcService();
          addTearDown(service.dispose);
          await tester.pumpWidget(
            MaterialApp(home: HomeScreen(pcService: service)),
          );
          service.debugApplyTelemetry(
            PcTelemetry.fromJson({
              'appGrid': {'rows': 2, 'columns': columns, 'revision': 'aligned'},
            }),
          );
          await tester.pumpAndSettle();
          final bounds = find.byKey(const ValueKey('deck-content-bounds'));
          final apps = tester.getRect(bounds);
          for (final profile in ['Multimedia', 'System', 'Productivity']) {
            await tester.tap(find.byTooltip(profile));
            await tester.pumpAndSettle();
            final current = tester.getRect(bounds);
            expect(current.left, closeTo(apps.left, 0.01), reason: profile);
            expect(current.right, closeTo(apps.right, 0.01), reason: profile);
            expect(tester.takeException(), isNull);
          }
          await tester.pumpWidget(const SizedBox.shrink());
        },
      );
    }
  }

  testWidgets('landscape screen uses a four column app grid', (tester) async {
    tester.view.physicalSize = const Size(900, 420);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const WinDeckApp());
    await tester.pumpAndSettle();

    Offset tileCenter(String name) => tester.getCenter(
      find.byWidgetPredicate(
        (widget) => widget is Semantics && widget.properties.label == name,
      ),
    );
    final chrome = tileCenter('Chrome');
    final github = tileCenter('GitHub');
    final vsCode = tileCenter('VS Code');
    final chatGpt = tileCenter('ChatGPT');
    final gemini = tileCenter('Gemini');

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

    final telemetry = PcTelemetry.fromJson({
      'shortcuts': [
        {'id': 'web-youtube', 'name': 'YouTube', 'icon': 'youtube'},
        for (var i = 1; i <= 8; i++)
          {'id': 'app-$i', 'name': 'Windows App $i', 'icon': 'app'},
      ],
    });
    service.debugApplyTelemetry(telemetry);
    await tester.pumpAndSettle();
    expect(values['grid.shortcuts'], contains('web-youtube'));
    expect(find.text('YouTube'), findsOneWidget);
    expect(find.text('Windows App 8'), findsNothing);

    await tester.tap(find.text('YouTube'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Next grid page'));
    await tester.pumpAndSettle();
    expect(find.text('YouTube'), findsNothing);

    service.icons['app-8'] = base64Decode(_testShortcutPng);
    final customIcon = find.byWidgetPredicate(
      (widget) => widget is Image && widget.image is MemoryImage,
    );
    service.debugApplyTelemetry(telemetry);
    await tester.pumpAndSettle();
    expect(find.text('YouTube'), findsNothing);
    expect(customIcon, findsOneWidget);
    final tile = find.ancestor(
      of: customIcon,
      matching: find.byWidgetPredicate(
        (widget) =>
            widget is Semantics && widget.properties.label == 'Windows App 8',
      ),
    );
    final iconRect = tester.getRect(customIcon);
    expect(
      iconRect.height / tester.getSize(tile).height,
      inInclusiveRange(0.54, 0.67),
    );
    expect(
      iconRect.bottom,
      lessThan(tester.getTopLeft(find.text('Windows App 8')).dy),
    );
    expect(
      values['grid.shortcuts'],
      contains(base64Encode(service.icons['app-8']!)),
    );

    await tester.tap(find.text('Windows App 8'));
    await tester.pumpAndSettle();
    expect(service.launchedIds, ['web-youtube', 'app-8']);

    await service.disconnect();
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(screen);
    await tester.pumpAndSettle();
    expect(find.text('YouTube'), findsOneWidget);
    await tester.tap(find.byTooltip('Next grid page'));
    await tester.pumpAndSettle();
    expect(customIcon, findsOneWidget);
    await tester.tap(find.byTooltip('Previous grid page'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('YouTube'));
    await tester.pumpAndSettle();
    expect(service.launchedIds, hasLength(2));
    expect(find.text('Find my PC'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'app outline stays green while open and launch-only highlights expire',
    (tester) async {
      _mockStorage();
      final service = _ShortcutTestService();
      addTearDown(service.dispose);
      await tester.pumpWidget(
        MaterialApp(home: HomeScreen(pcService: service)),
      );

      void reportOpen(List<String> ids) {
        service.debugApplyTelemetry(
          PcTelemetry.fromJson({
            'shortcuts': [
              {'id': 'editor', 'name': 'Editor', 'icon': 'app'},
              {'id': 'browser', 'name': 'Browser', 'icon': 'app'},
            ],
            'openShortcutIds': ids,
          }),
        );
      }

      BoxDecoration decoration(String app, BoxShape shape) {
        final card = find.byWidgetPredicate(
          (widget) => widget is Semantics && widget.properties.label == app,
        );
        final container = find.descendant(
          of: card,
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is AnimatedContainer &&
                widget.decoration is BoxDecoration &&
                (widget.decoration! as BoxDecoration).shape == shape,
          ),
        );
        return tester.widget<AnimatedContainer>(container).decoration!
            as BoxDecoration;
      }

      const green = Color(0xFF43DD82);
      const gray = Color(0xFF777B81);
      Color? dot(String app) => decoration(app, BoxShape.circle).color;
      Color? outline(String app) =>
          (decoration(app, BoxShape.rectangle).border as Border?)?.top.color;

      reportOpen(['browser']);
      await tester.pumpAndSettle();
      expect(dot('Editor'), gray);
      expect(dot('Browser'), green);
      expect(outline('Editor'), isNot(green));
      expect(outline('Browser'), green);

      await tester.pump(const Duration(seconds: 9));
      expect(outline('Browser'), green);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      await mouse.moveTo(tester.getCenter(find.text('Browser')));
      await tester.pumpAndSettle();
      await mouse.moveTo(Offset.zero);
      await tester.pumpAndSettle();
      expect(outline('Browser'), green);
      await mouse.removePointer();

      await tester.tap(find.byTooltip('Multimedia'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Productivity'));
      await tester.pumpAndSettle();
      expect(outline('Browser'), green);

      await tester.tap(find.text('Editor'));
      await tester.pumpAndSettle();
      expect(service.launchedIds, ['editor']);
      expect(dot('Editor'), green);
      expect(outline('Editor'), green);

      reportOpen(['editor', 'browser']);
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 9));
      expect(outline('Editor'), green);

      reportOpen(['browser']);
      await tester.pumpAndSettle();
      expect(outline('Editor'), isNot(green));
      expect(dot('Editor'), gray);
      expect(dot('Browser'), green);
      expect(outline('Browser'), green);

      await tester.tap(find.text('Editor'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 9));
      expect(outline('Editor'), isNot(green));
      expect(dot('Editor'), gray);

      service.launchSucceeds = false;
      await tester.tap(find.text('Editor'));
      await tester.pumpAndSettle();
      expect(dot('Editor'), gray);
      expect(find.text('Could not open Editor.'), findsOneWidget);

      await service.disconnect();
      await tester.pumpAndSettle();
      expect(dot('Browser'), gray);
      expect(outline('Browser'), isNot(green));
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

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

  testWidgets('dragged shortcut positions keep gaps online and offline', (
    tester,
  ) async {
    final storage = _mockStorage();
    final service = _ShortcutTestService();
    addTearDown(service.dispose);
    await tester.pumpWidget(MaterialApp(home: HomeScreen(pcService: service)));
    service.debugApplyTelemetry(
      PcTelemetry.fromJson({
        'activeProfileId': 'work',
        'appGrid': {'rows': 2, 'columns': 4, 'revision': 'positioned'},
        'shortcuts': [
          {'id': 'a', 'name': 'Top app', 'icon': 'app', 'slot': 1},
          {'id': 'b', 'name': 'Bottom app', 'icon': 'app', 'slot': 7},
        ],
      }),
    );
    await tester.pumpAndSettle();

    Finder card(String name) => find.byWidgetPredicate(
      (widget) => widget is Semantics && widget.properties.label == name,
    );
    final top = tester.getRect(card('Top app'));
    final bottom = tester.getRect(card('Bottom app'));
    expect(find.byKey(const ValueKey('empty-app-slot')), findsNWidgets(6));
    expect(bottom.left, greaterThan(top.right));
    expect(bottom.top, greaterThan(top.bottom));
    await tester.tap(find.text('Bottom app'));
    await tester.pumpAndSettle();
    expect(service.launchedIds, ['b']);
    final cached = jsonDecode(storage['grid.shortcuts']!) as List;
    expect(cached.map((item) => item['slot']), [1, 7]);

    await tester.pumpWidget(const SizedBox.shrink());
    final offline = PcService();
    addTearDown(offline.dispose);
    await tester.pumpWidget(MaterialApp(home: HomeScreen(pcService: offline)));
    await tester.pumpAndSettle();
    expect(tester.getRect(card('Top app')), top);
    expect(tester.getRect(card('Bottom app')), bottom);
    expect(find.byKey(const ValueKey('empty-app-slot')), findsNWidgets(6));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('PC panel fits above the keyboard on a small phone', (
    tester,
  ) async {
    _mockStorage();
    tester.view.physicalSize = const Size(640, 360);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final service = _PairingTestService();
    addTearDown(service.dispose);
    await tester.pumpWidget(MaterialApp(home: HomeScreen(pcService: service)));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('PC connection'));
    await tester.pumpAndSettle();

    final pin = find.byType(TextField);
    await tester.ensureVisible(pin);
    await tester.showKeyboard(pin);
    // Pairing codes are the only connection input, even above the keyboard.
    tester.view.viewInsets = const FakeViewPadding(bottom: 160);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpAndSettle();

    expect(find.byType(TextField), findsOneWidget);
    expect(find.text('CONNECT BY ADDRESS'), findsNothing);
    await tester.enterText(pin, '123456');
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('pairing stays editable when the keyboard leaves a short space', (
    tester,
  ) async {
    _mockStorage();
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(480, 210);
    tester.view.padding = const FakeViewPadding(left: 44, right: 32);
    tester.platformDispatcher.textScaleFactorTestValue = 2.0;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetPadding);
    addTearDown(tester.view.resetViewInsets);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    final service = _PairingTestService();
    addTearDown(service.dispose);
    await tester.pumpWidget(MaterialApp(home: HomeScreen(pcService: service)));
    await tester.tap(find.byTooltip('PC connection'));
    await tester.pumpAndSettle();
    final pin = find.byType(TextField).first;
    await tester.ensureVisible(pin);
    await tester.showKeyboard(pin);
    await tester.enterText(pin, '123');

    tester.view.viewInsets = const FakeViewPadding(bottom: 156);
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<EditableText>(find.byType(EditableText).first)
          .focusNode
          .hasFocus,
      isTrue,
    );
    expect(pin.hitTestable(), findsOneWidget);
    await tester.enterText(pin, '123456');
    await tester.pumpAndSettle();

    expect(find.text('123456'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final (size, padding, scale) in const [
    (Size(320, 568), FakeViewPadding(top: 24, bottom: 20), 2.5),
    (Size(520, 190), FakeViewPadding(left: 42, right: 24, bottom: 12), 2.0),
    (Size(844, 390), FakeViewPadding(left: 47, right: 47, bottom: 20), 1.3),
    (Size(1024, 768), FakeViewPadding(top: 24, bottom: 20), 1.6),
  ]) {
    testWidgets('deck navigation fits ${size.width}×${size.height} at $scale', (
      tester,
    ) async {
      _mockStorage();
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      tester.view.padding = padding;
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetPadding);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      final service = _ShortcutTestService()
        ..icons['epic'] = base64Decode(_testShortcutPng);
      addTearDown(service.dispose);
      await tester.pumpWidget(
        MaterialApp(home: HomeScreen(pcService: service)),
      );
      service.debugApplyTelemetry(
        PcTelemetry.fromJson({
          'appGrid': {'rows': 3, 'columns': 5, 'revision': 'compact-check'},
          'activeProfileId': 'daily',
          'profiles': [
            {'id': 'daily', 'name': 'Daily'},
          ],
          'shortcuts': [
            for (var slot = 1; slot < 15; slot++)
              {'id': '$slot', 'name': 'Shortcut $slot', 'icon': 'app'},
            {'id': 'epic', 'name': 'Epic Games Launcher', 'icon': 'app'},
          ],
        }),
      );
      await tester.pumpAndSettle();

      final lastSlot = find.text('Epic Games Launcher');
      await tester.ensureVisible(lastSlot);
      await tester.pumpAndSettle();
      expect(lastSlot.hitTestable(), findsOneWidget);
      final epicTile = find.byWidgetPredicate(
        (widget) =>
            widget is Semantics &&
            widget.properties.label == 'Epic Games Launcher',
      );
      final icon = find.descendant(
        of: epicTile,
        matching: find.byWidgetPredicate(
          (widget) => widget is Image && widget.image is MemoryImage,
        ),
      );
      final iconBounds = tester.getRect(icon);
      expect(iconBounds.bottom, lessThan(tester.getTopLeft(lastSlot).dy));
      final indicator = find.descendant(
        of: epicTile,
        matching: find.byWidgetPredicate(
          (widget) => switch (widget) {
            AnimatedContainer(
              decoration: BoxDecoration(shape: BoxShape.circle),
            ) =>
              true,
            _ => false,
          },
        ),
      );
      expect(
        tester.getCenter(indicator).dx,
        closeTo(tester.getCenter(epicTile).dx, 0.01),
      );
      expect(
        tester.getTopLeft(indicator).dy,
        greaterThan(tester.getBottomLeft(lastSlot).dy),
      );
      if (size == const Size(844, 390)) {
        expect(
          iconBounds.height / tester.getSize(epicTile).height,
          inInclusiveRange(0.54, 0.67),
        );
      }

      await tester.tap(find.byTooltip('App grid presets'));
      await tester.pumpAndSettle();
      await tester.tap(_presetOption('Daily'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Multimedia'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Previous'));
      await tester.pumpAndSettle();
      expect(find.text('Previous').hitTestable(), findsOneWidget);
      await tester.tap(find.byTooltip('System'));
      await tester.pumpAndSettle();
      final storage = find.text('STORAGE');
      await tester.ensureVisible(storage);
      await tester.pumpAndSettle();
      expect(storage.hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('tapping a profile selects it without hiding the apps', (
    tester,
  ) async {
    await tester.pumpWidget(const WinDeckApp());
    await tester.pumpAndSettle();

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

    final mediaCard = find.byKey(const ValueKey('media-player-card'));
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
    await tester.pumpAndSettle();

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
