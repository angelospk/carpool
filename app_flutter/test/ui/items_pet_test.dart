import 'package:carpool/data/models.dart';
import 'package:carpool/ui/items_screen.dart';
import 'package:carpool/ui/pet_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'harness.dart';

void main() {
  testWidgets('a tap adds a thing, a hold takes it back, the boot stops at four', (tester) async {
    await bigPhone(tester);
    Things? chosen;
    final fake = fakeApi({});
    await tester.pumpWidget(scaledApp(Builder(
      builder: (context) => TextButton(
        onPressed: () async => chosen = await Navigator.of(context).push<Things>(MaterialPageRoute(
          builder: (_) => ItemsScreen(api: fake.api, initial: const Things()),
        )),
        child: const Text('go'),
      ),
    )));
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();

    for (var i = 0; i < 5; i++) {
      await tester.tap(find.byKey(const Key('thing-suit')));
      await tester.pump();
    }
    await tester.pump();
    await tester.longPress(find.byKey(const Key('thing-suit')));
    await tester.tap(find.byKey(const Key('thing-cage')));
    await tester.pump();
    await tester.tap(find.text('Έτοιμο'));
    await tester.pumpAndSettle();

    expect(chosen!.suitcase, 3);
    expect(chosen!.pet, isTrue);
    expect(thingsSummary(chosen!), 'Τρεις βαλίτσες, ένα κατοικίδιο');
  });

  testWidgets('the card of the animal is saved as filled', (tester) async {
    await bigPhone(tester);
    final fake = fakeApi({'PUT /v1/me/pet': const NoContent()});
    await tester.pumpWidget(scaledApp(PetScreen(api: fake.api)));

    await tester.tap(find.text('Γάτα'));
    await tester.tap(find.text('Μεσαίο'));
    await tester.enterText(find.widgetWithText(TextField, 'Όνομα'), 'Μίσα');
    await tester.tap(find.byType(Switch));
    await tester.pump();
    await tester.tap(find.text('Αποθήκευση'));
    await tester.pumpAndSettle();

    expect(fake.bodies['PUT /v1/me/pet'], {
      'species': 'cat',
      'size': 'medium',
      'name': 'Μίσα',
      'caged': true,
      'note': '',
    });
  });
}
