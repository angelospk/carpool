import 'package:carpool/core/athens_time.dart';
import 'package:carpool/data/models.dart';
import 'package:carpool/ui/options_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'fonts.dart';
import 'harness.dart';

final journey = JourneyQuery(
  origin: const Place(id: 'a', name: 'Αλεξανδρούπολη', area: '', lat: 40.85, lon: 25.87),
  destination: const Place(id: 'k', name: 'Καβάλα', area: '', lat: 40.94, lon: 24.41),
  windowStart: DateTime.parse('2026-07-31T08:00:00+03:00'),
  windowEnd: DateTime.parse('2026-07-31T09:00:00+03:00'),
  seats: 1,
);

Map<String, Object?> car(String id, String depart, String arrive) =>
    {'occurrence_id': id, 'depart_at': depart, 'arrive_at': arrive, 'fits': true, 'max_price_eur': 6.0};

void main() {
  setUpAll(() async {
    initAthensTime();
    await loadAppFonts();
  });
  setUp(() => holdClock(DateTime.parse('2026-07-30T12:00:00+03:00')));

  testWidgets('nobody goes: says so, no KTEL, and asks to be told', (t) async {
    await phoneOf(t, 390);
    String? requested;
    final f = fakeApi({
      'POST /v1/options': {'options': <Object>[]},
      'POST /v1/requests': {'request_id': 'r1'},
    });
    await t.pumpWidget(scaledApp(OptionsScreen(api: f.api, journey: journey, onRequested: (id) => requested = id)));
    await t.pumpAndSettle();
    expect(find.text('Κανείς για Καβάλα αύριο'), findsOneWidget);
    expect(find.textContaining('ΚΤΕΛ'), findsNothing);
    expect(find.text('Η πιο κοντινή μέρα'), findsNothing, reason: 'no day has a car');
    await t.tap(find.text('Πες μου όταν βγει'));
    await t.pumpAndSettle();
    expect(requested, 'r1');
  });

  testWidgets('the nearest day with a car is offered', (t) async {
    await phoneOf(t, 390);
    final f = fakeApi({}, fail: (key, body) {
      if (key != 'POST /v1/options') return null;
      final day = DateTime.parse((body! as Map)['window_start'] as String);
      return day.isBefore(DateTime.parse('2026-08-01T00:00:00+03:00'))
          ? {'options': <Object>[]}
          : {
              'options': [
                car('o1', '2026-08-01T08:10:00+03:00', '2026-08-01T10:00:00+03:00'),
                car('o2', '2026-08-01T08:30:00+03:00', '2026-08-01T10:20:00+03:00'),
              ],
            };
    });
    await t.pumpWidget(scaledApp(OptionsScreen(api: f.api, journey: journey)));
    await t.pumpAndSettle();
    expect(find.text('Σάββατο, 2 διαδρομές'), findsOneWidget);
    await t.tap(find.text('Σάββατο, 2 διαδρομές'));
    await t.pumpAndSettle();
    expect(find.text('Ζήτησε θέση για 08:10'), findsOneWidget);
    final sent = f.bodies['POST /v1/options'] as Map<String, dynamic>;
    expect(DateTime.parse(sent['window_start'] as String), DateTime.parse('2026-08-01T08:00:00+03:00'));
  });

  testWidgets('a lost answer is sent again, the very same', (t) async {
    await phoneOf(t, 390);
    String? requested;
    final bodies = <Object?>[];
    var lost = true;
    final f = fakeApi({
      'POST /v1/options': {'options': [car('o1', '2026-07-31T08:14:00+03:00', '2026-07-31T10:00:00+03:00')]},
      'GET /v1/requests/r1': {
        'id': 'r1',
        'status': 'asking',
        'origin_label': 'Αλεξανδρούπολη',
        'destination_label': 'Καβάλα',
        'window_start': '2026-07-31T08:00:00+03:00',
        'window_end': '2026-07-31T09:00:00+03:00',
        'seats': 1,
        'ask_expires_at': '2026-07-30T17:39:00+03:00',
      },
    }, fail: (key, body) {
      if (key != 'POST /v1/requests') return null;
      bodies.add(body);
      if (lost) {
        lost = false;
        return http.ClientException('lost');
      }
      return null;
    }, answers: {'POST /v1/requests': {'request_id': 'r1', 'asking': true}});
    await t.pumpWidget(scaledApp(OptionsScreen(api: f.api, journey: journey, onRequested: (id) => requested = id)));
    await t.pumpAndSettle();
    await t.tap(find.text('Ζήτησε θέση για 08:14'));
    await t.pumpAndSettle();
    expect(find.text('Το αίτημα δεν έφυγε'), findsOneWidget);
    expect(find.text('Με τον οδηγό των 08:14'), findsOneWidget);
    await t.tap(find.text('Ξαναστείλ’ το'));
    await t.pumpAndSettle();
    expect(bodies, hasLength(2));
    expect(bodies[1], bodies[0]);
    expect(find.text('Έφυγε'), findsOneWidget);
    expect(find.text('Οι οδηγοί απαντούν έως 17:39.'), findsOneWidget);
    await t.tap(find.text('Δες ποιοι απαντούν'));
    await t.pumpAndSettle();
    expect(requested, 'r1');
  });

  testWidgets('a taken seat offers the next car', (t) async {
    await phoneOf(t, 390);
    String? requested;
    var full = true;
    final f = fakeApi({
      'POST /v1/options': {
        'options': [
          car('o1', '2026-07-31T08:14:00+03:00', '2026-07-31T10:00:00+03:00'),
          car('o2', '2026-07-31T08:22:00+03:00', '2026-07-31T09:05:00+03:00'),
        ],
      },
      'POST /v1/requests': {'request_id': 'r2'},
    }, fail: (key, body) {
      if (key != 'POST /v1/requests' || !full) return null;
      full = false;
      return const Fail(409, 'no_seats');
    });
    await t.pumpWidget(scaledApp(OptionsScreen(api: f.api, journey: journey, onRequested: (id) => requested = id)));
    await t.pumpAndSettle();
    await t.tap(find.text('Ζήτησε θέση για 08:14'));
    await t.pumpAndSettle();
    expect(find.text('Πρόλαβε άλλος τη θέση'), findsOneWidget);
    expect(find.text('Η αμέσως επόμενη'), findsOneWidget);
    expect(find.text('Φτάνει 09:05. Χωράνε όλα'), findsOneWidget);
    await t.tap(find.text('Ζήτησε θέση στις 08:22'));
    await t.pumpAndSettle();
    expect((f.bodies['POST /v1/requests'] as Map)['prefer_occurrence_id'], 'o2');
    expect(requested, 'r2');
  });

  testWidgets('a taken seat with no other car goes back to the list', (t) async {
    await phoneOf(t, 390);
    final f = fakeApi({
      'POST /v1/options': {'options': [car('o1', '2026-07-31T08:14:00+03:00', '2026-07-31T10:00:00+03:00')]},
      'POST /v1/requests': const Fail(409, 'no_seats'),
    });
    await t.pumpWidget(scaledApp(OptionsScreen(api: f.api, journey: journey)));
    await t.pumpAndSettle();
    await t.tap(find.text('Ζήτησε θέση για 08:14'));
    await t.pumpAndSettle();
    expect(find.text('Η αμέσως επόμενη'), findsNothing);
    await t.tap(find.text('Δες όλες'));
    await t.pumpAndSettle();
    expect(find.text('Ζήτησε θέση για 08:14'), findsOneWidget);
  });
}
