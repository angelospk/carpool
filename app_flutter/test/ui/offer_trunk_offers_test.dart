import 'package:carpool/core/athens_time.dart';
import 'package:carpool/data/models.dart';
import 'package:carpool/ui/drive_screen.dart';
import 'package:carpool/ui/my_routes_screen.dart';
import 'package:carpool/ui/publish_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'harness.dart';

const _alex = Place(id: 'p1', name: 'Αλεξανδρούπολη', area: '', lat: 40.85, lon: 25.87);
const _fere = Place(id: 'p2', name: 'Φέρες', area: '', lat: 40.9, lon: 26.2);

Map<String, Object?> _route([Map<String, Object?> extra = const {}]) => {
      'id': 'r1',
      'origin_label': 'Αλεξανδρούπολη',
      'destination_label': 'Κομοτηνή',
      'route_km': 64.0,
      'seats': 3,
      'kind': 'recurring',
      'weekdays': [1, 2, 3, 4, 5],
      'depart_earliest': '08:10',
      'depart_latest': '08:25',
      'upcoming_trips': 3,
      'kept_trips': 0,
      'link_opens': 12,
      'nudge_when_leaving': false,
      'origin_lat': 40.85,
      'origin_lon': 25.87,
      'destination_lat': 41.12,
      'destination_lon': 25.4,
      'next_departure': {
        'occurrence_id': 't1',
        // 2026-12-26 08:10 in Athens.
        'departs_at': '2026-12-26T06:10:00Z',
        'seats_free': 2,
        'passengers': ['Μαρία'],
      },
      ...extra,
    };

Finder _plus(String tooltip) => find.byTooltip(tooltip);

Future<void> _tapShown(WidgetTester tester, Finder f) async {
  await tester.scrollUntilVisible(f, 200, scrollable: find.byType(Scrollable).last);
  await tester.tap(f);
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(initAthensTime);

  testWidgets('the trunk says what does not fit and the offer sends what does', (tester) async {
    await bigPhone(tester);
    final fake = fakeApi({
      'POST /v1/routes/preview': {'routes': <Object>[]},
      'POST /v1/routes': {'template_id': 't9'},
    });
    await tester.pumpWidget(scaledApp(PublishScreen(
      api: fake.api,
      mapBuilder: fakeMap,
      today: DateTime(2026, 12, 25),
      initialOrigin: _alex,
      initialDestination: _fere,
    )));
    await tester.pumpAndSettle();
    expect(find.text('Αύριο στις 07:30 έως 07:45'), findsOneWidget);

    await _tapShown(tester, find.text('Τι χωράει;'));
    expect(find.text('Τι χωράει σήμερα;'), findsOneWidget);
    expect(find.text('Το καπάκι κλείνει'), findsOneWidget);
    await _tapShown(tester, _plus('Μία βαλίτσα περισσότερη'));
    expect(find.text('Δεν χωράει η βαλίτσα. Με τα καθίσματα κάτω ίσως χωρέσει'), findsOneWidget);
    await _tapShown(tester, find.byType(Switch));
    expect(find.text('Δίνεις 1 θέση'), findsOneWidget);
    await _tapShown(tester, _plus('Μία βαλίτσα περισσότερη'));
    await tester.tap(find.text('Τόσα χωράνε'));
    await tester.pumpAndSettle();

    expect(find.text('Δύο βαλίτσες, δύο μικρές'), findsOneWidget);
    await tester.tap(find.text('Δημοσίευσε'));
    await tester.pumpAndSettle();
    final body = fake.bodies['POST /v1/routes']! as Map<String, dynamic>;
    expect(body['luggage_items'], {'suitcases': 2, 'cabins': 2, 'bulky': 0});
    expect(body['seats'], 1, reason: 'the back seats are down');
  });

  testWidgets('an edit sends the terms it was given back unchanged', (tester) async {
    await bigPhone(tester);
    final fake = fakeApi({
      'GET /v1/me/routes': {
        'routes': [
          _route({
            'group_id': 'g1',
            'vehicle_id': 'v2',
            'contribution_share': 0.5,
            'pricing_mode': 'formula',
            'luggage_items': {'suitcases': 1, 'cabins': 0, 'bulky': 1},
          }),
        ],
      },
      'POST /v1/routes/preview': {'routes': <Object>[]},
      'PUT /v1/me/routes/r1': {'template_id': 'r1'},
    });
    await tester.pumpWidget(scaledApp(MyRoutesScreen(api: fake.api)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Άλλαξε'));
    await tester.pumpAndSettle();
    expect(find.text('Μία βαλίτσα, ένα ογκώδες'), findsOneWidget);
    await tester.tap(find.text('Αποθήκευση αλλαγών'));
    await tester.pumpAndSettle();
    final body = fake.bodies['PUT /v1/me/routes/r1']! as Map<String, dynamic>;
    expect(body['group_id'], 'g1', reason: 'a group route must not open to everybody');
    expect(body['vehicle_id'], 'v2');
    expect(body['contribution_share'], 0.5);
    expect(body['luggage_items'], {'suitcases': 1, 'cabins': 0, 'bulky': 1});
  });

  testWidgets('the card says who is in, sends the link and starts today', (tester) async {
    await bigPhone(tester);
    holdClock(DateTime.utc(2026, 12, 25, 19, 20));
    final fake = fakeApi({
      'GET /v1/me/routes': {
        'routes': [_route()],
      },
      'POST /v1/me/routes/r1/share': {'token': 'x', 'url': 'https://example.test/r/x'},
    });
    String? shared;
    await tester.pumpWidget(scaledApp(MyRoutesScreen(api: fake.api, share: (t) async => shared = t)));
    await tester.pumpAndSettle();
    expect(find.text('Δευτέρα έως Παρασκευή'), findsOneWidget);
    expect(find.text('Αύριο: Μαρία, μένουν 2 θέσεις'), findsOneWidget);
    expect(find.text('Τον σύνδεσμο τον άνοιξαν 12 φορές'), findsOneWidget);
    expect(find.text('Ξεκινάω τώρα'), findsNothing, reason: 'the next car leaves tomorrow');
    await tester.tap(find.text('Στείλε'));
    await tester.pumpAndSettle();
    expect(shared, 'https://example.test/r/x');
  });

  testWidgets('a car leaving today can be driven from the list', (tester) async {
    await bigPhone(tester);
    holdClock(DateTime.utc(2026, 12, 26, 5));
    final fake = fakeApi({
      'GET /v1/me/routes': {
        'routes': [_route()],
      },
      'GET /v1/asks/pending': {'asks': <Object>[]},
    });
    await tester.pumpWidget(scaledApp(MyRoutesScreen(api: fake.api)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ξεκινάω τώρα'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(DriveScreen), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
