// The car is nearly there: the passenger sees the two words, says the plate
// matches, and the server has it.
import 'package:carpool/core/athens_time.dart';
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

  testWidgets('the passenger boards with the two words and the plate', (
    t,
  ) async {
    final e = E2E(t);
    final driver = e.backend.addDriver(phone: '+306900000021', name: 'Νίκος');
    final eleni = e.backend.seedUser(phone: '+306900000022', name: 'Ελένη');
    final soon = DateTime.now().add(const Duration(minutes: 20));
    final trip = e.backend.seedTrip(driver: driver, departEarliest: soon);
    final booking = e.backend.addBooking(
      trip: trip,
      passenger: eleni,
      pickupAt: soon,
    );
    await e.startSignedIn('+306900000022', name: 'Ελένη');

    await waitFor(t, find.text('Πλ. Δημαρχείου'));
    await scrollAndTap(t, buttonWithText('Δες το σημείο'));
    await waitFor(t, find.text('Σημείο συνάντησης'));
    await pressBack(t);
    await openTab(t, 'Διαδρομές');
    await tapOn(t, find.textContaining('Φέρες').first);
    await scrollAndTap(t, buttonWithText('Είμαι εκεί'));
    await waitFor(t, find.text('γαλάζιο'));
    await tapOn(t, buttonWithText('Το είπε'));
    await waitFor(t, find.text('γαλάζιο καράβι'));
    await tapOn(t, buttonWithText('Ναι, μπήκα'));
    await waitFor(t, find.text('Η θέση σου'));
    expect(e.backend.plateAnswers[booking.id], isTrue);

    expectNoMissing(e.net);
    await endFilm(t);
  });
}
