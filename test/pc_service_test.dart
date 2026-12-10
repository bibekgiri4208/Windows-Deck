import 'package:flutter_test/flutter_test.dart';
import 'package:win_deck/pc/pc_service.dart';

void main() {
  test('parses the agent telemetry payload', () {
    final telemetry = PcTelemetry.fromJson({
      'machine': 'DESKTOP-TEST',
      'os': 'Microsoft Windows 11',
      'cpuPercent': 42.5,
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
    expect(telemetry.cpuPercent, 42.5);
    expect(telemetry.memoryPercent, 25.0);
    expect(telemetry.uptimeSeconds, 93784);
    expect(telemetry.batteryPercent, 87);
    expect(telemetry.charging, isTrue);
    expect(telemetry.drives, hasLength(1));
    expect(telemetry.drives.single.name, 'C:');
    expect(telemetry.drives.single.freeBytes, 250 * 1000 * 1000 * 1000);
  });

  test('treats missing telemetry fields as zero', () {
    final telemetry = PcTelemetry.fromJson(const {});

    expect(telemetry.machine, 'Windows PC');
    expect(telemetry.cpuPercent, 0);
    expect(telemetry.drives, isEmpty);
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
