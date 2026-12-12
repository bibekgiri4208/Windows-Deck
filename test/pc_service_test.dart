import 'package:flutter_test/flutter_test.dart';
import 'package:win_deck/pc/pc_service.dart';

void main() {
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
