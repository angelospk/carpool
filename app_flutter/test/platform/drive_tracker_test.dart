import 'dart:async';

import 'package:carpool/platform/drive_tracker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';

import '../data/fixtures.dart';
import '../ui/harness.dart';

/// A memory whose writes wait for the test to let them through.
class GatedMemory extends MemoryDriveMemory {
  Completer<void>? gate;

  @override
  Future<void> write(String tripId) async {
    await gate?.future;
    return super.write(tripId);
  }
}

Map<String, Object?> driving(String id, {String role = 'driver', String? endedAt}) => {
      ...tripJson,
      'id': id,
      'role': role,
      'drive_set_at': '2026-07-30T04:31:00Z',
      'drive_ended_at': endedAt,
    };

Position fix(double lat) => Position(
      latitude: lat,
      longitude: 25.8,
      timestamp: DateTime.utc(2026, 7, 30, 4, 40),
      accuracy: 10,
      altitude: 0,
      altitudeAccuracy: 0,
      heading: 0,
      headingAccuracy: 0,
      speed: 0,
      speedAccuracy: 0,
    );

void main() {
  late GatedMemory memory;
  late StreamController<Position> fixes;

  setUp(() async {
    memory = GatedMemory();
    DriveTracker.memory = memory;
    DriveTracker.permit = () async => true;
    fixes = StreamController<Position>.broadcast();
    DriveTracker.positions = () => fixes.stream;
    // Nothing left running from the test before.
    await DriveTracker.stop(fakeApi({}).api, null);
  });

  group('after a relaunch', () {
    test('the driver\'s drive the app was killed during starts sharing again', () async {
      await memory.write('occ1');
      final f = fakeApi({'GET /v1/trips/occ1': driving('occ1')});
      final started = <String>[];
      await DriveTracker.resume(f.api, start: (api, id) async => started.add(id));
      expect(started, ['occ1']);
    });

    test('with no drive remembered, nothing starts', () async {
      final f = fakeApi({});
      final started = <String>[];
      await DriveTracker.resume(f.api, start: (api, id) async => started.add(id));
      expect(started, isEmpty);
      expect(f.calls, isEmpty);
    });

    test('a trip on which this account is a passenger is forgotten, not shared', () async {
      await memory.write('occ1');
      final f = fakeApi({'GET /v1/trips/occ1': driving('occ1', role: 'passenger')});
      final started = <String>[];
      await DriveTracker.resume(f.api, start: (api, id) async => started.add(id));
      expect(started, isEmpty);
      expect(await memory.read(), isNull);
    });

    test('a drive already ended is forgotten', () async {
      await memory.write('occ1');
      final f = fakeApi({'GET /v1/trips/occ1': driving('occ1', endedAt: '2026-07-30T05:00:00Z')});
      final started = <String>[];
      await DriveTracker.resume(f.api, start: (api, id) async => started.add(id));
      expect(started, isEmpty);
      expect(await memory.read(), isNull);
    });

    test('a trip that is gone is forgotten', () async {
      await memory.write('occ1');
      final f = fakeApi({});
      await DriveTracker.resume(f.api, start: (api, id) async => fail('must not start'));
      expect(await memory.read(), isNull);
    });

    test('offline, the drive stays remembered for the next launch', () async {
      await memory.write('occ1');
      final f = fakeApi({'GET /v1/trips/occ1': const Fail(503, 'unavailable')});
      await DriveTracker.resume(f.api, start: (api, id) async => fail('must not start'));
      expect(await memory.read(), 'occ1');
    });

    test('the real start shares again without telling the server it stopped', () async {
      await memory.write('occ1');
      final f = fakeApi({
        'GET /v1/trips/occ1': driving('occ1'),
        'DELETE /v1/trips/occ1/position': const NoContent(),
      });
      await DriveTracker.resume(f.api);
      expect(DriveTracker.isSharing('occ1'), isTrue);
      expect(await memory.read(), 'occ1');
      expect(f.calls, isNot(contains('DELETE /v1/trips/occ1/position')));
    });
  });

  group('stop', () {
    test('«Τέλος» forgets the drive and tells the server', () async {
      final f = fakeApi({'DELETE /v1/trips/occ1/position': const NoContent()});
      await DriveTracker.start(f.api, 'occ1');
      expect(DriveTracker.isSharing('occ1'), isTrue);
      await DriveTracker.stop(f.api, 'occ1');
      expect(DriveTracker.isSharing('occ1'), isFalse);
      expect(await memory.read(), isNull);
      expect(f.calls, contains('DELETE /v1/trips/occ1/position'));
    });

    test('after a sign-out, the next account does not pick up the last one\'s drive', () async {
      await memory.write('occ1');
      final f = fakeApi({'DELETE /v1/trips/occ1/position': const NoContent()});
      await DriveTracker.stop(f.api, null);
      expect(f.calls, contains('DELETE /v1/trips/occ1/position'));
      await DriveTracker.resume(f.api, start: (api, id) async => fail('must not start'));
    });

    test('a stop that cannot reach the server still forgets the drive', () async {
      await memory.write('occ1');
      final f = fakeApi({'DELETE /v1/trips/occ1/position': const Fail(500, 'internal')});
      await DriveTracker.stop(f.api, 'occ1');
      expect(await memory.read(), isNull);
    });

    test('a stop while the permission dialog is up means no sharing and nothing remembered', () async {
      final asked = Completer<bool>();
      DriveTracker.permit = () => asked.future;
      final f = fakeApi({'DELETE /v1/trips/occ1/position': const NoContent()});
      final starting = DriveTracker.start(f.api, 'occ1');
      await Future<void>.delayed(Duration.zero);
      await DriveTracker.stop(f.api, null);
      asked.complete(true);
      await starting;
      expect(DriveTracker.isSharing('occ1'), isFalse);
      expect(fixes.hasListener, isFalse);
      expect(await memory.read(), isNull);
    });

    test('a stop while the drive is being remembered means no sharing and nothing remembered', () async {
      memory.gate = Completer<void>();
      final f = fakeApi({'DELETE /v1/trips/occ1/position': const NoContent()});
      final starting = DriveTracker.start(f.api, 'occ1');
      for (var i = 0; i < 5; i++) {
        await Future<void>.delayed(Duration.zero);
      }
      final stopping = DriveTracker.stop(f.api, null);
      memory.gate!.complete();
      await starting;
      await stopping;
      expect(DriveTracker.isSharing('occ1'), isFalse);
      expect(fixes.hasListener, isFalse);
      expect(await memory.read(), isNull);
    });

    test('a refused permission starts nothing and forgets the drive', () async {
      await memory.write('occ1');
      DriveTracker.permit = () async => false;
      await DriveTracker.start(fakeApi({}).api, 'occ1');
      expect(DriveTracker.isSharing('occ1'), isFalse);
      expect(await memory.read(), isNull);
    });
  });

  group('a drive running', () {
    test('picking up the same drive keeps it remembered while the permission is asked', () async {
      await memory.write('occ1');
      final asked = Completer<bool>();
      DriveTracker.permit = () => asked.future;
      final f = fakeApi({});
      final starting = DriveTracker.start(f.api, 'occ1');
      await Future<void>.delayed(Duration.zero);
      expect(await memory.read(), 'occ1');
      asked.complete(true);
      await starting;
      expect(f.calls, isNot(contains('DELETE /v1/trips/occ1/position')));
    });

    test('starting another drive ends the remembered one at the server', () async {
      await memory.write('occ1');
      final f = fakeApi({'DELETE /v1/trips/occ1/position': const NoContent()});
      await DriveTracker.start(f.api, 'occ2');
      expect(f.calls, contains('DELETE /v1/trips/occ1/position'));
      expect(DriveTracker.isSharing('occ2'), isTrue);
      expect(await memory.read(), 'occ2');
    });

    test('a fix that arrives after a sign-out stops the drive and is not sent', () async {
      final f = fakeApi({'DELETE /v1/trips/occ1/position': const NoContent()});
      await DriveTracker.start(f.api, 'occ1');
      await f.api.signOut();
      fixes.add(fix(40.85));
      await pumpEventQueue();
      expect(f.calls, isNot(contains('PUT /v1/trips/occ1/position')));
      expect(DriveTracker.isSharing('occ1'), isFalse);
    });

    test('the server closing the drive stops it', () async {
      final f = fakeApi({
        'PUT /v1/trips/occ1/position': const Fail(409, 'not_sharing_now'),
        'DELETE /v1/trips/occ1/position': const NoContent(),
      });
      await DriveTracker.start(f.api, 'occ1');
      fixes.add(fix(40.85));
      await pumpEventQueue();
      expect(DriveTracker.isSharing('occ1'), isFalse);
      expect(await memory.read(), isNull);
    });

    test('a late refusal for a drive since restarted leaves the new one running', () async {
      final put = Completer<void>();
      final f = fakeApi({
        'PUT /v1/trips/occ1/position': const Fail(409, 'not_sharing_now'),
        'DELETE /v1/trips/occ1/position': const NoContent(),
      }, holds: {'PUT /v1/trips/occ1/position': put});
      await DriveTracker.start(f.api, 'occ1');
      fixes.add(fix(40.85));
      await pumpEventQueue();
      // «Φεύγω» again, as the trip screen does on reopening a drive.
      await DriveTracker.start(f.api, 'occ1');
      put.complete();
      await pumpEventQueue();
      expect(DriveTracker.isSharing('occ1'), isTrue);
      expect(await memory.read(), 'occ1');
    });
  });
}
