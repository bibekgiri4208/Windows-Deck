import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:win_deck/home/pc_panel.dart';
import 'package:win_deck/pc/pc_service.dart';

const _pc = PcDevice(name: 'Studio PC', host: '192.168.1.10', port: 47800);
const _otherPc = PcDevice(name: 'Office PC', host: '192.168.1.11', port: 47800);

class _PanelService extends PcService {
  PcConnectionState phase = PcConnectionState.idle;
  List<PcDevice> found = [];
  PcDevice? selected;
  PcDevice? saved;
  String? failure;
  int searches = 0;
  int forgotten = 0;
  bool delayConnection = false;
  final connections = <PcDevice>[];
  final submittedCodes = <String>[];
  Completer<List<PcDevice>>? _search;
  Completer<bool>? _connection;
  Completer<bool>? _pair;

  @override
  PcConnectionState get state => phase;
  @override
  bool get isConnected => phase == PcConnectionState.connected;
  @override
  bool get isDiscovering => phase == PcConnectionState.discovering;
  @override
  List<PcDevice> get devices => found;
  @override
  PcDevice? get device => selected;
  @override
  PcDevice? get savedDevice => saved;
  @override
  String? get error => failure;
  @override
  Future<void> restoreSaved() async {}

  void reportConnected() {
    selected ??= _pc;
    phase = PcConnectionState.connected;
    notifyListeners();
  }

  void notifyAgain() => notifyListeners();

  @override
  Future<List<PcDevice>> discover() {
    searches++;
    found = [];
    failure = null;
    phase = PcConnectionState.discovering;
    _search = Completer<List<PcDevice>>();
    notifyListeners();
    return _search!.future;
  }

  void finishSearch(List<PcDevice> results, {String? error}) {
    found = results;
    failure = error;
    if (phase == PcConnectionState.discovering) phase = PcConnectionState.idle;
    notifyListeners();
    _search!.complete(results);
  }

  @override
  Future<bool> connect(PcDevice target) async {
    connections.add(target);
    selected = target;
    failure = null;
    phase = PcConnectionState.connecting;
    notifyListeners();
    if (delayConnection) {
      _connection = Completer<bool>();
      return _connection!.future;
    }
    phase = PcConnectionState.pairing;
    notifyListeners();
    return false;
  }

  void finishConnection() {
    phase = PcConnectionState.pairing;
    notifyListeners();
    _connection!.complete(false);
  }

  @override
  Future<bool> reconnectSaved() => connect(saved!);

  @override
  Future<bool> pair(String pin) {
    submittedCodes.add(pin);
    _pair = Completer<bool>();
    return _pair!.future;
  }

  void finishPair({bool success = false}) {
    failure = success ? null : 'Invalid or expired pairing code.';
    phase = success ? PcConnectionState.connected : PcConnectionState.pairing;
    notifyListeners();
    _pair!.complete(success);
  }

  @override
  void clearError() {
    if (failure == null) return;
    failure = null;
    notifyListeners();
  }

  @override
  Future<void> disconnect() async {
    phase = PcConnectionState.idle;
    selected = null;
    failure = null;
    notifyListeners();
  }

  @override
  Future<void> forgetSaved() async {
    forgotten++;
    saved = null;
    notifyListeners();
  }
}

