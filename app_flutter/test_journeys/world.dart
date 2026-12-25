// The real stack the journeys run against (scripts/journeys.sh): people are
// the app's own Api clients, the clock is moved in the database.
import 'dart:io';

import 'package:carpool/data/api.dart';
import 'package:carpool/data/models.dart';
import 'package:flutter_test/flutter_test.dart';

final String base =
    Platform.environment['JOURNEY_API'] ??
    (throw StateError('run scripts/journeys.sh'));

/// Runs SQL in the journeys' database and returns what it printed.
Future<String> sql(String statement) async {
  final process = await Process.start('bash', [
    Platform.environment['JOURNEY_SQL']!,
  ]);
  process.stdin.writeln(statement);
  await process.stdin.close();
  final out = process.stdout.transform(systemEncoding.decoder).join();
  final err = process.stderr.transform(systemEncoding.decoder).join();
  if (await process.exitCode != 0) fail('sql: ${await err}');
  return (await out).trim();
}

/// Moves a departure to [fromNow] of this minute, to reach the day of the trip.
Future<void> departIn(String tripId, Duration fromNow) async {
  await sql('''
    UPDATE trip_occurrences
       SET depart_earliest = now() + interval '${fromNow.inSeconds} seconds',
           depart_latest = now() + interval '${fromNow.inSeconds} seconds',
           service_date = (now() + interval '${fromNow.inSeconds} seconds') AT TIME ZONE 'Europe/Athens'
     WHERE id = '$tripId';
  ''');
}

class Person {
  Person._(this.api, this.tokens, this.subject);

  final Api api;
  final MemoryTokenStore tokens;

  /// Who the mock Google says they are.
  final String subject;
  late final String id;

  String get identityToken => 'mock:$subject';
}

Person stranger(String subject) {
  final tokens = MemoryTokenStore();
  return Person._(Api(baseUrl: base, tokens: tokens), tokens, subject);
}

Future<Place> town(Api api, String name) async =>
    (await api.places(name)).firstWhere((p) => p.name == name);

/// A new account, made the way the app makes one with Google.
Future<Person> join(String name) async {
  final person = stranger('$name-${DateTime.now().microsecondsSinceEpoch}');
  final first = await person.api.signInWithIdentity(
    'google',
    person.identityToken,
  );
  await person.api.completeIdentitySignup(
    signupToken: first['signup_token'] as String,
    name: name,
    homePlaceId: (await town(person.api, 'Αλεξανδρούπολη')).id,
    dateOfBirth: '1990-01-31',
  );
  person.id = (await person.api.me()).id;
  return person;
}

int _plate = 1000;

Future<Person> joinDriver(String name) async {
  final person = await join(name);
  await person.api.putDriver(
    make: 'Toyota',
    model: 'Yaris',
    fuel: 'petrol',
    plate: 'ΕΒΑ${_plate++}',
    colour: 'Κόκκινο',
    engineCc: 1300,
  );
  return person;
}

/// A day of its own per journey, so that one journey's cars and searches never
/// meet another's in the shared database.
DateTime day(int ahead) {
  final now = DateTime.now().toUtc();
  return DateTime.utc(now.year, now.month, now.day + ahead);
}

String date(DateTime d) => d.toIso8601String().substring(0, 10);

/// The driver publishes a one-off drive at 10:00 Athens time.
Future<PublishResult> publish(
  Person driver,
  int ahead, {
  String to = 'Φέρες',
}) async => driver.api.publishRoute(
  RouteDraft(
    origin: await town(driver.api, 'Αλεξανδρούπολη'),
    destination: await town(driver.api, to),
    seats: 3,
    oneoffDate: date(day(ahead)),
    departEarliest: '10:00',
    departLatest: '10:15',
  ),
);

/// The passenger's side of the same road, around the same hour.
Future<JourneyQuery> search(Person passenger, int ahead) async => JourneyQuery(
  origin: await town(passenger.api, 'Αλεξανδρούπολη'),
  destination: await town(passenger.api, 'Φέρες'),
  // 10:00 in Athens is 07:00 or 08:00 UTC.
  windowStart: day(ahead).add(const Duration(hours: 5)),
  windowEnd: day(ahead).add(const Duration(hours: 10)),
  seats: 1,
);

/// Published, searched, asked and accepted: a booking both sides hold.
Future<
  ({
    Person driver,
    Person passenger,
    String tripId,
    String requestId,
    String bookingId,
  })
>
booked(int ahead) async {
  final driver = await joinDriver('Νίκος');
  final passenger = await join('Μαρία');
  final tripId = (await publish(driver, ahead)).firstOccurrenceId!;
  final query = await search(passenger, ahead);
  final found = await passenger.api.options(query);
  final created = await passenger.api.createRequest(
    query,
    preferOccurrenceId: found.cars.single.occurrenceId,
  );
  final ask = (await driver.api.pendingAsks()).single;
  final bookingId = await driver.api.acceptAsk(ask.id);
  return (
    driver: driver,
    passenger: passenger,
    tripId: tripId,
    requestId: created.requestId,
    bookingId: bookingId,
  );
}

Matcher refused(int status, [String? code]) => throwsA(
  isA<ApiException>()
      .having((e) => e.status, 'status', status)
      .having((e) => e.code, 'code', code ?? isNotEmpty),
);
