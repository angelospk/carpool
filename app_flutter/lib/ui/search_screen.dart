import 'package:flutter/material.dart';
import 'package:timezone/timezone.dart' as tz;

import '../core/athens_time.dart';
import '../data/api.dart';
import '../data/models.dart';
import 'circle/onion.dart';
import 'circle/onion_screen.dart';
import 'items_screen.dart';
import 'options_screen.dart';
import 'money/budget_screen.dart';
import 'place_search.dart';
import 'road/place_field.dart';
import 'road/tokens.dart';
import 'road/widgets.dart';

/// «Πού πας;»: two places, a day, a window, what comes along. The options
/// screen then shows the cars and asks for a seat.
class SearchScreen extends StatefulWidget {
  const SearchScreen({
    super.key,
    required this.api,
    this.onRequested,
    this.now,
    this.initialOrigin,
    this.initialDestination,
    this.initialDay,
    this.initialWindow,
  });

  final Api api;
  final void Function(String requestId)? onRequested;

  /// The Athens wall clock the form starts from; now, when not given.
  final DateTime? now;
  final Place? initialOrigin;
  final Place? initialDestination;

  /// The day to start on, for a search again; today when it has passed.
  final DateTime? initialDay;

  /// The window to start with, for a search again.
  final (TimeOfDay, TimeOfDay)? initialWindow;

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

/// How far ahead a day can be picked.
const int _horizonDays = 21;

const List<String> _weekdays = ['Δευ', 'Τρί', 'Τετ', 'Πέμ', 'Παρ', 'Σάβ', 'Κυρ'];

String _hm(TimeOfDay t) =>
    '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

class _SearchScreenState extends State<SearchScreen> {
  Place? _from;
  Place? _to;

  /// Today in Athens, as a date: the first day that can be picked.
  late DateTime _today;

  /// The day, at midnight Athens time. Today to begin with, read when the
  /// screen is built rather than when the app started.
  late DateTime _day;
  late TimeOfDay _start;
  late TimeOfDay _end;
  TimeOfDay? _arriveBy;

  int _seats = 1;
  Things _things = const Things();
  double? _budget;
  String? _error;

  /// The profile's circle, for the row; no row when it cannot be read.
  Privacy? _privacy;
  RideVisibility _visibility = const RideVisibility();

  @override
  void initState() {
    super.initState();
    _from = widget.initialOrigin;
    _to = widget.initialDestination;
    // Round up to the next quarter hour: "now" is a request a driver can still
    // take. A quarter hour that crosses midnight also moves the day.
    final now = widget.now ?? athensNow();
    _today = DateTime(now.year, now.month, now.day);
    final minutesToAdd = 15 - (now.minute % 15);
    final rounded =
        now.add(Duration(minutes: minutesToAdd == 15 ? 0 : minutesToAdd));
    _day = DateTime(rounded.year, rounded.month, rounded.day);
    _start = TimeOfDay(hour: rounded.hour, minute: rounded.minute);
    _end = TimeOfDay.fromDateTime(rounded.add(const Duration(minutes: 60)));
    final day = widget.initialDay;
    if (day != null) {
      final picked = DateTime(day.year, day.month, day.day);
      if (picked.isAfter(_day)) _day = picked;
    }
    final window = widget.initialWindow;
    if (window != null) {
      _start = window.$1;
      _end = window.$2;
    }
    _loadPrivacy();
  }

  Future<void> _loadPrivacy() async {
    try {
      final privacy = await widget.api.privacy();
      if (mounted) setState(() => _privacy = privacy);
    } catch (_) {
      // The search works without the row.
    }
  }

  Future<void> _pickCircle() async {
    final picked = await Navigator.of(context).push<RideVisibility>(MaterialPageRoute(
      builder: (_) => OnionScreen(api: widget.api, ride: _visibility),
    ));
    if (picked == null || !mounted) return;
    setState(() => _visibility = picked);
    await _loadPrivacy();
  }

  tz.TZDateTime _athensOn(DateTime day, TimeOfDay time) => tz.TZDateTime(
        tz.getLocation('Europe/Athens'),
        day.year,
        day.month,
        day.day,
        time.hour,
        time.minute,
      );

