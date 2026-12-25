import 'package:carpool/core/athens_time.dart';
import 'package:carpool/ui/guest/guest_req_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'harness.dart';

Map<String, Object?> guest(String id, String name, {Object? amount = 7}) => {
  'id': id,
  'name': name,
  'stop': 'Έξω από το ΚΤΕΛ',
  'destination': 'Κομοτηνή',
  'seats': 1,
  'depart': '2026-12-26T15:40:00Z',
  'expires_at': '2026-12-26T15:35:00Z',
  'amount_eur': ?amount,
  'revealed': false,
};

void main() {
  setUpAll(() {
    initAthensTime();
  });

  testWidgets('talk first, then decide, with the code typed in', (
    tester,
  ) async {
    await bigPhone(tester);
    final dialled = <Uri>[];
    final routes = <String, Object>{
      'GET /v1/guest/requests': {
        'requests': [guest('g1', 'Γιώργος')],
      },
      'POST /v1/guest/requests/g1/reveal': {'phone': '+306900000002'},
      'POST /v1/guest/requests/g1/accept': const Fail(409, 'guest_code'),
    };
    final fake = fakeApi(routes);
    await tester.pumpWidget(
      scaledApp(
        GuestReqScreen(
          api: fake.api,
          dial: (u) async {
            dialled.add(u);
            return true;
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Παίρνεις τον επισκέπτη;'), findsOneWidget);
    expect(find.text('Χωρίς λογαριασμό και κριτικές'), findsOneWidget);
    expect(find.text('έως 7 €'), findsOneWidget);
    expect(find.textContaining('+30690'), findsNothing);
    expect(find.text('Τον παίρνω'), findsNothing, reason: 'talk first');

    await tester.tap(find.text('Μίλα του πρώτα'));
    await tester.pumpAndSettle();
    expect(dialled.single.toString(), 'tel:+306900000002');
    expect(find.text('Τι είπατε;'), findsOneWidget);
    expect(find.text('+306900000002'), findsOneWidget);

    await tester.tap(find.text('Δεν το σήκωσε'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Μίλα του πρώτα'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Τον παίρνω'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '4827');
    await tester.pump();
    await tester.tap(find.text('Τον παίρνω'));
    await tester.pumpAndSettle();
    expect(fake.bodies['POST /v1/guest/requests/g1/accept'], {'code': '4827'});
    expect(find.text('Ο κωδικός δεν είναι σωστός'), findsOneWidget);

    routes['POST /v1/guest/requests/g1/accept'] = const NoContent();
    routes['GET /v1/guest/requests'] = {'requests': <Object>[]};
    await tester.tap(find.text('Τον παίρνω'));
    await tester.pumpAndSettle();
    expect(find.text('Κλείστηκε: Γιώργος'), findsOneWidget);
  });

  testWidgets('no figure, no amount; «Δεν μπορώ» asks for no phone', (
    tester,
  ) async {
    await bigPhone(tester);
    final routes = <String, Object>{
      'GET /v1/guest/requests': {
        'requests': [guest('g1', 'Μαρία', amount: null)],
      },
      'POST /v1/guest/requests/g1/decline': const NoContent(),
    };
    final fake = fakeApi(routes);
    await tester.pumpWidget(scaledApp(GuestReqScreen(api: fake.api)));
    await tester.pumpAndSettle();
    expect(find.text('Συνεισφορά'), findsNothing);

    routes['GET /v1/guest/requests'] = {'requests': <Object>[]};
    await tester.tap(find.text('Δεν μπορώ'));
    await tester.pumpAndSettle();
    expect(fake.calls, contains('POST /v1/guest/requests/g1/decline'));
    expect(fake.calls.where((c) => c.endsWith('/reveal')), isEmpty);
    expect(find.text('Κανένα αίτημα τώρα'), findsOneWidget);
  });

  testWidgets('fits a narrow phone with large text', (tester) async {
    await phoneOf(tester, 320);
    final fake = fakeApi({
      'GET /v1/guest/requests': {
        'requests': [guest('g1', 'Κωνσταντίνος-Παναγιώτης Μακρυγιαννόπουλος')],
      },
      'POST /v1/guest/requests/g1/reveal': {'phone': '+306900000002'},
    });
    await tester.pumpWidget(
      scaledApp(
        GuestReqScreen(api: fake.api, dial: (_) async => true),
        scale: 1.5,
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.scrollUntilVisible(
      find.text('Μίλα του πρώτα'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Μίλα του πρώτα'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
