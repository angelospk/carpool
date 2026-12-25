// Step 2.6: the driver's three screens. Ο1 offer (with the saved car), Ο2 the
// ask, Ο3 the agreed trip with the passenger's pick-up.

import 'package:carpool/core/athens_time.dart';
import 'package:carpool/data/models.dart';
import 'package:carpool/ui/ask_screen.dart';
import 'package:carpool/ui/chat_screen.dart';
import 'package:carpool/ui/driver_setup_screen.dart';
import 'package:carpool/ui/meeting_point_screen.dart';
import 'package:carpool/ui/publish_screen.dart';
import 'package:carpool/ui/trip_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../data/fixtures.dart';
import 'fonts.dart';
import 'harness.dart';

const car = {
  'vehicles': [
    {
      'id': 'v1',
      'name': 'Toyota Yaris',
      'make': 'Toyota',
      'model': 'Yaris',
      'colour': 'λευκό',
      'plate': 'ΑΒΗ 1234',
      'is_default': true,
    }
  ],
};

/// The trip as its driver reads it: one passenger, Ελένη, picked up at
/// Πλ. Δημαρχείου at 07:38.
final driverTrip = {
  ...tripJson,
  'role': 'driver',
  'seats_total': 3,
  'seats_free': 2,
  'passengers': [
    {...((tripJson['passengers'] as List).first as Map), 'seats': 1},
  ],
  'stops': [
    for (final stop in tripJson['stops'] as List) {...(stop as Map), 'mine': false},
  ],
};

TripScreen driverScreen(dynamic api) => TripScreen(
      api: api,
      tripId: 'occ1',
      mapBuilder: fakeMap,
      locate: () async => null,
      livePoll: const Duration(minutes: 5),
      chatPoll: const Duration(minutes: 5),
      onStartDrive: (_) async {},
    );

