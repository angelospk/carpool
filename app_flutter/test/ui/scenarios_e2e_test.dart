import 'package:carpool/ui/ask_screen.dart';
import 'package:carpool/ui/home_screen.dart';
import 'package:carpool/ui/journeys_screen.dart';
import 'package:carpool/ui/request_screen.dart';
import 'package:carpool/ui/road/widgets.dart';
import 'package:carpool/ui/search_screen.dart';
import 'package:carpool/ui/trip_screen.dart';
import 'package:carpool/core/athens_time.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../data/fixtures.dart';
import 'fonts.dart';
import 'harness.dart';

Map<String, Object?> scenarioStatus(
  String state, {
  String? bookingId,
  String? occurrenceId,
}) => {
  'id': 'r1',
  'status': state,
  'origin_label': 'Αλεξανδρούπολη',
  'destination_label': 'Φέρες',
  'origin_lon': 25.87,
  'origin_lat': 40.85,
  'destination_lon': 26.20,
  'destination_lat': 40.90,
  'window_start': '2026-12-14T05:15:00Z',
  'window_end': '2026-12-14T05:45:00Z',
  'seats': 1,
  'ask_expires_at': null,
  'driver_name': state == 'matched' ? 'Νίκος' : null,
  'depart_earliest': state == 'matched' ? '2026-12-14T05:30:00Z' : null,
  'booking_id': bookingId,
  'occurrence_id': occurrenceId,
  'server_time': '2026-12-13T19:00:00Z',
};

Map<String, Object?> scenarioHomeWithRecent() => {
  ...homeEmptyJson,
  'recent_routes': [
    {
      'booking_id': 'b-old',
      'origin_label': 'Αλεξανδρούπολη',
      'destination_label': 'Φέρες',
      'origin_lon': 25.87,
      'origin_lat': 40.85,
      'destination_lon': 26.20,
      'destination_lat': 40.90,
      'driver_name': 'Νίκος',
      'last_depart': '2026-12-12T05:30:00Z',
    },
  ],
};

Map<String, Object?> scenarioPastRide({required bool confirmed}) => {
  'id': 'occ9',
  'booking_id': 'b9',
  'role': 'passenger',
  'depart_earliest': '2026-12-12T05:30:00Z',
  'depart_latest': '2026-12-12T06:00:00Z',
  'status': 'scheduled',
  'route_km': 17.0,
  'origin_label': 'Αλεξανδρούπολη',
  'destination_label': 'Φέρες',
  'price_eur': 3.5,
  'seats_free': 2,
  'seats': 1,
  'driver_name': 'Νίκος',
  'confirmed_by_me': confirmed,
};

