import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:win_deck/home/multimedia_view.dart';
import 'package:win_deck/pc/pc_service.dart';

class _MediaService extends PcService {
  final commands = <String>[];
  final volumes = <double>[];
  final muteStates = <bool>[];
  bool failVolume = false;
  bool failCommand = false;
  Completer<bool>? holdVolume;
  bool spectrumSupported = true;
  bool metadataSupported = true;
  bool emitPlaybackState = true;
  final spectrumWatches = <bool>[];
  final spectrumIntervals = <int>[];
  final metadataWatches = <bool>[];

  @override
  bool get supportsAudioSpectrum => spectrumSupported;

  @override
  bool get supportsMediaSession => metadataSupported;

  @override
  void watchNowPlaying(bool enabled) {
    metadataWatches.add(enabled);
    super.watchNowPlaying(enabled);
  }

  @override
  void watchSpectrum(bool enabled, {int intervalMs = 50}) {
    spectrumWatches.add(enabled);
    spectrumIntervals.add(intervalMs);
    super.watchSpectrum(enabled, intervalMs: intervalMs);
  }

  void report({
    double volume = 65,
    bool muted = false,
    double peak = 0.6,
    bool legacy = false,
  }) {
    spectrumSupported = !legacy;
    metadataSupported = !legacy;
    debugApplyTelemetry(
      PcTelemetry.fromJson({
        'machine': 'STUDIO-PC',
        if (!legacy)
          'audio': {
            'available': true,
            'volume': volume,
            'muted': muted,
            'peak': peak,
          },
      }),
    );
    if (!legacy) {
      if (nowPlaying.value == null) {
        debugApplyMediaSession(
          PcMediaSession.parse({
            'available': true,
            'hasSession': false,
            'playbackStatus': 'stopped',
          })!,
        );
      }
      debugApplySpectrum(
        PcSpectrum(
          available: true,
          bands: List.generate(32, (index) => index / 32),
        ),
      );
    }
  }

  @override
  Future<bool> media(String command) async {
    commands.add(command);
    if (!failCommand &&
        emitPlaybackState &&
        nowPlaying.value?.hasSession == true &&
        command == 'playpause') {
      final state = nowPlaying.value!;
      reportTrack(
        title: state.title,
        artist: state.artist,
        playing: !state.playing,
        position: state.positionMs,
        duration: state.durationMs,
      );
    }
    return !failCommand;
  }

  void reportTrack({
    String title = 'Midnight City',
    String artist = 'M83',
    bool playing = true,
    int position = 42000,
    int duration = 240000,
  }) {
    debugApplyMediaSession(
      PcMediaSession.parse({
        'available': true,
        'hasSession': true,
        'title': title,
        'artist': artist,
        'source': 'Spotify.exe',
        'playbackStatus': playing ? 'playing' : 'paused',
        'positionMs': position,
        'durationMs': duration,
      })!,
    );
  }

  @override
  Future<bool> setVolume(double level) async {
    volumes.add(level);
    final accepted = holdVolume == null
        ? !failVolume
        : await holdVolume!.future;
    if (accepted) report(volume: level, muted: audio?.muted ?? false);
    return accepted;
  }

  @override
  Future<bool> setMuted(bool muted) async {
    muteStates.add(muted);
    report(volume: audio?.volume ?? 0, muted: muted);
    return true;
  }
}

