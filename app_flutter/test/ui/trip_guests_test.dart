import 'package:carpool/ui/guest/trip_guests.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'harness.dart';

void main() {
  Widget host(Widget child) => scaledApp(Scaffold(body: ListView(children: [child])));

  testWidgets('a taken guest with seats and phone; then cancelled', (
    tester,
  ) async {
    await bigPhone(tester);
    final dialled = <Uri>[];
    final routes = <String, Object>{
      'GET /v1/trips/t1/guests': {
        'guests': [
          {'id': 'g1', 'name': 'Γιώργος', 'seats': 2, 'status': 'accepted', 'phone': '+306900000002'},
        ],
      },
    };
    final fake = fakeApi(routes);
    await tester.pumpWidget(host(TripGuests(
      api: fake.api,
      tripId: 't1',
      alone: true,
      poll: const Duration(seconds: 5),
      dial: (u) async {
        dialled.add(u);
        return true;
      },
    )));
    await tester.pumpAndSettle();
    expect(find.text('Γιώργος'), findsOneWidget);
    expect(find.text('Επισκέπτης · 2 θέσεις'), findsOneWidget);
    expect(find.text('Κανείς ακόμα'), findsNothing);
    await tester.tap(find.text('+306900000002'));
    expect(dialled.single.toString(), 'tel:+306900000002');

    routes['GET /v1/trips/t1/guests'] = {
      'guests': [
        {'id': 'g1', 'name': 'Γιώργος', 'seats': 2, 'status': 'cancelled'},
      ],
    };
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.text('Ακύρωσε, δεν θα έρθει'), findsOneWidget);
    expect(find.textContaining('+30690'), findsNothing);
    expect(find.text('Κανείς ακόμα'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('no guests: only «Κανείς ακόμα», and nothing beside passengers', (
    tester,
  ) async {
    final fake = fakeApi({'GET /v1/trips/t1/guests': {'guests': <Object>[]}});
    await tester.pumpWidget(host(TripGuests(api: fake.api, tripId: 't1', alone: true)));
    await tester.pumpAndSettle();
    expect(find.text('Κανείς ακόμα'), findsOneWidget);
    await tester.pumpWidget(host(TripGuests(api: fake.api, tripId: 't1', alone: false)));
    await tester.pumpAndSettle();
    expect(find.byType(Text), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
}
