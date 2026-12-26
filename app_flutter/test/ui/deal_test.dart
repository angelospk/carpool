import 'package:carpool/core/athens_time.dart';
import 'package:carpool/ui/ask_screen.dart';
import 'package:carpool/ui/request_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'harness.dart';

const Map<String, Object?> _ask = {
  'id': 'a1',
  'occurrence_id': '',
  'passenger_name': 'Μαρία',
  'detour_min': 3,
  'detour_km': 1.2,
  'price_eur': 7,
  'seats': 1,
  'window_start': '2026-12-26T06:00:00Z',
  'window_end': '2026-12-26T06:30:00Z',
  'depart_earliest': '2026-12-26T06:10:00Z',
  'expires_at': '2099-01-01T00:00:00Z',
  'pickup_lon': 25.85,
  'pickup_lat': 40.85,
};

void main() {
  setUpAll(initAthensTime);

  testWidgets('«Ναι, αλλά…» proposes a stop near the passenger, nearest first', (tester) async {
    await bigPhone(tester);
    final fake = fakeApi({
      'GET /v1/asks/a1': _ask,
      'POST /v1/places/near': {
        'place': {'id': 'p1', 'name': 'Αλεξανδρούπολη', 'lat': 40.85, 'lon': 25.87},
      },
      'GET /v1/places/points': {
        'points': [
          {'name': 'Λιμάνι', 'lat': 40.85, 'lon': 25.87},
          {'name': 'Βενζινάδικο', 'lat': 40.851, 'lon': 25.855},
          {'name': 'Πολύ μακριά', 'lat': 40.85, 'lon': 26.2},
        ],
      },
      'POST /v1/asks/a1/proposal': const NoContent(),
    });
    await tester.pumpWidget(scaledApp(AskScreen(api: fake.api, askId: 'a1', mapBuilder: fakeMap)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ναι, αλλά…'));
    await tester.pumpAndSettle();

    expect(find.text('Μένει το σημείο'), findsOneWidget);
    expect(find.text('Πολύ μακριά'), findsNothing, reason: 'further than a walk');
    expect(tester.getTopLeft(find.text('Βενζινάδικο')).dy,
        lessThan(tester.getTopLeft(find.text('Λιμάνι')).dy));
    await tester.tap(find.text('Πρότεινέ το'));
    await tester.pumpAndSettle();

    expect(fake.bodies['POST /v1/asks/a1/proposal'],
        {'lon': 25.855, 'lat': 40.851, 'label': 'Βενζινάδικο'});
    expect(fake.calls, isNot(contains('POST /v1/asks/a1/accept')));
  });

  testWidgets('the passenger answers the proposed point', (tester) async {
    await bigPhone(tester);
    final fake = fakeApi({
      'GET /v1/requests/r1': {
        'id': 'r1',
        'status': 'asking',
        'origin_label': 'Αλεξανδρούπολη',
        'destination_label': 'Φέρες',
        'window_start': '2026-12-26T06:00:00Z',
        'window_end': '2026-12-26T06:30:00Z',
        'proposal': {'id': 'p9', 'label': 'Βενζινάδικο', 'walk_m': 430},
      },
      'POST /v1/requests/r1/proposal/accept': {'booking_id': 'b1'},
    });
    await tester.pumpWidget(scaledApp(RequestScreen(api: fake.api, requestId: 'r1')));
    await tester.pumpAndSettle();
    expect(find.text('Ο οδηγός προτείνει: Βενζινάδικο'), findsOneWidget);
    expect(find.text('Περπάτημα 6′'), findsOneWidget);

    await tester.tap(find.text('Ναι'));
    await tester.pumpAndSettle();
    expect(fake.bodies['POST /v1/requests/r1/proposal/accept'], {'proposal_id': 'p9'});
    await tester.pumpWidget(const SizedBox());
  });
}
