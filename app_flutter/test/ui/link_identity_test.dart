import 'package:carpool/data/signin.dart';
import 'package:carpool/ui/auth/link_identity.dart';
import 'package:carpool/ui/profile_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'harness.dart';

IdentityProvider? _mock(SignInProvider p) => FakeIdentityProvider('mock:${p.name}-me');

void main() {
  Widget host(Widget child) => scaledApp(Scaffold(body: child));

  testWidgets('links Google to the account in use', (tester) async {
    final fake = fakeApi({'POST /v1/me/identities/google': const NoContent()});
    await tester.pumpWidget(host(LinkIdentity(api: fake.api, identity: _mock)));
    await tester.tap(find.text('Σύνδεση με Google'));
    await tester.pumpAndSettle();
    expect(fake.bodies['POST /v1/me/identities/google'], {'identity_token': 'mock:google-me'});
    expect(find.text('Συνδέθηκε με Google'), findsOneWidget);
    expect(find.text('Σύνδεση με Apple'), findsOneWidget);
  });

  testWidgets('says so when the identity is in use', (tester) async {
    final fake = fakeApi({
      'POST /v1/me/identities/apple': const Fail(409, 'identity_in_use'),
    });
    await tester.pumpWidget(host(LinkIdentity(api: fake.api, identity: _mock)));
    await tester.tap(find.text('Σύνδεση με Apple'));
    await tester.pumpAndSettle();
    expect(find.text('Αυτός ο λογαριασμός Google ή Apple χρησιμοποιείται ήδη.'), findsOneWidget);
    expect(find.text('Σύνδεση με Apple'), findsOneWidget);
  });

  testWidgets('no SDK, no button', (tester) async {
    final fake = fakeApi({});
    await tester.pumpWidget(host(LinkIdentity(api: fake.api, identity: (_) => null)));
    expect(find.byType(Text), findsNothing);
  });

  testWidgets('sits under the profile', (tester) async {
    await bigPhone(tester);
    final fake = fakeApi({
      'GET /v1/me': {'id': 'u1', 'name': 'Μαρία', 'phone': '+306900000001'},
    });
    await tester.pumpWidget(scaledApp(ProfileScreen(api: fake.api, identity: _mock)));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Σύνδεση με Google'), 200,
        scrollable: find.byType(Scrollable).first);
    expect(find.text('Σύνδεση με Google'), findsOneWidget);
  });
}
