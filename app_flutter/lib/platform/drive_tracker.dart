import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:geolocator/geolocator.dart';

import '../core/geo.dart';
import '../data/api.dart';
import '../data/models.dart';

/// Where the drive's trip id survives the process. Android kills the app (and
/// the foreground service with it) now and then; the next launch reads the id
/// and picks the drive up again.
abstract class DriveMemory {
  Future<String?> read();
  Future<void> write(String tripId);
  Future<void> clear();
}

/// In memory only, for tests.
class MemoryDriveMemory implements DriveMemory {
  String? _tripId;

  @override
  Future<String?> read() async => _tripId;

  @override
  Future<void> write(String tripId) async => _tripId = tripId;

  @override
  Future<void> clear() async => _tripId = null;
}

class SecureDriveMemory implements DriveMemory {
  SecureDriveMemory({FlutterSecureStorage? storage})
      : _storage = storage ?? const FlutterSecureStorage();

  static const String _key = 'carpool_drive_trip';

  final FlutterSecureStorage _storage;

  // A storage failure must never break a drive, so every call swallows it.
  @override
  Future<String?> read() async {
    try {
      return await _storage.read(key: _key);
    } catch (error) {
      debugPrint('the remembered drive could not be read: $error');
      return null;
    }
  }

  @override
  Future<void> write(String tripId) async {
    try {
      await _storage.write(key: _key, value: tripId);
    } catch (error) {
      debugPrint('the drive could not be remembered: $error');
    }
  }

  @override
  Future<void> clear() async {
    try {
      await _storage.delete(key: _key);
    } catch (error) {
      debugPrint('the remembered drive could not be forgotten: $error');
    }
  }
}

/// The car's position while somebody is driving, kept going with the screen
/// off.
///
/// The trip screen shares a position only while it is open, which is fine for
/// "where is the car" at a corner and useless for a drive: the driver's phone
/// is in a holder showing a maps app. Here the operating system keeps
/// delivering fixes to a foreground service, which is the blue pill on iOS and
/// the ongoing notification Android insists on. It is started by «Φεύγω» and
/// stopped by «Τέλος», never on its own.
///
/// Only the When In Use permission is asked for: a session the driver starts
/// in the foreground keeps running in the background.
class DriveTracker {
  DriveTracker._();

  static StreamSubscription<Position>? _subscription;

  /// The last fix sent, or null when nothing has been sent for this drive.
  static LatLon? _lastSent;
  static DateTime? _lastSentAt;

  /// Sends once every half minute, or at once when the car has clearly moved.
  /// A waiting passenger needs the car to be somewhere real, not an exact
  /// trace of every metre.
  static const Duration _minGap = Duration(seconds: 30);
  static const double _minMoveM = 150;

  /// Whether this phone is sharing a position for that trip right now.
  static String? _tripId;

  static bool isSharing(String tripId) => _tripId == tripId && _subscription != null;

  /// The Api session the drive started under. A fix arriving under another
  /// (somebody signed out, or in) stops the drive instead of being sent.
  static int? _session;

  /// Bumped by every stop, so a start still waiting on the permission dialog
  /// knows it was overtaken (a sign-out meanwhile) and does not switch on.
  static int _generation = 0;

  /// Public so tests can swap it.
  static DriveMemory memory = SecureDriveMemory();

  /// Whether sampling may start: asks for When In Use if it was never asked.
  /// Swappable, because a test has no location platform.
  static Future<bool> Function() permit = _askPermission;

  /// True when Android has permanently denied location and the user must
  /// change the app permission in Settings before sharing can start.
  static bool permissionNeedsSettings = false;

  /// Checks the location permission before the server marks a drive active.
  static Future<bool> ensurePermission() async {
    try {
      permissionNeedsSettings = false;
      return await permit();
    } catch (error) {
      debugPrint('the drive cannot start: no location permission ($error)');
      return false;
    }
  }

  /// The fixes, as the operating system delivers them. Swappable for tests.
  static Stream<Position> Function() positions = _positionStream;

  /// Memory reads and writes run one at a time, in the order asked: a stop's
  /// read-and-forget must not interleave with a start's write.
  static Future<void> _memoryQueue = Future<void>.value();

  static Future<T> _serial<T>(Future<T> Function() op) {
    final next = _memoryQueue.then((_) => op());
    _memoryQueue = next.then<void>((_) {}, onError: (Object _) {});
    return next;
  }

  /// After a relaunch: shares again for the drive the last process was in the
  /// middle of, once the server says it is still this account's drive. The
  /// phone may have been handed to somebody who has a seat on that trip.
  static Future<void> resume(
    Api api, {
    Future<void> Function(Api api, String tripId)? start,
  }) async {
    final generation = _generation;
    final id = await _serial(memory.read);
    if (id == null || isSharing(id) || generation != _generation) return;
    TripDetail trip;
    try {
      trip = await api.trip(id);
    } on ApiException catch (error) {
      // Gone, or not ours: nothing to pick up, now or on a later launch. A
      // session that ended is cleared by the sign-out path, not here.
      if (error.status == 403 || error.status == 404) await _forget(generation);
      return;
    } catch (error) {
      // Offline: the next launch tries again.
      debugPrint('the remembered drive could not be checked: $error');
      return;
    }
    if (generation != _generation) return;
    final driving = trip.role == TripRole.driver &&
        trip.driveSetAt != null &&
        trip.driveEndedAt == null;
    if (!driving) {
      await _forget(generation);
      return;
    }
    await (start ?? DriveTracker.start)(api, id);
  }

