import 'package:carpool/core/athens_time.dart';
import 'package:carpool/data/api.dart';
import 'package:carpool/data/models.dart';
import 'package:carpool/ui/money/after_screen.dart';
import 'package:carpool/ui/money/budget_screen.dart';
import 'package:carpool/ui/money/payment_screen.dart';
import 'package:carpool/ui/money/price_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../data/fixtures.dart';
import 'harness.dart';

const _from = Place(id: 'a', name: 'Αλεξανδρούπολη', area: 'Έβρος', lat: 40.85, lon: 25.87);
const _to = Place(id: 'b', name: 'Φέρες', area: 'Έβρος', lat: 40.90, lon: 26.17);

Map<String, Object> _car(double price) => {
      'occurrence_id': 'o$price',
      'depart_at': '2026-03-02T06:00:00Z',
      'arrive_at': '2026-03-02T07:00:00Z',
      'max_price_eur': price,
    };

/// Pushes [screen] over a button, so what it pops can be read.
Future<List<T?>> _open<T>(WidgetTester tester, Widget screen) async {
  final popped = <T?>[];
  await tester.pumpWidget(scaledApp(Builder(
    builder: (context) => TextButton(
      onPressed: () async => popped.add(
          await Navigator.of(context).push<T>(MaterialPageRoute(builder: (_) => screen))),
      child: const Text('open'),
    ),
  )));
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return popped;
}

void main() {
  setUpAll(() {
    initAthensTime();
  });

  testWidgets('the budget says how many cars are left and pops the figure', (tester) async {
    await bigPhone(tester);
    final f = fakeApi({
      'POST /v1/options': {'options': [_car(3), _car(7)]},
    });
    final journey = JourneyQuery(
      origin: _from,
      destination: _to,
      windowStart: DateTime.utc(2026, 3, 2, 5),
      windowEnd: DateTime.utc(2026, 3, 2, 9),
      seats: 1,
      budget: 2,
    );
    final popped = await _open<({double? budget})>(
        tester, BudgetScreen(api: f.api, budget: 5, journey: journey));

    expect(find.text('Βλέπεις 1 από τις 2 διαδρομές'), findsOneWidget);
    expect((f.bodies['POST /v1/options'] as Map).containsKey('budget_eur'), isFalse,
        reason: 'the count is over every car');
    await tester.tap(find.text('Ό,τι είναι'));
    await tester.pumpAndSettle();
    expect(find.text('Βλέπεις και τις 2 διαδρομές'), findsOneWidget);
    await tester.tap(find.text('Μόνο δωρεάν'));
    await tester.tap(find.text('Έτοιμο'));
    await tester.pumpAndSettle();
    expect(popped.single!.budget, 0);
    expect(journey.withBudget(0).toJson()['budget_eur'], 0);
  });

  testWidgets('a driver can only ask less than the share of one passenger', (tester) async {
    await bigPhone(tester);
    const cost = TripCost(fuelCents: 1200, tollCents: 0);
    final popped = await _open<PriceChoice>(
        tester, const PriceScreen(choice: PriceChoice(PriceMode.formula), cost: cost));

    await tester.tap(find.text('Δικό μου, πιο χαμηλό'));
    await tester.pumpAndSettle();
    final slider = tester.widget<Slider>(find.byType(Slider));
    expect(slider.max, 6);
    slider.onChanged!(4.5);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Έτοιμο'));
    await tester.pumpAndSettle();
    final terms = popped.single!.applyTo(const {});
    expect(terms, {'pricing_mode': 'formula', 'own_price_eur': 4.5});
  });

  testWidgets('after the ride the passenger sees the bill and how to pay it', (tester) async {
    await bigPhone(tester);
    final trip = TripDetail.fromJson({
      ...tripJson,
      'status': 'completed',
      'price_eur': 6,
      'final_price_eur': 4,
      'final_breakdown': {'passengers': 2},
      'driver': {
        ...(tripJson['driver'] as Map),
        'can_rate': true,
        'iris_phone': '6900000000',
        'revolut_tag': 'nikos1',
      },
    });
    final opened = <Uri>[];
    final f = fakeApi({
      'GET /v1/me/favorites': {'favorites': <Object>[]},
      'PUT /v1/me/favorites/d1': const NoContent(),
    });
    await tester.pumpWidget(scaledApp(AfterScreen(
      api: f.api,
      trip: trip,
      launch: (uri) async {
        opened.add(uri);
        return true;
      },
    )));
    await tester.pumpAndSettle();

    expect(find.text('Το μερίδιό σου'), findsOneWidget);
    expect(find.text('Ήσασταν 2 επιβάτες'), findsOneWidget);
    expect(find.text('4 €'), findsOneWidget);
    expect(find.text('6 €'), findsOneWidget);
    expect(find.text('IRIS'), findsOneWidget);
    await tester.tap(find.text('Revolut'));
    await tester.pumpAndSettle();
    expect(opened.single.toString(), 'https://revolut.me/nikos1');
    await tester.tap(find.byKey(const Key('favorite-d1')));
    await tester.pumpAndSettle();
    expect(f.calls.where((c) => c.endsWith('/v1/me/favorites/d1')), hasLength(1));
  });

  testWidgets('the driver saves how to be paid', (tester) async {
    await bigPhone(tester);
    final f = fakeApi({
      'GET /v1/me/payment': {'revolut_tag': 'old', 'iris_phone': null},
      'PUT /v1/me/payment': const Fail(400, 'invalid_iris'),
    });
    await _open<void>(tester, PaymentScreen(api: f.api));

    await tester.enterText(find.byKey(const Key('pay-iris')), '123');
    await tester.tap(find.text('Έτοιμο'));
    await tester.pumpAndSettle();
    expect(f.bodies['PUT /v1/me/payment'], {'revolut_tag': 'old', 'iris_phone': '123'});
    expect(find.textContaining('69'), findsOneWidget, reason: 'the refusal is said');
  });
}
