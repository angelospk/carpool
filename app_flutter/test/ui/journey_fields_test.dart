import 'package:carpool/core/athens_time.dart';
import 'package:carpool/data/models.dart';
import 'package:carpool/ui/journey_fields.dart';
import 'package:carpool/ui/publish_screen.dart';
import 'package:carpool/ui/search_screen.dart';
import 'package:carpool/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/timezone.dart' as tz;

import 'harness.dart';

const _alex = Place(id: 'pl-alex', name: 'Αλεξανδρούπολη', area: 'Έβρος', lat: 40.85, lon: 25.87);
const _fere = Place(id: 'pl-fere', name: 'Φέρες', area: 'Έβρος', lat: 40.9, lon: 26.2);

/// What the host saw JourneyFields report.
class _Seen {
  DateTime? day;
  TimeOfDay? start;
  TimeOfDay? end;
  int? seats;
  Place? from;
  Place? to;
}

/// Holds the state JourneyFields reports, the way a screen does.
class _Host extends StatefulWidget {
  const _Host({required this.seen, required this.today, required this.start, required this.end});
  final _Seen seen;
  final DateTime today;
  final TimeOfDay start;
  final TimeOfDay end;
  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  late DateTime _day = widget.today;
  late TimeOfDay _start = widget.start;
  late TimeOfDay _end = widget.end;
  int _seats = 1;
  Place? _from = _alex;
  Place? _to = _fere;

  @override
  Widget build(BuildContext context) {
    final api = fakeApi(const {}).api;
    return JourneyFields(
      api: api,
      from: _from,
      to: _to,
      onPlacesChanged: (from, to) => setState(() {
        _from = widget.seen.from = from;
        _to = widget.seen.to = to;
      }),
      today: widget.today,
      lastDay: DateTime(widget.today.year, widget.today.month, widget.today.day + 21),
      day: _day,
      onDayChanged: (day) => setState(() => _day = widget.seen.day = day),
      windowStart: _start,
      windowEnd: _end,
      onWindowChanged: (start, end) => setState(() {
        _start = widget.seen.start = start;
        _end = widget.seen.end = end;
      }),
      seats: _seats,
      maxSeats: 4,
      onSeatsChanged: (seats) => setState(() => _seats = widget.seen.seats = seats),
    );
  }
}

Widget _app(Widget child) => MaterialApp(
      theme: carpoolTheme(),
      home: Scaffold(body: SingleChildScrollView(padding: const EdgeInsets.all(18), child: child)),
    );

int _minutes(TimeOfDay t) => t.hour * 60 + t.minute;

tz.TZDateTime _athens(int y, int m, int d, int h, int min) =>
    tz.TZDateTime(tz.getLocation('Europe/Athens'), y, m, d, h, min);

