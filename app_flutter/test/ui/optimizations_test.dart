import 'package:carpool/core/athens_time.dart';
import 'package:carpool/ui/home_screen.dart';
import 'package:carpool/ui/journeys_screen.dart';
import 'package:carpool/ui/trip_chat.dart';
import 'package:carpool/ui/trip_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../data/fixtures.dart';
import 'fonts.dart';
import 'harness.dart';

void main() {
  setUpAll(() async {
    initAthensTime();
    await loadAppFonts();
  });

  testWidgets('completion waits for depart_latest', (tester) async {
    await bigPhone(tester);
    holdClock(DateTime.utc(2026, 7, 30, 4, 45));
    final f = fakeApi({
      'GET /v1/trips/occ1': tripJson,
      'GET /v1/trips/occ1/live': liveJson,
    });
    await tester.pumpWidget(
      scaledApp(
        TripScreen(
          api: f.api,
          tripId: 'occ1',
          mapBuilder: fakeMap,
          livePoll: const Duration(minutes: 5),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Ολοκληρώσαμε'), findsNothing);

    holdClock(DateTime.utc(2026, 7, 30, 5, 0));
    await tester.pumpWidget(
      scaledApp(
        TripScreen(
          api: f.api,
          tripId: 'occ1',
          mapBuilder: fakeMap,
          livePoll: const Duration(minutes: 5),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Ολοκληρώσαμε'), findsOneWidget);
  });

  testWidgets(
    'chat send button listens to the draft without reloading messages',
    (tester) async {
      await bigPhone(tester);
      final f = fakeApi({
        'GET /v1/trips/occ1/messages': {'messages': <Object>[]},
        'POST /v1/trips/occ1/messages': messageJson(
          'm1',
          'p1',
          'Ελένη',
          'Έρχομαι',
        ),
      });
      await tester.pumpWidget(
        scaledApp(
          Scaffold(
            body: TripChat(
              api: f.api,
              tripId: 'occ1',
              myId: 'p1',
              poll: const Duration(minutes: 5),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final send = find.widgetWithText(FilledButton, 'Στείλε');
      expect(tester.widget<FilledButton>(send).onPressed, isNull);
      await tester.enterText(find.byType(TextField), 'Έρχομαι');
      await tester.pump();
      expect(tester.widget<FilledButton>(send).onPressed, isNotNull);
      expect(
        f.calls.where((call) => call == 'GET /v1/trips/occ1/messages'),
        hasLength(1),
      );
    },
  );

  testWidgets('home keeps journeys alive when switching tabs', (tester) async {
    await bigPhone(tester);
    final f = fakeApi({
      'GET /v1/home': homeEmptyJson,
      'GET /v1/trips/upcoming': {'trips': <Object>[]},
      'GET /v1/requests/mine': {'requests': <Object>[]},
      'GET /v1/trips/past': {'trips': <Object>[]},
    });
    await tester.pumpWidget(scaledApp(HomeScreen(api: f.api)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Διαδρομές μου'));
    await tester.pumpAndSettle();
    expect(find.byType(JourneysScreen), findsOneWidget);
    await tester.tap(find.text('Αρχική'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Διαδρομές μου'));
    await tester.pumpAndSettle();
    expect(
      f.calls.where((call) => call == 'GET /v1/trips/upcoming'),
      hasLength(1),
    );
  });
}
