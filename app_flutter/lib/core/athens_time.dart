import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import 'format.dart';

bool _initialised = false;

/// Loads the time-zone database. Safe to call more than once.
void initAthensTime() {
  if (_initialised) return;
  tzdata.initializeTimeZones();
  _initialised = true;
}

tz.Location get _athens => tz.getLocation('Europe/Athens');

/// The instant the screens count from. Tests set it to hold the clock still.
DateTime Function() clock = DateTime.now;

tz.TZDateTime _local(DateTime instant) => tz.TZDateTime.from(instant.toUtc(), _athens);

/// The Athens wall clock for an instant, as 'HH:mm'.
String athensHm(DateTime instant) {
  final local = _local(instant);
  return '${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
}

const List<String> _weekdays = ['Δευ', 'Τρί', 'Τετ', 'Πέμ', 'Παρ', 'Σάβ', 'Κυρ'];
const List<String> _months = [
  'Ιαν', 'Φεβ', 'Μαρ', 'Απρ', 'Μαΐ', 'Ιουν', 'Ιουλ', 'Αυγ', 'Σεπ', 'Οκτ', 'Νοε', 'Δεκ', //
];

/// The Athens day for an instant, as 'Πέμ 30/7'.
String athensDay(DateTime instant) {
  final local = _local(instant);
  final name = _weekdays[local.weekday - 1];
  return '$name ${local.day}/${local.month}';
}

/// The Athens day for an instant, as 'Δευ 14 Δεκ'.
String athensDayMonth(DateTime instant) {
  final local = _local(instant);
  return '${_weekdays[local.weekday - 1]} ${local.day} ${_months[local.month - 1]}';
}

/// An instant on the Athens wall clock.
DateTime athensOf(DateTime instant) => _local(instant);

/// The Athens wall clock now.
DateTime athensNow() => _local(clock());

/// Whole Athens days from today to the day of [instant]: 0 today, 1 tomorrow.
int _daysFromToday(DateTime instant) {
  final now = athensNow();
  final then = _local(instant);
  final today = DateTime.utc(now.year, now.month, now.day);
  final day = DateTime.utc(then.year, then.month, then.day);
  return day.difference(today).inDays;
}

/// 'Σήμερα', 'Αύριο', 'Χθες', or null for any other day.
String? relativeDay(DateTime instant) => switch (_daysFromToday(instant)) {
      0 => 'Σήμερα',
      1 => 'Αύριο',
      -1 => 'Χθες',
      _ => null,
    };

/// The day line of a ticket: 'Αύριο · Δευ 14 Δεκ', or 'Δευ 14 Δεκ'.
String dayLine(DateTime instant) {
  final near = relativeDay(instant);
  final day = athensDayMonth(instant);
  return near == null ? day : '$near · $day';
}

/// How long until [instant]: 'σε 45′', 'σε 10 ώρες', 'σε 3 μέρες', or null
/// once it has passed.
String? untilText(DateTime instant) {
  final left = instant.toUtc().difference(clock().toUtc());
  if (left.isNegative) return null;
  final minutes = (left.inSeconds / 60).ceil();
  if (minutes < 60) return 'σε $minutes$prime';
  final hours = (minutes / 60).round();
  if (hours < 24) return hours == 1 ? 'σε 1 ώρα' : 'σε $hours ώρες';
  final days = _daysFromToday(instant);
  return days <= 1 ? 'σε $hours ώρες' : 'σε $days μέρες';
}

/// When something was last true, for «Τελευταία ενημέρωση …»: '21:02' today,
/// 'χθες 21:02', or 'Πέμ 30/7 21:02'.
String sinceText(DateTime instant) {
  final time = athensHm(instant);
  return switch (_daysFromToday(instant)) {
    0 => time,
    -1 => 'χθες $time',
    _ => '${athensDay(instant)} $time',
  };
}