  /// The instant of [time] on the chosen day, or on the next one when it is
  /// before the window's start: 23:30 to 00:30 ends tomorrow. By the calendar,
  /// since a day with a clock change is not 24 hours.
  tz.TZDateTime _after(tz.TZDateTime start, TimeOfDay time) {
    final same = _athensOn(_day, time);
    return same.isBefore(start)
        ? _athensOn(DateTime(_day.year, _day.month, _day.day + 1), time)
        : same;
  }

  Future<void> _pickPlace({required bool origin}) async {
    final place =
        await pickPlace(context, widget.api, title: origin ? 'Από' : 'Προς');
    if (place == null || !mounted) return;
    setState(() => origin ? _from = place : _to = place);
  }

  Future<TimeOfDay?> _pickTime(TimeOfDay initial, String help) =>
      showTimePicker(context: context, initialTime: initial, helpText: help);

  Future<void> _pickWindow() async {
    final start = await _pickTime(_start, 'Φεύγω από');
    if (start == null || !mounted) return;
    final end = await _pickTime(_end, 'Έως');
    if (!mounted) return;
    setState(() {
      _start = start;
      _end = end ?? _end;
      _error = null;
    });
  }

  Future<void> _pickArrival() async {
    final time = await _pickTime(_arriveBy ?? _end, 'Να φτάσω έως');
    if (time == null || !mounted) return;
    setState(() {
      _arriveBy = time;
      _error = null;
    });
  }

  Future<void> _pickDay() async {
    final last = DateTime(_today.year, _today.month, _today.day + _horizonDays);
    final picked = await showDatePicker(
      context: context,
      initialDate: _day.isAfter(last) ? last : _day,
      firstDate: _today,
      lastDate: last,
      helpText: 'Πότε',
    );
    if (picked == null || !mounted) return;
    setState(() => _day = DateTime(picked.year, picked.month, picked.day));
  }

  Future<void> _pickThings() async {
    final things = await Navigator.of(context).push<Things>(MaterialPageRoute(
      builder: (_) => ItemsScreen(api: widget.api, initial: _things),
    ));
    if (things != null && mounted) setState(() => _things = things);
  }

  Future<void> _pickBudget() async {
    final from = _from;
    final to = _to;
    final start = _athensOn(_day, _start);
    final picked = await Navigator.of(context).push<({double? budget})>(MaterialPageRoute(
      builder: (_) => BudgetScreen(
        api: widget.api,
        budget: _budget,
        journey: from == null || to == null
            ? null
            : JourneyQuery(
                origin: from,
                destination: to,
                windowStart: start,
                windowEnd: _after(start, _end),
                seats: _seats,
                things: _things,
                visibility: _visibility,
              ),
      ),
    ));
    if (picked != null && mounted) setState(() => _budget = picked.budget);
  }

