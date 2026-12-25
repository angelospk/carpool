import 'package:carpool/core/athens_time.dart';
import 'package:carpool/data/api.dart';
import 'package:carpool/data/signin.dart';
import 'package:carpool/ui/app_scope.dart';
import 'package:carpool/ui/auth/about_screen.dart';
import 'package:carpool/ui/auth/code_screen.dart';
import 'package:carpool/ui/auth/identity.dart';
import 'package:carpool/ui/auth/phone_screen.dart';
import 'package:carpool/ui/auth/welcome_screen.dart';
import 'package:carpool/ui/delete_account_screen.dart';
import 'package:carpool/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'harness.dart';

const _tokens = {'access_token': 'new-access', 'refresh_token': 'new-refresh'};
const _ticket = {'signup_token': 'ticket-1', 'display_name': 'Ελένη Τεστ'};
const _fere = {'id': 'pl-fere', 'name': 'Φέρες', 'area': 'Έβρος', 'lat': 40.9, 'lon': 26.2, 'kind': 'town'};

IdentityProvider? _mock(SignInProvider p) => FakeIdentityProvider('mock:${p.name}');
IdentityProvider? _none(SignInProvider p) => null;

int _signedIn = 0;

Future<void> _pump(WidgetTester t, Api api, Widget home) async {
  _signedIn = 0;
  await phoneOf(t, 390);
  await t.pumpWidget(AppScope(
    api: api,
    signedIn: false,
    onSignedIn: () => _signedIn++,
    onSignedOut: () async {},
    openRoute: (_) {},
    child: MaterialApp(theme: carpoolTheme(), home: home),
  ));
  await t.pumpAndSettle();
}

Future<void> _tap(WidgetTester t, Finder f) async {
  await t.ensureVisible(f);
  await t.pumpAndSettle();
  await t.tap(f);
  await t.pumpAndSettle();
}

Future<void> _fillAbout(WidgetTester t) async {
  await _tap(t, find.text('Πόλη ή χωριό'));
  await t.enterText(find.byType(TextField).last, 'Φερ');
  await t.pump(const Duration(milliseconds: 300));
  await t.pumpAndSettle();
  await _tap(t, find.text('Φέρες'));
  await _tap(t, find.text('Ημερομηνία γέννησης, δεν φαίνεται πουθενά'));
  await _tap(t, find.text('OK'));
}

