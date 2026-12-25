// Step 2.7: the passenger's three screens. Ε2 waits (open → asking), Ε3 shows
// the confirmed seat once a driver says yes.

import 'package:carpool/core/athens_time.dart';
import 'package:carpool/ui/meeting_point_screen.dart';
import 'package:carpool/ui/request_screen.dart';
import 'package:carpool/ui/search_screen.dart';
import 'package:carpool/ui/trip_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../data/fixtures.dart';
import 'fonts.dart';
import 'harness.dart';

const statusKey = 'GET /v1/requests/r1';

Map<String, Object?> status(String state, {String? occurrenceId, String? askExpiresAt}) => {
      'id': 'r1',
      'status': state,
      'origin_label': 'Αλεξανδρούπολη',
      'destination_label': 'Φέρες',
      'window_start': '2026-07-30T04:30:00Z',
      'window_end': '2026-07-30T05:00:00Z',
      'seats': 1,
      'ask_expires_at': askExpiresAt,
      'booking_id': occurrenceId == null ? null : 'b1',
      'occurrence_id': occurrenceId,
      'server_time': '2026-07-30T04:00:00Z',
    };

void main() {
  setUpAll(() async {
    initAthensTime();
    await loadAppFonts();
  });

  testWidgets('passengerWaitsThenSeesConfirmedSeat', (tester) async {
    await phoneOf(tester, 390);
    final routes = <String, Object>{
      statusKey: status('open'),
      'GET /v1/trips/occ1': tripJson,
      'GET /v1/trips/occ1/live': liveJson,
    };
    final f = fakeApi(routes);
    await tester.pumpWidget(scaledApp(RequestScreen(api: f.api, requestId: 'r1')));
    await tester.pumpAndSettle();

    // open: nobody asked yet.
    expect(find.text('Ψάχνουμε θέση'), findsOneWidget);
    expect(find.text('Εντάξει'), findsOneWidget);
    expect(find.text('Ακύρωσε το αίτημα'), findsOneWidget);

    // asking: one driver was asked, with a time to answer by.
    routes[statusKey] = status('asking', askExpiresAt: '2026-07-30T04:05:00Z')
      ..['asked'] = [
        {'status': 'declined', 'depart_at': '2026-07-30T04:20:00Z'},
        {'status': 'pending', 'depart_at': '2026-07-30T04:30:00Z'},
      ];
    await tester.pump(const Duration(seconds: 16));
    await tester.pumpAndSettle();
    expect(find.text('Ρωτήσαμε έναν οδηγό'), findsOneWidget);
    expect(find.text('Απαντούν έως 07:05'), findsOneWidget);
    expect(find.text('Δεν μπορεί'), findsOneWidget);
    expect(find.text('07:30'), findsOneWidget);
    expect(find.text('Ακύρωσε το αίτημα'), findsOneWidget);
    expect(find.byType(TripScreen), findsNothing);

    // matched: the ticket says the seat is held, and opens the named trip.
    routes[statusKey] = status('matched', occurrenceId: 'occ1');
    await tester.pump(const Duration(seconds: 16));
    await tester.pumpAndSettle();
    expect(find.text('Έχεις θέση'), findsOneWidget);
    expect(find.text('Παραλαβή'), findsOneWidget);
    expect(find.text('07:38'), findsOneWidget);
    expect(find.byType(TripScreen), findsNothing);
    await tester.tap(find.text('Δες το ταξίδι'));
    await tester.pumpAndSettle();
    expect(find.byType(TripScreen), findsOneWidget);
    expect(find.text('Έχεις θέση!'), findsOneWidget);
    expect(find.text('Κλειδωμένη'), findsOneWidget);
    expect(find.text('Νίκος'), findsOneWidget);
    expect(find.text('Toyota Yaris · λευκό'), findsOneWidget);
    expect(find.text('ΕΒΡ 4521'), findsOneWidget);
    expect(find.text('Πλ. Δημαρχείου'), findsOneWidget);
    expect(find.text('07:38'), findsOneWidget);
    expect(find.text('Δες το σημείο'), findsOneWidget);
    expect(find.text('Μήνυμα'), findsOneWidget);
    expect(find.text('Δεν θα έρθω'), findsOneWidget);

    await tester.tap(find.text('Δες το σημείο'));
    await tester.pumpAndSettle();
    expect(find.byType(MeetingPointScreen), findsOneWidget);
    expect(find.textContaining('Περίπου 07:38'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('cancelling a waiting request asks first', (tester) async {
    await phoneOf(tester, 390);
    final f = fakeApi({statusKey: status('asking'), 'DELETE /v1/requests/r1': const NoContent()});
    await tester.pumpWidget(scaledApp(RequestScreen(api: f.api, requestId: 'r1')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ακύρωσε το αίτημα'));
    await tester.pumpAndSettle();
    expect(find.text('Ακύρωση αιτήματος'), findsOneWidget, reason: 'the dialog');
    expect(f.calls, isNot(contains('DELETE /v1/requests/r1')));
    await tester.tap(find.descendant(of: find.byType(AlertDialog), matching: find.text('Ακύρωση')));
    await tester.pumpAndSettle();
    expect(f.calls, contains('DELETE /v1/requests/r1'));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('an expired request offers a new search, another time or another day', (tester) async {
    holdClock(DateTime.utc(2026, 7, 29, 9));
    await phoneOf(tester, 390);
    final f = fakeApi({statusKey: status('expired')});
    await tester.pumpWidget(scaledApp(RequestScreen(api: f.api, requestId: 'r1')));
    await tester.pumpAndSettle();
    expect(find.text('Δεν βρέθηκε θέση'), findsOneWidget);
    expect(find.text('Κανένας οδηγός για Φέρες\nαύριο 07:30–08:00.'), findsOneWidget);
    expect(find.text('Ψάξε ξανά'), findsOneWidget);
    expect(find.text('Άλλη ώρα'), findsOneWidget);
    await tester.tap(find.text('Άλλη μέρα'));
    await tester.pumpAndSettle();
    final search = tester.widget<SearchScreen>(find.byType(SearchScreen));
    expect(search.initialDay, DateTime(2026, 7, 31));
    expect(search.initialWindow, (const TimeOfDay(hour: 7, minute: 30), const TimeOfDay(hour: 8, minute: 0)));
    await tester.pumpWidget(const SizedBox());
  });

  group('no overflow', () {
    for (final width in [320.0, 390.0, 430.0]) {
      for (final scale in [1.0, 1.5]) {
        testWidgets('waiting, expired and confirmed at $width px, text ×$scale', (tester) async {
          await phoneOf(tester, width);
          final routes = <String, Object>{
            'GET /v1/trips/occ1': tripJson,
            'GET /v1/trips/occ1/live': liveJson,
          };
          final f = fakeApi(routes);
          for (final state in ['open', 'asking', 'expired', 'cancelled']) {
            routes[statusKey] = status(state, askExpiresAt: '2026-07-30T04:05:00Z');
            await tester.pumpWidget(scaledApp(RequestScreen(api: f.api, requestId: 'r1'), scale: scale));
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull, reason: state);
            await tester.pumpWidget(const SizedBox());
          }
          await tester.pumpWidget(scaledApp(
            TripScreen(
              api: f.api,
              tripId: 'occ1',
              mapBuilder: fakeMap,
              locate: () async => null,
              livePoll: const Duration(minutes: 5),
            ),
            scale: scale,
          ));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: 'confirmed');
          await tester.pumpWidget(const SizedBox());
        });
      }
    }
  });
}
