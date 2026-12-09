import 'package:flutter/services.dart';

/// Snapshot of the device battery.
class BatteryStatus {
  const BatteryStatus({required this.level, required this.charging});

  /// Charge percentage, 0-100.
  final int level;

  /// Whether the device is currently charging or full.
  final bool charging;
}

/// Reads the device battery through a small platform channel implemented in
/// `MainActivity.kt`, so no extra plugin dependency is needed.
class BatteryService {
  BatteryService._();

  static final BatteryService instance = BatteryService._();

  static const MethodChannel _channel = MethodChannel('win_deck/battery');

  /// Returns the current battery status, or null when it cannot be read (for
  /// example on platforms without the native handler).
  Future<BatteryStatus?> read() async {
    try {
      final result = await _channel.invokeMapMethod<String, dynamic>(
        'getBatteryStatus',
      );
      if (result == null) return null;

      final level = (result['level'] as num?)?.toInt() ?? -1;
      if (level < 0) return null;

      return BatteryStatus(
        level: level.clamp(0, 100),
        charging: result['charging'] == true,
      );
    } catch (_) {
      return null;
    }
  }
}
