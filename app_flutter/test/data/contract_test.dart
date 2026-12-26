// The server's main answers, kept in ../fixtures/contract and held there by
// internal/api/contract_fixtures_test.go. Here: the client reads them, and the
// fake backend of the end-to-end scenarios sends nothing the server does not.
import 'dart:convert';
import 'dart:io';

import 'package:carpool/data/api.dart';
import 'package:carpool/data/models.dart';
import 'package:carpool/data/trip_api.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../../integration_test/backends.dart';
import '../../integration_test/fixtures.dart';
import '../../integration_test/harness.dart' show FakeNet;

Object? fixture(String name) =>
    jsonDecode(File('../fixtures/contract/$name.json').readAsStringSync());

Map<String, dynamic> object(String name) =>
    fixture(name)! as Map<String, dynamic>;

List<dynamic> list(String name, String key) =>
    object(name)[key] as List<dynamic>;

/// A client whose every answer is the fixture [name].
Api answering(String name) => Api(
  baseUrl: 'http://api',
  tokens: MemoryTokenStore(access: 'a', refresh: 'r'),
  client: MockClient(
    (_) async => http.Response.bytes(
      utf8.encode(jsonEncode(fixture(name))),
      200,
      headers: {'content-type': 'application/json; charset=utf-8'},
    ),
  ),
);

/// Where [sent] is not the shape of [real]: a key the server does not send, or
/// a value of another kind. A null fits anything, and a key may be left out.
List<String> strays(String path, Object? sent, List<Object?> real) {
  final seen = real.nonNulls.toList();
  if (sent == null || seen.isEmpty) return const [];
  String kind(Object value) => switch (value) {
    Map() => 'an object',
    List() => 'a list',
    String() => 'a string',
    num() => 'a number',
    bool() => 'a bool',
    _ => 'something else',
  };
  if (kind(sent) != kind(seen.first)) {
    return [
      '$path: the server sends ${kind(seen.first)}, the fake ${kind(sent)}',
    ];
  }
  if (sent is Map) {
    final maps = seen.cast<Map>();
    return [
      for (final entry in sent.entries)
        if (!maps.any((m) => m.containsKey(entry.key)))
          '$path.${entry.key}: the server does not send it'
        else
          ...strays('$path.${entry.key}', entry.value, [
            for (final m in maps) m[entry.key],
          ]),
    ];
  }
  if (sent is List) {
    final all = [for (final l in seen.cast<List>()) ...l];
    return [for (final item in sent) ...strays('$path[]', item, all)];
  }
  return const [];
}