  void _submit() {
    final from = _from;
    final to = _to;
    if (from == null || to == null) return;
    final start = _athensOn(_day, _start);
    final end = _after(start, _end);
    if (!end.isAfter(start)) {
      setState(() => _error = 'Η τελευταία ώρα πρέπει να είναι μετά την πρώτη.');
      return;
    }
    if (end.isBefore(athensNow())) {
      setState(() => _error = 'Αυτή η ώρα έχει ήδη περάσει. Διάλεξε μελλοντική ώρα.');
      return;
    }
    final arrive = _arriveBy;
    final latest = arrive == null ? null : _after(start, arrive);
    if (latest != null && !latest.isAfter(start)) {
      setState(() => _error = 'Η άφιξη πρέπει να είναι μετά την αναχώρηση.');
      return;
    }
    setState(() => _error = null);
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => OptionsScreen(
        api: widget.api,
        onRequested: widget.onRequested,
        journey: JourneyQuery(
          origin: from,
          destination: to,
          windowStart: start,
          windowEnd: end,
          seats: _seats,
          things: _things,
          latestArrival: latest,
          visibility: _visibility,
          budget: _budget,
        ),
      ),
    ));
  }

  String _dayChip(DateTime day) => '${_weekdays[day.weekday - 1]} ${day.day}';

  @override
  Widget build(BuildContext context) {
    final r = Road.of(context);
    final tomorrow = DateTime(_today.year, _today.month, _today.day + 1);
    final next = DateTime(_today.year, _today.month, _today.day + 2);
    final other = _day != _today && _day != tomorrow && _day != next;
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
                keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                children: [
                  const RoadHead('Πού πας;'),
                  const SizedBox(height: 8),
                  Stack(
                    alignment: Alignment.centerRight,
                    children: [
                      Column(
                        children: [
                          PlaceField(
                            key: const Key('search-from'),
                            endPadding: 72,
                            icon: 'MapPin',
                            label: 'Από',
                            place: _from,
                            onTap: () => _pickPlace(origin: true),
                          ),
                          const SizedBox(height: 8),
                          PlaceField(
                            key: const Key('search-to'),
                            endPadding: 72,
                            icon: 'Flag',
                            label: 'Προς',
                            place: _to,
                            onTap: () => _pickPlace(origin: false),
                          ),
                        ],
                      ),
                      Padding(
                        padding: const EdgeInsets.only(right: 12),
                        child: IconButton(
                          tooltip: 'Αλλαγή κατεύθυνσης',
                          style: IconButton.styleFrom(
                            backgroundColor: r.bg,
                            side: BorderSide(color: r.line),
                          ),
                          onPressed: () => setState(() {
                            final from = _from;
                            _from = _to;
                            _to = from;
                          }),
                          icon: const RoadIcon('ArrowUpDown', size: 20),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      RoadChip('Σήμερα',
                          key: const Key('journey-day-today'),
                          on: _day == _today,
                          onTap: () => setState(() => _day = _today)),
                      RoadChip('Αύριο',
                          key: const Key('journey-day-tomorrow'),
                          on: _day == tomorrow,
                          onTap: () => setState(() => _day = tomorrow)),
                      RoadChip(_dayChip(next),
                          on: _day == next,
                          onTap: () => setState(() => _day = next)),
                      RoadChip(
                        other ? '${_dayChip(_day)}/${_day.month}' : 'Κι άλλες',
                        key: const Key('journey-day-other'),
                        on: other,
                        onTap: _pickDay,
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  RoadRow(
                    key: const Key('journey-window-times'),
                    icon: 'Clock',
                    title: 'Φεύγω ${_hm(_start)} έως ${_hm(_end)}',
                    onTap: _pickWindow,
                  ),
                  RoadRow(
                    icon: 'Flag',
                    title: _arriveBy == null
                        ? 'Να φτάσω έως: όποτε'
                        : 'Να φτάσω έως ${_hm(_arriveBy!)}',
                    onTap: _pickArrival,
                    trailing: _arriveBy == null
                        ? null
                        : IconButton(
                            tooltip: 'Χωρίς όριο άφιξης',
                            onPressed: () => setState(() => _arriveBy = null),
                            icon: const RoadIcon('X', size: 20),
                          ),
                  ),
                  RoadRow(
                    icon: 'Briefcase',
                    title: thingsSummary(_things),
                    onTap: _pickThings,
                  ),
                  RoadRow(
                    icon: 'Users',
                    title: 'Άτομα',
                    trailing: RoadStepper(
                      value: _seats,
                      min: 1,
                      max: 4,
                      less: 'Μία λιγότερη',
                      more: 'Μία περισσότερη',
                      onChanged: (seats) => setState(() => _seats = seats),
                    ),
                  ),
                  RoadRow(
                    key: const Key('journey-budget'),
                    icon: 'Coins',
                    title: budgetLine(_budget),
                    onTap: _pickBudget,
                  ),
                  if (_privacy != null)
                    RoadRow(
                      icon: 'Eye',
                      title: findLine(_visibility.layer ?? _privacy!.findLayer),
                      onTap: _pickCircle,
                    ),
                  if (_error != null) ...[
                    const SizedBox(height: 12),
                    Text(_error!, style: TextStyle(color: r.bad)),
                  ],
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
              child: SizedBox(
                width: double.infinity,
                child: RoadButton(
                  'Δες επιλογές',
                  onPressed: _from != null && _to != null ? _submit : null,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
