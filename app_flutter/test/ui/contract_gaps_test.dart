import 'package:carpool/core/athens_time.dart';
import 'package:carpool/ui/ask_screen.dart';
import 'package:carpool/ui/home_screen.dart';
import 'package:carpool/ui/journeys_screen.dart';
import 'package:carpool/ui/request_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'harness.dart';

void main() {
  setUpAll(initAthensTime);

  testWidgets('Home shows recent_routes, opens prefilled Search and supports Ξανά', (tester) async {
    await phoneOf(tester, 390);
    holdClock(DateTime.utc(2026, 7, 30, 6, 0));

    final server = fakeApi({
      'GET /v1/home': {
        'server_time': '2026-07-30T09:00:00+03:00',
        'user': {'id': 'u1', 'name': 'Γιώργος'},
        'next_trip': null,
        'pending_actions': [],
        'open_request': null,
        'recent_routes': [
          {
            'booking_id': 'b-1',
            'origin_label': 'Αλεξανδρούπολη',
            'destination_label': 'Φέρες',
            'origin_lon': 25.8743,
            'origin_lat': 40.8476,
            'destination_lon': 26.1717,
            'destination_lat': 40.8975,
            'driver_name': 'Νίκος',
            'last_depart': '2026-07-29T07:30:00+03:00',
          },
        ],
      },
      'POST /v1/bookings/b-1/again': {'request_id': 'r-2', 'asking': true},
    });

    await tester.pumpWidget(scaledApp(HomeScreen(api: server.api, mapBuilder: fakeMap)));
    await tester.pumpAndSettle();

    expect(find.textContaining(' → '), findsWidgets);
    expect(find.text('Αλεξανδρούπολη → Φέρες'), findsOneWidget);
    expect(find.text('Νίκος'), findsOneWidget);

    await tester.tap(find.text('Ξανά'));
    await tester.pumpAndSettle();
    expect(server.calls, contains('POST /v1/bookings/b-1/again'));

    await tester.tap(find.text('Αλεξανδρούπολη → Φέρες'));
    await tester.pumpAndSettle();
    expect(find.text('Αλεξανδρούπολη'), findsOneWidget);
    expect(find.text('Φέρες'), findsOneWidget);
    expect(find.text('Δες επιλογές'), findsOneWidget);
  });

  testWidgets('Request waiting shows when the asked driver leaves, not who', (tester) async {
    await phoneOf(tester, 390);
    holdClock(DateTime.utc(2026, 7, 30, 6, 0));

    final askingServer = fakeApi({
      'GET /v1/requests/r-ask': {
        'id': 'r-ask',
        'status': 'asking',
        'origin_label': 'Αλεξανδρούπολη',
        'destination_label': 'Φέρες',
        'origin_lon': 25.8743,
        'origin_lat': 40.8476,
        'destination_lon': 26.1717,
        'destination_lat': 40.8975,
        'window_start': '2026-07-30T10:00:00+03:00',
        'window_end': '2026-07-30T12:00:00+03:00',
        'seats': 1,
        'ask_expires_at': '2026-07-30T09:25:00+03:00',
        'driver_name': 'Νίκος',
        'depart_earliest': '2026-07-30T10:15:00+03:00',
        'booking_id': null,
        'occurrence_id': null,
        'server_time': '2026-07-30T09:00:00+03:00',
        'asked': [
          {'status': 'pending', 'depart_at': '2026-07-30T10:15:00+03:00'},
        ],
      },
    });

    await tester.pumpWidget(scaledApp(RequestScreen(api: askingServer.api, requestId: 'r-ask')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('Ρωτήσαμε έναν οδηγό'), findsOneWidget);
    expect(find.text('10:15'), findsOneWidget, reason: 'the light of the driver asked');
    expect(find.textContaining('Νίκος'), findsNothing, reason: 'names show once both agree');
  });

  testWidgets('Expired request Ψάξε ξανά keeps origin and destination coordinates', (tester) async {
    await phoneOf(tester, 390);
    holdClock(DateTime.utc(2026, 7, 30, 6, 0));

    final expiredServer = fakeApi({
      'GET /v1/requests/r-exp': {
        'id': 'r-exp',
        'status': 'expired',
        'origin_label': 'Αλεξανδρούπολη',
        'destination_label': 'Φέρες',
        'origin_lon': 25.8743,
        'origin_lat': 40.8476,
        'destination_lon': 26.1717,
        'destination_lat': 40.8975,
        'window_start': '2026-07-30T10:00:00+03:00',
        'window_end': '2026-07-30T12:00:00+03:00',
        'seats': 1,
        'ask_expires_at': null,
        'driver_name': null,
        'depart_earliest': null,
        'booking_id': null,
        'occurrence_id': null,
        'server_time': '2026-07-30T13:00:00+03:00',
      },
      'POST /v1/requests': {'request_id': 'r-new'},
    });

    await tester.pumpWidget(scaledApp(RequestScreen(api: expiredServer.api, requestId: 'r-exp')));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Ψάξε ξανά'));
    await tester.pumpAndSettle();

    // Coordinates preserved -> CTA is immediately enabled and submits the same places.
    await tester.tap(find.text('Δες επιλογές'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ζήτησε θέση'));
    await tester.pumpAndSettle();
    final sent = expiredServer.bodies['POST /v1/requests'] as Map<String, dynamic>?;
    expect(sent, isNotNull);
    expect((sent!['origin_lon'] as num).toDouble(), closeTo(25.8743, 0.0001));
    expect((sent['origin_lat'] as num).toDouble(), closeTo(40.8476, 0.0001));
    expect((sent['destination_lon'] as num).toDouble(), closeTo(26.1717, 0.0001));
    expect((sent['destination_lat'] as num).toDouble(), closeTo(40.8975, 0.0001));
  });

  testWidgets('AskScreen draws pickup pin and per-ask pickup_at time', (tester) async {
    await phoneOf(tester, 390);
    holdClock(DateTime.utc(2026, 7, 30, 6, 0));

    final server = fakeApi({
      'GET /v1/asks/ask-1': {
        'id': 'ask-1',
        'occurrence_id': 'occ-1',
        'passenger_name': 'Ελένη',
        'passenger_rating': 4.8,
        'passenger_rating_count': 4,
        'origin_label': 'Λιμάνι',
        'destination_label': 'Φέρες',
        'detour_min': 3.0,
        'detour_km': 2.0,
        'price_eur': 2.5,
        'seats': 1,
        'window_start': '2026-07-30T07:00:00+03:00',
        'window_end': '2026-07-30T08:00:00+03:00',
        'depart_earliest': '2026-07-30T07:30:00+03:00',
        'expires_at': '2026-07-30T09:20:00+03:00',
        'pickup_lon': 25.8743,
        'pickup_lat': 40.8476,
        'pickup_at': '2026-07-30T07:42:00+03:00',
      },
      'GET /v1/trips/occ-1': Fail(404, 'not_found'),
    });

    await tester.pumpWidget(scaledApp(AskScreen(api: server.api, askId: 'ask-1', mapBuilder: fakeMap)));
    await tester.pumpAndSettle();

    expect(find.text('pins:pickup lines:'), findsOneWidget);
    expect(find.text('07:42'), findsOneWidget);
  });

  testWidgets('JourneysScreen disables completion button when confirmed_by_me is true', (tester) async {
    await phoneOf(tester, 390);
    holdClock(DateTime.utc(2026, 7, 30, 12, 0));

    final server = fakeApi({
      'GET /v1/trips/upcoming': {'trips': []},
      'GET /v1/requests/mine': {'requests': []},
      'GET /v1/trips/past': {
        'trips': [
          {
            'id': 'occ-confirmed',
            'booking_id': 'b-confirmed',
            'role': 'passenger',
            'depart_earliest': '2026-07-29T07:30:00+03:00',
            'depart_latest': '2026-07-29T08:00:00+03:00',
            'status': 'scheduled',
            'route_km': 25.0,
            'origin_label': 'Αλεξανδρούπολη',
            'destination_label': 'Φέρες',
            'price_eur': 2.5,
            'seats_free': 2,
            'seats': 1,
            'driver_name': 'Νίκος',
            'confirmed_by_me': true,
          },
          {
            'id': 'occ-pending',
            'booking_id': 'b-pending',
            'role': 'passenger',
            'depart_earliest': '2026-07-28T07:30:00+03:00',
            'depart_latest': '2026-07-28T08:00:00+03:00',
            'status': 'scheduled',
            'route_km': 25.0,
            'origin_label': 'Κομοτηνή',
            'destination_label': 'Ξάνθη',
            'price_eur': 3.0,
            'seats_free': 1,
            'seats': 1,
            'driver_name': 'Μαρία',
            'confirmed_by_me': false,
          },
        ],
      },
    });

    await tester.pumpWidget(scaledApp(JourneysScreen(api: server.api)));
    await tester.pumpAndSettle();

    expect(find.text('Επιβεβαίωσες'), findsOneWidget);
    expect(find.text('Ολοκληρώσαμε'), findsOneWidget);
    final disabledBtn = tester.widget<OutlinedButton>(
      find.ancestor(of: find.text('Επιβεβαίωσες'), matching: find.byType(OutlinedButton)),
    );
    expect(disabledBtn.onPressed, isNull);
  });
}
