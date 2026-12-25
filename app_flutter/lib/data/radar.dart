/// The radar: what somebody is looking for, and the rides it finds.
library;

import 'api.dart';
import 'models.dart';

class RadarHit {
  const RadarHit({
    required this.occurrenceId,
    required this.originLabel,
    required this.destination,
    required this.departAt,
    required this.seatsFree,
  });

  factory RadarHit.fromJson(Map<String, dynamic> json) => RadarHit(
        occurrenceId: json['occurrence_id'] as String,
        originLabel: json['origin_label'] as String? ?? '',
        destination: _place(
          json['destination_label'] as String? ?? '',
          json['destination_lat'] as num,
          json['destination_lon'] as num,
        ),
        departAt: DateTime.parse(json['depart_at'] as String).toUtc(),
        seatsFree: (json['seats_free'] as num).toInt(),
      );

  final String occurrenceId;
  final String originLabel;
  final Place destination;
  final DateTime departAt;
  final int seatsFree;
}

Place _place(String label, num lat, num lon) =>
    Place(id: '$lat,$lon', name: label, area: '', lat: lat.toDouble(), lon: lon.toDouble());

class RadarWatch {
  const RadarWatch({
    required this.id,
    required this.origin,
    this.destination,
    this.days = const [],
    this.afterMin,
    this.beforeMin,
    this.maxRoadMin,
    this.active = true,
    this.hits = const [],
  });

  factory RadarWatch.fromJson(Map<String, dynamic> json) {
    Place? at(Object? value) {
      if (value is! Map) return null;
      return _place(value['label'] as String, value['lat'] as num, value['lon'] as num);
    }

    return RadarWatch(
      id: json['id'] as String,
      origin: at(json['origin'])!,
      destination: at(json['destination']),
      days: [for (final d in json['days'] as List? ?? const []) (d as num).toInt()],
      afterMin: (json['after_min'] as num?)?.toInt(),
      beforeMin: (json['before_min'] as num?)?.toInt(),
      maxRoadMin: (json['max_road_min'] as num?)?.toInt(),
      active: json['active'] as bool? ?? true,
      hits: [
        for (final h in json['hits'] as List? ?? const [])
          RadarHit.fromJson((h as Map).cast<String, dynamic>()),
      ],
    );
  }

  final String id;
  final Place origin;

  /// Null is «Έκπληξέ με»: anywhere.
  final Place? destination;

  /// 0 is Sunday; empty is any day.
  final List<int> days;
  final int? afterMin;
  final int? beforeMin;
  final int? maxRoadMin;
  final bool active;
  final List<RadarHit> hits;

  Map<String, Object?> toJson() {
    Map<String, Object?> at(Place p) => {'lat': p.lat, 'lon': p.lon, 'label': p.name};
    final to = destination;
    return {
      'origin': at(origin),
      'destination': to == null ? null : at(to),
      'days': days,
      'after_min': afterMin,
      'before_min': beforeMin,
      'max_road_min': maxRoadMin,
    };
  }
}

extension RadarApi on Api {
  Future<List<RadarWatch>> watches() async {
    final body = await request('GET', '/v1/me/watches') as Map;
    return [
      for (final w in body['watches'] as List)
        RadarWatch.fromJson((w as Map).cast<String, dynamic>()),
    ];
  }

  Future<void> addWatch(RadarWatch watch) =>
      request('POST', '/v1/me/watches', body: watch.toJson());

  Future<void> setWatch(String id, {required bool active}) =>
      request('PATCH', '/v1/me/watches/$id', body: {'active': active});

  Future<void> removeWatch(String id) => request('DELETE', '/v1/me/watches/$id');

  Future<void> dismissHit(String watchId, String occurrenceId) => request(
        'POST',
        '/v1/me/watches/$watchId/dismiss',
        body: {'occurrence_id': occurrenceId},
      );
}
