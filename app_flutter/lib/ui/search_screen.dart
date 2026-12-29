import 'package:flutter/material.dart' hide Ink;
import 'package:timezone/timezone.dart' as tz;

import '../core/athens_time.dart';
import '../data/api.dart';
import '../data/models.dart';
import 'glyphs.dart';
import 'journey_fields.dart';
import 'messages.dart';
import 'request_screen.dart';
import 'theme.dart';

/// Asking for a seat. Two places and a time window are the whole question; the
/// server decides which drivers on that road are worth asking.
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

  int _seats = 1;
  bool _busy = false;
  String? _error;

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
    final rounded = now.add(Duration(minutes: minutesToAdd == 15 ? 0 : minutesToAdd));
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
  }

  tz.TZDateTime _athensOn(DateTime day, TimeOfDay time) {
    return tz.TZDateTime(
      tz.getLocation('Europe/Athens'),
      day.year,
      day.month,
      day.day,
      time.hour,
      time.minute,
    );
  }

  bool get _ready => _from != null && _to != null && !_busy;

  Future<void> _submit() async {
    final from = _from;
    final to = _to;
    if (from == null || to == null || _busy) return;

    final start = _athensOn(_day, _start);
    var end = _athensOn(_day, _end);
    // 23:30 to 00:30 is an hour that ends the next day, not a backwards one.
    // The next day by the calendar: a day with a clock change is not 24 hours.
    if (end.isBefore(start)) end = _athensOn(DateTime(_day.year, _day.month, _day.day + 1), _end);
    if (!end.isAfter(start)) {
      setState(() => _error = 'Η τελευταία ώρα πρέπει να είναι μετά την πρώτη.');
      return;
    }
    if (end.isBefore(athensNow())) {
      setState(() => _error = 'Αυτή η ώρα έχει ήδη περάσει. Διάλεξε μελλοντική ώρα.');
      return;
    }

    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await widget.api.createRequest(
        origin: from,
        destination: to,
        windowStart: start,
        windowEnd: end,
        seats: _seats,
      );
      if (!mounted) return;
      final onRequested = widget.onRequested;
      if (onRequested != null) {
        onRequested(result.requestId);
      } else {
        Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (_) => RequestScreen(api: widget.api, requestId: result.requestId),
        ));
      }
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = failureText(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Θέλω θέση')),
      body: SafeArea(
        child: SingleChildScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: EdgeInsets.fromLTRB(pageGutter(context), 8, pageGutter(context), 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Πού θες να πας;',
                style: TextStyle(fontSize: 28, fontWeight: FontWeight.w600, height: 1.15),
              ),
              const SizedBox(height: 16),
              JourneyFields(
                api: widget.api,
                from: _from,
                to: _to,
                onPlacesChanged: (from, to) => setState(() {
                  _from = from;
                  _to = to;
                }),
                today: _today,
                lastDay: DateTime(_today.year, _today.month, _today.day + 21),
                day: _day,
                onDayChanged: (day) => setState(() => _day = day),
                windowStart: _start,
                windowEnd: _end,
                onWindowChanged: (start, end) => setState(() {
                  _start = start;
                  _end = end;
                }),
                seats: _seats,
                maxSeats: 4,
                onSeatsChanged: (seats) => setState(() => _seats = seats),
                enabled: !_busy,
              ),
              const SizedBox(height: 12),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.notifications_none_rounded, size: 16, color: Ink.muted),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Σου στέλνουμε ειδοποίηση μόλις δεχτεί ένας οδηγός. '
                        'Δεν χρειάζεται να ανοίγεις την εφαρμογή.',
                        style: TextStyle(color: Ink.muted, fontSize: 12, height: 1.45),
                      ),
                    ),
                  ],
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(_error!, style: const TextStyle(color: Ink.red)),
              ],
              const SizedBox(height: 20),
              FilledButton(
                onPressed: _ready ? _submit : null,
                style: FilledButton.styleFrom(
                  backgroundColor: Ink.amber,
                  foregroundColor: Ink.night,
                ),
                child: _busy
                    ? const SizedBox(
                        height: 20,
                        width: 20,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Ink.night),
                      )
                    : IconLabel(
                        icon: SeatGlyph(size: 20, color: _ready ? Ink.night : Ink.muted),
                        label: 'Ζήτησε θέση',
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
