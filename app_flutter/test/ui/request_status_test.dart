import 'dart:async';

import 'package:carpool/core/athens_time.dart';
import 'package:carpool/ui/request_screen.dart';
import 'package:carpool/ui/theme.dart';
import 'package:carpool/ui/trip_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'harness.dart';

const statusKey = 'GET /v1/requests/r1';

Map<String, Object?> status(
  String state, {
  String? bookingId,
  String? occurrenceId,
  String? askExpiresAt,
}) =>
    {
      'id': 'r1',
      'status': state,
      'origin_label': 'Αλεξανδρούπολη',
      'destination_label': 'Φέρες',
      'window_start': '2026-07-30T04:30:00Z',
      'window_end': '2026-07-30T05:00:00Z',
      'seats': 1,
      'ask_expires_at': askExpiresAt,
      'booking_id': bookingId,
      'occurrence_id': occurrenceId,
      'server_time': '2026-07-30T04:00:00Z',
    };

Map<String, Object?> similarTrip(String id) => {
      'id': id, 'role': 'passenger', 'depart_earliest': '2026-07-30T04:40:00Z',
      'depart_latest': '2026-07-30T05:10:00Z', 'status': 'scheduled', 'route_km': 17.0,
      'origin_label': 'Αλεξανδρούπολη', 'destination_label': 'Φέρες', 'price_eur': 3.5,
      'seats_free': 2,
    };

Future<void> lifecycle(WidgetTester tester, AppLifecycleState state) async {
  // The test binding insists on legal transitions: resumed → inactive → hidden → paused.
  const down = [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused];
  const up = [AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed];
  for (final s in state == AppLifecycleState.paused ? down : up) {
    tester.binding.handleAppLifecycleStateChanged(s);
  }
  await tester.pump();
}

Future<List<String>> open(WidgetTester tester, Map<String, Object> routes) async {
  await bigPhone(tester);
  final f = fakeApi(routes);
  await tester.pumpWidget(MaterialApp(theme: carpoolTheme(), home: RequestScreen(api: f.api, requestId: 'r1')));
  await tester.pumpAndSettle();
  return f.calls;
}

Future<String> openedTrip(WidgetTester tester) async {
  expect(find.text('Έχεις θέση'), findsOneWidget);
  await tester.tap(find.text('Δες το ταξίδι'));
  await tester.pumpAndSettle();
  return tester.widget<TripScreen>(find.byType(TripScreen)).tripId;
}