Future<void> _show(
  WidgetTester tester,
  _MediaService service, {
  Size size = const Size(760, 310),
  double scale = 1,
  VoidCallback? onConnect,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  addTearDown(service.dispose);
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData.dark(),
      home: Scaffold(
        backgroundColor: Colors.black,
        body: AnimatedBuilder(
          animation: service,
          builder: (context, _) => MultimediaView(
            service: service,
            onConnect: onConnect ?? () {},
            entrance: (child, _) => child,
            entranceProgress: const AlwaysStoppedAnimation(1),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Slider _slider(WidgetTester tester) =>
    tester.widget<Slider>(find.byKey(const ValueKey('pc-volume-slider')));

void main() {
  testWidgets(
    'real track metadata, playback state and progress are shown live',
    (tester) async {
      final service = _MediaService()
        ..report()
        ..reportTrack();
      await _show(tester, service);
      expect(find.text('Midnight City'), findsOneWidget);
      expect(find.text('M83'), findsOneWidget);
      expect(find.text('PLAYING'), findsOneWidget);
      expect(find.byTooltip('Pause'), findsOneWidget);
      final primary = find.byKey(const ValueKey('media-play-pause'));
      expect(
        tester
            .widget<Icon>(
              find.descendant(of: primary, matching: find.byType(Icon)),
            )
            .icon,
        Icons.pause_rounded,
      );
      expect(
        tester
            .widget<LinearProgressIndicator>(
              find.byKey(const ValueKey('media-playback-progress')),
            )
            .value,
        closeTo(42000 / 240000, 0.001),
      );
      final slider = tester.element(
        find.byKey(const ValueKey('pc-volume-slider')),
      );
      await tester.tap(primary);
      await tester.pumpAndSettle();
      expect(service.commands, ['playpause']);
      expect(find.byTooltip('Play'), findsOneWidget);
      expect(find.text('PAUSED'), findsOneWidget);
      expect(
        tester
            .widget<Icon>(
              find.descendant(of: primary, matching: find.byType(Icon)),
            )
            .icon,
        Icons.play_arrow_rounded,
      );
      service.reportTrack(
        title: 'Another song',
        artist: 'Another artist',
        position: 60000,
      );
      await tester.pumpAndSettle();
      expect(find.text('Another song'), findsOneWidget);
      expect(find.text('Another artist'), findsOneWidget);
      expect(find.text('Midnight City'), findsNothing);
      expect(find.byTooltip('Pause'), findsOneWidget);
      expect(find.text('1:00'), findsOneWidget);
      expect(
        tester.element(find.byKey(const ValueKey('pc-volume-slider'))),
        same(slider),
      );
    },
  );

  testWidgets('play button follows PC state, not a fake local toggle', (
    tester,
  ) async {
    final service = _MediaService()
      ..report()
      ..reportTrack()
      ..emitPlaybackState = false;
    await _show(tester, service);
    await tester.tap(find.byKey(const ValueKey('media-play-pause')));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Pause'), findsOneWidget);
    service.reportTrack(playing: false);
    await tester.pumpAndSettle();
    expect(find.byTooltip('Play'), findsOneWidget);
    service.debugApplyMediaSession(const PcMediaSession.unavailable());
    await tester.pumpAndSettle();
    expect(find.text('Media details unavailable'), findsOneWidget);
    expect(find.byTooltip('Play / Pause'), findsOneWidget);
  });

  testWidgets(
    'old PC agents show an explicit update requirement instead of a fake song',
    (tester) async {
      final service = _MediaService()..report(legacy: true);
      await _show(tester, service);
      expect(find.text('Update Win Deck Agent'), findsOneWidget);
      expect(find.text('AGENT UPDATE NEEDED'), findsOneWidget);
      expect(find.text('Your soundtrack.'), findsNothing);
    },
  );

  testWidgets(
    'landscape has a large player on the left and volume on the right',
    (tester) async {
      final service = _MediaService()..report();
      await _show(tester, service);
      final player = tester.getRect(
        find.byKey(const ValueKey('media-player-card')),
      );
      final volume = tester.getRect(
        find.byKey(const ValueKey('media-volume-card')),
      );
      expect(player.width, greaterThan(volume.width * 2));
      expect(volume.left, greaterThan(player.right));
      expect(volume.top, player.top);
      expect(volume.height, player.height);
      expect(find.byKey(const ValueKey('media-visualizer')), findsOneWidget);
      expect(find.text('65%'), findsOneWidget);
      expect(find.text('LIVE'), findsOneWidget);
      expect(_slider(tester).value, 65);
      for (final (label, command) in [
        ('Previous', 'prev'),
        ('Play / Pause', 'playpause'),
        ('Next', 'next'),
      ]) {
        await tester.tap(find.byTooltip(label));
        await tester.pumpAndSettle();
        expect(service.commands.last, command);
      }
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'vertical slider changes Windows volume rather than sending key repeats',
    (tester) async {
      final service = _MediaService()..report();
      await _show(tester, service);
      await tester.drag(
        find.byKey(const ValueKey('pc-volume-slider')),
        const Offset(0, -30),
      );
      await tester.pumpAndSettle();
      expect(service.volumes, isNotEmpty);
      expect(service.volumes.last, greaterThan(65));
      expect(service.commands, isEmpty);
      expect(_slider(tester).value, service.volumes.last);
      await tester.tap(find.text('Mute'));
      await tester.pumpAndSettle();
      expect(service.muteStates, [true]);
      expect(find.text('MUTED'), findsOneWidget);
      expect(find.text('Unmute'), findsOneWidget);
      await tester.tap(find.text('Unmute'));
      await tester.pumpAndSettle();
      expect(service.muteStates, [true, false]);
    },
  );

  testWidgets(
    'slider coalesces drag input and sends the final value after an in-flight command',
    (tester) async {
      final service = _MediaService()..report();
      final pending = Completer<bool>();
      service.holdVolume = pending;
      await _show(tester, service);
      _slider(tester).onChangeStart!(65);
      _slider(tester).onChanged!(60);
      await tester.pump(const Duration(milliseconds: 100));
      expect(service.volumes, [60]);
      _slider(tester).onChanged!(80);
      await tester.pump(const Duration(milliseconds: 100));
      expect(service.volumes, [60]);
      service.report(volume: 20);
      await tester.pump();
      expect(_slider(tester).value, 80);
      _slider(tester).onChangeEnd!(90);
      await tester.pump();
      expect(service.volumes, [60]);
      service.holdVolume = null;
      pending.complete(true);
      await tester.pumpAndSettle();
      expect(service.volumes, [60, 90]);
      expect(_slider(tester).value, 90);
    },
  );

  testWidgets('volume errors roll back optimistic state and remain visible', (
    tester,
  ) async {
    final service = _MediaService()
      ..report()
      ..failVolume = true;
    await _show(tester, service);
    _slider(tester).onChangeStart!(65);
    _slider(tester).onChanged!(90);
    _slider(tester).onChangeEnd!(90);
    await tester.pumpAndSettle();
    expect(_slider(tester).value, 65);
    expect(find.text('Could not change PC volume.'), findsOneWidget);
  });

  testWidgets(
    'new PC volume telemetry updates a slider that is not being dragged',
    (tester) async {
      final service = _MediaService()..report();
      await _show(tester, service);
      service.report(volume: 25, muted: true, peak: 0);
      await tester.pumpAndSettle();
      expect(_slider(tester).value, 25);
      expect(find.text('25%'), findsOneWidget);
      expect(find.text('Unmute'), findsOneWidget);
      expect(find.text('LIVE'), findsNothing);
      await service.disconnect();
      await tester.pumpAndSettle();
      expect(_slider(tester).onChanged, isNull);
      expect(find.text('Connect PC'), findsOneWidget);
      expect(find.text('LIVE'), findsNothing);
    },
  );

  testWidgets(
    'older agents retain playback and stepped volume without fake slider readings',
    (tester) async {
      final service = _MediaService()..report(legacy: true);
      await _show(tester, service);
      expect(_slider(tester).onChanged, isNull);
      expect(find.text('Update PC agent for slider'), findsOneWidget);
      expect(find.text('—'), findsOneWidget);
      await tester.tap(find.byTooltip('Volume +'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Mute'));
      await tester.pumpAndSettle();
      expect(service.commands, ['volumeup', 'mute']);
      expect(service.volumes, isEmpty);
    },
  );

  testWidgets('leaving Multimedia cancels queued volume changes', (
    tester,
  ) async {
    final service = _MediaService()..report();
    await _show(tester, service);
    _slider(tester).onChanged!(90);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
    expect(service.volumes, isEmpty);
    expect(service.spectrumWatches.last, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'disposal during a volume request does not send queued commands',
    (tester) async {
      final pending = Completer<bool>();
      final service = _MediaService()
        ..report()
        ..holdVolume = pending;
      await _show(tester, service);
      _slider(tester).onChanged!(70);
      await tester.pump(const Duration(milliseconds: 100));
      _slider(tester).onChanged!(90);
      await tester.pumpWidget(const SizedBox.shrink());
      pending.complete(true);
      await tester.pump(const Duration(seconds: 1));
      expect(service.volumes, [70]);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'visualizer respects reduced motion and never runs a repeating animation',
    (tester) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      final service = _MediaService()..report();
      await _show(tester, service);
      service.report(peak: 0.9);
      await tester.pumpAndSettle();
      final animation = tester.widget<TweenAnimationBuilder<List<double>>>(
        find.byType(TweenAnimationBuilder<List<double>>),
      );
      expect(animation.duration, Duration.zero);
      expect(tester.binding.hasScheduledFrame, isFalse);
      expect(service.spectrumWatches, contains(true));
      expect(service.spectrumIntervals.last, 250);
      expect(service.metadataWatches.last, isTrue);
    },
  );

  testWidgets(
    'spectrum stops in the background and resumes in the foreground',
    (tester) async {
      final service = _MediaService()..report();
      await _show(tester, service);
      expect(service.spectrumWatches.last, isTrue);
      addTearDown(
        () => tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        ),
      );
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      expect(service.spectrumWatches.last, isTrue);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      expect(service.spectrumWatches.last, isFalse);
      expect(service.metadataWatches.last, isFalse);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(service.spectrumWatches.last, isTrue);
      expect(service.metadataWatches.last, isTrue);
      await tester.pumpWidget(const SizedBox.shrink());
      expect(service.spectrumWatches.last, isFalse);
      expect(service.metadataWatches.last, isFalse);
    },
  );

  testWidgets(
    'live FFT frames repaint the visualizer without replacing the volume slider',
    (tester) async {
      final service = _MediaService()..report();
      await _show(tester, service);
      final sliderElement = tester.element(
        find.byKey(const ValueKey('pc-volume-slider')),
      );
      final painter = tester
          .widget<CustomPaint>(find.byKey(const ValueKey('media-visualizer')))
          .painter;
      expect(find.text('BASS'), findsOneWidget);
      expect(find.text('MIDS'), findsOneWidget);
      expect(find.text('TREBLE'), findsOneWidget);
      service.debugApplySpectrum(
        PcSpectrum(
          available: true,
          bands: List.generate(32, (index) => index < 8 ? 0.9 : 0.05),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<CustomPaint>(find.byKey(const ValueKey('media-visualizer')))
            .painter,
        isNot(same(painter)),
      );
      expect(
        tester.element(find.byKey(const ValueKey('pc-volume-slider'))),
        same(sliderElement),
      );
      expect(_slider(tester).value, 65);
      service.debugApplySpectrum(const PcSpectrum.unavailable());
      await tester.pumpAndSettle();
      expect(find.text('Audio spectrum unavailable'), findsOneWidget);
      expect(tester.binding.hasScheduledFrame, isFalse);
    },
  );

  for (final size in const [
    Size(320, 568),
    Size(390, 844),
    Size(520, 190),
    Size(640, 360),
    Size(844, 390),
    Size(1024, 768),
  ]) {
    for (final scale in [1.0, 1.6, 2.5]) {
      testWidgets('media layout fits $size at $scale', (tester) async {
        final service = _MediaService()
          ..report()
          ..reportTrack(
            title: 'A long song title from the current music player',
            artist: 'An artist with a long name',
          );
        await _show(tester, service, size: size, scale: scale);
        final player = tester.getRect(
          find.byKey(const ValueKey('media-player-card')),
        );
        final volume = tester.getRect(
          find.byKey(const ValueKey('media-volume-card')),
        );
        if (size.width >= 480) {
          expect(volume.left, greaterThan(player.right));
        } else {
          expect(volume.top, greaterThan(player.bottom));
        }
        await tester.ensureVisible(
          find.byKey(const ValueKey('pc-volume-slider')),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });
    }
  }
}
