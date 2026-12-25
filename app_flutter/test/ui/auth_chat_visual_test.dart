import 'package:carpool/ui/auth/about_screen.dart';
import 'package:carpool/ui/auth/phone_screen.dart';
import 'package:carpool/ui/auth/welcome_screen.dart';
import 'package:carpool/ui/place_search.dart';
import 'package:carpool/ui/trip_chat.dart';
import 'package:carpool/core/athens_time.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../data/fixtures.dart';
import 'harness.dart';

void main() {
  setUpAll(initAthensTime);

  testWidgets('secondary screens fit a narrow phone at large text', (
    tester,
  ) async {
    await phoneOf(tester, 320, height: 844);
    final phoneApi = fakeApi(const {}).api;

    await tester.pumpWidget(scaledApp(WelcomeScreen(api: phoneApi), scale: 1.5));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(scaledApp(PhoneScreen(api: phoneApi), scale: 1.5));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(
      scaledApp(AboutScreen(api: phoneApi, signupToken: 'token'), scale: 1.5),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(
      scaledApp(PlaceSearchDialog(api: phoneApi, title: 'Πού;'), scale: 1.5),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    final chatApi = fakeApi({
      'GET /v1/trips/occ1/messages': {
        'messages': [
          messageJson('m1', 'd1', 'Νίκος', 'Καλημέρα, στις 7:30 εκεί'),
        ],
      },
    }).api;
    await tester.pumpWidget(
      scaledApp(
        Scaffold(
          body: ListView(
            padding: const EdgeInsets.all(18),
            children: [
              TripChat(
                api: chatApi,
                tripId: 'occ1',
                myId: 'p1',
                poll: Duration.zero,
              ),
            ],
          ),
        ),
        scale: 1.5,
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