  static Future<void> _forget(int generation) => _serial(() async {
        if (generation == _generation) await memory.clear();
      });

  static Future<void> start(Api api, String tripId) async {
    // The stop below bumps the generation once; any other stop meanwhile
    // (a sign-out) shows up as a second bump.
    final generation = _generation + 1;
    // Another drive left running ends at the server; the same one, picked up
    // after a relaunch, must not flash «stopped» to its passengers.
    await stop(api, null, sameDrive: tripId);
    if (generation != _generation) return;

    final allowed = await ensurePermission();
    if (!allowed) {
      debugPrint('the drive cannot start: location permission was refused');
      await _forget(generation);
      return;
    }
    if (generation != _generation) return;

    // Before sampling starts, so a kill at any later moment is remembered.
    // Inside the queue, so a stop asked for meanwhile forgets it after.
    final wrote = await _serial(() async {
      if (generation != _generation) return false;
      await memory.write(tripId);
      return true;
    });
    // No await from here to the subscription: a stop cannot slip in between.
    if (!wrote || generation != _generation) return;
    _tripId = tripId;
    _session = api.session;
    _lastSent = null;
    _lastSentAt = null;
    _subscription = positions().listen(
      (position) => _send(api, tripId, position),
      onError: (Object error) => debugPrint('a position could not be read: $error'),
      cancelOnError: false,
    );
  }

  static Future<bool> _askPermission() async {
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    permissionNeedsSettings = permission == LocationPermission.deniedForever;
    return permission != LocationPermission.denied &&
        permission != LocationPermission.deniedForever;
  }

  static Future<bool> openPermissionSettings() => Geolocator.openAppSettings();

  static Stream<Position> _positionStream() {
    // Android keeps the fixes coming through a foreground service. iOS has no
    // service to describe: it wants the activity type and the indicator.
    final settings = Platform.isIOS
        ? AppleSettings(
            accuracy: LocationAccuracy.high,
            distanceFilter: 0,
            activityType: ActivityType.automotiveNavigation,
            showBackgroundLocationIndicator: true,
            pauseLocationUpdatesAutomatically: false,
          )
        : AndroidSettings(
            accuracy: LocationAccuracy.high,
            distanceFilter: 0,
            // Faster than _minGap: a fix arriving a moment early would
            // otherwise be dropped and the next one sent a minute late.
            intervalDuration: const Duration(seconds: 10),
            foregroundNotificationConfig: const ForegroundNotificationConfig(
              notificationTitle: 'Μοιράζεσαι τη θέση σου',
              notificationText: 'Οι επιβάτες σου βλέπουν πού είσαι μέχρι το τέλος της διαδρομής.',
              enableWakeLock: true,
              setOngoing: true,
            ),
          );
    return Geolocator.getPositionStream(locationSettings: settings);
  }

  /// Stops sampling and tells the server, which lets the passengers see the
  /// car stop sharing rather than wait on a stale fix.
  ///
  /// [sameDrive] is the trip about to start again: it is stopped here only,
  /// and stays remembered, so a kill before it restarts does not lose it.
  static Future<void> stop(Api api, String? tripId, {String? sameDrive}) async {
    _generation++;
    final current = _tripId;
    _tripId = null;
    _lastSent = null;
    _lastSentAt = null;
    final subscription = _subscription;
    _subscription = null;
    await subscription?.cancel();
    // Right after a relaunch nothing is active here, but the last process may
    // have left a drive on the server: its remembered id says which.
    final remembered = await _serial(() async {
      final id = await memory.read();
      if (id == null || id != sameDrive) await memory.clear();
      return id;
    });
    final id = tripId ?? current ?? remembered;
    if (id == null || id == sameDrive) return;
    try {
      // Bounded: a sign-out must not hang on a dead connection, and the
      // server stops showing a position that stops arriving anyway.
      await api.stopPosition(id).timeout(const Duration(seconds: 5));
    } catch (error) {
      // The trip may already be over, from another phone. There is nobody
      // left to tell.
      debugPrint('the drive could not say it ended: $error');
    }
  }

  static Future<void> _send(Api api, String tripId, Position position) async {
    if (_tripId != tripId) return;
    final generation = _generation;
    if (api.session != _session) {
      await stop(api, null);
      return;
    }

    final point = LatLon(position.latitude, position.longitude);
    final now = DateTime.now();
    final lastAt = _lastSentAt;
    final lastPoint = _lastSent;
    final movedFar = lastPoint == null || metersBetween(lastPoint, point) >= _minMoveM;
    final apartEnough = lastAt == null || now.difference(lastAt) >= _minGap;
    if (!movedFar && !apartEnough) return;

    _lastSent = point;
    _lastSentAt = now;

    try {
      await api.putPosition(
        tripId,
        position.latitude,
        position.longitude,
        accuracyM: position.accuracy,
        observedAt: position.timestamp,
      );
    } on ApiException catch (error) {
      // The server will take no more for this trip: «Τέλος» on another phone,
      // the trip called off, or its window closed because nobody said «Τέλος».
      // Then sampling stops here too, rather than running until the battery
      // notices. A dropped connection is not that, and changes nothing.
      // An answer about a drive that has since been stopped or restarted
      // says nothing about the one running now.
      if ((error.status == 404 || error.status == 409) && generation == _generation) {
        debugPrint('the drive is over at the server (${error.status})');
        await stop(api, null);
      }
    } catch (error) {
      // Offline: the next fix tries again.
      debugPrint('a position was not sent: $error');
    }
  }
}