void main() {
  group('the client reads what the server sends', () {
    test('me, places and privacy', () async {
      expect((await answering('me').me()).id, object('me')['id']);
      final places = await answering('places').places('Φέρ');
      expect(places.first.name, 'Φέρες');
      expect(
        (await answering('privacy').privacy()),
        isA<Privacy>().having(
          (p) => p.seenLayer,
          'seenLayer',
          object('privacy')['seen_layer'],
        ),
      );
    });

    test('the search and the request', () async {
      final api = answering('options');
      final place = (await answering('places').places('Φέρ')).first;
      final found = await api.options(
        JourneyQuery(
          origin: place,
          destination: place,
          windowStart: DateTime.now(),
          windowEnd: DateTime.now(),
          seats: 1,
        ),
      );
      expect(
        found.cars.single.occurrenceId,
        (list('options', 'options').single as Map)['occurrence_id'],
      );
      expect(
        (await answering('my_requests').myRequests()).single.askingNow,
        isTrue,
      );
      final asking = await answering('request_asking').requestStatus('x');
      expect(
        (asking.status, asking.proposal!.label),
        ('asking', 'Βενζινάδικο στην έξοδο'),
      );
      expect(asking.asked.single.status, 'pending');
      final matched = await answering('request_matched').requestStatus('x');
      expect(
        (matched.status, matched.bookingId),
        ('matched', object('accept_ask')['booking_id']),
      );
      expect(await answering('accept_ask').acceptAsk('x'), matched.bookingId);
    });

    test('the asks of a driver', () async {
      final asks = await answering('pending_asks').pendingAsks();
      expect(asks.single.passengerName, 'Επιβάτης');
      expect((await answering('ask').ask('x')).pickupPoint, isNotNull);
    });

    test('the home screen', () async {
      expect((await answering('home_driver').home()).nextTrip, isNotNull);
      expect((await answering('home_passenger').home()).nextTrip, isNotNull);
      expect(
        (await answering('home_waiting').home()).openRequest!.status,
        'asking',
      );
    });

    test('a trip, its chat and the history', () async {
      final mine = await answering('trip_passenger').trip('x');
      expect(mine.bookingId, isNotNull);
      expect(mine.board, isNotNull);
      expect(
        (await answering('trip_day_passenger').trip('x')).driver.phone,
        isNotNull,
      );
      final theirs = await answering('trip_driver').trip('x');
      expect(theirs.passengers.single.board!.say, mine.board!.say);
      expect(theirs.stops, hasLength(2));
      final done = await answering('trip_completed').trip('x');
      expect(done.summary.status, 'completed');
      expect(done.finalPriceEur, isNotNull);
      expect(
        (await answering('upcoming_trips').upcomingTrips()).single.id,
        mine.summary.id,
      );
      expect(
        (await answering('past_trips').pastTrips()).single.confirmedByMe,
        isTrue,
      );
      expect(
        (await answering('messages').messages('x')).single.body,
        'Καλημέρα',
      );
      expect(
        (await answering('send_message').sendMessage('x', 'y')).body,
        'Καλημέρα',
      );
    });

    test('a driver: routes, cars and guests', () async {
      expect(
        (await answering('my_routes').myRoutes()).single.destinationLabel,
        'Φέρες',
      );
      expect(
        (await answering('vehicles').vehicles()).single.name,
        'Toyota Yaris',
      );
      expect((await answering('vehicles').garage()).single.plate, isNotEmpty);
      expect(
        (await answering('guest_requests').pendingGuestRequests()).single.name,
        'Γιώργος',
      );
      expect(
        (await answering('trip_guests').tripGuests('x')).single.phone,
        '+306900000002',
      );
    });
  });

  test('the fake backend sends nothing the server does not', () async {
    ensureAthensTime();
    final backend = CarpoolBackend();
    final net = FakeNet();
    backend.install(net);
    final driver = backend.addDriver(phone: '+306900000001', name: 'Νίκος');
    final passenger = backend.seedUser(phone: '+306900000002', name: 'Μαρία');
    final trip = backend.seedTrip(driver: driver);
    final ask = backend.addAsk(trip: trip, passenger: passenger);
    final found = <String>[];

    /// [also] is the same answer at another moment of the ride, with keys
    /// that are only there then.
    Future<void> check(
      String name,
      FakeUser user,
      String method,
      String path, {
      Map<String, Object?>? body,
      String? also,
    }) async {
      final request = http.Request(method, Uri.parse('http://api$path'))
        ..headers['authorization'] = 'Bearer ${user.accessToken}';
      if (body != null) request.body = jsonEncode(body);
      final response = await http.Response.fromStream(await net.send(request));
      expect(
        response.statusCode,
        lessThan(300),
        reason: '$name: ${response.body}',
      );
      found.addAll(
        strays(name, jsonDecode(utf8.decode(response.bodyBytes)), [
          fixture(name),
          if (also != null) fixture(also),
        ]),
      );
    }

    await check('me', passenger, 'GET', '/v1/me');
    await check('places', passenger, 'GET', '/v1/places?q=%CE%A6%CE%AD%CF%81');
    await check('privacy', passenger, 'GET', '/v1/me/privacy');
    await check('my_requests', passenger, 'GET', '/v1/requests/mine');
    await check(
      'request_asking',
      passenger,
      'GET',
      '/v1/requests/${ask.requestId}',
    );
    await check('pending_asks', driver, 'GET', '/v1/asks/pending');
    await check('ask', driver, 'GET', '/v1/asks/${ask.id}');
    await check('home_driver', driver, 'GET', '/v1/home');
    await check('home_waiting', passenger, 'GET', '/v1/home');
    await check('accept_ask', driver, 'POST', '/v1/asks/${ask.id}/accept');
    await check(
      'request_matched',
      passenger,
      'GET',
      '/v1/requests/${ask.requestId}',
    );
    await check('home_passenger', passenger, 'GET', '/v1/home');
    await check('upcoming_trips', passenger, 'GET', '/v1/trips/upcoming');
    await check(
      'send_message',
      passenger,
      'POST',
      '/v1/trips/${trip.id}/messages',
      body: {'body': 'Καλημέρα'},
    );
    await check('messages', driver, 'GET', '/v1/trips/${trip.id}/messages');
    await check(
      'trip_driver',
      driver,
      'GET',
      '/v1/trips/${trip.id}',
      also: 'trip_day_driver',
    );
    await check(
      'trip_passenger',
      passenger,
      'GET',
      '/v1/trips/${trip.id}',
      also: 'trip_day_passenger',
    );
    await check('vehicles', driver, 'GET', '/v1/me/vehicles');
    expect(found, isEmpty, reason: found.join('\n'));
  });
}
