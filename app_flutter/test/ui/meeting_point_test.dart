// Step 2.8: «Δες το σημείο» shows the same agreed pick-up, at the same time,
// to the driver and to the passenger, and hands directions to Google Maps.

import 'package:carpool/core/athens_time.dart';
import 'package:carpool/ui/map/map_spec.dart';
import 'package:carpool/ui/meeting_point_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../data/fixtures.dart';
import 'fonts.dart';
import 'harness.dart';

/// What one role sees: the pin drawn, the label, the time, and the link.
typedef Seen = ({MapPin pin, String label, String time, Uri link});

void main() {
  setUpAll(() async {
    initAthensTime();
    await loadAppFonts();
  });

  // Two passengers on the trip: the driver's view must pick Ελένη's pick-up
  // when asked for hers, and the passenger only ever gets their own.
  final other = {
    'kind': 'pickup',
    'mine': false,
    'passenger_id': 'p2',
    'name': 'Σοφία',
    'label': 'Πλατεία Φερών',
    'point': [25.95, 40.86],
    'at': '2026-07-30T04:50:00Z',
  };
  final stops = tripJson['stops'] as List;
  final passengerView = {
    ...tripJson,
    'stops': [stops[0], stops[1]],
  };
  final driverView = {
    ...tripJson,
    'role': 'driver',
    'stops': [
      {...(stops[0] as Map), 'mine': false},
      other,
      {...(stops[1] as Map), 'mine': false},
    ],
  };

  Future<Seen> look(WidgetTester tester, Map<String, Object?> trip, {String? passengerId}) async {
    await phoneOf(tester, 390);
    MapSpec? drawn;
    Uri? launched;
    final f = fakeApi({'GET /v1/trips/occ1': trip});
    await tester.pumpWidget(scaledApp(MeetingPointScreen(
      api: f.api,
      tripId: 'occ1',
      passengerId: passengerId,
      mapBuilder: (context, spec) {
        drawn = spec;
        return const SizedBox.expand();
      },
      launch: (uri) async {
        launched = uri;
        return true;
      },
    )));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Άνοιξε στο Google Maps'));
    await tester.pumpAndSettle();
    final seen = (
      pin: drawn!.pins.single,
      label: tester.widget<Text>(find.byKey(const Key('meeting-label'))).data!,
      time: tester.widget<Text>(find.byKey(const Key('meeting-time'))).data!,
      link: launched!,
    );
    await tester.pumpWidget(const SizedBox());
    return seen;
  }

  testWidgets('both roles see the same point and time; the link walks or drives', (tester) async {
    final passenger = await look(tester, passengerView);
    final driver = await look(tester, driverView, passengerId: 'p1');

    expect(passenger.pin.kind, PinKind.pickup);
    expect(passenger.pin.at.lat, driver.pin.at.lat);
    expect(passenger.pin.at.lon, driver.pin.at.lon);
    expect(passenger.label, 'Πλ. Δημαρχείου');
    expect(driver.label, passenger.label);
    expect(passenger.time, startsWith('Περίπου 07:38'));
    expect(driver.time, passenger.time);

    expect(
      passenger.link.toString(),
      'https://www.google.com/maps/dir/?api=1&destination=40.85,25.85&travelmode=walking',
    );
    expect(
      driver.link.toString(),
      'https://www.google.com/maps/dir/?api=1&destination=40.85,25.85&travelmode=driving',
    );
  });

  testWidgets('a driver with no passenger named sees the next pick-up', (tester) async {
    final driver = await look(tester, driverView);
    expect(driver.label, 'Πλ. Δημαρχείου');
  });

  testWidgets('a driver skips a past pick-up and sees the next one', (tester) async {
    holdClock(DateTime.utc(2026, 7, 30, 4, 45));
    final driver = await look(tester, driverView);
    expect(driver.label, 'Πλατεία Φερών');
    expect(driver.time, startsWith('Περίπου 07:50'));
  });

  testWidgets('a trip with no pick-up yet says so instead of a pin', (tester) async {
    await phoneOf(tester, 390);
    final f = fakeApi({'GET /v1/trips/occ1': {...tripJson, 'role': 'driver', 'stops': <Object>[]}});
    await tester.pumpWidget(scaledApp(MeetingPointScreen(api: f.api, tripId: 'occ1', mapBuilder: fakeMap)));
    await tester.pumpAndSettle();
    expect(find.text('Δεν υπάρχει ακόμα σημείο συνάντησης.'), findsOneWidget);
    expect(find.byKey(const Key('map')), findsNothing);
  });

  for (final width in [320.0, 390.0, 430.0]) {
    for (final scale in [1.0, 1.5]) {
      testWidgets('no overflow at $width px, text ×$scale', (tester) async {
        await phoneOf(tester, width);
        final f = fakeApi({'GET /v1/trips/occ1': tripJson});
        await tester.pumpWidget(scaledApp(MeetingPointScreen(api: f.api, tripId: 'occ1', mapBuilder: fakeMap), scale: scale));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });
    }
  }
}