void main() {
  setUpAll(initAthensTime);

  testWidgets('acceptedBeforeFirstRefreshOpensExactTrip', (tester) async {
    await open(tester, {statusKey: status('matched', bookingId: 'b1', occurrenceId: 'occ7')});
    expect(await openedTrip(tester), 'occ7');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('twoSimilarTripsOpensTheReturnedOne', (tester) async {
    // Two near-identical trips on the same road and window: only the id the
    // server returned says which one is this request's.
    final calls = await open(tester, {
      statusKey: status('matched', bookingId: 'b2', occurrenceId: 'occ2'),
      'GET /v1/trips/upcoming': {'trips': [similarTrip('occ1'), similarTrip('occ2')]},
    });
    expect(await openedTrip(tester), 'occ2');
    expect(calls, isNot(contains('GET /v1/trips/upcoming')));
    expect(calls, isNot(contains('GET /v1/requests/mine')));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('expiredShowsExpiredState', (tester) async {
    await open(tester, {statusKey: status('expired')});
    expect(find.text('Δεν βρέθηκε θέση'), findsOneWidget);
    expect(find.text('Ψάξε ξανά'), findsOneWidget);
    expect(find.byType(TripScreen), findsNothing);
    expect(find.text('Ακύρωσε το αίτημα'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('cancelledShowsCancelledState', (tester) async {
    await open(tester, {statusKey: status('cancelled')});
    expect(find.text('Το αίτημα ακυρώθηκε.'), findsOneWidget);
    expect(find.byType(TripScreen), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('failedPollKeepsLastState', (tester) async {
    final routes = <String, Object>{
      statusKey: status('asking', askExpiresAt: '2026-07-30T04:05:00Z'),
    };
    await open(tester, routes);
    expect(find.text('Ρωτήσαμε έναν οδηγό'), findsOneWidget);
    for (final failure in [const Fail(500, 'internal'), const Fail(404, 'not_found')]) {
      routes[statusKey] = failure;
      await tester.pump(const Duration(seconds: 16));
      await tester.pumpAndSettle();
      expect(find.text('Ρωτήσαμε έναν οδηγό'), findsOneWidget);
      expect(find.text('Δεν φόρτωσε το αίτημά σου.'), findsNothing);
      expect(find.text('Αλεξανδρούπολη → Φέρες'), findsOneWidget);
    }
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('pollingStopsWhenBackgrounded', (tester) async {
    final routes = <String, Object>{statusKey: status('open')};
    final calls = await open(tester, routes);
    int polls() => calls.where((c) => c == statusKey).length;
    expect(polls(), 1);
    await tester.pump(const Duration(seconds: 16));
    expect(polls(), 2);

    await lifecycle(tester, AppLifecycleState.paused);
    await tester.pump(const Duration(seconds: 60));
    expect(polls(), 2);

    // Coming back reads once straight away, then resumes the rhythm.
    await lifecycle(tester, AppLifecycleState.resumed);
    await tester.pump();
    expect(polls(), 3);
    await tester.pump(const Duration(seconds: 16));
    expect(polls(), 4);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('nullLabelsShowFallbackEndpoints', (tester) async {
    final body = status('open')..['origin_label'] = null..['destination_label'] = null;
    await open(tester, {statusKey: body});
    expect(find.text('Σημείο παραλαβής → Προορισμός'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  Future<void> cover(WidgetTester tester) async {
    Navigator.of(tester.element(find.byType(RequestScreen))).push(
      MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('cover'))),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('lateMatchWhileCoveredWaitsForReturn', (tester) async {
    await bigPhone(tester);
    final routes = <String, Object>{statusKey: status('asking')};
    final holds = <String, Completer<void>>{};
    final f = fakeApi(routes, holds: holds);
    int polls() => f.calls.where((c) => c == statusKey).length;
    await tester.pumpWidget(
        MaterialApp(theme: carpoolTheme(), home: RequestScreen(api: f.api, requestId: 'r1')));
    await tester.pumpAndSettle();
    expect(polls(), 1);

    // A poll goes out, and while it is out another screen covers this one.
    final gate = Completer<void>();
    holds[statusKey] = gate;
    routes[statusKey] = status('matched', bookingId: 'b1', occurrenceId: 'occ7');
    await tester.pump(const Duration(seconds: 16));
    expect(polls(), 2);
    await cover(tester);
    gate.complete();
    holds.clear();
    await tester.pumpAndSettle();
    expect(find.byType(TripScreen), findsNothing);
    expect(find.text('cover'), findsOneWidget);

    // Covered, it does not poll either.
    await tester.pump(const Duration(seconds: 60));
    expect(polls(), 2);

    // Back on top: one read, and the trip the server named.
    Navigator.of(tester.element(find.text('cover'))).pop();
    await tester.pumpAndSettle();
    expect(polls(), 3);
    expect(await openedTrip(tester), 'occ7');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('pollingResumesWhenReturnReadIsNotMatched', (tester) async {
    await bigPhone(tester);
    final routes = <String, Object>{statusKey: status('asking')};
    final holds = <String, Completer<void>>{};
    final f = fakeApi(routes, holds: holds);
    int polls() => f.calls.where((c) => c == statusKey).length;
    await tester.pumpWidget(
        MaterialApp(theme: carpoolTheme(), home: RequestScreen(api: f.api, requestId: 'r1')));
    await tester.pumpAndSettle();

    // A match lands while covered.
    final gate = Completer<void>();
    holds[statusKey] = gate;
    routes[statusKey] = status('matched', bookingId: 'b1', occurrenceId: 'occ7');
    await tester.pump(const Duration(seconds: 16));
    await cover(tester);
    gate.complete();
    holds.clear();
    await tester.pumpAndSettle();
    expect(polls(), 2);

    // The return read fails: the screen keeps polling rather than going quiet.
    routes[statusKey] = const Fail(500, 'internal');
    Navigator.of(tester.element(find.text('cover'))).pop();
    await tester.pumpAndSettle();
    expect(polls(), 3);
    expect(find.byType(TripScreen), findsNothing);

    // The booking was cancelled and the request is asking again: still polled.
    routes[statusKey] = status('asking');
    await tester.pump(const Duration(seconds: 16));
    expect(polls(), 4);
    await tester.pump(const Duration(seconds: 16));
    expect(polls(), 5);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('lateMatchWhileBackgroundedWaitsForResume', (tester) async {
    await bigPhone(tester);
    final routes = <String, Object>{statusKey: status('asking')};
    final holds = <String, Completer<void>>{};
    final f = fakeApi(routes, holds: holds);
    int polls() => f.calls.where((c) => c == statusKey).length;
    await tester.pumpWidget(
        MaterialApp(theme: carpoolTheme(), home: RequestScreen(api: f.api, requestId: 'r1')));
    await tester.pumpAndSettle();

    final gate = Completer<void>();
    holds[statusKey] = gate;
    routes[statusKey] = status('matched', bookingId: 'b1', occurrenceId: 'occ7');
    await tester.pump(const Duration(seconds: 16));
    expect(polls(), 2);
    await lifecycle(tester, AppLifecycleState.paused);
    gate.complete();
    holds.clear();
    await tester.pumpAndSettle();
    expect(find.byType(TripScreen), findsNothing);

    await lifecycle(tester, AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(polls(), 3);
    expect(await openedTrip(tester), 'occ7');
    await tester.pumpWidget(const SizedBox());
  });
}
