// The driver accepts one ask, declines another, and sees why a yes was refused
// (no free seats, then an expired ask) with nothing left to press.
import 'package:carpool/core/athens_time.dart';
import 'package:carpool/ui/map/map_spec.dart';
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

  testWidgets('accept, decline, and refusals leave the right state', (t) async {
    final e = E2E(t);
    final driver = e.backend.addDriver(phone: '+306900000021', name: 'Νίκος');
    final trip = e.backend.seedTrip(
      driver: driver,
      departEarliest: athensAt(1, 7, 30),
      departLatest: athensAt(1, 8, 0),
    );
    final giorgos = e.backend.seedUser(phone: '+306900000022', name: 'Γιώργος');
    final maria = e.backend.seedUser(phone: '+306900000023', name: 'Μαρία');
    final sofia = e.backend.seedUser(phone: '+306900000024', name: 'Σοφία');
    final eleni = e.backend.seedUser(phone: '+306900000025', name: 'Ελένη');
    final first = e.backend.addAsk(
      trip: trip,
      passenger: giorgos,
      originLabel: 'Πλ. Δημαρχείου',
      pickupLon: 25.85,
      pickupLat: 40.85,
    );
    await e.startSignedIn('+306900000021', name: 'Νίκος');

    await waitFor(t, find.text('Γιώργος ζητά θέση'));
    // At the wheel: the same question, answered later.
    await scrollAndTap(t, find.text('Οδηγώ'));
    await waitFor(t, find.textContaining('Γιώργος: στον δρόμο σου'));
    await tapOn(t, find.text('Αργότερα'));
    await waitFor(t, find.text('Κανένα αίτημα τώρα'));
    expect(first.status, 'pending');

    // A guest from the QR at a stop, from the same wheel: no account, so no
    // phone until the driver asks to talk.
    var waiting = true;
    e.net.on(
      r'/v1/guest/requests$',
      (_) => json({
        'requests': [
          if (waiting)
            {
              'id': 'g1',
              'name': 'Νίκη',
              'stop': 'ΚΤΕΛ',
              'destination': 'Κομοτηνή',
              'seats': 1,
            },
        ],
      }),
    );
    e.net.on(r'/v1/guest/requests/g1/decline$', (_) {
      waiting = false;
      return noContent();
    });
    await tapOn(t, find.byTooltip('Επισκέπτες από QR'));
    await waitFor(t, find.text('Παίρνεις τον επισκέπτη;'));
    expect(find.text('Επισκέπτης Νίκη'), findsOneWidget);
    await tapOn(t, buttonWithText('Δεν μπορώ'));
    await waitFor(t, find.text('Κανένα αίτημα τώρα'));
    expect(waiting, isFalse);
    await pressBack(t);

    await pressBack(t);
    await waitFor(t, find.text('Γιώργος ζητά θέση'));
    await tapOn(t, buttonWithText('Απάντησε').first);
    await waitFor(t, find.text('Παίρνεις μαζί σου;'));
    await waitFor(t, find.text('Γιώργος'));
    expect(find.text('+6′'), findsOneWidget);
    expect(find.text('έως 3,50 €'), findsOneWidget);
    expect(e.map.last.pins.where((p) => p.kind == PinKind.pickup), isNotEmpty);
    await scrollAndTap(t, buttonWithText('Δέχομαι'));
    await waitFor(t, find.text('Η διαδρομή σου'));
    await waitFor(t, find.text('Έχεις επιβάτη'));
    await waitFor(t, find.textContaining('Γιώργος · 1 θέση'));
    expect(first.status, 'accepted');
    expect(e.backend.bookings, hasLength(1));

    // Back home, then decline the second passenger.
    await pressBack(t);
    final second = e.backend.addAsk(
      trip: trip,
      passenger: maria,
      originLabel: 'Κομοτηνή',
    );
    await refreshHome(t);
    await waitFor(t, find.text('Μαρία ζητά θέση'));
    await tapOn(t, buttonWithText('Απάντησε').first);
    await waitFor(t, find.text('Παίρνεις μαζί σου;'));
    await waitFor(t, find.text('Μαρία'));
    await tapOn(t, find.text('Δεν μπορώ'));
    await waitUntil(
      t,
      () => second.status == 'declined',
      'the decline to reach the server',
    );
    await waitGone(t, find.text('Μαρία ζητά θέση'));

    // A yes refused for a full car.
    final third = e.backend.addAsk(
      trip: trip,
      passenger: sofia,
      originLabel: 'Άνθεια',
    );
    e.net.on(
      '/v1/asks/${third.id}/accept\$',
      (_) => errorResponse(409, 'no_seats'),
    );
    await refreshHome(t);
    await waitFor(t, find.text('Σοφία ζητά θέση'));
    await tapOn(t, buttonWithText('Απάντησε').first);
    await waitFor(t, find.text('Παίρνεις μαζί σου;'));
    await scrollAndTap(t, buttonWithText('Δέχομαι'));
    await waitFor(t, find.textContaining('Δεν υπάρχουν ελεύθερες θέσεις'));
    expect(find.text('Δέχομαι'), findsNothing);
    expect(find.text('Δεν μπορώ'), findsNothing);
    third.status = 'expired';
    await pressBack(t);

    // A yes refused because the ask had already expired.
    final fourth = e.backend.addAsk(
      trip: trip,
      passenger: eleni,
      originLabel: 'Φέρες',
    );
    e.net.on(
      '/v1/asks/${fourth.id}/accept\$',
      (_) => errorResponse(409, 'ask_expired'),
    );
    await refreshHome(t);
    await waitFor(t, find.text('Ελένη ζητά θέση'));
    await tapOn(t, buttonWithText('Απάντησε').first);
    await waitFor(t, find.text('Παίρνεις μαζί σου;'));
    await scrollAndTap(t, buttonWithText('Δέχομαι'));
    await waitFor(t, find.textContaining('Η ερώτηση έληξε'));
    expect(find.text('Δέχομαι'), findsNothing);
    expect(find.text('Δεν μπορώ'), findsNothing);

    expectNoMissing(e.net);
    await endFilm(t);
  });
}
