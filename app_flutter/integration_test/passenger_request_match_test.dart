// A passenger picks both ends, asks for a seat, waits while one driver is
// asked, and the trip opens the moment the server says yes.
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

  testWidgets('the passenger requests a seat and the match opens the trip', (
    t,
  ) async {
    final e = E2E(t);
    final driver = e.backend.addDriver(phone: '+306900000021', name: 'Νίκος');
    final now = nowUtc();
    final trip = e.backend.seedTrip(
      driver: driver,
      departEarliest: now.add(const Duration(minutes: 30)),
      departLatest: now.add(const Duration(minutes: 60)),
    );
    await e.startSignedIn('+306900000022', name: 'Γιώργος');

    await waitFor(t, find.text('Πού πας;'));
    await tapOn(t, find.text('Πού πας;'));
    await waitFor(t, find.text('Δες επιλογές'));
    await pickBothPlaces(t);

    // What I give: a ceiling for the cars the search shows.
    await scrollAndTap(t, find.byKey(const Key('journey-budget')));
    await tapOn(t, find.text('Έως ένα ποσό'));
    await tapOn(t, find.text('Έτοιμο'));
    await waitFor(t, find.text('Δίνω έως 5 €'));

    await scrollAndTap(t, buttonWithText('Δες επιλογές'));
    await waitFor(t, find.text('Πες μου όταν βγει'));
    await scrollAndTap(t, buttonWithText('Πες μου όταν βγει'));
    await waitFor(t, find.textContaining('Ρωτήσαμε'));
    expect(e.backend.requests, hasLength(1));
    final request = e.backend.requests.single;
    expect(request.status, 'asking');
    expect(request.askId, isNotNull);
    final submitted = e.backend.requestPosts.single;
    final windowStart = DateTime.parse(submitted['window_start'] as String);
    final windowEnd = DateTime.parse(submitted['window_end'] as String);
    expect(windowStart.isBefore(windowEnd), isTrue);
    expect(trip.departEarliest.isAfter(windowEnd), isFalse);
    expect(trip.departLatest.isBefore(windowStart), isFalse);

    // The driver answers yes; the request polls and shows the ticket.
    await beat(t);
    final booking = e.backend.matchRequest(request.id);
    await waitFor(
      t,
      find.text('Δες το ταξίδι'),
      timeout: const Duration(seconds: 30),
    );
    await scrollAndTap(t, buttonWithText('Δες το ταξίδι'));
    await waitFor(t, find.text('Έχεις θέση!'));
    await waitFor(t, find.text('Κλειδωμένη'));
    expect(booking.cancelled, isFalse);
    expect(find.text('Νίκος'), findsWidgets);
    expect(find.text('Toyota Yaris · λευκό'), findsOneWidget);
    expect(find.text('ΕΒΡ 4521'), findsOneWidget);
    expect(request.status, 'matched');
    expect(e.backend.asks[request.askId]!.status, 'accepted');

    expectNoMissing(e.net);
    await endFilm(t);
  });
}
