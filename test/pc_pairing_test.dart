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
        }),
      );

      socket.listen((data) {
        if (data is! String) return;
        final message = jsonDecode(data) as Map<String, dynamic>;
        received.add(message);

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
          socket.add(
            jsonEncode({
              'type': 'event',
              'event': 'telemetry',
              'payload': {
                'shortcuts': [
                  {'id': 'app', 'name': 'Calculator', 'icon': 'app'},
                  {'id': 'invalid', 'name': 'Editor', 'icon': 'app'},
                ],
              },
            }),
          );
          socket.add(
            jsonEncode({
              'type': 'event',
              'event': 'shortcutIcons',
              'payload': {
                'app': png,
                'inactive': png,
                'invalid': 'not an image',
              },
            }),
          );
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
  });
}
