// The core journeys, against a real API and database. See scripts/journeys.sh.
import 'package:carpool/data/api.dart';
import 'package:carpool/data/trip_api.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'world.dart';

void main() {
  test('A1 sign up and in', () async {
    // An old-style account: a phone and a code.
    final phone = '+3069${DateTime.now().millisecondsSinceEpoch % 100000000}'
        .padRight(13, '0');
    final first = stranger('a1-phone');
    final code = await first.api.requestOtp(phone);
    final verified = await first.api.verifyOtp(phone, code!);
    await first.api.completeSignup(
      signupToken: verified.signupToken!,
      name: 'Ελένη',
      homePlaceId: (await town(first.api, 'Αλεξανδρούπολη')).id,
      dateOfBirth: '1990-01-31',
    );
    final me = await first.api.me();
    expect((me.name, me.phone), ('Ελένη', phone));

    // Out, and in again on another phone.
    final kept = (await first.tokens.read())!;
    await first.api.signOut();
    await expectLater(first.api.me(), refused(401));
    // Out on the server too: a kept copy of the session does not renew.
    final copy = stranger('a1-copy');
    await copy.tokens.write('not-a-token', kept.refresh);
    await expectLater(copy.api.me(), refused(401));
    final second = stranger('a1-phone-again');
    final again = await second.api.verifyOtp(
      phone,
      (await second.api.requestOtp(phone))!,
    );
    expect(again.signupToken, isNull);
    expect((await second.api.me()).id, me.id);

    // A new account with Google, and the same identity signs in to it.
    final google = await join('Πέτρος');
    final back = stranger(google.subject);
    await back.api.signInWithIdentity('google', back.identityToken);
    expect((await back.api.me()).id, google.id);

    // A session whose access token went bad renews itself once.
    final pair = (await back.tokens.read())!;
    await back.tokens.write('not-a-token', pair.refresh);
    expect((await back.api.me()).id, google.id);
  });

  test(
    'A2 a driver publishes, a passenger searches and asks, the driver accepts',
    () async {
      final driver = await joinDriver('Νίκος');
      final passenger = await join('Μαρία');
      final tripId = (await publish(driver, 3)).firstOccurrenceId!;
      expect((await driver.api.myRoutes()).single.upcomingTrips, 1);

      final query = await search(passenger, 3);
      final found = await passenger.api.options(query);
      expect(found.cars.single.occurrenceId, tripId);
      final created = await passenger.api.createRequest(
        query,
        preferOccurrenceId: tripId,
      );
      expect((await passenger.api.myRequests()).single.id, created.requestId);
      expect(
        (await passenger.api.requestStatus(created.requestId)).status,
        'asking',
      );

      final ask = (await driver.api.pendingAsks()).single;
      expect(ask.passengerName, 'Μαρία');
      expect((await driver.api.ask(ask.id)).occurrenceId, tripId);
      expect((await driver.api.home()).pendingActions, isNotEmpty);
      final bookingId = await driver.api.acceptAsk(ask.id);

      final status = await passenger.api.requestStatus(created.requestId);
      expect(
        (status.status, status.bookingId, status.occurrenceId),
        ('matched', bookingId, tripId),
      );
      // The wish is met: it is no longer listed as one still looking.
      expect(await passenger.api.myRequests(), isEmpty);
      expect((await passenger.api.home()).nextTrip!.id, tripId);
      expect((await passenger.api.upcomingTrips()).single.id, tripId);
      final seen = await passenger.api.trip(tripId);
      expect((seen.driver.name, seen.bookingId), ('Νίκος', bookingId));
      expect((await driver.api.trip(tripId)).passengers.single.name, 'Μαρία');

      await passenger.api.sendMessage(tripId, 'Καλημέρα');
      expect((await driver.api.messages(tripId)).single.body, 'Καλημέρα');
    },
  );

  test('A3 the driver proposes another meeting point', () async {
    final driver = await joinDriver('Νίκος');
    final passenger = await join('Μαρία');
    final tripId = (await publish(driver, 4)).firstOccurrenceId!;
    final created = await passenger.api.createRequest(
      await search(passenger, 4),
      preferOccurrenceId: tripId,
    );
    final ask = (await driver.api.pendingAsks()).single;
    final spots = await driver.api.meetingSpotsNear(
      lon: ask.pickupLon!,
      lat: ask.pickupLat!,
    );
    expect(spots, isNotEmpty);

    // «No» once: the ask stays with the driver, without the point.
    await driver.api.proposePoint(ask.id, spots.first);
    expect(
      (await passenger.api.requestStatus(created.requestId)).proposal!.label,
      spots.first.name,
    );
    await passenger.api.rejectPoint(created.requestId);
    expect(
      (await passenger.api.requestStatus(created.requestId)).proposal,
      isNull,
    );

    // Then «yes»: that books the seat at the proposed point.
    final next = (await driver.api.pendingAsks()).single;
    await driver.api.proposePoint(next.id, spots.last);
    final proposal = (await passenger.api.requestStatus(created.requestId))
        .proposal!;
    await passenger.api.acceptPoint(created.requestId, proposal.id);
    final status = await passenger.api.requestStatus(created.requestId);
    expect((status.status, status.occurrenceId), ('matched', tripId));
    final stops = (await driver.api.trip(tripId)).stops;
    expect(
      stops.where((s) => s.kind == 'pickup').single.label,
      spots.last.name,
    );
  });

  test(
    'A4 the day of the trip: words, plate, arrival, final price, rating',
    () async {
      final t = await booked(5);
      final driver = t.driver.api, passenger = t.passenger.api;
      await departIn(t.tripId, const Duration(minutes: 10));

      final mine = await passenger.trip(t.tripId);
      final theirs = (await driver.trip(t.tripId)).passengers.single;
      expect(mine.board, isNotNull);
      expect(
        (theirs.board!.say, theirs.board!.answer),
        (mine.board!.say, mine.board!.answer),
      );

      await passenger.confirmPlate(t.bookingId, matches: true);
      expect((await passenger.trip(t.tripId)).plateConfirmed, isTrue);
      // With somebody aboard the car may not leave before the agreed time.
      await driver.startDrive(
        t.tripId,
        (await driver.trip(t.tripId)).summary.departLatest
            .add(const Duration(minutes: 1)),
      );
      await passenger.putPosition(t.tripId, 40.8457, 25.8739);
      expect((await driver.live(t.tripId)).positions.map((p) => p.userId), [
        t.passenger.id,
      ]);
      await driver.endDrive(t.tripId);

      await departIn(t.tripId, const Duration(minutes: -30));
      await driver.confirmTrip(t.tripId);
      await passenger.confirmTrip(t.tripId);

      final done = await passenger.trip(t.tripId);
      expect(done.summary.status, 'completed');
      expect(done.finalPriceEur, isNotNull);
      expect(done.finalPriceEur, lessThanOrEqualTo(done.summary.priceEur));
      expect(
        (await driver.trip(t.tripId)).passengers.single.finalPriceEur,
        done.finalPriceEur,
      );
      expect((await passenger.pastTrips()).single.bookingId, t.bookingId);

      await passenger.rate(t.tripId, rateeId: t.driver.id, stars: 5);
      await driver.rate(t.tripId, rateeId: t.passenger.id, stars: 4);
      expect((await passenger.trip(t.tripId)).driver.rated, isTrue);
      // A rating shows from the next day, when both have rated.
      expect((await driver.trip(t.tripId)).passengers.single.rating, isNull);
      await sql(
        "UPDATE ratings SET created_at = created_at - interval '1 day';",
      );
      expect((await driver.trip(t.tripId)).passengers.single.rating, 4);
      expect((await passenger.trip(t.tripId)).driver.rating, 5);
      expect((await passenger.me()).rating, 4);
    },
  );

  test('A5 a restricted rider and a driver never see each other', () async {
    final driver = await joinDriver('Νίκος');
    await driver.api.updateProfile({'gender': 'male'});
    final rider = await join('Άννα');
    await rider.api.updateProfile({'gender': 'female', 'women_only': true});
    final tripId = (await publish(driver, 6)).firstOccurrenceId!;
    final query = await search(rider, 6);

    expect((await rider.api.options(query)).cars, isEmpty);
    final created = await rider.api.createRequest(
      query,
      preferOccurrenceId: tripId,
    );
    expect(created.requestId, isNotEmpty);
    expect((await rider.api.requestStatus(created.requestId)).asked, isEmpty);
    expect(await driver.api.pendingAsks(), isEmpty);
    await expectLater(rider.api.trip(tripId), refused(404));

    // Blocking does the same between two who could otherwise ride together.
    final other = await join('Κώστας');
    await other.api.block(driver.id);
    expect((await other.api.options(await search(other, 6))).cars, isEmpty);
    await other.api.createRequest(
      await search(other, 6),
      preferOccurrenceId: tripId,
    );
    expect(await driver.api.pendingAsks(), isEmpty);
    await other.api.unblock(driver.id);
    expect(
      (await other.api.options(await search(other, 6))).cars,
      hasLength(1),
    );
  });

  test('A6 a guest asks from a QR and the driver takes them', () async {
    final driver = await joinDriver('Νίκος');
    await driver.api.setPrivacy({'seen_layer': 4});
    final tripId = (await publish(driver, 7)).firstOccurrenceId!;
    await departIn(tripId, const Duration(hours: 2));

    // The guest has a browser, not the app.
    final browser = http.Client();
    addTearDown(browser.close);
    final stop = await browser.get(Uri.parse('$base/s/ktel'));
    expect(stop.statusCode, 200);
    final cookie = stop.headers['set-cookie']!.split(';').first;
    final ride = RegExp('ride=([0-9a-f-]{36})')
        .allMatches(stop.body)
        .map((m) => m[1]!)
        .firstWhere((id) => id == tripId);
    final until = await sql(
      "SELECT to_char((now() + interval '4 hours') AT TIME ZONE 'Europe/Athens', 'HH24:MI')",
    );
    final form = {
      'ride': ride,
      'name': 'Γιώργος',
      'phone': '690 000 0002',
      'seats': '1',
      'until': until,
    };
    Future<http.Response> post(Map<String, String> fields) async {
      // Not followed, to see the redirect a browser would get.
      final request = http.Request('POST', Uri.parse('$base/s/ktel/ask'))
        ..followRedirects = false
        ..headers['cookie'] = cookie
        ..bodyFields = fields;
      return http.Response.fromStream(await browser.send(request));
    }

    final first = await post(form);
    final token = RegExp('name="token" value="([^"]+)"')
        .firstMatch(first.body)![1]!;
    final code = RegExp(r'<span>(\d)</span>')
        .allMatches(first.body)
        .map((m) => m[1])
        .join();
    final sent = await post({...form, 'token': token});
    expect(
      (sent.statusCode, sent.headers['location']),
      (303, '/g/$token'),
      reason: sent.body,
    );

    final request = (await driver.api.pendingGuestRequests()).single;
    expect(request.name, 'Γιώργος');
    expect(await driver.api.revealGuest(request.id), '+306900000002');
    await expectLater(
      driver.api.acceptGuest(request.id, code == '0000' ? '1111' : '0000'),
      refused(409, 'guest_code'),
    );
    await driver.api.acceptGuest(request.id, code);
    final aboard = (await driver.api.tripGuests(tripId)).single;
    expect((aboard.name, aboard.cancelled), ('Γιώργος', false));
    final page = await browser.get(Uri.parse('$base/g/$token'));
    expect(page.body, contains('Έρχεται'));
  });

  test('A7 cancelling, and deleting an account', () async {
    final t = await booked(8);
    await t.passenger.api.cancelBooking(t.bookingId);
    expect((await t.driver.api.trip(t.tripId)).passengers, isEmpty);
    expect(await t.passenger.api.upcomingTrips(), isEmpty);
    await t.driver.api.cancelTrip(t.tripId);
    expect(
      (await t.driver.api.upcomingTrips()).where(
        (x) => x.status != 'cancelled',
      ),
      isEmpty,
    );

    // Deleting with a booking still held: the other side is not left with it.
    final held = await booked(9);
    await held.driver.api.deleteAccountWithIdentity(
      'google',
      held.driver.identityToken,
    );
    await expectLater(held.driver.api.me(), refused(403, 'account_closed'));
    expect(await held.passenger.api.upcomingTrips(), isEmpty);
    expect((await held.passenger.api.home()).nextTrip, isNull);

    // An account with a phone proves itself with a code.
    final phone =
        '+3069${(DateTime.now().millisecondsSinceEpoch + 7) % 100000000}'
            .padRight(13, '0');
    final old = stranger('a7-phone');
    final verified = await old.api.verifyOtp(
      phone,
      (await old.api.requestOtp(phone))!,
    );
    await old.api.completeSignup(
      signupToken: verified.signupToken!,
      name: 'Σοφία',
      homePlaceId: (await town(old.api, 'Αλεξανδρούπολη')).id,
      dateOfBirth: '1990-01-31',
    );
    await old.api.deleteAccount((await old.api.requestDeleteCode())!);
    await expectLater(old.api.me(), refused(403, 'account_closed'));
  });
}
