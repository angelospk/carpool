// A failed refresh keeps the booked ticket on screen, and a relaunch while
// offline keeps the session (no surprise sign-out); back online, the seat
// returns. A driver's mid-drive position also resumes after a relaunch.
import 'dart:async';

import 'package:carpool/core/athens_time.dart';
import 'package:carpool/data/api.dart';
import 'package:carpool/platform/drive_tracker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:integration_test/integration_test.dart';

import 'backends.dart';
import 'fixtures.dart';
import 'harness.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() {
    ensureAthensTime();
    initAthensTime();
  });

  testWidgets('stale booking survives offline and a relaunch', (t) async {
    final e = E2E(t);
    final driver = e.backend.addDriver(phone: '+306900000021', name: 'Νίκος');
    final eleni = e.backend.seedUser(phone: '+306900000022', name: 'Ελένη');
    final trip = e.backend.seedTrip(
      driver: driver,
      departEarliest: athensAt(1, 7, 30),
      departLatest: athensAt(1, 8, 0),
    );
    e.backend.addBooking(
      trip: trip,
      passenger: eleni,
      pickupLabel: 'Πλ. Δημαρχείου',
      pickupAt: athensAt(1, 7, 38),
    );
    await e.startSignedIn('+306900000022', name: 'Ελένη');
    await waitFor(t, find.text('Έχεις θέση'));
    await waitFor(t, find.text('Πλ. Δημαρχείου'));

    // Offline refresh: the ticket stays and says it is stale.
    e.net.offline = (_) => true;
    await refreshHome(t);
    await waitFor(t, find.text('Δεν ενημερώθηκε'));
    await waitFor(t, find.textContaining('Η θέση σου δεν χάθηκε'));
    expect(find.text('Έχεις θέση'), findsOneWidget);

    // Relaunching while offline keeps the session: no phone screen.
    await e.relaunch();
    await waitFor(t, find.text('Δεν ενημερώθηκε'));
    await waitFor(t, find.text('Δοκίμασε ξανά'));
    expect(find.text('Έχω λογαριασμό'), findsNothing);
    expect(await e.tokens.read(), isNotNull);

    // Back online: retry brings the booking back and clears the warning.
    e.net.offline = (_) => false;
    await tapOn(t, find.text('Δοκίμασε ξανά'));
    await waitFor(t, find.text('Έχεις θέση'));
    await waitGone(t, find.text('Δεν ενημερώθηκε'));
    expect(find.text('Πλ. Δημαρχείου'), findsOneWidget);

    // A drive left running across a relaunch shares again.
    final driveNow = nowUtc();
    final drive = e.backend.seedTrip(
      driver: driver,
      departEarliest: driveNow.add(const Duration(minutes: 10)),
      departLatest: driveNow.add(const Duration(minutes: 30)),
      driveSetAt: driveNow.subtract(const Duration(minutes: 5)),
    );
    await DriveTracker.memory.write(drive.id);
    final fixes = StreamController<Position>.broadcast();
    DriveTracker.permit = () async => true;
    DriveTracker.positions = () => fixes.stream;
    await e.switchTo('+306900000021', name: 'Νίκος');
    await waitUntil(
      t,
      () => DriveTracker.isSharing(drive.id),
      'the drive to start sharing again',
    );
    fixes.add(
      Position(
        latitude: 40.851,
        longitude: 25.83,
        timestamp: nowUtc(),
        accuracy: 10,
        altitude: 0,
        altitudeAccuracy: 0,
        heading: 0,
        headingAccuracy: 0,
        speed: 0,
        speedAccuracy: 0,
      ),
    );
    await waitUntil(
      t,
      () => e.backend.positions[drive.id]?.isNotEmpty ?? false,
      'the resumed drive to send a position',
    );
    expect(e.backend.positions[drive.id]!.single['lat'], 40.851);
    expect(
      e.net.asked.any((url) => url.contains('/v1/trips/${drive.id}/position')),
      isTrue,
    );

    await fixes.close();
    await DriveTracker.stop(
      Api(baseUrl: 'http://api.test', tokens: e.tokens, client: e.net),
      null,
    );
    expectNoMissing(e.net);
    await endFilm(t);
  });
}
