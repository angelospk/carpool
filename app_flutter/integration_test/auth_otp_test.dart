// Phone → OTP → sign-up with an invite code, then sign out and sign back in
// with the same number: a wrong code is refused and the right one opens home.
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

  testWidgets('phone OTP signs up with an invite, then signs back in', (
    t,
  ) async {
    final e = E2E(t);
    e.backend.requiredInvite = 'AB12CD';
    await e.startSignedOut();

    await tapOn(t, find.text('Ξεκίνα'));
    await typeInto(t, find.byType(TextField), '6900000001');
    await dismissKeyboard(t);
    await tapOn(t, buttonWithText('Στείλε κωδικό'));
    await waitFor(t, find.text('Γράψε τον κωδικό'));
    expect(
      t.widget<TextField>(find.byType(TextField)).controller!.text,
      '123456',
      reason: 'DEV_MODE fills the code the server returned',
    );
    await tapOn(t, find.widgetWithText(FilledButton, 'Συνέχεια'));

    await waitFor(t, find.text('Πώς σε λένε;'));
    await typeInto(t, find.byType(TextField).first, 'Ελένη Τεστ');
    await dismissKeyboard(t);
    await tapOn(t, find.text('Πόλη ή χωριό'));
    await pickPlace(t, typed: 'Φερ', name: 'Φέρες');
    await waitFor(t, find.text('Φέρες · Έβρος'));

    await scrollAndTap(t, find.text('Ημερομηνία γέννησης, δεν φαίνεται πουθενά'));
    await waitFor(t, find.text('ΟΚ'));
    await tapOn(t, find.text('ΟΚ'));
    await dismissKeyboard(t);

    final invite = find.byType(TextField).last;
    await bringIntoView(t, invite);
    await typeInto(t, invite, 'ab12cd');
    await dismissKeyboard(t);
    await scrollAndTap(t, buttonWithText('Έτοιμο'));

    await waitFor(t, find.text('Θέλω θέση'));
    expect(e.backend.usersByPhone['+306900000001']?.name, 'Ελένη Τεστ');
    expect(e.backend.usersByPhone['+306900000001']?.homePlaceId, 'pl-feres');

    // Sign out through the profile, then sign in again: wrong code first.
    await openTab(t, 'Εγώ');
    await waitFor(t, find.text('Το προφίλ σου'));
    await scrollAndTap(t, find.text('Αποσύνδεση'));
    await waitFor(t, find.byType(AlertDialog));
    await tapOn(
      t,
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.widgetWithText(FilledButton, 'Αποσύνδεση'),
      ),
    );
    await tapOn(t, find.text('Έχω λογαριασμό'));

    await typeInto(t, find.byType(TextField), '6900000001');
    await dismissKeyboard(t);
    await tapOn(t, buttonWithText('Στείλε κωδικό'));
    await waitFor(t, find.text('Γράψε τον κωδικό'));
    await typeInto(t, find.byType(TextField), '000000');
    await dismissKeyboard(t);
    await tapOn(t, find.widgetWithText(FilledButton, 'Συνέχεια'));
    await waitFor(t, find.text('Λάθος ή ληγμένος κωδικός'));

    await typeInto(t, find.byType(TextField), '123456');
    expect(
      t.widget<TextField>(find.byType(TextField)).controller!.text,
      '123456',
    );
    await dismissKeyboard(t);
    await idle(t, const Duration(milliseconds: 300));
    await tapOn(t, find.widgetWithText(FilledButton, 'Συνέχεια'));
    await waitFor(t, find.text('Θέλω θέση'));
    await openTab(t, 'Εγώ');
    await waitFor(t, find.textContaining('Ελένη'));

    // Sign out again, and come in as somebody new through Google.
    await scrollAndTap(t, find.text('Αποσύνδεση'));
    await waitFor(t, find.byType(AlertDialog));
    await tapOn(
      t,
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.widgetWithText(FilledButton, 'Αποσύνδεση'),
      ),
    );
    await tapOn(t, find.text('Ξεκίνα'));
    await dismissKeyboard(t);
    await scrollAndTap(t, buttonWithText('Google'));
    await waitFor(t, find.text('Πώς σε λένε;'));
    await typeInto(t, find.byType(TextField).first, 'Μαρία Τεστ');
    await dismissKeyboard(t);
    await tapOn(t, find.text('Πόλη ή χωριό'));
    await pickPlace(t, typed: 'Φερ', name: 'Φέρες');
    await scrollAndTap(t, find.text('Ημερομηνία γέννησης, δεν φαίνεται πουθενά'));
    await tapOn(t, find.text('ΟΚ'));
    await scrollAndTap(t, buttonWithText('Έτοιμο'));
    await waitFor(t, find.text('Θέλω θέση'));

    expectNoMissing(e.net);
    await endFilm(t);
  });
}
