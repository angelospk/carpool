// A ride the driver already confirmed: the passenger taps «Ολοκληρώσαμε»,
// opens the completed ride, rates the driver, then taps «Ξανά».
import 'package:carpool/core/athens_time.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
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

  testWidgets('complete, rate, and ask again for a past ride', (t) async {
    final e = E2E(t);
    final driver = e.backend.addDriver(phone: '+306900000021', name: 'Νίκος');
    final passenger = e.backend.seedUser(
      phone: '+306900000022',
      name: 'Γιώργος',
    );
    final trip = e.backend.seedTrip(
      driver: driver,
      departEarliest: athensAt(-1, 7, 30),
      departLatest: athensAt(-1, 8, 0),
      templateId: 'tpl-history',
    );
    final nextTrip = e.backend.seedTrip(
      driver: driver,
      departEarliest: athensAt(1, 7, 30),
      departLatest: athensAt(1, 8, 0),
      templateId: 'tpl-history',
    );
    final booking = e.backend.addBooking(
      trip: trip,
      passenger: passenger,
      pickupLabel: 'Αλεξανδρούπολη',
      pickupLon: 25.8743,
      pickupLat: 40.8476,
      driverConfirmed: true,
    );
    await e.startSignedIn('+306900000022', name: 'Γιώργος');

    await waitFor(t, find.text('Πού πας;'));
    await openTab(t, 'Διαδρομές');
    await waitFor(t, find.text('ΙΣΤΟΡΙΚΟ'));
    await waitFor(t, find.text('Ολοκληρώσαμε'));
    await scrollAndTap(t, find.text('Ολοκληρώσαμε'));
    await waitFor(t, find.text('Ξανά'));
    expect(booking.passengerConfirmed, isTrue);
    expect(trip.status, 'completed');

    // Open the completed ride from the history and rate the driver.
    await tapOn(t, find.text('Αλεξανδρούπολη → Φέρες'));
    await waitFor(t, find.text('Η θέση σου'));
    await waitFor(t, find.text('Φτάσατε'));
    await scrollAndTap(t, find.byKey(const Key('after-ride')));
    await waitFor(t, find.text('Το μερίδιό σου'));
    await bringIntoView(t, find.byKey(Key('star-${driver.id}-5')));
    await scrollAndTap(t, find.byKey(Key('star-${driver.id}-5')));
    await scrollAndTap(t, buttonWithText('Στείλε'));
    await waitFor(t, find.text('Βαθμολογήθηκε'));
    expect(e.backend.ratings['${trip.id}:${passenger.id}:${driver.id}'], 5);
    expect(e.net.asked.any((url) => url.endsWith('/rate')), isTrue);

    // Back in history, «Ξανά» starts a new request for the same driver.
    await pressBack(t);
    await pressBack(t);
    await waitFor(t, find.text('Ξανά'));
    await tapOn(t, find.text('Ξανά'));
    await waitFor(t, find.text('Ζητήθηκε από τον οδηγό'));
    await waitFor(t, find.text('ΑΙΤΗΜΑΤΑ ΣΕ ΑΝΑΜΟΝΗ'));
    expect(e.backend.requests, hasLength(1));
    expect(e.backend.requests.single.status, 'asking');
    final againAsks = e.backend.asks.values.where(
      (a) => a.tripId == nextTrip.id,
    );
    expect(againAsks, hasLength(1));
    expect(againAsks.single.status, 'pending');

    expectNoMissing(e.net);
    await endFilm(t);
  });
}