void main() {
  setUpAll(initAthensTime);

  testWidgets('welcome leads to the phone screen', (t) async {
    final f = fakeApi(const {});
    await _pump(t, f.api, WelcomeScreen(api: f.api, identity: _mock));
    expect(find.text('Κάποιος πάει ήδη εκεί που πας'), findsOneWidget);
    expect(find.text('Κομοτηνή'), findsNothing, reason: 'a sample, not data');
    await _tap(t, find.text('Ξεκίνα'));
    expect(find.text('Ποιο είναι το κινητό σου;'), findsOneWidget);
    await _tap(t, find.byTooltip('Πίσω'));
    await _tap(t, find.text('Έχω λογαριασμό'));
    expect(find.text('Στείλε κωδικό'), findsOneWidget);
  });

  testWidgets('the code screen says where and until when', (t) async {
    final f = fakeApi({
      'POST /v1/auth/otp/request': const {'expires_at': '2030-01-01T10:31:00Z'},
    });
    await _pump(t, f.api, PhoneScreen(api: f.api, identity: _none));
    await t.enterText(find.byType(TextField), '6900000000');
    await t.pump();
    await _tap(t, find.text('Στείλε κωδικό'));
    expect(find.text('Γράψε τον κωδικό'), findsOneWidget);
    expect(find.text('Στάλθηκε στο 690 000 0000. Ισχύει έως 12:31.'), findsOneWidget);
    expect(find.text('Στείλε νέο'), findsOneWidget);
    expect(find.text('Άλλος αριθμός'), findsOneWidget);
  });

  testWidgets('with no expiry from the server none is shown', (t) async {
    final f = fakeApi(const {});
    await _pump(t, f.api, CodeScreen(api: f.api, phone: '+306900000000'));
    expect(find.text('Στάλθηκε στο 690 000 0000.'), findsOneWidget);
  });

  testWidgets('a right code says so before moving on', (t) async {
    final f = fakeApi({'POST /v1/auth/otp/verify': _tokens});
    await _pump(t, f.api, CodeScreen(api: f.api, phone: '+306900000000'));
    await t.enterText(find.byType(TextField), '123456');
    await t.pump();
    await t.tap(find.text('Συνέχεια'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    expect(find.text('Σωστός. Πάμε.'), findsOneWidget);
    expect(_signedIn, 0);
    await t.pumpAndSettle();
    expect(_signedIn, 1);
  });

  testWidgets('Google signs a known account straight in', (t) async {
    final f = fakeApi({'POST /v1/auth/identity/google': _tokens});
    await _pump(t, f.api, PhoneScreen(api: f.api, identity: _mock));
    expect(find.text('Και με αυτά, το κινητό το ζητάμε μία φορά'), findsOneWidget);
    await _tap(t, find.text('Google'));
    expect(f.bodies['POST /v1/auth/identity/google'], {'identity_token': 'mock:google'});
    expect(_signedIn, 1);
  });

  testWidgets('a new Apple account goes through about, with gender and the typed number', (t) async {
    final f = fakeApi({
      'POST /v1/auth/identity/apple': _ticket,
      'POST /v1/auth/identity/signup/complete': _tokens,
      'PATCH /v1/me': {'id': 'u1', 'name': 'Ελένη Τεστ'},
      'PUT /v1/me/contact-phone': const NoContent(),
      'GET /v1/places': {'places': [_fere]},
    });
    await _pump(t, f.api, PhoneScreen(api: f.api, identity: _mock));
    await t.enterText(find.byType(TextField), '6900000000');
    await t.pump();
    await _tap(t, find.text('Apple'));
    expect(find.text('Πώς σε λένε;'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Ελένη Τεστ'), findsOneWidget);
    await _fillAbout(t);
    await _tap(t, find.text('Γυναίκα'));
    await _tap(t, find.text('Έτοιμο'));
    final body = f.bodies['POST /v1/auth/identity/signup/complete'] as Map;
    expect(body['signup_token'], 'ticket-1');
    expect(body['home_place_id'], 'pl-fere');
    expect(f.bodies['PATCH /v1/me'], {'gender': 'female'});
    expect(f.bodies['PUT /v1/me/contact-phone'], {'phone': '+306900000000'});
    expect(_signedIn, 1);
  });

  testWidgets('«Δεν λέω» and no number send neither', (t) async {
    final f = fakeApi({
      'POST /v1/auth/identity/google': _ticket,
      'POST /v1/auth/identity/signup/complete': _tokens,
      'GET /v1/places': {'places': [_fere]},
    });
    await _pump(t, f.api, PhoneScreen(api: f.api, identity: _mock));
    await _tap(t, find.text('Google'));
    await _fillAbout(t);
    await _tap(t, find.text('Δεν λέω'));
    await _tap(t, find.text('Έτοιμο'));
    expect(f.calls, isNot(contains('PATCH /v1/me')));
    expect(f.calls, isNot(contains('PUT /v1/me/contact-phone')));
    expect(_signedIn, 1);
  });

  testWidgets('without a token source there is no Google or Apple', (t) async {
    final f = fakeApi(const {});
    await _pump(t, f.api, PhoneScreen(api: f.api, identity: _none));
    expect(find.text('Google'), findsNothing);
    expect(find.text('Apple'), findsNothing);
    expect(find.text('Και με αυτά, το κινητό το ζητάμε μία φορά'), findsNothing);
  });

  test('the mock is never in a release build unless asked for', () {
    expect(mockIdentityAllowed(release: true, defined: false), isFalse);
    expect(mockIdentityAllowed(release: true, defined: true), isTrue);
    expect(mockIdentityAllowed(release: false, defined: false), isTrue);
  });

  testWidgets('a wrong birth date says the date is wrong', (t) async {
    final f = fakeApi({
      'POST /v1/auth/identity/signup/complete': const Fail(400, 'invalid_birth_date'),
      'GET /v1/places': {'places': [_fere]},
    });
    await _pump(t, f.api, AboutScreen(api: f.api, signupToken: 's', identitySignup: true, initialName: 'Ελένη'));
    await _fillAbout(t);
    await _tap(t, find.text('Έτοιμο'));
    expect(find.text('Η ημερομηνία γέννησης δεν είναι σωστή.'), findsOneWidget);
    expect(find.textContaining('18'), findsNothing);
  });

  test('a birth date of today or later is wrong, not underage', () {
    final now = DateTime(2026, 6, 15);
    expect(birthDateProblem(DateTime(2026, 6, 15), now), 'Η ημερομηνία γέννησης δεν είναι σωστή.');
    expect(birthDateProblem(DateTime(2027, 1, 1), now), 'Η ημερομηνία γέννησης δεν είναι σωστή.');
    expect(birthDateProblem(DateTime(2010, 1, 1), now), 'Πρέπει να είσαι 18 ετών.');
    expect(birthDateProblem(DateTime(2008, 6, 15), now), isNull);
  });

  testWidgets('an account with no login phone is deleted with its identity', (t) async {
    var deleted = 0;
    final f = fakeApi({
      'POST /v1/me/delete-code': const Fail(409, 'identity_required'),
      'DELETE /v1/me': const NoContent(),
    });
    await _pump(t, f.api, DeleteAccountScreen(api: f.api, identity: _mock, onDeleted: () async => deleted++));
    expect(find.byType(TextField), findsNothing);
    expect(find.text('Σου στείλαμε κωδικό με SMS'), findsNothing);
    await _tap(t, find.text('Διαγραφή με Google'));
    expect(f.bodies['DELETE /v1/me'], {'provider': 'google', 'identity_token': 'mock:google'});
    expect(deleted, 1);
  });
}
