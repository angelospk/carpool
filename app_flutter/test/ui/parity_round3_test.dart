import 'dart:async';

import 'package:carpool/core/athens_time.dart';
import 'package:carpool/ui/ask_screen.dart';
import 'package:carpool/ui/home_screen.dart';
import 'package:carpool/ui/request_screen.dart';
import 'package:carpool/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../data/fixtures.dart';
import 'harness.dart';

Widget app(Widget home) => MaterialApp(theme: carpoolTheme(), home: home);

const yes = 'Ναι, πάρ\' την';
const no = 'Όχι';

Future<void> scrollTo(WidgetTester tester, Finder finder) async {
  await tester.scrollUntilVisible(finder, 200, scrollable: find.byType(Scrollable).first);
  await tester.pumpAndSettle();
}

Map<String, Object> home({required Object again}) => {
      'GET /v1/me': {'id': 'p1', 'phone': '+30690', 'name': 'Ελένη'},
      'GET /v1/trips/upcoming': {'trips': <Object>[]},
      'GET /v1/trips/past': {
        'trips': [
          {
            'id': 'occ9', 'booking_id': 'b9', 'role': 'passenger',
            'depart_earliest': '2026-07-28T04:30:00Z', 'depart_latest': '2026-07-28T05:00:00Z',
            'status': 'completed', 'route_km': 17.0, 'origin_label': 'Αλεξανδρούπολη',
            'destination_label': 'Φέρες', 'price_eur': 3.5, 'seats_free': 2, 'seats': 1,
            'driver_name': 'Νίκος',
          }
        ]
      },
      'GET /v1/asks/pending': {'asks': <Object>[]},
      'GET /v1/requests/mine': {'requests': <Object>[]},
      'GET /v1/live/map': {'trips': <Object>[]},
      'POST /v1/bookings/b9/again': again,
    };

