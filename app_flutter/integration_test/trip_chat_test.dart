// The passenger writes on the trip's chat; the driver reads it and answers;
// the passenger sees the answer the next time the chat opens.
import 'package:carpool/core/athens_time.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'backends.dart';
import 'fixtures.dart';
import 'harness.dart';

Future<void> sendMessage(WidgetTester t, String text) async {
  await typeInto(t, find.byType(TextField), text);
  await dismissKeyboard(t);
  await tapOn(t, buttonWithText('Στείλε'));
  await waitFor(t, find.text(text));
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() {
    ensureAthensTime();
    initAthensTime();
  });

  testWidgets('passenger and driver exchange messages on the trip chat', (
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
    e.backend.addBooking(trip: trip, passenger: eleni);
    await e.startSignedIn('+306900000022', name: 'Ελένη');

    await waitFor(t, find.text('Έχεις θέση'));
    await scrollAndTap(t, find.text('Μήνυμα'));
    await waitFor(t, find.text('Μηνύματα'));
    await waitFor(t, find.text('Συνομιλία'));
    await sendMessage(t, 'Θα είμαι στη στάση στις 07:35');
    expect(e.backend.messages[trip.id], hasLength(1));
    expect(e.backend.messages[trip.id]!.single['sender_id'], eleni.id);

    await pressBack(t);
    await e.switchTo('+306900000021', name: 'Νίκος');
    await waitFor(t, find.text('Έχεις επιβάτη'));
    await scrollAndTap(t, find.text('Μήνυμα'));
    await waitFor(t, find.text('Μηνύματα'));
    await waitFor(t, find.text('Θα είμαι στη στάση στις 07:35'));
    await waitFor(t, find.text('Ελένη'));
    await sendMessage(t, 'Σε περιμένω στη στάση');
    expect(e.backend.messages[trip.id], hasLength(2));
    expect(e.backend.messages[trip.id]!.last['sender_id'], driver.id);

    await pressBack(t);
    await e.switchTo('+306900000022', name: 'Ελένη');
    await waitFor(t, find.text('Έχεις θέση'));
    await scrollAndTap(t, find.text('Μήνυμα'));
    await waitFor(t, find.text('Σε περιμένω στη στάση'));

    expectNoMissing(e.net);
    await endFilm(t);
  });
}
