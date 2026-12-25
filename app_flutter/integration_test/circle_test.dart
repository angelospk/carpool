// Who finds whom: the circle and how I travel from the profile, a group joined
// by its code, and a search that opens one circle more.
import 'package:carpool/core/athens_time.dart';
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

  testWidgets('a narrow circle: set it, join a group, open it for one search', (t) async {
    final e = E2E(t);
    await e.startSignedIn('+306900000031', name: 'Μαρία');
    await waitFor(t, find.text('Πού πας;'));
    await openTab(t, 'Εγώ');

    await scrollAndTap(t, find.text('Το κρεμμύδι μου'));
    await waitFor(t, find.text('Με ποιους ταξιδεύω;'));
    await scrollAndTap(t, find.text('Οι ομάδες μου'));
    await tapOn(t, find.text('Έτοιμο'));
    await waitFor(t, find.text('Σε βρίσκουν αγαπημένοι και ομάδες'));
    expect(e.backend.privacy['find_layer'], 2);

    await scrollAndTap(t, find.text('Ταξιδεύω έτσι'));
    await waitFor(t, find.text('Κάπνισμα'));
    await tapOn(t, find.text('Σε στάση'));
    await idle(t, const Duration(milliseconds: 500));
    expect(e.backend.travelPrefs, [
      {'topic': 'smoking', 'value': 1, 'must': false},
    ]);
    await tapOn(t, find.byTooltip('Πίσω'));

    await scrollAndTap(t, find.text('Μουσική'));
    await waitFor(t, find.byKey(const Key('music-new')));
    await typeInto(t, find.byKey(const Key('music-new')), 'Ρεμπέτικα');
    await dismissKeyboard(t);
    await scrollAndTap(t, find.byTooltip('Πρόσθεσε'));
    await waitFor(t, find.byType(InputChip));
    expect(e.backend.music, ['Ρεμπέτικα']);
    await tapOn(t, find.byTooltip('Πίσω'));

    await scrollAndTap(t, find.text('Οι κανόνες μου'));
    await waitFor(t, find.byType(Switch));
    await tapOn(t, find.byType(Switch).first);
    await idle(t, const Duration(milliseconds: 500));
    expect(e.backend.answerRules, hasLength(1));
    await tapOn(t, find.byTooltip('Πίσω'));

    await scrollAndTap(t, find.text('Επικοινωνία και επαφή ασφαλείας'));
    await scrollAndTap(t, find.text('Επαφή ασφαλείας'));
    await waitFor(t, find.byKey(const Key('contact-name')));
    await typeInto(t, find.byKey(const Key('contact-name')), 'Ελένη');
    await typeInto(t, find.byKey(const Key('contact-phone')), '6900000000');
    await dismissKeyboard(t);
    await tapOn(t, find.text('Έτοιμο'));
    await waitFor(t, find.text('Στείλε δοκιμαστικό'));
    expect(e.backend.safetyContact?['name'], 'Ελένη');
    await tapOn(t, find.byTooltip('Πίσω'));
    await tapOn(t, find.byTooltip('Πίσω'));

    await scrollAndTap(t, find.text('Ομάδες'));
    await bringIntoView(t, find.byKey(const Key('group-code')));
    await typeInto(t, find.byKey(const Key('group-code')), 'ACDE3467');
    await dismissKeyboard(t);
    await scrollAndTap(t, find.byTooltip('Μπες στην ομάδα'));
    await waitFor(t, find.text('18 άτομα, 6 διαδρομές αυτή την εβδομάδα'));
    await tapOn(t, find.byTooltip('Πίσω'));

    await scrollAndTap(t, find.text('Στήριξε το έργο'));
    await waitFor(t, find.text('Όλα τα άλλα μένουν δωρεάν για όλους.'));
    await tapOn(t, find.byTooltip('Πίσω'));

    await openTab(t, 'Ραντάρ');
    await waitFor(t, find.text('Τι ψάχνω'));

    await openTab(t, 'Αρχική');
    await tapOn(t, find.byKey(const Key('bell')));
    await waitFor(t, find.text('Ειδοποιήσεις'));
    await tapOn(t, find.byTooltip('Πίσω'));
    await tapOn(t, find.text('Πού πας;'));
    await waitFor(t, find.text('Δες επιλογές'));
    await pickBothPlaces(t);
    await bringIntoView(t, find.text('Ψάχνω σε αγαπημένους και ομάδες'));
    await scrollAndTap(t, buttonWithText('Δες επιλογές'));
    await waitFor(t, find.text('Στους δικούς σου δεν βρήκα'));
    await tapOn(t, find.text('Άνοιξέ το για τώρα'));
    await waitFor(t, find.text('Πες μου όταν βγει'));
    // For this search only.
    expect(e.backend.privacy['find_layer'], 2);

    expectNoMissing(e.net);
    await endFilm(t);
  });
}
