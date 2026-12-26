import 'package:timezone/timezone.dart' as tz;

import '../../core/athens_time.dart';
import '../../data/models.dart';

/// [journey] [days] later, at the same Athens wall-clock times: a day with a
/// clock change is not 24 hours long.
JourneyQuery daysLater(JourneyQuery journey, int days) {
  DateTime move(DateTime at) {
    final local = athensOf(at);
    return tz.TZDateTime(tz.getLocation('Europe/Athens'), local.year, local.month,
        local.day + days, local.hour, local.minute);
  }

  final arrival = journey.latestArrival;
  return journey.moved(move(journey.windowStart), move(journey.windowEnd),
      arrival == null ? null : move(arrival));
}

const List<String> fullWeekdays = [
  'Δευτέρα', 'Τρίτη', 'Τετάρτη', 'Πέμπτη', 'Παρασκευή', 'Σάββατο', 'Κυριακή', //
];
