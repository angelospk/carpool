import '../../core/athens_time.dart';
import '../../data/radar.dart';

/// 0 is Sunday, as the server counts.
const radarDays = ['Κυριακές', 'Δευτέρες', 'Τρίτες', 'Τετάρτες', 'Πέμπτες', 'Παρασκευές', 'Σάββατα'];
const _on = ['την Κυριακή', 'τη Δευτέρα', 'την Τρίτη', 'την Τετάρτη', 'την Πέμπτη', 'την Παρασκευή', 'το Σάββατο'];

String _clock(int minutes) =>
    '${(minutes ~/ 60).toString().padLeft(2, '0')}:${(minutes % 60).toString().padLeft(2, '0')}';

/// «Παρασκευές μετά τις 16:00», «Όποτε έχω χρόνο».
String watchLine(RadarWatch w) {
  final parts = <String>[
    if (w.days.isNotEmpty) [for (final d in w.days) radarDays[d]].join(', '),
    if (w.afterMin != null) 'μετά τις ${_clock(w.afterMin!)}',
    if (w.beforeMin != null) 'πριν τις ${_clock(w.beforeMin!)}',
  ];
  final when = parts.join(' ');
  final road = w.maxRoadMin == null ? null : 'έως ${w.maxRoadMin} λεπτά δρόμο';
  final all = [if (when.isNotEmpty) when, ?road].join(', ');
  return all.isEmpty ? 'Όποτε έχω χρόνο' : all;
}

/// «σήμερα», «αύριο», «το Σάββατο», or the date when it is further than a week.
String onDay(DateTime at) {
  final near = relativeDay(at);
  if (near != null) return near.toLowerCase();
  if (at.difference(clock()).inDays >= 6) return athensDayMonth(at);
  return _on[athensOf(at).weekday % 7];
}

/// «μία θέση», «δύο θέσεις».
String freeSeats(int n) => switch (n) {
      1 => 'μία θέση',
      2 => 'δύο θέσεις',
      3 => 'τρεις θέσεις',
      _ => '$n θέσεις',
    };
