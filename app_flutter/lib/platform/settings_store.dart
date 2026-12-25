import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// The few choices that stay on this phone and never reach the server.
abstract class SettingsStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
}

/// A keystore that cannot be read or written leaves the defaults.
class SecureSettingsStore implements SettingsStore {
  static const FlutterSecureStorage _storage = FlutterSecureStorage();

  @override
  Future<String?> read(String key) async {
    try {
      return await _storage.read(key: 'carpool_$key');
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> write(String key, String value) async {
    try {
      await _storage.write(key: 'carpool_$key', value: value);
    } catch (_) {}
  }
}

class MemorySettingsStore implements SettingsStore {
  final Map<String, String> values = {};

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String value) async => values[key] = value;
}