void main() {
  setUpAll(() async {
    initAthensTime();
    await loadAppFonts();
  });

  testWidgets('driverPublishesAcceptsAndSeesPassenger', (tester) async {
    await phoneOf(tester, 390);
    final f = fakeApi({
      'GET /v1/me/vehicles': car,
      'POST /v1/routes/preview': previewJson,
      'POST /v1/routes': {'template_id': 't9', 'first_occurrence_id': 'occ1'},
      'GET /v1/asks/a1': askJson,
      'POST /v1/asks/a1/accept': {'booking_id': 'b1'},
      'GET /v1/trips/occ1': driverTrip,
      'GET /v1/trips/occ1/live': liveJson,
    });

    // Ο1: the offer, in the car already on file.
    PublishResult? published;
    await tester.pumpWidget(scaledApp(PublishScreen(
      api: f.api,
      mapBuilder: fakeMap,
      today: DateTime(2026, 7, 29),
      initialOrigin: const Place(id: 'p1', name: 'Αλεξανδρούπολη', area: '', lat: 40.85, lon: 25.8),
      initialDestination: const Place(id: 'p2', name: 'Φέρες', area: '', lat: 40.85, lon: 26.0),
      onPublished: (r) => published = r,
    )));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Αλλαγή'), 200, scrollable: find.byType(Scrollable).last);
    expect(find.text('Toyota Yaris · λευκό'), findsOneWidget);
    expect(find.text('ΑΒΗ 1234'), findsOneWidget);
    expect(find.text('Αλλαγή'), findsOneWidget);
    final offer = find.text('Πρόσφερε θέση');
    await tester.scrollUntilVisible(offer, 200, scrollable: find.byType(Scrollable).last);
    await tester.tap(offer);
    await tester.pumpAndSettle();
    expect(published?.firstOccurrenceId, 'occ1');

    // Ο2: somebody asks; the driver sees the detour and says yes.
    String? accepted;
    await tester.pumpWidget(scaledApp(AskScreen(
      api: f.api,
      askId: 'a1',
      mapBuilder: fakeMap,
      onAccepted: (id) => accepted = id,
    )));
    await tester.pumpAndSettle();
    expect(find.text('Μαρία'), findsOneWidget);
    expect(find.text('+6′'), findsOneWidget);
    expect(find.text('έως 3,50 €'), findsOneWidget);
    expect(find.text('για απάντηση'), findsOneWidget);
    await tester.tap(find.text('Δέχομαι'));
    await tester.pumpAndSettle();
    expect(f.calls, contains('POST /v1/asks/a1/accept'));
    expect(accepted, 'occ1');

    // Ο3: the agreed trip, with the passenger at their pick-up.
    await tester.pumpWidget(scaledApp(driverScreen(f.api)));
    await tester.pumpAndSettle();
    expect(find.text('Έχεις επιβάτη'), findsOneWidget);
    expect(find.text('07:30'), findsWidgets);
    expect(find.text('1 / 3 ΘΕΣΕΙΣ'), findsOneWidget);
    expect(find.text('Παραλαβή'), findsOneWidget);
    expect(find.text('Πλ. Δημαρχείου'), findsOneWidget);
    expect(find.text('07:38'), findsOneWidget);
    expect(find.text('Ελένη · 1 θέση'), findsOneWidget);
    expect(find.text('Ακύρωση'), findsOneWidget);
    expect(find.byKey(const Key('map')), findsNothing);

    await tester.tap(find.text('Δες το σημείο'));
    await tester.pumpAndSettle();
    expect(find.byType(MeetingPointScreen), findsOneWidget);
    expect(find.text('Πλ. Δημαρχείου'), findsOneWidget);
    expect(find.textContaining('Περίπου 07:38'), findsOneWidget);
    expect(tester.widget<Text>(find.byKey(const Key('map'))).data, contains('pins:pickup'));
  });

  testWidgets('a driver with no car on file adds it from the offer', (tester) async {
    await phoneOf(tester, 390);
    final f = fakeApi({'GET /v1/me/vehicles': {'vehicles': <Object>[]}});
    await tester.pumpWidget(scaledApp(PublishScreen(api: f.api, mapBuilder: fakeMap, today: DateTime(2026, 7, 29))));
    await tester.pumpAndSettle();
    final add = find.text('Πρόσθεσε το αυτοκίνητό σου');
    await tester.scrollUntilVisible(add, 200, scrollable: find.byType(Scrollable).last);
    await tester.tap(add);
    await tester.pumpAndSettle();
    expect(find.byType(DriverSetupScreen), findsOneWidget);
  });

  testWidgets('the passenger row and «Μήνυμα» open the chat', (tester) async {
    await phoneOf(tester, 390);
    final f = fakeApi({
      'GET /v1/trips/occ1': driverTrip,
      'GET /v1/trips/occ1/live': liveJson,
      'GET /v1/trips/occ1/messages': {'messages': <Object>[]},
    });
    await tester.pumpWidget(scaledApp(driverScreen(f.api)));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Μήνυμα'));
    await tester.pumpAndSettle();
    expect(find.byType(ChatScreen), findsOneWidget);
  });

  group('no overflow', () {
    for (final width in [320.0, 390.0, 430.0]) {
      for (final scale in [1.0, 1.5]) {
        testWidgets('ask and driver trip at $width px, text ×$scale', (tester) async {
          await phoneOf(tester, width);
          final f = fakeApi({
            'GET /v1/me/vehicles': car,
            'GET /v1/asks/a1': askJson,
            'GET /v1/trips/occ1': driverTrip,
            'GET /v1/trips/occ1/live': liveJson,
          });
          for (final screen in <Widget>[
            AskScreen(api: f.api, askId: 'a1', mapBuilder: fakeMap),
            driverScreen(f.api),
            PublishScreen(api: f.api, mapBuilder: fakeMap, today: DateTime(2026, 7, 29)),
          ]) {
            await tester.pumpWidget(scaledApp(screen, scale: scale));
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull, reason: '${screen.runtimeType}');
            await tester.pumpWidget(const SizedBox());
          }
        });
      }
    }
  });
}
