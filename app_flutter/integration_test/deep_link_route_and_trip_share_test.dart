// A route deep link tapped before signing in waits for the session and opens
// the shared route (both the custom scheme and the https path); «Ζήτησε θέση»
// opens a prefilled search. A passenger's «Μοιράσου» asks for the trip share
// link and hands the server's URL to the share sheet.
import 'package:carpool/core/athens_time.dart';
import 'package:carpool/ui/road/widgets.dart';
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

  testWidgets(
    'deep link route opens after sign-in and trip share calls share',
    (t) async {
      final e = E2E(t);
      final driver = e.backend.addDriver(phone: '+306900000021', name: 'Νίκος');
      final eleni = e.backend.seedUser(phone: '+306900000022', name: 'Ελένη');
      final trip = e.backend.seedTrip(
        driver: driver,
        departEarliest: athensAt(1, 7, 30),
        departLatest: athensAt(1, 8, 0),
      );
      e.backend.addBooking(trip: trip, passenger: eleni);
      e.backend.seedSharedRoute('routeTok');
      await e.startSignedOut();

      // A link before sign-in is remembered, not lost.
      e.links.open(Uri.parse('carpool://r/routeTok'));
      await idle(t, const Duration(milliseconds: 600));
      expect(find.text('Έχω λογαριασμό'), findsOneWidget);
      expect(find.textContaining('Από Αλεξανδρούπολη'), findsNothing);

      await tapOn(t, find.text('Έχω λογαριασμό'));
      await typeInto(t, find.byType(TextField), '6900000022');
      await dismissKeyboard(t);
      await tapOn(t, buttonWithText('Στείλε κωδικό'));
      await waitFor(t, find.text('Γράψε τον κωδικό'));
      await tapOn(t, buttonWithText('Συνέχεια'));

      await waitFor(t, find.textContaining('Από Αλεξανδρούπολη'));
      await waitFor(t, find.widgetWithText(RoadSign, 'Φέρες'));
      await waitFor(t, find.text('07:30'));
      await waitFor(t, find.textContaining('κάθε καθημερινή'));
      await waitFor(t, find.text('3 θέσεις'));

      // https link also opens the shared route while signed in.
      await pressBack(t);
      await waitFor(t, find.text('Έχεις θέση'));
      e.links.open(Uri.parse('https://carpool.haroldpoi.dev/app/r/routeTok'));
      await waitFor(t, find.textContaining('Από Αλεξανδρούπολη'));
      await waitFor(t, find.text('3 θέσεις'));

      await scrollAndTap(t, buttonWithText('Ζήτησε θέση'));
      await waitFor(t, find.text('Δες επιλογές'));
      await waitFor(t, find.text('Αλεξανδρούπολη · Έβρος'));
      await waitFor(t, find.text('Φέρες · Έβρος'));
      expect(
        e.backend.requests,
        isEmpty,
        reason: 'opening the form creates no request',
      );

      // Back home, open the booked trip, share it.
      await pressBack(t);
      await pressBack(t);
      await waitFor(t, find.text('Έχεις θέση'));
      await openTab(t, 'Διαδρομές');
      await tapOn(t, find.widgetWithText(RoadSign, 'Φέρες'));
      await waitFor(t, find.text('Η θέση σου'));
      await waitFor(t, find.text('Έχεις θέση!'));
      await scrollAndTap(t, find.text('Μοιράσου'));
      await waitUntil(
        t,
        () => e.shareCalls == 1,
        'the share sheet to be handed the link',
      );
      expect(e.backend.shareCalls, contains(trip.id));
      expect(
        e.lastSharedText,
        contains('https://carpool.haroldpoi.dev/t/t-${trip.id}'),
      );
      expect(e.lastSharedText, contains('Αλεξανδρούπολη → Φέρες'));
      expect(e.lastSharedText, contains('Νίκος'));
      expect(
        e.net.asked.any((url) => url.endsWith('/trips/${trip.id}/share')),
        isTrue,
      );

      expectNoMissing(e.net);
      await endFilm(t);
    },
  );
}
