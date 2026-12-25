// The passenger and the driver see the same agreed pick-up, point and time on
// the meeting point screen; the map gets the pickup pin.
import 'package:carpool/core/athens_time.dart';
import 'package:carpool/ui/map/map_spec.dart';
import 'package:carpool/ui/road/widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'backends.dart';
import 'fixtures.dart';
import 'harness.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() {
    ensureAthensTime();
    initAthensTime();
  });

  testWidgets('both roles see the same meeting point and time', (t) async {
    final e = E2E(t);
    final driver = e.backend.addDriver(phone: '+306900000021', name: 'Νίκος');
    final eleni = e.backend.seedUser(phone: '+306900000022', name: 'Ελένη');
    final trip = e.backend.seedTrip(
      driver: driver,
      departEarliest: athensAt(1, 7, 30),
      departLatest: athensAt(1, 8, 0),
    );
    e.backend.addBooking(
      trip: trip,
      passenger: eleni,
      pickupLabel: 'Πλ. Δημαρχείου',
      pickupLon: 25.85,
      pickupLat: 40.85,
      pickupAt: athensAt(1, 7, 38),
    );
    await e.startSignedIn('+306900000022', name: 'Ελένη');

    await waitFor(t, find.text('Έχεις θέση'));
    await waitFor(t, find.text('Πλ. Δημαρχείου'));
    await waitFor(t, find.text('07:38'));
    await scrollAndTap(t, buttonWithText('Δες το σημείο'));
    await waitFor(t, find.text('Σημείο συνάντησης'));
    expect(
      t.widget<Text>(find.byKey(const Key('meeting-label'))).data,
      'Πλ. Δημαρχείου',
    );
    expect(
      t.widget<Text>(find.byKey(const Key('meeting-time'))).data,
      contains('07:38'),
    );
    final passengerPin = e.map.last.pins.single;
    expect(passengerPin.kind, PinKind.pickup);
    expect(passengerPin.at.lat, 40.85);
    expect(passengerPin.at.lon, 25.85);

    await pressBack(t);
    await e.switchTo('+306900000021', name: 'Νίκος');
    await waitFor(t, find.text('Έχεις επιβάτη'));
    await openTab(t, 'Διαδρομές');
    await tapOn(t, find.widgetWithText(RoadSign, 'Φέρες'));
    await waitFor(t, find.text('Η διαδρομή σου'));
    await waitFor(t, find.text('Παραλαβή'));
    await scrollAndTap(t, buttonWithText('Δες το σημείο'));
    await waitFor(t, find.text('Σημείο συνάντησης'));
    expect(
      t.widget<Text>(find.byKey(const Key('meeting-label'))).data,
      'Πλ. Δημαρχείου',
    );
    expect(
      t.widget<Text>(find.byKey(const Key('meeting-time'))).data,
      contains('07:38'),
    );
    final driverPin = e.map.last.pins.single;
    expect(driverPin.kind, PinKind.pickup);
    expect(driverPin.at.lat, passengerPin.at.lat);
    expect(driverPin.at.lon, passengerPin.at.lon);

    expectNoMissing(e.net);
    await endFilm(t);
  });
}