void main() {
  setUpAll(initAthensTime);

  group('an ask', () {
    testWidgets('a yes opens the trip it made', (tester) async {
      await bigPhone(tester);
      String? opened;
      final f = fakeApi({'GET /v1/asks/a1': askJson, 'POST /v1/asks/a1/accept': {'booking_id': 'b1'}});
      await tester.pumpWidget(app(AskScreen(
        api: f.api,
        askId: 'a1',
        mapBuilder: fakeMap,
        onAccepted: (occurrenceId) => opened = occurrenceId,
      )));
      await tester.pumpAndSettle();
      await tester.tap(find.text(yes));
      await tester.pumpAndSettle();
      expect(opened, 'occ1');
    });

    const closing = {
      'no_seats': 'Δεν υπάρχουν ελεύθερες θέσεις',
      'party_cap': 'Το αυτοκίνητο έχει ήδη δύο παρέες επιβατών',
      'itinerary_changed': 'Η διαδρομή άλλαξε και αυτός ο επιβάτης δεν χωράει πια',
      'no_luggage_room': 'Δεν υπάρχει χώρος για τις αποσκευές του',
      'ask_expired': 'Η ερώτηση έληξε.',
      'ask_closed': 'Η ερώτηση έκλεισε',
      'trip_departed': 'Η διαδρομή έχει ήδη ξεκινήσει',
      'not_yours': 'Το αίτημα απαντήθηκε ήδη',
      'not_found': 'Δεν βρέθηκε. Ίσως ακυρώθηκε.',
    };
    for (final entry in closing.entries) {
      testWidgets('a yes refused with ${entry.key} says why and leaves nothing to press', (tester) async {
        await bigPhone(tester);
        final f = fakeApi({
          'GET /v1/asks/a1': askJson,
          'POST /v1/asks/a1/accept': Fail(409, entry.key),
        });
        await tester.pumpWidget(app(AskScreen(api: f.api, askId: 'a1', mapBuilder: fakeMap)));
        await tester.pumpAndSettle();
        await tester.tap(find.text(yes));
        await tester.pumpAndSettle();
        expect(find.textContaining(entry.value), findsWidgets);
        expect(find.text(yes), findsNothing);
        expect(find.text(no), findsNothing);
      });
    }

    testWidgets('an ask that is over when opened says so, with no retry', (tester) async {
      await bigPhone(tester);
      // What the server answers for an expired ask's GET.
      final f = fakeApi({'GET /v1/asks/a1': const Fail(404, 'not_found')});
      await tester.pumpWidget(app(AskScreen(api: f.api, askId: 'a1', mapBuilder: fakeMap)));
      await tester.pumpAndSettle();
      expect(find.textContaining('Δεν βρέθηκε. Ίσως ακυρώθηκε.'), findsOneWidget);
      expect(find.text('Ξανά'), findsNothing);
    });

    testWidgets('an ask that failed to load for another reason can be retried', (tester) async {
      await bigPhone(tester);
      final f = fakeApi({'GET /v1/asks/a1': const Fail(500, 'internal')});
      await tester.pumpWidget(app(AskScreen(api: f.api, askId: 'a1', mapBuilder: fakeMap)));
      await tester.pumpAndSettle();
      expect(find.text('Ξανά'), findsOneWidget);
    });

    testWidgets('a yes that failed for another reason can be tried again', (tester) async {
      await bigPhone(tester);
      final f = fakeApi({
        'GET /v1/asks/a1': askJson,
        'POST /v1/asks/a1/accept': const Fail(500, 'internal'),
      });
      await tester.pumpWidget(app(AskScreen(api: f.api, askId: 'a1', mapBuilder: fakeMap)));
      await tester.pumpAndSettle();
      await tester.tap(find.text(yes));
      await tester.pumpAndSettle();
      expect(find.textContaining('Κάτι πήγε στραβά'), findsWidgets);
      expect(find.text(yes), findsOneWidget);
    });

    testWidgets('a no refused because the ask closed leaves nothing to press', (tester) async {
      await bigPhone(tester);
      final f = fakeApi({
        'GET /v1/asks/a1': askJson,
        'POST /v1/asks/a1/decline': const Fail(409, 'ask_closed'),
      });
      await tester.pumpWidget(app(AskScreen(api: f.api, askId: 'a1', mapBuilder: fakeMap)));
      await tester.pumpAndSettle();
      await tester.tap(find.text(no));
      await tester.pumpAndSettle();
      expect(find.textContaining('Η ερώτηση έκλεισε'), findsWidgets);
      expect(find.text(yes), findsNothing);
      expect(find.text(no), findsNothing);
    });

    testWidgets('a no sends the decline and closes the screen', (tester) async {
      await bigPhone(tester);
      final navigator = GlobalKey<NavigatorState>();
      final f = fakeApi({
        'GET /v1/asks/a1': askJson,
        'POST /v1/asks/a1/decline': const NoContent(),
      });
      await tester.pumpWidget(MaterialApp(
        theme: carpoolTheme(),
        navigatorKey: navigator,
        home: const Scaffold(body: Text('home')),
      ));
      navigator.currentState!.push(MaterialPageRoute<void>(
        builder: (_) => AskScreen(api: f.api, askId: 'a1', mapBuilder: fakeMap),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.text(no));
      await tester.pumpAndSettle();
      expect(f.calls, contains('POST /v1/asks/a1/decline'));
      expect(find.text('home'), findsOneWidget);
    });
  });

  group('«Ξανά» on a past ride', () {
    Future<({List<String> calls})> tapAgain(WidgetTester tester, Object again) async {
      await bigPhone(tester);
      final f = fakeApi(home(again: again));
      await tester.pumpWidget(app(HomeScreen(api: f.api, mapBuilder: fakeMap, onOpenTrip: (_) {})));
      await tester.pumpAndSettle();
      await scrollTo(tester, find.text('Ξανά'));
      await tester.tap(find.text('Ξανά'));
      await tester.pumpAndSettle();
      return (calls: f.calls);
    }

    testWidgets('asks the same driver and says so', (tester) async {
      final r = await tapAgain(tester, {'request_id': 'req2', 'ask_id': 'ask2', 'asking': true});
      expect(r.calls, contains('POST /v1/bookings/b9/again'));
      expect(find.text('Ζητήθηκε από τον οδηγό'), findsOneWidget);
    });

    testWidgets('says there is no next ride when nobody was asked', (tester) async {
      await tapAgain(tester, {'request_id': 'req2', 'asking': false});
      expect(find.text('Δεν υπάρχει επόμενη διαδρομή με ελεύθερη θέση'), findsOneWidget);
    });

    testWidgets('says there is no next ride when there is nothing to repeat', (tester) async {
      await tapAgain(tester, const Fail(409, 'nothing_to_repeat'));
      expect(find.text('Δεν υπάρχει επόμενη διαδρομή με ελεύθερη θέση'), findsOneWidget);
    });

    testWidgets('any other failure says so', (tester) async {
      await tapAgain(tester, const Fail(500, 'internal'));
      expect(find.textContaining('Κάτι πήγε στραβά'), findsOneWidget);
    });

    testWidgets('a second tap while the first is out sends nothing more', (tester) async {
      await bigPhone(tester);
      final hold = Completer<void>();
      final f = fakeApi(
        home(again: {'request_id': 'req2', 'asking': true}),
        holds: {'POST /v1/bookings/b9/again': hold},
      );
      await tester.pumpWidget(app(HomeScreen(api: f.api, mapBuilder: fakeMap, onOpenTrip: (_) {})));
      await tester.pumpAndSettle();
      await scrollTo(tester, find.text('Ξανά'));
      await tester.tap(find.text('Ξανά'));
      await tester.pump();
      await tester.tap(find.text('Ξανά'), warnIfMissed: false);
      await tester.pump();
      hold.complete();
      await tester.pumpAndSettle();
      expect(f.calls.where((c) => c == 'POST /v1/bookings/b9/again'), hasLength(1));
    });

    testWidgets('tapping the ride itself still opens its trip', (tester) async {
      await bigPhone(tester);
      String? opened;
      final f = fakeApi(home(again: {'request_id': 'r', 'asking': true}));
      await tester.pumpWidget(app(HomeScreen(api: f.api, mapBuilder: fakeMap, onOpenTrip: (id) => opened = id)));
      await tester.pumpAndSettle();
      await scrollTo(tester, find.text('Αλεξανδρούπολη → Φέρες'));
      await tester.tap(find.text('Αλεξανδρούπολη → Φέρες'));
      expect(opened, 'occ9');
      expect(f.calls, isNot(contains('POST /v1/bookings/b9/again')));
    });
  });

  group('a request that left the open list', () {
    Map<String, Object?> request() => {
          'id': 'r1', 'origin_label': 'Αλεξανδρούπολη', 'destination_label': 'Φέρες',
          'window_start': '2026-07-30T04:30:00Z', 'window_end': '2026-07-30T05:00:00Z',
          'seats': 1, 'status': 'open', 'drivers_asked': 2, 'asking_now': true,
        };
    Map<String, Object?> trip(String day) => {
          'id': 'occ$day', 'role': 'passenger', 'depart_earliest': '2026-07-${day}T04:40:00Z',
          'depart_latest': '2026-07-${day}T05:10:00Z', 'status': 'scheduled', 'route_km': 17.0,
          'origin_label': 'Αλεξανδρούπολη', 'destination_label': 'Φέρες', 'price_eur': 3.5,
          'seats_free': 2,
        };

    Future<Map<String, Object>> open(WidgetTester tester) async {
      await bigPhone(tester);
      final routes = <String, Object>{
        'GET /v1/requests/mine': {'requests': [request()]},
        'GET /v1/trips/upcoming': {'trips': <Object>[]},
      };
      final f = fakeApi(routes);
      await tester.pumpWidget(app(RequestScreen(api: f.api, requestId: 'r1')));
      await tester.pumpAndSettle();
      routes['GET /v1/requests/mine'] = {'requests': <Object>[]};
      return routes;
    }

    testWidgets('does not offer another day\'s trip on the same road as its match', (tester) async {
      final routes = await open(tester);
      routes['GET /v1/trips/upcoming'] = {'trips': [trip('31')]};
      await tester.pump(const Duration(seconds: 16));
      await tester.pumpAndSettle();
      expect(find.text('Αυτό το αίτημα δεν είναι πια ανοιχτό.'), findsOneWidget);
      expect(find.text('Άνοιξε τη διαδρομή'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a trip in its window is the match, and stays so on the next poll', (tester) async {
      final routes = await open(tester);
      routes['GET /v1/trips/upcoming'] = {'trips': [trip('30')]};
      await tester.pump(const Duration(seconds: 16));
      await tester.pumpAndSettle();
      expect(find.text('Άνοιξε τη διαδρομή'), findsOneWidget);
      await tester.pump(const Duration(seconds: 16));
      await tester.pumpAndSettle();
      expect(find.text('Άνοιξε τη διαδρομή'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
  });
}
