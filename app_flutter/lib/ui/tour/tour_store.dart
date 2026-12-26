import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Whether this phone has already been shown the tour.
abstract class TourStore {
  Future<bool> seen();
  Future<void> markSeen();
}

class SecureTourStore implements TourStore {
  static const FlutterSecureStorage _storage = FlutterSecureStorage();
  static const String _key = 'carpool_tour_seen';

  /// A keystore that cannot be read counts as seen: better no tour than one on
  /// every launch.
  @override
  Future<bool> seen() async {
    try {
      return await _storage.read(key: _key) != null;
    } catch (_) {
      return true;
    }
  }

  @override
  Future<void> markSeen() async {
    try {
      await _storage.write(key: _key, value: '1');
    } catch (_) {}
  }
}

class MemoryTourStore implements TourStore {
  MemoryTourStore({this.wasSeen = false});

  bool wasSeen;

  @override
  Future<bool> seen() async => wasSeen;

  @override
  Future<void> markSeen() async => wasSeen = true;
}
