import 'package:carpool/data/models.dart';
import 'package:carpool/platform/deep_links.dart';
import 'package:carpool/ui/my_routes_screen.dart';
import 'package:carpool/ui/publish_screen.dart';
import 'package:carpool/ui/shared_route_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../data/fixtures.dart';
import 'harness.dart';

void main() {
  test('shared route links accept custom scheme and web paths', () {
    expect(parseSharedRouteToken(Uri.parse('carpool://r/AbC_12')), 'AbC_12');
    expect(
      parseSharedRouteToken(Uri.parse('https://carpool.example/app/r/AbC_12')),
      'AbC_12',
    );
    expect(
      parseSharedRouteToken(Uri.parse('https://carpool.example/r/AbC_12')),
      'AbC_12',
    );
    expect(
      parseSharedRouteToken(
        Uri.parse('https://carpool.example/app/r/AbC_12/extra'),
      ),
      isNull,
    );
    expect(parseSharedRouteToken(Uri.parse('carpool://other/AbC_12')), isNull);
  });

  testWidgets(
    'a shared route shows its public facts and opens a prefilled search',
    (tester) async {
      final f = fakeApi({
        'GET /v1/shared-routes/tok': const {
          'origin_label': 'Αλεξανδρούπολη',
          'destination_label': 'Φέρες',
          'kind': 'recurring',
          'weekdays': [1, 2, 3, 4, 5],
          'oneoff_date': null,
          'depart_earliest': '07:30',
          'depart_latest': '08:00',
          'seats': 3,
          'for_group': false,
        },
        'GET /v1/places': const {'places': []},
      });
      await tester.pumpWidget(
        scaledApp(SharedRouteScreen(api: f.api, token: 'tok')),
      );
      await tester.pumpAndSettle();

      expect(find.text('Αλεξανδρούπολη'), findsOneWidget);
      expect(find.text('Φέρες'), findsOneWidget);
      expect(find.textContaining('Καθημερινές'), findsOneWidget);
      expect(find.text('Ζήτησε θέση'), findsOneWidget);
    },
  );

  testWidgets('route edit sends PUT and explains a locked via', (tester) async {
    await bigPhone(tester);
    final f = fakeApi({
      'GET /v1/routes/preview': previewJson,
      'PUT /v1/me/routes/r1': const Fail(409, 'route_via_changed'),
    });
    await tester.pumpWidget(
      scaledApp(
        PublishScreen(
          api: f.api,
          mapBuilder: fakeMap,
          editingRouteId: 'r1',
          initialOrigin: const Place(
            id: 'p1',
            name: 'Αλεξανδρούπολη',
            area: '',
            lat: 40.85,
            lon: 25.8,
          ),
          initialDestination: const Place(
            id: 'p2',
            name: 'Φέρες',
            area: '',
            lat: 40.85,
            lon: 26.0,
          ),
          initialSeats: 3,
          initialWeekdays: [1, 2, 3, 4, 5],
          initialDepartEarliest: '07:30',
          initialDepartLatest: '08:00',
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Αλλαγή διαδρομής'), findsOneWidget);
    final publish = find.text('Αποθήκευση αλλαγών');
    await tester.scrollUntilVisible(
      publish,
      250,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.tap(publish);
    await tester.pump(const Duration(milliseconds: 200));

    expect(f.calls, contains('PUT /v1/me/routes/r1'));
    expect(find.textContaining('Δεν αλλάζει ο δρόμος'), findsOneWidget);
    final body = f.bodies['PUT /v1/me/routes/r1'] as Map<String, dynamic>;
    expect(body['origin_label'], 'Αλεξανδρούπολη');
    expect(body['destination_label'], 'Φέρες');
  });

  testWidgets(
    'route edit selects the saved alternative road, can clear it, and closes the form',
    (tester) async {
      await bigPhone(tester);
      final f = fakeApi({
        'GET /v1/me/routes': {
          'routes': [
            {
              ...routeJson,
              'via': [25.9, 40.95],
            },
          ],
        },
        'POST /v1/routes/preview': previewJson,
        'PUT /v1/me/routes/r1': {'template_id': 'r1'},
      });
      await tester.pumpWidget(scaledApp(MyRoutesScreen(api: f.api)));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Επεξεργασία'));
      await tester.pumpAndSettle();

      expect(find.text('Αλλαγή διαδρομής'), findsOneWidget);
      // The saved alternative road is selected, not the shortest one.
      final check = find.byIcon(Icons.check);
      expect(check, findsOneWidget);
      expect(
        find.descendant(
          of: find.ancestor(of: check, matching: find.byType(Row)),
          matching: find.textContaining('25′'),
        ),
        findsOneWidget,
      );

      // Choosing the main road sends an explicit null via, clearing the saved
      // alternative, and a successful save returns to the list.
      await tester.tap(find.text('Ο συντομότερος'));
      await tester.pumpAndSettle();
      final save = find.text('Αποθήκευση αλλαγών');
      await tester.scrollUntilVisible(
        save,
        250,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.tap(save);
      await tester.pumpAndSettle();

      expect(f.calls, contains('PUT /v1/me/routes/r1'));
      final body = f.bodies['PUT /v1/me/routes/r1'] as Map<String, dynamic>;
      expect(body.containsKey('via'), isTrue);
      expect(body['via'], isNull);
      expect(find.byType(PublishScreen), findsNothing);
      expect(find.byType(MyRoutesScreen), findsOneWidget);
    },
  );

  test('shared route model keeps the public API shape', () {
    final route = SharedRoute.fromJson(const {
      'origin_label': 'Α',
      'destination_label': 'Β',
      'kind': 'oneoff',
      'weekdays': <int>[],
      'oneoff_date': '2026-12-30',
      'depart_earliest': '09:00',
      'depart_latest': '09:30',
      'seats': 2,
      'for_group': true,
    });
    expect(route.oneoffDate, '2026-12-30');
    expect(route.forGroup, isTrue);
  });
}
