import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:win_deck/home/home_screen.dart';
import 'package:win_deck/pc/pc_service.dart';

PcTelemetry _telemetryWithDrives(int driveCount) {
  return PcTelemetry(
    machine: 'TEST-PC',
    os: 'Windows 11',
    cpuName: 'Intel Core i7-12700H',
    cpuPercent: 37.4,
    memoryPercent: 62.3,
    memoryUsedBytes: 20 * 1024 * 1024 * 1024,
    memoryTotalBytes: 32 * 1024 * 1024 * 1024,
    uptimeSeconds: 184923,
    drives: [
      for (var i = 0; i < driveCount; i++)
        PcDrive(
          name: '${String.fromCharCode(67 + i)}:',
          label: 'Volume label $i with a long name',
          type: 'Fixed',
          totalBytes: 1000 * 1000 * 1000 * 1000,
          freeBytes: (600 - i * 100) * 1000 * 1000 * 1000,
        ),
    ],
    gpus: const [
      PcGpu(
        name: 'NVIDIA GeForce RTX 3060 Laptop GPU',
        kind: 'dedicated',
        usagePercent: 41,
        dedicatedVideoMemory: 6 * 1024 * 1024 * 1024,
      ),
      PcGpu(
        name: 'Intel Iris Xe Graphics',
        kind: 'integrated',
        usagePercent: 4,
        dedicatedVideoMemory: 128 * 1024 * 1024,
      ),
    ],
    batteryPresent: true,
    batteryPercent: 71,
    charging: false,
    receivedAt: DateTime(2026),
  );
}

void main() {
  for (final size in const [
    Size(1024, 600),
    Size(900, 240),
    Size(480, 720),
    Size(540, 240),
  ]) {
    testWidgets('system entrance is not clipped by scroll areas at $size', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final service = PcService();
      addTearDown(service.dispose);
      service.debugApplyTelemetry(_telemetryWithDrives(4));
      await tester.pumpWidget(
        MaterialApp(home: HomeScreen(pcService: service)),
      );
      await tester.pumpAndSettle();

      final button = find.byTooltip('System');
      final origin = tester.getCenter(button);
      await tester.tap(button);
      await tester.pump();

      final content = find.byKey(const ValueKey('deck-content-bounds'));
      final scrollAreas = find.descendant(
        of: content,
        matching: find.byType(SingleChildScrollView),
      );
      expect(scrollAreas, findsWidgets);
      for (final label in ['CPU', 'GPU', 'MEMORY', 'UPTIME']) {
        final slide = find
            .ancestor(
              of: find.text(label),
              matching: find.byType(SlideTransition),
            )
            .first;
        final card = find
            .descendant(of: slide, matching: find.byType(RepaintBoundary))
            .first;
        final box = tester.renderObject<RenderBox>(card);
        final center = box.localToGlobal(box.size.center(Offset.zero));
        expect(center.dx, closeTo(origin.dx, 0.01), reason: label);
        expect(center.dy, closeTo(origin.dy, 0.01), reason: label);
      }

      for (final elapsed in [0, 80, 160, 240]) {
        await tester.pump(Duration(milliseconds: elapsed));
        for (final scroll in tester.widgetList<SingleChildScrollView>(
          scrollAreas,
        )) {
          expect(scroll.clipBehavior, Clip.none);
        }
        expect(tester.takeException(), isNull);
      }
      await tester.pumpAndSettle();
      for (final scroll in tester.widgetList<SingleChildScrollView>(
        scrollAreas,
      )) {
        expect(scroll.clipBehavior, Clip.hardEdge);
      }

      final scrollable = find
          .descendant(of: scrollAreas.first, matching: find.byType(Scrollable))
          .first;
      final position = tester.state<ScrollableState>(scrollable).position;
      if (position.maxScrollExtent > 0) {
        await tester.drag(scrollAreas.first, const Offset(0, -100));
        await tester.pumpAndSettle();
        expect(position.pixels, greaterThan(0));
      }
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  // Regression coverage for the connected System dashboard: several drives,
  // small landscape screens and larger accessibility text must never overflow.
  for (final size in const [
    Size(1024, 600),
    Size(960, 400),
    Size(900, 240),
    Size(640, 360),
    Size(540, 240),
    Size(480, 300),
  ]) {
    for (final count in const [1, 4, 7]) {
      for (final scale in const [1.0, 1.3, 1.6]) {
        testWidgets('system ${size.width.toInt()}x${size.height.toInt()} '
            'drives=$count @$scale', (tester) async {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1.0;
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

          final service = PcService();
          addTearDown(service.dispose);
          service.debugApplyTelemetry(_telemetryWithDrives(count));

          await tester.pumpWidget(
            MaterialApp(
              theme: ThemeData(brightness: Brightness.dark),
              home: HomeScreen(pcService: service),
            ),
          );
          await tester.tap(find.byTooltip('System'));
          await tester.pumpAndSettle();

          expect(tester.takeException(), isNull);
        });
      }
    }
  }

  testWidgets('system memory card shows available and total memory', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 420);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final service = PcService();
    addTearDown(service.dispose);
    service.debugApplyTelemetry(_telemetryWithDrives(1));

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(brightness: Brightness.dark),
        home: HomeScreen(pcService: service),
      ),
    );
    await tester.tap(find.byTooltip('System'));
    await tester.pumpAndSettle();

    expect(find.text('12.0 GB'), findsOneWidget);
    expect(find.textContaining('62% of 32.0 GB used'), findsOneWidget);
    expect(find.text('2d 3h'), findsOneWidget);
    expect(find.textContaining('Since Dec 29, 8:37 PM'), findsOneWidget);
    expect(find.text('Volume label 0 with a long name (C:)'), findsOneWidget);
    expect(find.text('559 GB available · 931 GB total'), findsOneWidget);
    expect(find.textContaining('% free'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