/// Scrolls the publish sheet's lazy list until [finder] is built, then taps.
Future<void> _tapInSheet(WidgetTester tester, Finder finder, {double step = 200}) async {
  await tester.scrollUntilVisible(finder, step, scrollable: find.byType(Scrollable).last);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(initAthensTime);

  group('journeyFieldsPreserveAthensDepartureWindow', () {
    testWidgets('day chips move only the day, on the night the clocks go back', (tester) async {
      await bigPhone(tester);
      final seen = _Seen();
      // 25 October 2026: Athens leaves summer time at 04:00.
      final today = DateTime(2026, 10, 24);
      await tester.pumpWidget(_app(_Host(
        seen: seen,
        today: today,
        start: const TimeOfDay(hour: 7, minute: 30),
        end: const TimeOfDay(hour: 7, minute: 40),
      )));
      expect(find.text('07:30–07:40'), findsOneWidget);

      await _tap(tester, find.byKey(const Key('journey-day-tomorrow')));
      expect(seen.day, DateTime(2026, 10, 25));
      expect(seen.day!.hour, 0, reason: 'a day is a date, never midnight plus or minus an hour');
      expect(seen.start, isNull, reason: 'a new day leaves the window alone');
      expect(find.text('07:30–07:40'), findsOneWidget);

      await _tap(tester, find.byKey(const Key('journey-day-today')));
      expect(seen.day, today);
    });

    testWidgets('dragging the window keeps its length, its day and stays inside the day', (tester) async {
      await bigPhone(tester);
      final seen = _Seen();
      await tester.pumpWidget(_app(_Host(
        seen: seen,
        today: DateTime(2026, 10, 24),
        start: const TimeOfDay(hour: 7, minute: 30),
        end: const TimeOfDay(hour: 7, minute: 40),
      )));

      final bar = find.byKey(const Key('journey-window-bar'));
      await tester.drag(bar, const Offset(60, 0));
      await tester.pumpAndSettle();
      expect(seen.start, isNotNull);
      expect(_minutes(seen.start!), greaterThan(7 * 60 + 30));
      expect(_minutes(seen.start!) % 5, 0, reason: 'five-minute steps');
      expect(_minutes(seen.end!) - _minutes(seen.start!), 10);
      expect(seen.day, isNull, reason: 'moving the time never moves the day');

      // Far past the end of the day: the window stops before midnight.
      for (var i = 0; i < 12; i++) {
        await tester.drag(bar, const Offset(400, 0));
        await tester.pumpAndSettle();
      }
      expect(_minutes(seen.end!), lessThanOrEqualTo(23 * 60 + 55));
      expect(_minutes(seen.end!) - _minutes(seen.start!), 10);
      expect(seen.day, isNull);

      // And before it starts.
      for (var i = 0; i < 12; i++) {
        await tester.drag(bar, const Offset(-400, 0));
        await tester.pumpAndSettle();
      }
      expect(_minutes(seen.start!), 0);
      expect(_minutes(seen.end!), 10);
    });

    testWidgets('swap trades the two places and seats step within their bounds', (tester) async {
      await bigPhone(tester);
      final seen = _Seen();
      await tester.pumpWidget(_app(_Host(
        seen: seen,
        today: DateTime(2026, 10, 24),
        start: const TimeOfDay(hour: 7, minute: 30),
        end: const TimeOfDay(hour: 7, minute: 40),
      )));
      await _tap(tester, find.byTooltip('Αντιστροφή'));
      expect(seen.from, _fere);
      expect(seen.to, _alex);

      await _tap(tester, find.byTooltip('Μία περισσότερη'));
      expect(seen.seats, 2);
      for (var i = 0; i < 5; i++) {
        final more = find.byTooltip('Μία περισσότερη');
        await tester.ensureVisible(more);
        await tester.tap(more);
        await tester.pump();
      }
      expect(seen.seats, 4, reason: 'the screen sets the ceiling');
    });

    testWidgets('search sends the Athens window of the day picked, across a clock change', (tester) async {
      await bigPhone(tester);
      final f = fakeApi({'POST /v1/requests': const {'request_id': 'req-1', 'asking': false}});
      // 30 March 2030, 20:10 in Athens; summer time starts the next night.
      await tester.pumpWidget(MaterialApp(
        theme: carpoolTheme(),
        home: SearchScreen(
          api: f.api,
          now: _athens(2030, 3, 30, 20, 10),
          initialOrigin: _alex,
          initialDestination: _fere,
          onRequested: (_) {},
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.text('Φεύγω 20:15 έως 21:15'), findsOneWidget);

      await _tap(tester, find.byKey(const Key('journey-day-tomorrow')));
      await _tap(tester, find.widgetWithText(FilledButton, 'Δες επιλογές'));
      await _tap(tester, find.widgetWithText(FilledButton, 'Ζήτησε θέση'));

      final body = f.bodies['POST /v1/requests'] as Map<String, dynamic>;
      expect(body, {
        'origin_lon': 25.87,
        'origin_lat': 40.85,
        'destination_lon': 26.2,
        'destination_lat': 40.9,
        'origin_label': 'Αλεξανδρούπολη',
        'destination_label': 'Φέρες',
        // 20:15 Athens summer time is 17:15 UTC.
        'window_start': _athens(2030, 3, 31, 20, 15).toUtc().toIso8601String(),
        'window_end': _athens(2030, 3, 31, 21, 15).toUtc().toIso8601String(),
        'seats': 1,
      });
      expect(body['window_start'], '2030-03-31T17:15:00.000Z');
    });

    testWidgets('search: a window that crosses midnight still ends the next day', (tester) async {
      await bigPhone(tester);
      final f = fakeApi({'POST /v1/requests': const {'request_id': 'req-1', 'asking': false}});
      await tester.pumpWidget(MaterialApp(
        theme: carpoolTheme(),
        home: SearchScreen(
          api: f.api,
          now: _athens(2030, 3, 30, 23, 40),
          initialOrigin: _alex,
          initialDestination: _fere,
          onRequested: (_) {},
        ),
      ));
      await tester.pumpAndSettle();
      await _tap(tester, find.widgetWithText(FilledButton, 'Δες επιλογές'));
      await _tap(tester, find.widgetWithText(FilledButton, 'Ζήτησε θέση'));

      final body = f.bodies['POST /v1/requests'] as Map<String, dynamic>;
      expect(body['window_start'], '2030-03-30T21:45:00.000Z');
      expect(body['window_end'], '2030-03-30T22:45:00.000Z');
    });

    testWidgets('publish sends the same route body for the same inputs', (tester) async {
      await bigPhone(tester);
      final f = fakeApi({
        'POST /v1/routes/preview': {'routes': <Object>[]},
        'POST /v1/routes': {'template_id': 't9', 'route_km': 26.0, 'ends_at_port': false},
      });
      await tester.pumpWidget(MaterialApp(
        theme: carpoolTheme(),
        home: PublishScreen(
          api: f.api,
          mapBuilder: fakeMap,
          today: DateTime(2026, 10, 24),
          initialOrigin: _alex,
          initialDestination: _fere,
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.text('07:30–07:45'), findsOneWidget);

      final send = find.widgetWithText(FilledButton, 'Πρόσφερε θέση');
      await _tapInSheet(tester, send);
      expect(f.bodies['POST /v1/routes'], {
        'origin_lon': 25.87,
        'origin_lat': 40.85,
        'destination_lon': 26.2,
        'destination_lat': 40.9,
        'origin_label': 'Αλεξανδρούπολη',
        'destination_label': 'Φέρες',
        'seats': 3,
        'kind': 'oneoff',
        'oneoff_date': '2026-10-25',
        'depart_earliest': '07:30',
        'depart_latest': '07:45',
      });

      await _tapInSheet(tester, find.byKey(const Key('journey-day-today')), step: -200);
      await _tapInSheet(tester, find.byTooltip('Μία λιγότερη'));
      await _tapInSheet(tester, send);
      final again = f.bodies['POST /v1/routes'] as Map<String, dynamic>;
      expect(again['oneoff_date'], '2026-10-24');
      expect(again['seats'], 2);
      expect(again['depart_earliest'], '07:30');
    });

    testWidgets('publish: weekly sends the weekdays instead of a date', (tester) async {
      await bigPhone(tester);
      final f = fakeApi({
        'POST /v1/routes/preview': {'routes': <Object>[]},
        'POST /v1/routes': {'template_id': 't9', 'route_km': 26.0, 'ends_at_port': false},
      });
      await tester.pumpWidget(MaterialApp(
        theme: carpoolTheme(),
        home: PublishScreen(
          api: f.api,
          mapBuilder: fakeMap,
          today: DateTime(2026, 10, 24),
          initialOrigin: _alex,
          initialDestination: _fere,
        ),
      ));
      await tester.pumpAndSettle();
      await _tapInSheet(tester, find.text('Κάθε εβδομάδα'));
      await _tapInSheet(tester, find.widgetWithText(FilledButton, 'Πρόσφερε θέση'));
      final body = f.bodies['POST /v1/routes'] as Map<String, dynamic>;
      expect(body['kind'], 'recurring');
      expect(body.containsKey('oneoff_date'), isFalse);
      expect(body['weekdays'], [DateTime.now().weekday]);
    });
  });

  for (final width in [320.0, 390.0]) {
    testWidgets('journey fields fit $width px at text ×1.5', (tester) async {
      tester.view.physicalSize = Size(width, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        theme: carpoolTheme(),
        home: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(1.5)),
          child: Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(18),
              child: _Host(
                seen: _Seen(),
                today: DateTime(2026, 10, 24),
                start: const TimeOfDay(hour: 23, minute: 30),
                end: const TimeOfDay(hour: 0, minute: 30),
              ),
            ),
          ),
        ),
      ));
      expect(tester.takeException(), isNull);
    });
  }
}
