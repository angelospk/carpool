/// The copy of the next trip kept on the phone, for when there is no signal.
/// It holds names, a plate and a number, so it lives in secure storage, goes
/// a day after the trip could last have left, and goes at sign-out.
library;

import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../core/athens_time.dart';
import 'models.dart';

/// One string, kept somewhere.
abstract class CacheStore {
  Future<String?> read();

  Future<void> write(String? value);
}

class MemoryCacheStore implements CacheStore {
  String? value;

  @override
  Future<String?> read() async => value;

  @override
  Future<void> write(String? value) async => this.value = value;
}

class SecureCacheStore implements CacheStore {
  const SecureCacheStore();

  static const _key = 'carpool_trips';
  static const _storage = FlutterSecureStorage();

  @override
  Future<String?> read() => _storage.read(key: _key);

  @override
  Future<void> write(String? value) => value == null
      ? _storage.delete(key: _key)
      : _storage.write(key: _key, value: value);
}

/// A trip as it was last read, and what waits to be said on it.
typedef CachedTrip = ({TripDetail trip, DateTime savedAt, List<String> queued});

class TripCache {
  TripCache([this.store = const SecureCacheStore()]);

  static final TripCache shared = TripCache();

  final CacheStore store;

  /// Reads and writes are one at a time, so that none undoes another: a read
  /// also writes, when it drops what has expired.
  Future<void> _tail = Future.value();

  Future<Map<String, dynamic>> _all() async {
    final text = await store.read();
    if (text == null) return {};
    final all = (jsonDecode(text) as Map).cast<String, dynamic>();
    final now = clock().toUtc();
    final before = all.length;
    all.removeWhere(
      (_, e) => !now.isBefore(DateTime.parse((e as Map)['expires'] as String)),
    );
    if (all.length != before) await _put(all);
    return all;
  }

  Future<void> _put(Map<String, dynamic> all) =>
      store.write(all.isEmpty ? null : jsonEncode(all));

  /// Never throws: a phone that cannot keep the copy still shows the trip.
  Future<void> _change(void Function(Map<String, dynamic> all) change) {
    return _tail = _tail.then((_) async {
      try {
        final all = await _all();
        change(all);
        await _put(all);
      } catch (_) {}
    });
  }

  /// Keeps [trip], or drops it once it is over.
  Future<void> save(TripDetail trip) => _change((all) {
    if (trip.status == 'cancelled' ||
        trip.status == 'completed' ||
        trip.raw.isEmpty) {
      all.remove(trip.id);
      return;
    }
    final old = all[trip.id] as Map?;
    all[trip.id] = {
      'trip': trip.raw,
      'saved_at': clock().toUtc().toIso8601String(),
      'expires': trip.departLatest
          .toUtc()
          .add(const Duration(days: 1))
          .toIso8601String(),
      'queued': old?['queued'] ?? <Object>[],
    };
  });

  Future<CachedTrip?> read(String tripId) {
    final result = _tail.then((_) => _read(tripId));
    _tail = result;
    return result;
  }

  Future<CachedTrip?> _read(String tripId) async {
    try {
      final e = (await _all())[tripId] as Map?;
      if (e == null) return null;
      return (
        trip: TripDetail.fromJson((e['trip'] as Map).cast<String, dynamic>()),
        savedAt: DateTime.parse(e['saved_at'] as String),
        queued: [for (final q in e['queued'] as List) q as String],
      );
    } catch (_) {
      return null;
    }
  }

  /// The seat is given back: nothing of it stays.
  Future<void> remove(String tripId) => _change((all) => all.remove(tripId));

  Future<void> queue(String tripId, String message) => _change((all) {
    final e = all[tripId] as Map?;
    if (e != null) e['queued'] = [...e['queued'] as List, message];
  });

  Future<void> sent(String tripId, String message) => _change((all) {
    final e = all[tripId] as Map?;
    if (e != null) e['queued'] = [...e['queued'] as List]..remove(message);
  });

  /// Drops what has expired.
  Future<void> purge() => _change((_) {});

  Future<void> clear() => _tail = _tail.then((_) async {
    try {
      await store.write(null);
    } catch (_) {}
  });
}
