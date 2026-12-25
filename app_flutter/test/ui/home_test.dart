// Step 2.3: the home screen reads GET /v1/home once per refresh, and a failed
// read never shows an empty booking.

import 'dart:async';
import 'dart:convert';

import 'package:carpool/core/athens_time.dart';
import 'package:carpool/data/api.dart';
import 'package:carpool/ui/home_screen.dart';
import 'package:carpool/ui/journeys_screen.dart';
import 'package:carpool/ui/meeting_point_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../data/fixtures.dart';
import 'fonts.dart';
import 'harness.dart';

const homeKey = 'GET /v1/home';
const tripId = '33333333-3333-4333-8333-333333333333';

int count(List<String> calls, String key) => calls.where((c) => c == key).length;

void main() {
  setUpAll(() async {
    initAthensTime();
    await loadAppFonts();
  });

  Future<({GlobalKey<HomeScreenState> key, List<String> calls, Map<String, Object> routes, Api api})> open(
    WidgetTester tester,
    Object home, {
    double width = 390,
    double scale = 1,
    void Function(String)? onOpenAsk,
    void Function(String)? onOpenRequest,
    RouteObserver<ModalRoute<void>>? routeObserver,
  }) async {
    holdClock(fixtureNow);
    await phoneOf(tester, width);
    final routes = <String, Object>{homeKey: home};
    final f = fakeApi(routes);
    final key = GlobalKey<HomeScreenState>();
    await tester.pumpWidget(scaledApp(
      HomeScreen(
        key: key,
        api: f.api,
        mapBuilder: fakeMap,
        routeObserver: routeObserver,
        onOpenAsk: onOpenAsk,
        onOpenRequest: onOpenRequest,
        onOpenTrip: (_) {},
        onSearch: () {},
        onPublish: () {},
      ),
      scale: scale,
      observers: routeObserver == null ? const [] : [routeObserver],
    ));
    await tester.pumpAndSettle();
    return (key: key, calls: f.calls, routes: routes, api: f.api);
  }

  Future<void> refresh(WidgetTester tester, GlobalKey<HomeScreenState> key) async {
    key.currentState!.refresh();
    await tester.pumpAndSettle();
  }

  testWidgets('homeRefreshMakesExactlyOneDataRequest', (tester) async {
    final h = await open(tester, homeBookedJson);
    expect(h.calls, [homeKey]);
    await refresh(tester, h.key);
    expect(h.calls, [homeKey, homeKey], reason: 'one read per refresh, nothing else');
    expect(find.byKey(const Key('map')), findsNothing, reason: 'no map until «Δες το σημείο»');
  });

  testWidgets('a booked seat shows the ticket, the meeting point and the way out', (tester) async {
    await open(tester, homeBookedJson);
    expect(find.text('Έχεις θέση'), findsOneWidget);
    expect(find.text('07:35'), findsOneWidget);
    expect(find.text('Λιμάνι'), findsOneWidget);
    expect(find.text('Αλεξανδρούπολη'), findsOneWidget);
    expect(find.text('Κομοτηνή'), findsOneWidget);
    expect(find.text('Μαρία'), findsOneWidget);
    expect(find.text('Toyota Yaris · Λευκό'), findsOneWidget);
    expect(find.text('2,37 €'), findsOneWidget);
    expect(find.text('Δες το σημείο'), findsOneWidget);
    expect(find.text('Μήνυμα'), findsOneWidget);
    expect(find.text('Ακύρωση'), findsOneWidget);
    expect(find.text('Θέλω θέση'), findsOneWidget);
    expect(find.text('Πού πας;'), findsNothing);
  });

  testWidgets('a driver card shows the next pickup time and calls it a pickup', (tester) async {
    final driverHome = {
      ...homeDriverAskingJson,
      'next_trip': {
        ...(homeDriverAskingJson['next_trip'] as Map),
        'pickup_at': '2026-12-14T07:35:00+02:00',
        'pickup_label': 'Αλεξανδρούπολη · Λιμάνι',
      },
    };
    await open(tester, driverHome);
    expect(find.text('07:35'), findsOneWidget);
    expect(find.text('07:30'), findsNothing);
    expect(find.textContaining('παραλαβή ·'), findsOneWidget);
    expect(find.textContaining('αναχώρηση ·'), findsNothing);
  });

  testWidgets('failure after success keeps the card, stale, with the time of the last update', (tester) async {
    final h = await open(tester, homeBookedJson);
    h.routes[homeKey] = const Fail(500, 'internal');
    await refresh(tester, h.key);
    expect(find.text('Έχεις θέση'), findsOneWidget);
    expect(find.text('Λιμάνι'), findsOneWidget);
    expect(find.text('Δεν ενημερώθηκε'), findsOneWidget);
    expect(find.text('Τελευταία ενημέρωση 21:00'), findsOneWidget);
    expect(find.textContaining('Η θέση σου δεν χάθηκε'), findsOneWidget);

    // «Ξανά» on the banner reads again, and a good answer clears the warning.
    h.routes[homeKey] = homeBookedJson;
    await tester.tap(find.text('Ξανά'));
    await tester.pumpAndSettle();
    expect(find.text('Δεν ενημερώθηκε'), findsNothing);
    expect(find.text('Έχεις θέση'), findsOneWidget);
  });

  testWidgets('an empty successful answer removes the old card', (tester) async {
    final h = await open(tester, homeBookedJson);
    h.routes[homeKey] = homeEmptyJson;
    await refresh(tester, h.key);
    expect(find.text('Έχεις θέση'), findsNothing);
    expect(find.text('Λιμάνι'), findsNothing);
    expect(find.text('Πού πας;'), findsOneWidget);
    expect(find.text('Θέλω θέση'), findsOneWidget);
    expect(find.text('Έχω θέση'), findsOneWidget);
  });

  testWidgets('a first failure says so and offers to try again', (tester) async {
    final h = await open(tester, const Fail(500, 'internal'));
    expect(find.text('Δεν ενημερώθηκε'), findsOneWidget);
    expect(find.text('Δοκίμασε ξανά'), findsOneWidget);
    expect(find.text('Πού πας;'), findsNothing, reason: 'a failure is not an empty day');

    h.routes[homeKey] = homeBookedJson;
    await tester.tap(find.text('Δοκίμασε ξανά'));
    await tester.pumpAndSettle();
    expect(find.text('Έχεις θέση'), findsOneWidget);
    expect(count(h.calls, homeKey), 2);
  });

  testWidgets('sign-out clears everything read for the account that left', (tester) async {
    final h = await open(tester, homeBookedJson);
    expect(find.text('Έχεις θέση'), findsOneWidget);
    await h.api.signOut();
    h.routes[homeKey] = const Fail(500, 'internal');
    await refresh(tester, h.key);
    expect(find.text('Έχεις θέση'), findsNothing);
    expect(find.text('Λιμάνι'), findsNothing);
    expect(find.text('Μαρία'), findsNothing);
    expect(find.text('Δοκίμασε ξανά'), findsOneWidget);
  });

  testWidgets('a driver with a passenger asking sees the ask and answers it', (tester) async {
    String? opened;
    await open(tester, homeDriverAskingJson, onOpenAsk: (id) => opened = id);
    expect(find.text('Γιώργος ζητά θέση'), findsOneWidget);
    expect(find.textContaining('απάντηση έως 21:25'), findsOneWidget);
    expect(find.text('Σου ζητούν θέση'), findsOneWidget);
    await tester.tap(find.text('Απάντησε').first);
    await tester.pumpAndSettle();
    expect(opened, '66666666-6666-4666-8666-666666666666');
  });

  testWidgets('a passenger waiting sees the request and opens it', (tester) async {
    String? opened;
    await open(tester, homeWaitingJson, onOpenRequest: (id) => opened = id);
    expect(find.text('Περιμένεις απάντηση'), findsOneWidget);
    expect(find.text('07:15–07:45'), findsOneWidget);
    await tester.tap(find.text('Δες το αίτημα'));
    await tester.pumpAndSettle();
    expect(opened, '11111111-1111-4111-8111-111111111111');
  });

  testWidgets('«Δες το σημείο» reads the trip and draws the map only then', (tester) async {
    final h = await open(tester, homeBookedJson);
    h.routes['GET /v1/trips/$tripId'] = {...tripJson, 'id': tripId};
    expect(h.calls, isNot(contains('GET /v1/trips/$tripId')));
    await tester.tap(find.text('Δες το σημείο'));
    await tester.pumpAndSettle();
    expect(find.byType(MeetingPointScreen), findsOneWidget);
    expect(h.calls, contains('GET /v1/trips/$tripId'));
    expect(tester.widget<Text>(find.byKey(const Key('map'))).data, contains('pins:pickup'));
  });

  testWidgets('history lives under «Διαδρομές μου», not on the home screen', (tester) async {
    final h = await open(tester, homeEmptyJson);
    expect(h.calls, isNot(contains('GET /v1/trips/past')));
    h.routes.addAll({
      'GET /v1/trips/upcoming': {'trips': <Object>[]},
      'GET /v1/requests/mine': {'requests': <Object>[]},
      'GET /v1/trips/past': {'trips': <Object>[]},
    });
    await tester.tap(find.text('Διαδρομές'));
    await tester.pumpAndSettle();
    expect(find.byType(JourneysScreen), findsOneWidget);
    expect(h.calls, contains('GET /v1/trips/past'));
  });

  testWidgets('a visit to another screen refreshes the tabs without rebuilding them', (tester) async {
    final observer = RouteObserver<ModalRoute<void>>();
    final h = await open(tester, homeBookedJson, routeObserver: observer);
    h.routes.addAll({
      'GET /v1/trips/upcoming': {'trips': <Object>[]},
      'GET /v1/requests/mine': {'requests': <Object>[]},
      'GET /v1/trips/past': {'trips': <Object>[]},
    });
    await tester.tap(find.text('Διαδρομές'));
    await tester.pumpAndSettle();
    expect(count(h.calls, 'GET /v1/trips/past'), 1);
    final state = tester.state(find.byType(JourneysScreen));
    await tester.tap(find.text('Αρχική'));
    await tester.pumpAndSettle();
    // Push and pop a screen from Home: what it changed may touch the tabs.
    h.routes['GET /v1/trips/$tripId'] = {...tripJson, 'id': tripId};
    await tester.tap(find.text('Δες το σημείο'));
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Διαδρομές'));
    await tester.pumpAndSettle();
    expect(
      count(h.calls, 'GET /v1/trips/past'),
      2,
      reason: 'returning to a stale tab must read it again',
    );
    expect(
      tester.state(find.byType(JourneysScreen)),
      same(state),
      reason: 'the tab stays alive instead of being rebuilt',
    );
  });

  testWidgets('cancelling a booked seat asks first, then frees it and reads again', (tester) async {
    final h = await open(tester, homeBookedJson);
    h.routes['DELETE /v1/bookings/22222222-2222-4222-8222-222222222222'] = const NoContent();
    await tester.ensureVisible(find.text('Ακύρωση'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ακύρωση'));
    await tester.pumpAndSettle();
    expect(find.text('Η θέση σου επιστρέφει και ο/η Μαρία θα ειδοποιηθεί.'), findsOneWidget);
    expect(h.calls, isNot(contains('DELETE /v1/bookings/22222222-2222-4222-8222-222222222222')));
    h.routes[homeKey] = homeEmptyJson;
    await tester.tap(find.descendant(of: find.byType(AlertDialog), matching: find.text('Δεν θα έρθω')));
    await tester.pumpAndSettle();
    expect(h.calls, contains('DELETE /v1/bookings/22222222-2222-4222-8222-222222222222'));
    expect(find.text('Πού πας;'), findsOneWidget);
  });

  testWidgets('an older answer landing late does not replace a newer one', (tester) async {
    holdClock(fixtureNow);
    await phoneOf(tester, 390);
    final first = Completer<void>();
    var reads = 0;
    Map<String, Object?> booked(String to) => {
          ...homeBookedJson,
          'next_trip': {...(homeBookedJson['next_trip'] as Map), 'destination_label': to},
        };
    final api = Api(
      baseUrl: 'http://api',
      tokens: MemoryTokenStore(access: 'a', refresh: 'r'),
      client: MockClient((req) async {
        reads++;
        final read = reads;
        if (read == 2) await first.future;
        final body = booked(switch (read) { 1 => 'Πρώτο', 2 => 'Παλιό', _ => 'Νέο' });
        return http.Response(jsonEncode(body), 200, headers: {'content-type': 'application/json; charset=utf-8'});
      }),
    );
    final key = GlobalKey<HomeScreenState>();
    await tester.pumpWidget(scaledApp(HomeScreen(key: key, api: api, mapBuilder: fakeMap)));
    await tester.pumpAndSettle();
    expect(find.text('Πρώτο'), findsOneWidget);
    key.currentState!.refresh(); // hangs
    await tester.pump();
    await refresh(tester, key); // answers at once
    expect(find.text('Νέο'), findsOneWidget);
    first.complete();
    await tester.pumpAndSettle();
    expect(find.text('Νέο'), findsOneWidget);
    expect(find.text('Παλιό'), findsNothing);
  });

  group('no overflow', () {
    final answers = <String, Object>{
      'empty': homeEmptyJson,
      'booked': homeBookedJson,
      'driver asked': homeDriverAskingJson,
      'waiting': homeWaitingJson,
      'first failure': const Fail(500, 'internal'),
    };
    for (final width in [320.0, 390.0, 430.0]) {
      for (final scale in [1.0, 1.5]) {
        testWidgets('home at $width px, text ×$scale', (tester) async {
          for (final entry in answers.entries) {
            final h = await open(tester, entry.value, width: width, scale: scale);
            expect(tester.takeException(), isNull, reason: entry.key);
            if (entry.key == 'booked') {
              h.routes[homeKey] = const Fail(500, 'internal');
              await refresh(tester, h.key);
              expect(find.text('Δεν ενημερώθηκε'), findsOneWidget);
              expect(tester.takeException(), isNull, reason: 'stale');
            }
            await tester.pumpWidget(const SizedBox());
          }
        });
      }
    }
  });

  testWidgets('a sign names a place; the month count only when the server sends one', (tester) async {
    await bigPhone(tester);
    final fake = fakeApi({
      'GET /v1/home': {
        'server_time': '2026-09-29T21:00:00+03:00',
        'user': {'id': 'u1', 'name': 'Άννα'},
        'next_trip': null, 'pending_actions': [], 'open_request': null, 'recent_routes': [],
      },
      'GET /v1/places/popular': {
        'places': [
          {'label': 'Κομοτηνή', 'lat': 41.1, 'lon': 25.4, 'km': 65, 'rides_last_month': 12},
          {'label': 'Θεσσαλονίκη', 'lat': 40.6, 'lon': 22.9, 'km': 340, 'rides_last_month': null},
        ],
      },
    });
    await tester.pumpWidget(scaledApp(HomeScreen(
      api: fake.api,
      locate: () async => (lat: 40.8491234, lon: 25.8743999),
    )));
    await tester.pumpAndSettle();

    expect(find.text('Κομοτηνή'), findsOneWidget);
    expect(find.text('Komotini'), findsOneWidget);
    expect(find.text('12 ταξίδια/μήνα'), findsOneWidget);
    // About a kilometre is enough for the signs: the exact spot stays on the phone.
    expect(fake.queries['GET /v1/places/popular'], 'lat=40.85&lon=25.87');
    expect(find.text('Θεσσαλονίκη'), findsOneWidget);
    expect(find.textContaining('ταξίδια/μήνα'), findsOneWidget);
  });
}
