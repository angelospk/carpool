import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:geolocator/geolocator.dart';

import '../core/geo.dart';
import '../data/api.dart';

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

  /// Bumped by every stop, so a start still waiting on the permission dialog
  /// knows it was overtaken (a sign-out meanwhile) and does not switch on.
  static int _generation = 0;

  /// Public so tests can swap it.
  static DriveMemory memory = SecureDriveMemory();

  /// After a relaunch: shares again for the drive the last process was in the
  /// middle of. If the server already closed that trip, start's own 404/409
  /// handling ends it.
  static Future<void> resume(
    Api api, {
    Future<void> Function(Api api, String tripId)? start,
  }) async {
    final id = await memory.read();
    if (id == null || isSharing(id)) return;
    await (start ?? DriveTracker.start)(api, id);
  }

  static Future<void> start(Api api, String tripId) async {
    // Another drive left running ends at the server; the same one, picked up
    // after a relaunch, must not flash «stopped» to its passengers.
    await stop(api, null, sameDrive: tripId);
    final generation = _generation;

    LocationPermission permission;
    try {
      permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
    } catch (error) {
      debugPrint('the drive cannot start: no location permission ($error)');
      return;
    }
    if (permission == LocationPermission.denied ||
        permission == LocationPermission.deniedForever) {
      debugPrint('the drive cannot start: location permission was refused');
      return;
    }
    if (generation != _generation) return;

    // Before sampling starts, so a kill at any later moment is remembered.
    await memory.write(tripId);
    _tripId = tripId;
    _lastSent = null;
    _lastSentAt = null;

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

    _subscription = Geolocator.getPositionStream(locationSettings: settings).listen(
      (position) => _send(api, tripId, position),
      onError: (Object error) => debugPrint('a position could not be read: $error'),
      cancelOnError: false,
    );
  }

  /// Stops sampling and tells the server, which lets the passengers see the
  /// car stop sharing rather than wait on a stale fix.
  ///
  /// [sameDrive] is the trip about to start again: it is stopped here only.
  static Future<void> stop(Api api, String? tripId, {String? sameDrive}) async {
    _generation++;
    final current = _tripId;
    _tripId = null;
    _lastSent = null;
    _lastSentAt = null;
    await _subscription?.cancel();
    _subscription = null;
    // Right after a relaunch nothing is active here, but the last process may
    // have left a drive on the server: its remembered id says which.
    final remembered = await memory.read();
    await memory.clear();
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
      if (error.status == 404 || error.status == 409) {
        debugPrint('the drive is over at the server (${error.status})');
        await stop(api, null);
      }
    } catch (error) {
      // Offline: the next fix tries again.
      debugPrint('a position was not sent: $error');
    }
  }
}