Future<void> _showPanel(
  WidgetTester tester,
  _PanelService service, {
  Size size = const Size(844, 390),
  double scale = 1,
  VoidCallback? onClose,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  addTearDown(service.dispose);
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData.dark(),
      home: Scaffold(
        resizeToAvoidBottomInset: false,
        body: PcPanel(service: service, onClose: onClose ?? () {}),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Finder get _pairButton => find.widgetWithText(FilledButton, 'Pair & connect');

void main() {
  testWidgets('connection surfaces use the deck charcoal palette', (
    tester,
  ) async {
    final service = _PanelService()..found = [_pc];
    await _showPanel(tester, service);
    final frame = tester.widget<Container>(
      find.byKey(const ValueKey('pc-connection-frame')),
    );
    final decoration = frame.decoration! as BoxDecoration;
    expect((decoration.gradient! as LinearGradient).colors, const [
      Color(0xFF1E2024),
      Color(0xFF101114),
    ]);
    expect(decoration.border, Border.all(color: const Color(0xFF2A2D32)));
    final cards = tester.widgetList<Container>(
      find.descendant(
        of: find.byKey(const ValueKey('pc-discovery-column')),
        matching: find.byType(Container),
      ),
    );
    expect(
      cards.any((card) {
        final style = card.decoration;
        return style is BoxDecoration &&
            style.gradient is LinearGradient &&
            (style.gradient! as LinearGradient).colors.first ==
                const Color(0xFF1F2226) &&
            (style.gradient! as LinearGradient).colors.last ==
                const Color(0xFF15171A);
      }),
      isTrue,
    );
    await tester.tap(find.text('Studio PC'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(find.byType(TextField)).decoration!.fillColor,
      const Color(0xFF101114),
    );
  });

  testWidgets('wide discovery keeps saved PC beside its own scrolling list', (
    tester,
  ) async {
    final service = _PanelService()
      ..saved = _pc
      ..found = [
        for (var i = 0; i < 12; i++)
          PcDevice(
            name: 'Computer $i',
            host: '192.168.1.${20 + i}',
            port: 47800,
          ),
      ];
    await _showPanel(tester, service);
    final primary = find.byKey(const ValueKey('pc-discovery-column'));
    final secondary = find.byKey(const ValueKey('pc-details-column'));
    final left = tester.getRect(primary);
    final right = tester.getRect(secondary);
    expect(right.left, greaterThan(left.right));
    expect(right.top, closeTo(left.top, 0.01));
    expect(find.text('Reconnect').hitTestable(), findsOneWidget);
    final header = find.text('PC CONNECTION');
    final headerBefore = tester.getRect(header);
    expect(
      find.ancestor(of: header, matching: find.byType(SingleChildScrollView)),
      findsNothing,
    );
    await tester.drag(find.text('Computer 0'), const Offset(0, -180));
    await tester.pumpAndSettle();
    expect(tester.getRect(primary).top, lessThan(left.top));
    expect(tester.getRect(secondary), right);
    expect(tester.getRect(header), headerBefore);
    await tester.ensureVisible(find.text("Can't find your PC?"));
    await tester.tap(find.text("Can't find your PC?"));
    await tester.pumpAndSettle();
    expect(find.text('A quick connection checklist'), findsOneWidget);
    expect(tester.getRect(header), headerBefore);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'two nearby PCs fit without scrolling at the normal landscape size',
    (tester) async {
      final service = _PanelService()..found = [_pc, _otherPc];
      await _showPanel(tester, service);
      final scroll = find
          .ancestor(
            of: find.byKey(const ValueKey('pc-discovery-column')),
            matching: find.byType(SingleChildScrollView),
          )
          .first;
      final scrollable = find
          .descendant(of: scroll, matching: find.byType(Scrollable))
          .first;
      expect(
        tester.state<ScrollableState>(scrollable).position.maxScrollExtent,
        0,
      );
      expect(find.text('Office PC').hitTestable(), findsOneWidget);
      expect(find.text('Have your code ready').hitTestable(), findsOneWidget);
    },
  );

  for (final (size, scale) in [
    (const Size(390, 844), 1.0),
    (const Size(844, 390), 1.6),
  ]) {
    testWidgets(
      'discovery stacks for narrow or larger-text layouts $size @$scale',
      (tester) async {
        final service = _PanelService()
          ..saved = _pc
          ..found = [_otherPc];
        await _showPanel(tester, service, size: size, scale: scale);
        final primary = tester.getRect(
          find.byKey(const ValueKey('pc-discovery-column')),
        );
        final secondary = tester.getRect(
          find.byKey(const ValueKey('pc-details-column')),
        );
        expect(secondary.top, greaterThan(primary.bottom));
        expect(secondary.left, closeTo(primary.left, 0.01));
        await tester.ensureVisible(find.text('Reconnect'));
        expect(find.text('Reconnect').hitTestable(), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'pairing instructions sit to the right without moving the input',
    (tester) async {
      final service = _PanelService()
        ..phase = PcConnectionState.pairing
        ..selected = _pc;
      await _showPanel(tester, service);
      final form = tester.getRect(
        find.byKey(const ValueKey('pc-pairing-form')),
      );
      final instructions = tester.getRect(
        find.byKey(const ValueKey('pc-code-instructions')),
      );
      expect(instructions.left, greaterThan(form.right));
      expect(find.text('Find your pairing code').hitTestable(), findsOneWidget);
      final input = find.byType(TextField);
      await tester.enterText(input, '123');
      await tester.pumpAndSettle();
      final field = tester.getRect(input);
      final element = tester.element(input);
      await tester.tap(find.text("Where's my code?"));
      await tester.pumpAndSettle();
      expect(find.textContaining('If a code expires'), findsOneWidget);
      expect(tester.element(input), same(element));
      expect(tester.getRect(input), field);
      expect(tester.widget<TextField>(input).controller!.text, '123');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'connection confirms, then fades and shrinks before closing once',
    (tester) async {
      final service = _PanelService();
      var closed = 0;
      await _showPanel(tester, service, onClose: () => closed++);
      final frame = find.byKey(const ValueKey('pc-connection-frame'));
      final before = tester.getRect(frame);
      service.reportConnected();
      await tester.pump();
      expect(find.text("You're connected"), findsOneWidget);
      expect(find.text('Opening your deck…'), findsOneWidget);
      expect(closed, 0);
      final exit = find.byKey(const ValueKey('pc-connection-exit'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(tester.widget<FadeTransition>(exit).opacity.value, 1);
      service.notifyAgain();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 420));
      expect(
        tester.widget<FadeTransition>(exit).opacity.value,
        inExclusiveRange(0, 1),
      );
      expect(tester.getRect(frame).width, lessThan(before.width));
      expect(closed, 0);
      await tester.pumpAndSettle();
      expect(closed, 1);
      service.notifyAgain();
      await tester.pump(const Duration(seconds: 1));
      expect(closed, 1);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('reduced motion confirms without scaling or fading', (
    tester,
  ) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final service = _PanelService();
    var closed = 0;
    await _showPanel(tester, service, onClose: () => closed++);
    final frame = find.byKey(const ValueKey('pc-connection-frame'));
    final before = tester.getRect(frame);
    service.reportConnected();
    await tester.pump();
    expect(find.text("You're connected"), findsOneWidget);
    expect(find.byKey(const ValueKey('pc-connection-exit')), findsNothing);
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.getRect(frame), before);
    expect(closed, 0);
    await tester.pumpAndSettle();
    expect(closed, 1);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a lost connection cancels the success exit', (tester) async {
    final service = _PanelService();
    var closed = 0;
    await _showPanel(tester, service, onClose: () => closed++);
    service.reportConnected();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await service.disconnect();
    await tester.pumpAndSettle();
    expect(find.text('Find my PC'), findsOneWidget);
    expect(find.text("You're connected"), findsNothing);
    expect(find.byKey(const ValueKey('pc-connection-exit')), findsNothing);
    await tester.pump(const Duration(seconds: 2));
    expect(closed, 0);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('success keeps its bounds while the keyboard hides', (
    tester,
  ) async {
    final service = _PanelService()
      ..phase = PcConnectionState.pairing
      ..selected = _pc;
    var closed = 0;
    await _showPanel(tester, service, onClose: () => closed++);
    await tester.enterText(find.byType(TextField), '123456');
    tester.view.viewInsets = const FakeViewPadding(bottom: 220);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpAndSettle();
    await tester.ensureVisible(_pairButton);
    final frame = find.byKey(const ValueKey('pc-connection-frame'));
    final before = tester.getRect(frame);
    await tester.tap(_pairButton);
    await tester.pump();
    service.finishPair(success: true);
    await tester.pump();
    for (final bottom in [160.0, 72.0, 0.0]) {
      tester.view.viewInsets = FakeViewPadding(bottom: bottom);
      await tester.pump(const Duration(milliseconds: 16));
      expect(tester.getRect(frame), before);
    }
    expect(closed, 0);
    await tester.pumpAndSettle();
    expect(closed, 1);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('the connection panel stays compact on a tablet', (tester) async {
    final service = _PanelService();
    await _showPanel(tester, service, size: const Size(1024, 768));
    final size = tester.getSize(
      find.byKey(const ValueKey('pc-connection-frame')),
    );
    expect(size.width, lessThanOrEqualTo(760));
    expect(size.height, lessThanOrEqualTo(460));
    expect(find.text('Find my PC').hitTestable(), findsOneWidget);
    expect(find.text('Your phone.\nYour control center.'), findsNothing);
  });

  testWidgets(
    'disposing during the success animation cancels its close callback',
    (tester) async {
      final service = _PanelService();
      var closed = 0;
      await _showPanel(tester, service, onClose: () => closed++);
      service.reportConnected();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 2));
      expect(closed, 0);
      expect(tester.takeException(), isNull);
    },
  );

  for (final size in const [Size(844, 390), Size(1024, 768)]) {
    testWidgets(
      'pairing geometry stays stable through keyboard frames at $size',
      (tester) async {
        final service = _PanelService()
          ..phase = PcConnectionState.pairing
          ..selected = _pc;
        await _showPanel(tester, service, size: size);
        final input = find.byType(TextField);
        await tester.enterText(input, '123');
        await tester.pumpAndSettle();
        final element = tester.element(input);
        final fieldBefore = tester.getRect(input);
        final frame = find.byKey(const ValueKey('pc-connection-frame'));
        final frameBefore = tester.getRect(frame);
        addTearDown(tester.view.resetViewInsets);

        for (final bottom in [
          24.0,
          72.0,
          128.0,
          160.0,
          200.0,
          220.0,
          160.0,
          72.0,
          0.0,
        ]) {
          tester.view.viewInsets = FakeViewPadding(bottom: bottom);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 16));
          final field = tester.getRect(input);
          expect(
            tester.getRect(frame).top,
            closeTo(frameBefore.top, 0.01),
            reason: 'The dialog must not recenter as the keyboard animates.',
          );
          expect(field.left, closeTo(fieldBefore.left, 0.01));
          expect(
            (field.top - fieldBefore.top).abs(),
            lessThanOrEqualTo(8),
            reason: 'Allow only minimal native caret reveal, not recentering.',
          );
          expect(
            field.size,
            fieldBefore.size,
            reason: 'The keyboard must not trigger a new form layout.',
          );
          expect(tester.element(input), same(element));
          expect(tester.widget<TextField>(input).focusNode!.hasFocus, isTrue);
          expect(tester.widget<TextField>(input).controller!.text, '123');
        }
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }

  testWidgets('discovery has initial, searching and empty states with help', (
    tester,
  ) async {
    final service = _PanelService();
    await _showPanel(tester, service);
    expect(find.text('Nearby PCs'), findsOneWidget);
    expect(find.text('Your PC will appear here'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    expect(find.textContaining('192.168.'), findsNothing);

    await tester.tap(find.text('Find my PC'));
    await tester.pump();
    expect(service.searches, 1);
    expect(find.text('Searching…'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    final searching = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Searching…'),
    );
    expect(searching.onPressed, isNull);

    service.finishSearch([]);
    await tester.pumpAndSettle();
    expect(find.text('No PCs found yet'), findsOneWidget);
    await tester.ensureVisible(find.text("Can't find your PC?"));
    await tester.tap(find.text("Can't find your PC?"));
    await tester.pumpAndSettle();
    expect(find.text('A quick connection checklist'), findsOneWidget);
    expect(find.text('Allow local discovery'), findsOneWidget);
    expect(find.textContaining('address'), findsNothing);
  });

  testWidgets('discovered PCs lead to pairing, validate and retry the code', (
    tester,
  ) async {
    final service = _PanelService()..found = [_pc, _otherPc];
    await _showPanel(tester, service);
    await tester.ensureVisible(find.text('Studio PC'));
    await tester.tap(find.text('Studio PC'));
    await tester.pumpAndSettle();
    expect(service.connections, [_pc]);
    expect(find.text('Pair with Studio PC'), findsOneWidget);
    expect(find.byType(TextField), findsOneWidget);
    expect(tester.widget<FilledButton>(_pairButton).onPressed, isNull);

    final input = find.byType(TextField);
    await tester.enterText(input, '12a345678');
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(input).controller!.text, '123456');
    await tester.ensureVisible(_pairButton);
    await tester.tap(_pairButton);
    await tester.pump();
    expect(service.submittedCodes, ['123456']);
    expect(tester.widget<TextField>(input).readOnly, isTrue);
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Pairing…'))
          .onPressed,
      isNull,
    );

    service.finishPair();
    await tester.pumpAndSettle();
    expect(find.text('Invalid or expired pairing code.'), findsOneWidget);
    expect(tester.widget<TextField>(input).focusNode!.hasFocus, isTrue);
    await tester.enterText(input, '654321');
    await tester.pumpAndSettle();
    await tester.ensureVisible(_pairButton);
    await tester.tap(_pairButton);
    await tester.pump();
    expect(service.submittedCodes, ['123456', '654321']);
    service.finishPair(success: true);
    await tester.pumpAndSettle();
    expect(find.text("You're connected"), findsOneWidget);
  });

  testWidgets('choosing a different PC clears the previous pairing code', (
    tester,
  ) async {
    final service = _PanelService()
      ..phase = PcConnectionState.pairing
      ..selected = _pc
      ..found = [_pc, _otherPc];
    await _showPanel(tester, service);
    await tester.enterText(find.byType(TextField), '123456');
    final change = find.text('Choose another PC');
    await tester.ensureVisible(change);
    await tester.tap(change);
    await tester.pumpAndSettle();
    expect(service.phase, PcConnectionState.idle);
    await tester.ensureVisible(find.text('Office PC'));
    await tester.tap(find.text('Office PC'));
    await tester.pumpAndSettle();
    expect(find.text('Pair with Office PC'), findsOneWidget);
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      isEmpty,
    );
  });

  testWidgets('saved PC reconnects and forgetting needs confirmation', (
    tester,
  ) async {
    final service = _PanelService()..saved = _pc;
    await _showPanel(tester, service);
    expect(find.text('Paired with this phone'), findsOneWidget);
    await tester.tap(find.text('Forget this PC'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(service.forgotten, 0);
    await tester.tap(find.text('Reconnect'));
    await tester.pumpAndSettle();
    expect(service.connections, [_pc]);
    expect(find.text('Pair with Studio PC'), findsOneWidget);
  });

  testWidgets('connection progress prevents a second PC selection', (
    tester,
  ) async {
    final service = _PanelService()
      ..found = [_pc, _otherPc]
      ..delayConnection = true;
    await _showPanel(tester, service);
    await tester.ensureVisible(find.text('Studio PC'));
    await tester.tap(find.text('Studio PC'));
    await tester.pump();
    expect(find.text('CONNECTING'), findsOneWidget);
    expect(find.text('Office PC'), findsNothing);
    expect(service.connections, [_pc]);
    service.finishConnection();
    await tester.pump();
    final input = find.byType(TextField);
    expect(input, findsOneWidget);
    final firstFrame = tester.getRect(input);
    // Focus is requested after the first pairing frame, before keyboard
    // metrics arrive. It must not introduce a second layout.
    await tester.pumpAndSettle();
    expect(tester.getRect(input), firstFrame);
    tester.view.viewInsets = const FakeViewPadding(bottom: 220);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpAndSettle();
    expect(tester.getRect(input), firstFrame);
    expect(tester.widget<TextField>(input).focusNode!.hasFocus, isTrue);
  });

  testWidgets('failed discovery offers help and allows a clean retry', (
    tester,
  ) async {
    final service = _PanelService();
    await _showPanel(tester, service);
    await tester.tap(find.text('Find my PC'));
    await tester.pump();
    service.finishSearch([], error: 'Wi-Fi search was blocked.');
    await tester.pumpAndSettle();
    expect(find.text('Wi-Fi search was blocked.'), findsOneWidget);
    await tester.ensureVisible(find.text('Find my PC'));
    await tester.tap(find.text('Find my PC'));
    await tester.pump();
    expect(service.searches, 2);
    expect(find.text('Wi-Fi search was blocked.'), findsNothing);
    service.finishSearch([_pc]);
    await tester.pumpAndSettle();
    expect(find.text('Studio PC'), findsOneWidget);
    expect(find.text('No PCs found yet'), findsNothing);
  });

  testWidgets('confirmed forgetting removes the saved PC', (tester) async {
    final service = _PanelService()..saved = _pc;
    await _showPanel(tester, service);
    await tester.tap(find.text('Forget this PC'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Forget'));
    await tester.pumpAndSettle();
    expect(service.forgotten, 1);
    expect(find.text('YOUR PAIRED PC'), findsNothing);
    expect(find.text('Find my PC'), findsOneWidget);
  });

  testWidgets('closing during pairing does not update a disposed panel', (
    tester,
  ) async {
    final service = _PanelService()
      ..phase = PcConnectionState.pairing
      ..selected = _pc;
    var closed = 0;
    await _showPanel(tester, service, onClose: () => closed++);
    await tester.enterText(find.byType(TextField), '123456');
    await tester.pumpAndSettle();
    await tester.ensureVisible(_pairButton);
    await tester.tap(_pairButton);
    await tester.pump();
    await tester.ensureVisible(find.byTooltip('Close PC panel'));
    await tester.tap(find.byTooltip('Close PC panel'));
    expect(closed, 1);
    await tester.pumpWidget(const SizedBox.shrink());
    service.finishPair();
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  for (final (size, scale) in const [
    (Size(320, 568), 2.5),
    (Size(520, 190), 2.0),
    (Size(844, 390), 1.3),
    (Size(1024, 768), 1.6),
  ]) {
    for (final pairing in [false, true]) {
      testWidgets('connection layout fits $size at $scale pairing=$pairing', (
        tester,
      ) async {
        final service = _PanelService()
          ..found = [_pc, _otherPc]
          ..phase = pairing ? PcConnectionState.pairing : PcConnectionState.idle
          ..selected = pairing ? _pc : null;
        await _showPanel(tester, service, size: size, scale: scale);
        if (pairing) {
          await tester.ensureVisible(find.byType(TextField));
          await tester.enterText(find.byType(TextField), '123');
          tester.view.viewInsets = FakeViewPadding(bottom: size.height * 0.55);
          addTearDown(tester.view.resetViewInsets);
          await tester.pumpAndSettle();
          expect(
            tester
                .widget<TextField>(find.byType(TextField))
                .focusNode!
                .hasFocus,
            isTrue,
          );
          await tester.enterText(find.byType(TextField), '123456');
          await tester.pumpAndSettle();
          expect(find.text('123456'), findsOneWidget);
        }
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      });
    }
  }
}
