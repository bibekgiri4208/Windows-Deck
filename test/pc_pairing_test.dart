import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:win_deck/pc/pc_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('pairs with an agent that answers on the local network', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final received = <Map<String, dynamic>>[];
    var masterVolume = 55.0;
    var muted = false;
    final spectrumStopped = Completer<void>();
    final mediaStopped = Completer<void>();
    var playing = true;
    var song = 'Midnight City';
    void Function()? emitSpectrum;
    void Function()? emitMedia;
    Map<String, dynamic> mediaState() => {
      'available': true,
      'hasSession': true,
      'title': song,
      'artist': 'M83',
      'source': 'Spotify.exe',
      'playbackStatus': playing ? 'playing' : 'paused',
      'positionMs': 42000,
      'durationMs': 240000,
    };
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder).drawColor(const ui.Color(0xFF2F86FF), ui.BlendMode.src);
    final picture = recorder.endRecording();
    final image = await picture.toImage(256, 256);
    final data = (await image.toByteData(format: ui.ImageByteFormat.png))!;
    final png = base64Encode(
      data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
    );
    image.dispose();
    picture.dispose();

    server.listen((request) async {
      if (request.uri.path != '/ws' ||
          !WebSocketTransformer.isUpgradeRequest(request)) {
        request.response.statusCode = HttpStatus.notFound;
        await request.response.close();
        return;
      }

      final socket = await WebSocketTransformer.upgrade(request);
      socket.add(
        jsonEncode({
          'type': 'hello',
          'protocol': 1,
          'version': 'test',
          'name': 'Test PC',
          'paired': false,
          'features': ['audioSpectrum', 'mediaSession'],
        }),
      );
      emitSpectrum = () => socket.add(
        jsonEncode({
          'type': 'event',
          'event': 'audioSpectrum',
          'payload': {
            'available': true,
            'bands': base64Encode(List.generate(32, (index) => index * 8)),
          },
        }),
      );
      emitMedia = () => socket.add(
        jsonEncode({
          'type': 'event',
          'event': 'mediaSession',
          'payload': mediaState(),
        }),
      );

      socket.listen((data) {
        if (data is! String) return;
        final message = jsonDecode(data) as Map<String, dynamic>;
        received.add(message);
        if (message['type'] == 'subscribe' &&
            message['event'] == 'mediaSession') {
          emitMedia!();
        }
        if (message['type'] == 'unsubscribe' &&
            message['event'] == 'mediaSession' &&
            !mediaStopped.isCompleted) {
          mediaStopped.complete();
        }
        if (message['action'] == 'action.media') {
          final payload = message['payload'] as Map<String, dynamic>;
          if (payload['command'] == 'playpause') playing = !playing;
          socket.add(
            jsonEncode({
              'type': 'result',
              'id': message['id'],
              'ok': true,
              'payload': {'sent': true, 'mediaSession': mediaState()},
            }),
          );
        }
        if (message['type'] == 'subscribe' &&
            message['event'] == 'audioSpectrum') {
          socket.add(
            jsonEncode({
              'type': 'subscribed',
              'id': message['id'],
              'event': 'audioSpectrum',
            }),
          );
          emitSpectrum!();
        }
        if (message['type'] == 'unsubscribe' &&
            message['event'] == 'audioSpectrum') {
          if (!spectrumStopped.isCompleted) spectrumStopped.complete();
        }
        if (message['action'] == 'system.ping') {
          socket.add(
            jsonEncode({'type': 'result', 'id': message['id'], 'ok': true}),
          );
        }

        void sendDeck(String profile) {
          socket.add(
            jsonEncode({
              'type': 'event',
              'event': 'telemetry',
              'payload': {
                'audio': {
                  'available': true,
                  'volume': masterVolume,
                  'muted': muted,
                  'peak': 0.3,
                },
                'activeProfileId': profile,
                'shortcutIconIds': ['app', 'play-app', 'invalid'],
                'shortcuts': profile == 'work'
                    ? [
                        {'id': 'app', 'name': 'Calculator', 'icon': 'app'},
                        {'id': 'invalid', 'name': 'Editor', 'icon': 'app'},
                      ]
                    : [
                        {'id': 'play-app', 'name': 'Steam', 'icon': 'app'},
                      ],
              },
            }),
          );
        }

        if (message['type'] == 'pair') {
          final ok = message['pin'] == '123456';
          socket.add(
            jsonEncode(
              ok
                  ? {
                      'type': 'authResult',
                      'ok': true,
                      'token': 'test-token',
                      'name': 'Test PC',
                    }
                  : {
                      'type': 'authResult',
                      'ok': false,
                      'error': 'Invalid or expired pairing code.',
                    },
            ),
          );
        }
        if (message['type'] == 'subscribe' &&
            message['shortcutIcons'] == true) {
          sendDeck('work');
          socket.add(
            jsonEncode({
              'type': 'event',
              'event': 'shortcutIcons',
              'payload': {
                'app': png,
                'play-app': png,
                'inactive': png,
                'invalid': 'not an image',
              },
            }),
          );
        }
        if (message['action'] == 'action.profile') {
          final payload = message['payload'] as Map<String, dynamic>;
          socket.add(
            jsonEncode({'type': 'result', 'id': message['id'], 'ok': true}),
          );
          sendDeck(payload['id'] as String);
        }
        if (message['action'] == 'action.volume') {
          final payload = message['payload'] as Map<String, dynamic>;
          if (payload['level'] == 13) {
            socket.add(
              jsonEncode({
                'type': 'result',
                'id': message['id'],
                'ok': false,
                'error': 'Audio device unavailable.',
              }),
            );
          } else {
            masterVolume =
                (payload['level'] as num?)?.toDouble() ?? masterVolume;
            muted = payload['muted'] as bool? ?? muted;
            socket.add(
              jsonEncode({
                'type': 'result',
                'id': message['id'],
                'ok': true,
                'payload': {
                  'available': true,
                  'volume': masterVolume,
                  'muted': muted,
                  'peak': 0.3,
                },
              }),
            );
          }
        }
      });
    });
    addTearDown(() => server.close(force: true));

    final service = PcService(
      discoveryWindow: const Duration(milliseconds: 100),
    );
    addTearDown(service.dispose);

    final device = PcDevice(
      name: 'Test PC',
      host: InternetAddress.loopbackIPv4.address,
      port: server.port,
    );

    final connected = await service.connect(device);
    expect(connected, isFalse);
    expect(service.state, PcConnectionState.pairing);

    final artworkReceived = Completer<void>();
    service.addListener(() {
      if (service.shortcutIcon('app') != null && !artworkReceived.isCompleted) {
        artworkReceived.complete();
      }
    });
    final paired = await service.pair('123456');
    expect(paired, isTrue);
    expect(service.state, PcConnectionState.connected);
    expect(
      received.any(
        (message) => message['type'] == 'pair' && message['pin'] == '123456',
      ),
      isTrue,
    );
    await artworkReceived.future.timeout(const Duration(seconds: 3));
    expect(
      received.singleWhere(
        (frame) => frame['type'] == 'subscribe',
      )['shortcutIconSize'],
      256,
    );
    expect(service.shortcutIcon('app'), base64Decode(png));
    expect(service.shortcutIcon('inactive'), isNull);
    expect(service.shortcutIcon('invalid'), isNull);
    expect(
      received.singleWhere(
        (frame) => frame['type'] == 'subscribe',
      )['prefetchShortcutIcons'],
      isTrue,
    );
    final workIcon = service.shortcutIcon('app');
    final playIcon = service.shortcutIcon('play-app');
    expect(playIcon, base64Decode(png));
    expect(service.audio?.volume, 55);
    expect(await service.setVolume(72), isTrue);
    expect(service.audio?.volume, 72);
    expect(await service.setMuted(true), isTrue);
    expect(service.audio?.muted, isTrue);
    expect(await service.setVolume(120), isTrue);
    expect(masterVolume, 100);
    final beforeInvalid = received.length;
    expect(await service.setVolume(double.nan), isFalse);
    expect(received.length, beforeInvalid);
    expect(await service.setVolume(13), isFalse);
    expect(service.audio?.volume, 100);
    expect(service.error, 'Audio device unavailable.');
    expect(service.supportsAudioSpectrum, isTrue);
    var rootNotifications = 0;
    void onRoot() => rootNotifications++;
    service.addListener(onRoot);
    final spectrumReceived = Completer<void>();
    final spectrumStale = Completer<void>();
    void onSpectrum() {
      if (service.spectrum.value?.available == true &&
          !spectrumReceived.isCompleted) {
        spectrumReceived.complete();
      } else if (service.spectrum.value?.available == false &&
          !spectrumStale.isCompleted) {
        spectrumStale.complete();
      }
    }

    service.spectrum.addListener(onSpectrum);
    service.watchSpectrum(true);
    await spectrumReceived.future.timeout(const Duration(seconds: 3));
    expect(service.spectrum.value?.bands, hasLength(32));
    expect(service.spectrum.value!.bands.last, closeTo(248 / 255, 0.001));
    expect(rootNotifications, 0);
    await spectrumStale.future.timeout(const Duration(seconds: 3));
    expect(service.spectrum.value?.available, isFalse);
    service.watchSpectrum(false);
    await spectrumStopped.future.timeout(const Duration(seconds: 3));
    expect(service.spectrum.value, isNull);
    emitSpectrum!(); // Late packets must not restart a hidden visualizer.
    expect((await service.invoke('system.ping'))?['ok'], isTrue);
    expect(service.spectrum.value, isNull);
    service.spectrum.removeListener(onSpectrum);
    service.removeListener(onRoot);
    expect(service.supportsMediaSession, isTrue);
    final mediaReceived = Completer<void>();
    final songChanged = Completer<void>();
    void onMedia() {
      if (service.nowPlaying.value?.title == 'Midnight City' &&
          !mediaReceived.isCompleted) {
        mediaReceived.complete();
      }
      if (service.nowPlaying.value?.title == 'Next song' &&
          !songChanged.isCompleted) {
        songChanged.complete();
      }
    }

    service.nowPlaying.addListener(onMedia);
    service.watchNowPlaying(true);
    await mediaReceived.future.timeout(const Duration(seconds: 3));
    expect(service.nowPlaying.value?.playing, isTrue);
    expect(await service.media('playpause'), isTrue);
    expect(service.nowPlaying.value?.playing, isFalse);
    final mediaCommand = received.lastWhere(
      (message) => message['action'] == 'action.media',
    );
    expect((mediaCommand['payload'] as Map)['source'], 'Spotify.exe');
    song = 'Next song';
    emitMedia!();
    await songChanged.future.timeout(const Duration(seconds: 3));
    expect(service.nowPlaying.value?.title, 'Next song');
    service.watchNowPlaying(false);
    await mediaStopped.future.timeout(const Duration(seconds: 3));
    emitMedia!();
    await service.invoke('system.ping');
    expect(service.nowPlaying.value, isNull);
    service.nowPlaying.removeListener(onMedia);

    Future<void> switchTo(String id) async {
      final deckReceived = Completer<void>();
      void onDeck() {
        if (service.telemetry?.activeProfileId == id &&
            !deckReceived.isCompleted) {
          deckReceived.complete();
        }
      }

      service.addListener(onDeck);
      try {
        expect(await service.selectGridProfile(id), isTrue);
        await deckReceived.future.timeout(const Duration(seconds: 3));
      } finally {
        service.removeListener(onDeck);
      }
    }

    // The mock agent sends only layout metadata on switches.
    await switchTo('play');
    expect(service.telemetry?.shortcuts?.single.id, 'play-app');
    expect(service.shortcutIcon('play-app'), same(playIcon));
    await switchTo('work');
    expect(service.shortcutIcon('app'), same(workIcon));
    await service.disconnect();
    expect(service.supportsAudioSpectrum, isFalse);
    expect(service.supportsMediaSession, isFalse);
    expect(service.spectrum.value, isNull);
  });
}
