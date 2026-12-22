import 'package:carpool/ui/blocked_screen.dart';
import 'package:carpool/ui/delete_account_screen.dart';
import 'package:carpool/ui/driver_setup_screen.dart';
import 'package:carpool/ui/my_routes_screen.dart';
import 'package:carpool/ui/profile_screen.dart';
import 'package:carpool/ui/user_profile_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../data/fixtures.dart';
import 'harness.dart';

void main() {
  testWidgets('secondary profile screens fit a narrow phone at large text', (
    tester,
  ) async {
    await phoneOf(tester, 320);
    final f = fakeApi({
      'GET /v1/me': const {
        'id': 'p1',
        'phone': '+306900000031',
        'name': 'Ελένη',
        'rating': 4.8,
      },
      'GET /v1/me/blocks': const {
        'blocked': [
          {'id': 'u2', 'name': 'Κώστας'},
        ],
      },
      'GET /v1/me/routes': {
        'routes': [routeJson],
      },
      'POST /v1/me/delete-code': const NoContent(),
    });
    final screens = <Widget>[
      ProfileScreen(api: f.api),
      DriverSetupScreen(api: f.api),
      MyRoutesScreen(api: f.api),
      UserProfileScreen(api: f.api, userId: 'u2', name: 'Κώστας'),
      BlockedScreen(api: f.api),
      DeleteAccountScreen(api: f.api, onDeleted: () async {}),
    ];
    for (final screen in screens) {
      await tester.pumpWidget(scaledApp(screen, scale: 1.5));
      await tester.pumpAndSettle();
      expect(
        tester.takeException(),
        isNull,
        reason: '${screen.runtimeType} overflowed',
      );
    }
  });
}
