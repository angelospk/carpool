// A new driver adds their car, picks the road through the alternative via
// point, offers seats, and lands on the trip they just published.
import 'package:carpool/core/athens_time.dart';
import 'package:carpool/ui/map/map_spec.dart';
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

  testWidgets('the driver adds a car and publishes the road they picked', (
    t,
  ) async {
    final e = E2E(t);
    await e.startSignedIn('+306900000011', name: 'Νίκος');

    await waitFor(t, find.text('Πού πας;'));
    await tapOn(t, find.text('Έχω θέση').first);
    await tapOn(t, find.text('Πού πας;'));
    await waitFor(t, find.text('Γράψε μια πόλη ή χωριό').first);

    // No car yet: add it from the offer.
    await scrollAndTap(
      t,
      find.text('Πρόσθεσε το αυτοκίνητό σου'),
      scrollable: find.byType(Scrollable).last,
    );
    await waitFor(t, find.text('Το αυτοκίνητό μου'));
    await bringIntoView(t, fieldWithLabel('Μάρκα'));
    await typeInto(t, fieldWithLabel('Μάρκα'), 'Toyota');
    await bringIntoView(t, fieldWithLabel('Μοντέλο'));
    await typeInto(t, fieldWithLabel('Μοντέλο'), 'Yaris');
    await bringIntoView(t, fieldWithLabel('Κυβικά'));
    await typeInto(t, fieldWithLabel('Κυβικά'), '1330');
    await bringIntoView(t, fieldWithLabel('Χρώμα'));
    await typeInto(t, fieldWithLabel('Χρώμα'), 'λευκό');
    await bringIntoView(t, fieldWithLabel('Πινακίδα'));
    await typeInto(t, fieldWithLabel('Πινακίδα'), 'ΑΒΗ 1234');
    await dismissKeyboard(t);
    await scrollAndTap(t, find.text('Αποθήκευση'));

    await idle(t, const Duration(milliseconds: 500));
    await bringIntoView(t, find.textContaining('Toyota Yaris'));
    await waitFor(t, find.textContaining('Toyota Yaris'));
    expect(e.backend.vehicles.values.expand((v) => v), hasLength(1));
    expect(e.backend.vehicles.values.first.single.plate, 'ΑΒΗ 1234');

    // Both ends from the place dialog, then the alternative road.
    await bringIntoView(t, find.text('Γράψε μια πόλη ή χωριό').first);
    await pickBothPlaces(t);
    await waitFor(t, find.text('25′ · 26 χλμ'));
    await scrollAndTap(t, find.text('25′ · 26 χλμ'));
    expect(
      e.map.last.lines.where((l) => l.style == LineStyle.route),
      isNotEmpty,
    );
    expect(
      e.map.last.lines.where((l) => l.style == LineStyle.alternative),
      isNotEmpty,
    );

    // The boot: two suitcases do not close the lid, so the seats go down.
    await scrollAndTap(t, find.text('Τι χωράει;'), scrollable: find.byType(Scrollable).last);
    await scrollAndTap(t, find.byType(Switch), scrollable: find.byType(Scrollable).last);
    await scrollAndTap(t, find.byTooltip('Μία βαλίτσα περισσότερη'),
        scrollable: find.byType(Scrollable).last);
    await tapOn(t, find.text('Τόσα χωράνε'));
    await waitFor(t, find.text('Δύο βαλίτσες, δύο μικρές'));

    // The price: whoever rides decides at the end.
    await scrollAndTap(t, find.byKey(const Key('offer-price')), scrollable: find.byType(Scrollable).last);
    await scrollAndTap(t, find.text('Ό,τι θέλει ο καθένας'), scrollable: find.byType(Scrollable).last);
    await tapOn(t, find.text('Έτοιμο'));
    await waitFor(t, find.text('Αποφασίζουν στο τέλος'));

    // Somebody to tell: asked once, right after publishing.
    e.backend.favorites = 2;
    await tapOn(t, find.text('Δημοσίευσε'));
    await waitFor(t, find.text('Ποιοι να το μάθουν;'));
    await tapOn(t, find.text('Πες το τους'));
    await waitFor(t, find.text('Η διαδρομή σου'));
    expect(e.backend.announcements.single['favorites'], isTrue);
    await waitFor(t, find.text('Κανείς ακόμα'));

    final published = e.backend.publishedRoutes.single;
    expect(published['kind'], 'oneoff');
    expect(published['pricing_mode'], 'free_contribution');
    expect(published['origin_label'], 'Αλεξανδρούπολη');
    expect(published['destination_label'], 'Φέρες');
    expect(published['via'], [25.9, 40.95]);
    expect(published['seats'], 1, reason: 'the back seats are down');
    expect(published['luggage_items'], {'suitcases': 2, 'cabins': 2, 'bulky': 0});
    expect(published['depart_earliest'], '07:30');
    expect(published['oneoff_date'], isA<String>());
    expect(e.backend.routes, hasLength(1));
    expect(e.backend.trips, hasLength(1));

    expectNoMissing(e.net);
    await endFilm(t);
  });
}
