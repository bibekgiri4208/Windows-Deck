import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:win_deck/pc/pc_service.dart';

void main() {
  test('media session metadata and timelines are parsed without guessed playback state', () {
    final state = PcMediaSession.parse({
      'available': true,
      'hasSession': true,
      'title': ' Song ',
      'artist': 'Artist',
      'source': 'Spotify.exe',
      'playbackStatus': 'Playing',
      'durationMs': 240000,
      'positionMs': 60000,
    })!;
    expect(state.title, 'Song');
    expect(state.playing, isTrue);
    expect(state.knownPlayback, isTrue);
    expect(state.positionMs, 60000);
    final invalid = PcMediaSession.parse({
      'available': true,
      'hasSession': true,
      'title': 'a' * 500,
      'playbackStatus': 'changing',
      'durationMs': 1000,
      'positionMs': double.infinity,
    })!;
    expect(invalid.title.length, 256);
    expect(invalid.positionMs, 0);
    expect(invalid.playing, isFalse);
    expect(invalid.knownPlayback, isFalse);
    expect(PcMediaSession.parse({}), isNull);
    expect(
      PcMediaSession.parse({'available': false, 'hasSession': true})!
          .hasSession,
      isFalse,
    );
  });

  test('now-playing updates do not notify the entire dashboard and clear on disconnect', () async {
    final service = PcService();
    addTearDown(service.dispose);
    service.debugApplyTelemetry(PcTelemetry.fromJson({}));
    var dashboard = 0;
    var player = 0;
    service.addListener(() => dashboard++);
    service.nowPlaying.addListener(() => player++);
    final state = PcMediaSession.parse({
      'available': true,
      'hasSession': true,
      'title': 'Song',
      'playbackStatus': 'paused',
    })!;
    service.debugApplyMediaSession(state);
    service.debugApplyMediaSession(state);
    expect(dashboard, 0);
    expect(player, 1);
    expect(service.nowPlaying.value?.title, 'Song');
    await service.disconnect();
    expect(service.nowPlaying.value, isNull);
  });

  test('audio state is optional, bounded and rejects non-finite levels', () {
    expect(PcTelemetry.fromJson({}).audio, isNull);
    final audio = PcTelemetry.fromJson({
      'audio': {'available': true, 'volume': 64.5, 'muted': true, 'peak': 0.8},
    }).audio!;
    expect(audio.available, isTrue);
    expect(audio.volume, 64.5);
    expect(audio.muted, isTrue);
    expect(audio.peak, 0.8);
    final bounded = PcAudio.fromJson({
      'available': true,
      'volume': 150,
      'peak': -1,
    });
    expect(bounded.volume, 100);
    expect(bounded.peak, 0);
    final invalid = PcAudio.fromJson({
      'available': true,
      'volume': double.nan,
      'peak': double.infinity,
    });
    expect(invalid.available, isFalse);
    expect(invalid.volume, 0);
    expect(invalid.peak, 0);
  });

  test(
    'spectrum frames use an isolated notifier and clear on disconnect',
    () async {
      final service = PcService();
      addTearDown(service.dispose);
      service.debugApplyTelemetry(PcTelemetry.fromJson({}));
      var telemetryNotifications = 0;
      var spectrumNotifications = 0;
      service.addListener(() => telemetryNotifications++);
      service.spectrum.addListener(() => spectrumNotifications++);
      final bands = List<double>.filled(32, 0.5);
      service.debugApplySpectrum(PcSpectrum(available: true, bands: bands));
      service.debugApplySpectrum(
        PcSpectrum(available: true, bands: List.of(bands)),
      );
      expect(telemetryNotifications, 0);
      expect(spectrumNotifications, 1);
      expect(service.spectrum.value?.bands, hasLength(32));
      await service.disconnect();
      expect(service.spectrum.value, isNull);
      expect(service.audio, isNull);
    },
  );

  test('spectrum parser preserves bass-to-treble order and rejects malformed bands', () {
    final bytes = List.generate(32, (index) => index * 8);
    final frame = PcSpectrum.parse({
      'available': true,
      'bands': base64Encode(bytes),
    })!;
    expect(frame.bands.first, 0);
    expect(frame.bands.last, closeTo(248 / 255, 0.0001));
    expect(frame.available, isTrue);
    for (final payload in [
      null,
      {},
      {'available': true},
      {'available': 'true'},
      {'available': true, 'bands': '!' * 44},
      {'available': true, 'bands': base64Encode(List.filled(31, 0))},
      {'available': true, 'bands': base64Encode(List.filled(33, 0))},
    ]) {
      expect(PcSpectrum.parse(payload), isNull);
    }
    expect(PcSpectrum.parse({'available': false})!.available, isFalse);
  });

  test('shortcut slots preserve gaps and support old sequential decks', () {
    final old = parsePcShortcuts([
      {'id': 'a', 'name': 'A', 'icon': 'app'},
      {'id': 'b', 'name': 'B', 'icon': 'app'},
    ])!;
    expect(old.map((item) => item.slot), [0, 1]);
    final positioned = parsePcShortcuts([
      {'id': 'a', 'name': 'A', 'icon': 'app', 'slot': 2},
      {'id': 'b', 'name': 'B', 'icon': 'app', 'slot': 12},
    ])!;
    expect(positioned.map((item) => item.slot), [2, 12]);
    for (final slot in [-1, 30, '3', 2]) {
      expect(
        parsePcShortcuts([
          {'id': 'a', 'name': 'A', 'icon': 'app', 'slot': 2},
          {'id': 'b', 'name': 'B', 'icon': 'app', 'slot': slot},
        ]),
        isNull,
      );
    }
  });

  test('parses the agent telemetry payload', () {
    final telemetry = PcTelemetry.fromJson({
      'machine': 'DESKTOP-TEST',
      'os': 'Microsoft Windows 11',
      'cpuName': 'AMD Ryzen 7 7800X3D',
      'cpuPercent': 42.5,
      'gpus': [
        {
          'name': 'Intel(R) UHD Graphics',
          'kind': 'integrated',
          'usagePercent': 3.2,
          'dedicatedVideoMemory': 128 * 1024 * 1024,
        },
        {
          'name': 'NVIDIA GeForce RTX 4070',
          'kind': 'dedicated',
          'usagePercent': 61.0,
          'dedicatedVideoMemory': 12 * 1024 * 1024 * 1024,
        },
      ],
      'memory': {
        'totalBytes': 32 * 1024 * 1024 * 1024,
        'usedBytes': 8 * 1024 * 1024 * 1024,
        'usedPercent': 25.0,
      },
      'uptimeSeconds': 93784,
      'drives': [
        {
          'name': 'C:',
          'label': 'System',
          'type': 'Fixed',
          'totalBytes': 1000 * 1000 * 1000 * 1000,
          'freeBytes': 250 * 1000 * 1000 * 1000,
        },
      ],
      'battery': {'present': true, 'percent': 87, 'charging': true},
    });

    expect(telemetry.machine, 'DESKTOP-TEST');
    expect(telemetry.cpuName, 'AMD Ryzen 7 7800X3D');
    expect(telemetry.cpuPercent, 42.5);
    expect(telemetry.memoryPercent, 25.0);
    expect(telemetry.memoryAvailableBytes, 24 * 1024 * 1024 * 1024);
    expect(telemetry.uptimeSeconds, 93784);
    expect(telemetry.batteryPercent, 87);
    expect(telemetry.charging, isTrue);
    expect(telemetry.drives, hasLength(1));
    expect(telemetry.drives.single.name, 'C:');
    expect(telemetry.drives.single.freeBytes, 250 * 1000 * 1000 * 1000);
    expect(telemetry.gpus, hasLength(2));
    expect(telemetry.primaryGpu?.name, 'NVIDIA GeForce RTX 4070');
    expect(telemetry.primaryGpu?.isDedicated, isTrue);
    expect(telemetry.primaryGpu?.usagePercent, 61.0);
  });

  test('unlabelled drives use an Explorer-style display name', () {
    PcDrive drive(String type) => PcDrive(
      name: 'C:',
      label: '',
      type: type,
      totalBytes: 1000,
      freeBytes: 500,
    );

    expect(drive('Fixed').displayLabel, 'Local Disk');
    expect(drive('Removable').displayLabel, 'Removable Disk');
    expect(drive('Network').displayLabel, 'Network Drive');
    expect(drive('Unknown').displayLabel, 'Drive');
    expect(
      const PcDrive(
        name: 'D:',
        label: '  Data  ',
        type: 'Fixed',
        totalBytes: 1000,
        freeBytes: 500,
      ).displayLabel,
      'Data',
    );
  });

  test('falls back to the integrated GPU when there is no dedicated one', () {
    final telemetry = PcTelemetry.fromJson({
      'gpus': [
        {
          'name': 'Intel(R) Iris(R) Xe Graphics',
          'kind': 'integrated',
          'usagePercent': 12.5,
        },
      ],
    });

    expect(telemetry.primaryGpu?.name, 'Intel(R) Iris(R) Xe Graphics');
    expect(telemetry.primaryGpu?.isDedicated, isFalse);
    expect(telemetry.primaryGpu?.usagePercent, 12.5);
  });

  test('treats missing telemetry fields as zero', () {
    final telemetry = PcTelemetry.fromJson(const {});

    expect(telemetry.machine, 'Windows PC');
    expect(telemetry.cpuName, '');
    expect(telemetry.cpuPercent, 0);
    expect(telemetry.drives, isEmpty);
    expect(telemetry.gpus, isEmpty);
    expect(telemetry.primaryGpu, isNull);
    expect(telemetry.batteryPresent, isFalse);
    expect(telemetry.batteryPercent, isNull);
  });

  test('identifies a device by address and port', () {
    const first = PcDevice(name: 'Desk', host: '192.168.1.5', port: 47800);
    const same = PcDevice(name: 'Other name', host: '192.168.1.5', port: 47800);
    const different = PcDevice(name: 'Desk', host: '192.168.1.5', port: 1);

    expect(first, same);
    expect(first, isNot(different));
  });
}
