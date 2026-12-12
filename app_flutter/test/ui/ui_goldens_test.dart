import 'package:carpool/core/athens_time.dart';
import 'package:carpool/data/models.dart';
import 'package:carpool/ui/journey_fields.dart';
import 'package:carpool/ui/theme.dart';
import 'package:carpool/ui/trip_ticket.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'harness.dart';
import 'fonts.dart';

/// Pictures of the new pieces at 390×844 for the owner to look at. They run
/// only with --update-goldens: pixels differ between machines, so CI does not
/// compare them.
///
///   flutter test test/ui/ui_goldens_test.dart --update-goldens
void main() {
  setUpAll(() async {
    initAthensTime();
    await loadAppFonts();
  });

  Future<void> phone(WidgetTester tester) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
  }

  Widget page(List<Widget> children) => MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: carpoolTheme(),
        home: Scaffold(
          body: SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
            ),
          ),
        ),
      );

  TripTicket ticket(TicketRole role, TripState state, {String? stale}) => TripTicket(
        role: role,
        state: state,
        dayText: stale == null ? 'Αύριο · Δευ 14 Δεκ' : 'Σήμερα · Δευ 14 Δεκ',
        timeText: '07:35',
        timeCaption: stale == null ? 'παραλαβή · σε 10 ώρες' : 'παραλαβή · σε 45′',
        fromName: 'Λιμάνι',
        fromArea: 'Αλεξανδρούπολη',
        toName: 'Κέντρο',
        toArea: 'Κομοτηνή',
        durationText: '~45′',
        party: role == TicketRole.passenger
            ? const TicketParty(name: 'Μαρία Κ.', initials: 'ΜΚ', car: 'Toyota Yaris · λευκό', plate: 'ΑΒΗ 1234')
            : const TicketParty(name: 'Γιώργος Π.', initials: 'ΓΠ', car: '1 θέση · Λιμάνι'),
        amountText: '2,37 €',
        amountCaption: 'συνεισφορά',
        staleSince: stale,
        onRetry: stale == null ? null : () {},
        onAction: () {},
      );

  testWidgets('trip ticket', (tester) async {
    await phone(tester);
    await tester.pumpWidget(page([
      ticket(TicketRole.passenger, TripState.matched),
      const SizedBox(height: 18),
      ticket(TicketRole.driver, TripState.asking),
    ]));
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('../goldens/trip_ticket.png'));
  }, skip: !autoUpdateGoldenFiles);

  testWidgets('trip ticket, stale and other states', (tester) async {
    await phone(tester);
    await tester.pumpWidget(page([
      ticket(TicketRole.passenger, TripState.matched, stale: 'χθες 21:02'),
      const SizedBox(height: 18),
      const TripTicket(
        role: TicketRole.passenger,
        state: TripState.expired,
        dayText: 'Αύριο · Δευ 14 Δεκ',
        timeText: '07:00–08:00',
        fromName: 'Αλεξανδρούπολη',
        toName: 'Κομοτηνή',
      ),
    ]));
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('../goldens/trip_ticket_stale.png'));
  }, skip: !autoUpdateGoldenFiles);

  testWidgets('journey fields', (tester) async {
    await phone(tester);
    final api = fakeApi(const {}).api;
    await tester.pumpWidget(page([
      const Text('Πού θες να πας;', style: TextStyle(fontSize: 23, fontWeight: FontWeight.w800, letterSpacing: -0.7)),
      const SizedBox(height: 12),
      JourneyFields(
        api: api,
        from: const Place(id: 'a', name: 'Λιμάνι', area: 'Αλεξ/πολη', lat: 40.84, lon: 25.87),
        to: const Place(id: 'b', name: 'Κομοτηνή', area: '', lat: 41.12, lon: 25.4),
        onPlacesChanged: (_, _) {},
        today: DateTime(2026, 12, 13),
        lastDay: DateTime(2027, 1, 3),
        day: DateTime(2026, 12, 14),
        onDayChanged: (_) {},
        windowStart: const TimeOfDay(hour: 7, minute: 30),
        windowEnd: const TimeOfDay(hour: 7, minute: 40),
        onWindowChanged: (_, _) {},
        seats: 1,
        maxSeats: 4,
        onSeatsChanged: (_) {},
      ),
    ]));
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('../goldens/journey_fields.png'));
  }, skip: !autoUpdateGoldenFiles);
}
