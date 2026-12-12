import 'package:carpool/ui/theme.dart';
import 'package:carpool/ui/trip_ticket.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fonts.dart';

/// The six states of §3.4, per role: the status text and the main action.
const _expected = <(TicketRole, TripState), (String, String)>{
  (TicketRole.passenger, TripState.open): ('Ψάχνουμε θέση', 'Δες το αίτημα'),
  (TicketRole.passenger, TripState.asking): ('Περιμένεις απάντηση', 'Δες το αίτημα'),
  (TicketRole.passenger, TripState.matched): ('Έχεις θέση', 'Δες το σημείο'),
  (TicketRole.passenger, TripState.cancelled): ('Η κράτηση ακυρώθηκε', 'Νέα διαδρομή'),
  (TicketRole.passenger, TripState.expired): ('Δεν βρέθηκε θέση', 'Ψάξε ξανά'),
  (TicketRole.passenger, TripState.completed): ('Φτάσατε', 'Ξανά'),
  (TicketRole.driver, TripState.open): ('Η διαδρομή δημοσιεύτηκε', 'Δες τη διαδρομή'),
  (TicketRole.driver, TripState.asking): ('Σου ζητούν θέση', 'Απάντησε'),
  (TicketRole.driver, TripState.matched): ('Έχεις επιβάτη', 'Δες το σημείο'),
  (TicketRole.driver, TripState.cancelled): ('Η διαδρομή ακυρώθηκε', 'Νέα διαδρομή'),
  (TicketRole.driver, TripState.expired): ('Η αναχώρηση πέρασε χωρίς κράτηση', 'Ξανά'),
  (TicketRole.driver, TripState.completed): ('Η διαδρομή ολοκληρώθηκε', 'Ξανά'),
};

TripTicket _ticket(
  TicketRole role,
  TripState state, {
  String? staleSince,
  VoidCallback? onAction,
}) =>
    TripTicket(
      role: role,
      state: state,
      dayText: 'Αύριο · Δευ 14 Δεκ',
      timeText: '07:35',
      timeCaption: 'παραλαβή · σε 10 ώρες',
      fromName: 'Λιμάνι',
      fromArea: 'Αλεξανδρούπολη',
      toName: 'Κέντρο',
      toArea: 'Κομοτηνή',
      durationText: '~45′',
      party: const TicketParty(
        name: 'Μαρία Κωνσταντινίδου',
        car: 'Toyota Yaris · λευκό',
        plate: 'ΑΒΗ 1234',
      ),
      amountText: '12,37 €',
      amountCaption: 'συνεισφορά',
      staleSince: staleSince,
      onRetry: staleSince == null ? null : () {},
      onAction: onAction,
    );

Widget _host(Widget child, {double scale = 1}) => MaterialApp(
      theme: carpoolTheme(),
      home: Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
          child: Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(18),
              child: child,
            ),
          ),
        ),
      ),
    );

void main() {
  setUpAll(loadAppFonts);

  testWidgets('ticketShowsCorrectStatusForEachRole', (tester) async {
    for (final entry in _expected.entries) {
      final (role, state) = entry.key;
      final (status, action) = entry.value;
      expect(tripStatusText(role, state), status, reason: '$role $state');
      expect(tripActionText(role, state), action, reason: '$role $state');

      var tapped = 0;
      await tester.pumpWidget(_host(_ticket(role, state, onAction: () => tapped++)));
      expect(find.text(status), findsOneWidget, reason: '$role $state');
      expect(find.text(action), findsOneWidget, reason: '$role $state');
      expect(find.text('07:35'), findsOneWidget);
      expect(find.text('Λιμάνι'), findsOneWidget);
      expect(find.text('Κέντρο'), findsOneWidget);
      expect(find.text('ΑΒΗ 1234'), findsOneWidget);
      expect(find.text('ΜΚ'), findsOneWidget, reason: 'the other party as initials');

      await tester.tap(find.text(action));
      expect(tapped, 1, reason: '$role $state');
    }
  });

  testWidgets('without an action handler the ticket shows no button', (tester) async {
    await tester.pumpWidget(_host(_ticket(TicketRole.passenger, TripState.matched)));
    expect(find.text('Δες το σημείο'), findsNothing);
    expect(find.text('Έχεις θέση'), findsOneWidget);
  });

  testWidgets('a stale ticket says when it was last updated and keeps the booking', (tester) async {
    await tester.pumpWidget(_host(_ticket(TicketRole.passenger, TripState.matched, staleSince: 'χθες 21:02')));
    expect(find.text('Δεν ενημερώθηκε'), findsOneWidget);
    expect(find.textContaining('χθες 21:02'), findsOneWidget);
    expect(find.text('Έχεις θέση'), findsOneWidget, reason: 'never an empty space where a booking was');
    expect(find.text('Ξανά'), findsOneWidget, reason: 'the retry on the banner');
  });

  testWidgets('a ticket with only the required fields lays out', (tester) async {
    await tester.pumpWidget(_host(const TripTicket(
      role: TicketRole.passenger,
      state: TripState.open,
      dayText: 'Σήμερα',
      timeText: '07:00–08:00',
      fromName: 'Αλεξανδρούπολη',
      toName: 'Κομοτηνή',
    )));
    expect(tester.takeException(), isNull);
    expect(find.text('Ψάχνουμε θέση'), findsOneWidget);
  });

  for (final width in [320.0, 390.0]) {
    for (final scale in [1.0, 1.5]) {
      testWidgets('no overflow at $width px, text ×$scale', (tester) async {
        tester.view.physicalSize = Size(width, 1400);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        for (final entry in _expected.keys) {
          final (role, state) = entry;
          for (final stale in [null, 'χθες 21:02']) {
            await tester.pumpWidget(
              _host(_ticket(role, state, staleSince: stale, onAction: () {}), scale: scale),
            );
            expect(tester.takeException(), isNull, reason: '$role $state stale=$stale');
          }
        }
      });
    }
  }
}
