import 'package:flutter/services.dart';

/// Tiny persistent key/value store implemented with Android
/// `SharedPreferences` in `MainActivity.kt`.
///
/// Keeping this on the existing platform-channel approach avoids adding a
/// plugin dependency (and the desktop symlink requirements that come with it).
class PcStore {
  PcStore._();

  static const MethodChannel _channel = MethodChannel('win_deck/storage');

  static Future<String?> read(String key) async {
    try {
      return await _channel.invokeMethod<String>('getString', {'key': key});
    } catch (_) {
      return null;
    }
  }

  static Future<void> write(String key, String value) async {
    try {
      await _channel.invokeMethod<void>('setString', {
        'key': key,
        'value': value,
      });
    } catch (_) {
      // Persistence is best-effort; the connection still works this session.
    }
  }

  static Future<void> remove(String key) async {
    try {
      await _channel.invokeMethod<void>('remove', {'key': key});
    } catch (_) {
      // Ignore.
    }
  }
}
