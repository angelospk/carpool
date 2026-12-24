// Shapes and places the fake backend and the end-to-end scenarios share.
// Nothing here carries an absolute date: the backend builds every answer around
// the current time in Europe/Athens, so a scenario does not go stale.
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

final tz.Location athensZone = tz.getLocation('Europe/Athens');

void ensureAthensTime() {
  tzdata.initializeTimeZones();
}

DateTime nowUtc() => DateTime.now().toUtc();

tz.TZDateTime nowAthens() => tz.TZDateTime.now(athensZone);

/// Midnight in Athens [days] from today.
DateTime athensDay(int days, {DateTime? from}) {
  final base = from == null
      ? nowAthens()
      : tz.TZDateTime.from(from.toUtc(), athensZone);
  return DateTime.utc(base.year, base.month, base.day + days);
}

/// An instant at an Athens wall-clock time on the day [days] from today.
tz.TZDateTime athensAt(int days, int hour, int minute, {DateTime? from}) {
  final day = athensDay(days, from: from);
  return tz.TZDateTime(athensZone, day.year, day.month, day.day, hour, minute);
}

String iso(DateTime instant) => instant.toUtc().toIso8601String();

/// The settlements the place search knows, enough for the Evros corridor.
const List<Map<String, Object>> places = [
  {
    'id': 'pl-alex',
    'name': 'Αλεξανδρούπολη',
    'area': 'Έβρος',
    'lat': 40.8476,
    'lon': 25.8743,
    'kind': 'city',
  },
  {
    'id': 'pl-feres',
    'name': 'Φέρες',
    'area': 'Έβρος',
    'lat': 40.8960,
    'lon': 26.1720,
    'kind': 'town',
  },
  {
    'id': 'pl-komotini',
    'name': 'Κομοτηνή',
    'area': 'Ροδόπη',
    'lat': 41.1216,
    'lon': 25.4004,
    'kind': 'city',
  },
  {
    'id': 'pl-anthia',
    'name': 'Άνθεια',
    'area': 'Έβρος',
    'lat': 40.8667,
    'lon': 25.9167,
    'kind': 'town',
  },
  {
    'id': 'pl-orestiada',
    'name': 'Ορεστιάδα',
    'area': 'Έβρος',
    'lat': 41.5020,
    'lon': 26.5290,
    'kind': 'city',
  },
];

const Map<String, Object> alexandroupoli = {
  'id': 'pl-alex',
  'name': 'Αλεξανδρούπολη',
  'area': 'Έβρος',
  'lat': 40.8476,
  'lon': 25.8743,
  'kind': 'city',
};

const Map<String, Object> feres = {
  'id': 'pl-feres',
  'name': 'Φέρες',
  'area': 'Έβρος',
  'lat': 40.8960,
  'lon': 26.1720,
  'kind': 'town',
};

const String shortestPolyline = '_dh|lA_suep@?_ibE?_ibE';
const String alternativePolyline = '_dh|lA_suep@_ibE_ibE~hbE_ibE';

/// Two roads between Αλεξανδρούπολη and Φέρες, as `POST /v1/routes/preview`
/// answers: the shortest, and one through a via point.
const List<Map<String, Object?>> previewRoutes = [
  {'polyline': shortestPolyline, 'km': 20.0, 'min': 20, 'via': null},
  {
    'polyline': alternativePolyline,
    'km': 26.0,
    'min': 25,
    'via': [25.9, 40.95],
  },
];

/// The public facts of a shared route link.
Map<String, Object?> sharedRouteFacts({
  String origin = 'Αλεξανδρούπολη',
  String destination = 'Φέρες',
}) => {
  'origin_label': origin,
  'destination_label': destination,
  'kind': 'recurring',
  'weekdays': [1, 2, 3, 4, 5],
  'oneoff_date': null,
  'depart_earliest': '07:30',
  'depart_latest': '08:00',
  'seats': 3,
  'for_group': false,
};
