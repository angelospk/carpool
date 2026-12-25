// Step 2.9: «Διαδρομές μου» holds what is ahead, what waits and what is
// done. A ride is completed with «Ολοκληρώσαμε»; «Ξανά» makes a new,
// separate request.

import 'package:carpool/core/athens_time.dart';
import 'package:carpool/ui/journeys_screen.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fonts.dart';
import 'harness.dart';

Map<String, Object?> pastRide(String status) => {
      'id': 'occ9', 'booking_id': 'b9', 'role': 'passenger',
      'depart_earliest': '2026-07-28T04:30:00Z', 'depart_latest': '2026-07-28T05:00:00Z',
      'status': status, 'route_km': 17.0, 'origin_label': 'Αλεξανδρούπολη',
      'destination_label': 'Φέρες', 'price_eur': 3.5, 'seats_free': 2, 'seats': 1,
      'driver_name': 'Νίκος',
    };

const upcoming = {
  'id': 'occ1', 'role': 'driver', 'depart_earliest': '2026-07-30T04:30:00Z',
  'depart_latest': '2026-07-30T05:00:00Z', 'status': 'scheduled', 'route_km': 17.0,
  'origin_label': 'Κομοτηνή', 'destination_label': 'Ξάνθη', 'price_eur': 3.5, 'seats_free': 2,
};

const newRequest = {
  'id': 'req2', 'origin_label': 'Αλεξανδρούπολη', 'destination_label': 'Φέρες',
  'window_start': '2026-08-04T04:30:00Z', 'window_end': '2026-08-04T05:00:00Z',
  'seats': 1, 'status': 'open', 'drivers_asked': 1, 'asking_now': true,
};

void main() {
  setUpAll(() async {
    initAthensTime();
    await loadAppFonts();
  });

  testWidgets('completedRideCanBeRequestedAgain', (tester) async {
    await phoneOf(tester, 390);
    final routes = <String, Object>{
      'GET /v1/trips/upcoming': {'trips': [upcoming]},
      'GET /v1/requests/mine': {'requests': <Object>[]},
      'GET /v1/trips/past': {'trips': [pastRide('scheduled')]},
      'POST /v1/trips/occ9/confirm': const NoContent(),
      'POST /v1/bookings/b9/again': {'request_id': 'req2', 'ask_id': 'ask2', 'asking': true},
    };
    final f = fakeApi(routes);
    await tester.pumpWidget(scaledApp(JourneysScreen(api: f.api, onOpenTrip: (_) {}, onOpenRequest: (_) {})));
    await tester.pumpAndSettle();

    expect(find.text('Διαδρομές'), findsOneWidget);
    expect(find.text('Ξάνθη'), findsOneWidget, reason: 'the sign says the place');
    expect(find.text('Έγιναν'), findsOneWidget);
    expect(find.text('Οι αγγελίες μου'), findsOneWidget);
    expect(find.text('Ξανά'), findsNothing, reason: 'not until the ride is completed');

    // This passenger says it happened; the driver already had.
    routes['GET /v1/trips/past'] = {'trips': [pastRide('completed')]};
    await tester.tap(find.text('Ολοκληρώσαμε'));
    await tester.pumpAndSettle();
    expect(f.calls, contains('POST /v1/trips/occ9/confirm'));
    expect(find.text('Φέρες, 28 Ιουλίου'), findsOneWidget);
    expect(find.text('Οδηγός: Νίκος'), findsOneWidget);

    // «Ξανά» makes a new request; the old ride stays as it was.
    routes['GET /v1/requests/mine'] = {'requests': [newRequest]};
    await tester.tap(find.text('Ξανά'));
    await tester.pumpAndSettle();
    expect(f.calls.where((c) => c == 'POST /v1/bookings/b9/again'), hasLength(1));
    expect(find.text('Ζητήθηκε από τον οδηγό'), findsOneWidget);
    expect(find.text('Περιμένουν απάντηση'), findsOneWidget);
    expect(find.text('Φέρες, Τρί 4/8 07:30'), findsOneWidget);
    expect(find.text('Ένας οδηγός'), findsOneWidget);
  });

  testWidgets('the waiting row says how many drivers and until when', (tester) async {
    await phoneOf(tester, 390);
    final f = fakeApi({
      'GET /v1/trips/upcoming': {'trips': <Object>[]},
      'GET /v1/requests/mine': {
        'requests': [
          {...newRequest, 'drivers_asked': 2, 'ask_expires_at': '2026-07-30T14:39:00Z'},
        ],
      },
      'GET /v1/trips/past': {'trips': <Object>[]},
    });
    await tester.pumpWidget(scaledApp(JourneysScreen(api: f.api)));
    await tester.pumpAndSettle();
    expect(find.text('Δύο οδηγοί, έως 17:39'), findsOneWidget);
  });

  testWidgets('a list that did not load says so instead of looking empty', (tester) async {
    await phoneOf(tester, 390);
    final f = fakeApi({
      'GET /v1/trips/upcoming': const Fail(500, 'internal'),
      'GET /v1/requests/mine': {'requests': <Object>[]},
      'GET /v1/trips/past': {'trips': <Object>[]},
    });
    await tester.pumpWidget(scaledApp(JourneysScreen(api: f.api)));
    await tester.pumpAndSettle();
    expect(find.text('Δεν φόρτωσε.'), findsOneWidget);
    expect(find.text('Δεν έχεις διαδρομές ακόμα.'), findsNothing);
  });

  for (final width in [320.0, 390.0, 430.0]) {
    for (final scale in [1.0, 1.5]) {
      testWidgets('no overflow at $width px, text ×$scale', (tester) async {
        await phoneOf(tester, width);
        final f = fakeApi({
          'GET /v1/trips/upcoming': {'trips': [upcoming]},
          'GET /v1/requests/mine': {'requests': [newRequest]},
          'GET /v1/trips/past': {'trips': [pastRide('scheduled'), pastRide('completed'), pastRide('cancelled')]},
        });
        await tester.pumpWidget(scaledApp(JourneysScreen(api: f.api), scale: scale));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });
    }
  }
}
