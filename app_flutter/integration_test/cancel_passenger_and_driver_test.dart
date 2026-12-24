// The passenger gives up their seat from home; the driver calls the whole
// departure off from the trip screen; both confirm first and both reach the
// server.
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

  testWidgets('passenger cancels a seat and driver cancels the trip', (
    t,
  ) async {
    final e = E2E(t);
    final driver = e.backend.addDriver(phone: '+306900000021', name: 'Νίκος');
    final eleni = e.backend.seedUser(phone: '+306900000022', name: 'Ελένη');
    final trip = e.backend.seedTrip(
      driver: driver,
      departEarliest: athensAt(1, 7, 30),
      departLatest: athensAt(1, 8, 0),
    );
    final booking = e.backend.addBooking(trip: trip, passenger: eleni);
    await e.startSignedIn('+306900000022', name: 'Ελένη');

    await waitFor(t, find.text('Έχεις θέση'));
    await scrollAndTap(t, find.text('Ακύρωση'));
    await waitFor(t, find.byType(AlertDialog));
    await waitFor(t, find.textContaining('Η θέση σου επιστρέφει'));
    await tapOn(
      t,
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.widgetWithText(FilledButton, 'Δεν θα έρθω'),
      ),
    );
    await waitFor(t, find.text('Η κράτηση ακυρώθηκε'));
    await waitGone(t, find.text('Έχεις θέση'));
    expect(booking.cancelled, isTrue);
    expect(find.text('Πού πάμε αύριο;'), findsOneWidget);

    await e.switchTo('+306900000021', name: 'Νίκος');
    await waitFor(t, find.text('Η διαδρομή δημοσιεύτηκε'));
    await openTab(t, 'Διαδρομές μου');
    await waitFor(t, find.text('ΕΠΟΜΕΝΕΣ'));
    await tapOn(t, find.text('Αλεξανδρούπολη → Φέρες'));
    await waitFor(t, find.text('Η διαδρομή σου'));
    await waitFor(t, find.text('Κανείς ακόμα'));
    await scrollAndTap(t, find.text('Ακύρωση'));
    await waitFor(t, find.byType(AlertDialog));
    await waitFor(t, find.text('Η διαδρομή αυτή δεν θα γίνει.'));
    await tapOn(
      t,
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.widgetWithText(FilledButton, 'Ακύρωση διαδρομής'),
      ),
    );
    await waitUntil(
      t,
      () => trip.status == 'cancelled',
      'the trip cancellation',
    );
    await waitFor(t, find.text('Η διαδρομή ακυρώθηκε'));
    expect(
      find.text('Ακύρωση'),
      findsNothing,
      reason: 'a cancelled trip has nothing left to cancel',
    );

    expectNoMissing(e.net);
    await endFilm(t);
  });
}