void main() {
  setUpAll(() async {
    initAthensTime();
    await loadAppFonts();
  });

  testWidgets('scenario A passenger goes from recent route to matched trip', (
    tester,
  ) async {
    holdClock(fixtureNow);
    await phoneOf(tester, 390);
    final routes = <String, Object>{
      'GET /v1/home': scenarioHomeWithRecent(),
      'POST /v1/requests': const {
        'request_id': 'r1',
        'asking': true,
        'ask_id': 'a1',
      },
      'GET /v1/requests/r1': scenarioStatus('asking'),
      'GET /v1/trips/occ1': tripJson,
      'GET /v1/trips/occ1/live': liveJson,
    };
    final f = fakeApi(routes);
    await tester.pumpWidget(
      scaledApp(HomeScreen(api: f.api, mapBuilder: fakeMap)),
    );
    await tester.pumpAndSettle();
    expect(find.text('Πού πας;'), findsOneWidget);
    expect(find.text('Αλεξανδρούπολη → Φέρες'), findsOneWidget);

    await tester.tap(find.text('Αλεξανδρούπολη → Φέρες'));
    await tester.pumpAndSettle();
    expect(find.byType(SearchScreen), findsOneWidget);
    await tester.tap(find.text('Δες επιλογές'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Πες μου όταν βγει'));
    await tester.pumpAndSettle();
    expect(f.bodies['POST /v1/requests'], isA<Map<String, dynamic>>());
    final requestBody = f.bodies['POST /v1/requests']! as Map<String, dynamic>;
    expect(requestBody['origin_lon'], 25.87);
    expect(requestBody['origin_lat'], 40.85);
    expect(requestBody['destination_lon'], 26.20);
    expect(requestBody['destination_lat'], 40.90);
    expect(find.byType(RequestScreen), findsOneWidget);
    expect(find.text('Ρωτήσαμε έναν οδηγό'), findsOneWidget);

    routes['GET /v1/requests/r1'] = scenarioStatus(
      'matched',
      bookingId: 'b1',
      occurrenceId: 'occ1',
    );
    await tester.pump(const Duration(seconds: 16));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Δες το ταξίδι'));
    await tester.pumpAndSettle();
    expect(find.byType(TripScreen), findsOneWidget);
    expect(find.text('Νίκος'), findsWidgets);
  });

  testWidgets('scenario B keeps a matched ticket visible while home is stale', (
    tester,
  ) async {
    holdClock(fixtureNow);
    await phoneOf(tester, 390);
    final routes = <String, Object>{'GET /v1/home': homeBookedJson};
    final f = fakeApi(routes);
    final key = GlobalKey<HomeScreenState>();
    await tester.pumpWidget(
      scaledApp(HomeScreen(key: key, api: f.api, mapBuilder: fakeMap)),
    );
    await tester.pumpAndSettle();
    expect(find.text('Έχεις θέση'), findsOneWidget);

    routes['GET /v1/home'] = const Fail(500, 'internal');
    await key.currentState!.refresh();
    await tester.pumpAndSettle();
    expect(find.text('Έχεις θέση'), findsOneWidget);
    expect(find.text('Δεν ενημερώθηκε'), findsOneWidget);
    expect(find.textContaining('Η θέση σου δεν χάθηκε'), findsOneWidget);

    routes['GET /v1/home'] = homeBookedJson;
    await tester.tap(find.text('Ξανά'));
    await tester.pumpAndSettle();
    expect(find.text('Δεν ενημερώθηκε'), findsNothing);
    expect(find.text('Έχεις θέση'), findsOneWidget);
  });

  testWidgets(
    'scenario C ask shows pickup facts and handles accept and refusals',
    (tester) async {
      holdClock(fixtureNow);
      await phoneOf(tester, 390);
      final detailedAsk = {
        ...askJson,
        'pickup_lon': 25.85,
        'pickup_lat': 40.85,
        'pickup_at': '2026-12-14T05:38:00Z',
      };
      final routes = <String, Object>{
        'GET /v1/asks/a1': detailedAsk,
        'GET /v1/trips/occ1': tripJson,
        'POST /v1/asks/a1/accept': const {'booking_id': 'b1'},
      };
      final f = fakeApi(routes);
      String? accepted;
      await tester.pumpWidget(
        scaledApp(
          AskScreen(
            api: f.api,
            askId: 'a1',
            mapBuilder: fakeMap,
            onAccepted: (id) => accepted = id,
          ),
          navigatorKey: GlobalKey<NavigatorState>(),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('map')), findsOneWidget);
      expect(
        tester.widget<Text>(find.byKey(const Key('map'))).data,
        contains('pins:pickup'),
      );
      expect(find.text('07:38'), findsOneWidget);
      expect(find.textContaining('4,8 από 12 κριτικές'), findsOneWidget);
      await tester.tap(find.text('Δέχομαι'));
      await tester.pumpAndSettle();
      expect(accepted, 'occ1');

      for (final refusal in ['no_seats', 'ask_expired']) {
        final refusalRoutes = <String, Object>{
          'GET /v1/asks/a1': detailedAsk,
          'GET /v1/trips/occ1': tripJson,
          'POST /v1/asks/a1/accept': Fail(409, refusal),
        };
        final refusalApi = fakeApi(refusalRoutes);
        await tester.pumpWidget(
          scaledApp(
            AskScreen(api: refusalApi.api, askId: 'a1', mapBuilder: fakeMap),
            navigatorKey: GlobalKey<NavigatorState>(),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Δέχομαι'));
        await tester.pumpAndSettle();
        expect(find.text('Δέχομαι'), findsNothing, reason: refusal);
        expect(
          find.textContaining(
            refusal == 'no_seats'
                ? 'Δεν υπάρχουν ελεύθερες θέσεις'
                : 'Η ερώτηση έληξε',
          ),
          findsWidgets,
        );
      }
    },
  );

  testWidgets(
    'scenario D retry preserves coordinates and history action state is exact',
    (tester) async {
      holdClock(fixtureNow);
      await phoneOf(tester, 390);
      final routes = <String, Object>{
        'GET /v1/requests/r1': scenarioStatus('expired'),
        'POST /v1/requests': const {
          'request_id': 'r2',
          'asking': true,
          'ask_id': 'a2',
        },
        'GET /v1/requests/r2': scenarioStatus('asking'),
      };
      final f = fakeApi(routes);
      await tester.pumpWidget(
        scaledApp(RequestScreen(api: f.api, requestId: 'r1')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Δεν βρέθηκε θέση'), findsOneWidget);
      await tester.tap(find.text('Ψάξε ξανά'));
      await tester.pumpAndSettle();
      expect(find.byType(SearchScreen), findsOneWidget);
      await tester.tap(find.text('Δες επιλογές'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Πες μου όταν βγει'));
      await tester.pumpAndSettle();
      final retry = f.bodies['POST /v1/requests']! as Map<String, dynamic>;
      expect(retry['origin_lon'], 25.87);
      expect(retry['origin_lat'], 40.85);
      expect(retry['destination_lon'], 26.20);
      expect(retry['destination_lat'], 40.90);

      Future<void> openHistory(bool confirmed) async {
        final historyRoutes = <String, Object>{
          'GET /v1/trips/upcoming': {'trips': <Object>[]},
          'GET /v1/requests/mine': {'requests': <Object>[]},
          'GET /v1/trips/past': {
            'trips': [scenarioPastRide(confirmed: confirmed)],
          },
        };
        final historyApi = fakeApi(historyRoutes);
        await tester.pumpWidget(
          scaledApp(
            JourneysScreen(api: historyApi.api),
            navigatorKey: GlobalKey<NavigatorState>(),
          ),
        );
        await tester.pumpAndSettle();
        final button = find.widgetWithText(
          RoadChip,
          confirmed ? 'Επιβεβαίωσες' : 'Ολοκληρώσαμε',
        );
        expect(button, findsOneWidget);
        expect(
          tester.widget<RoadChip>(button).onTap,
          confirmed ? isNull : isNotNull,
        );
      }

      await openHistory(true);
      await openHistory(false);
    },
  );
}
