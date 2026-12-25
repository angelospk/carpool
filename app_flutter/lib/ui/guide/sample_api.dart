import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../../core/athens_time.dart';
import '../../data/api.dart';
import '../../data/models.dart';

/// A server that answers from here, so a chapter can show the real screen with
/// sample data and nothing leaves the phone.
Api sampleApi() => Api(
      baseUrl: 'http://sample.invalid',
      tokens: MemoryTokenStore(access: 'sample', refresh: 'sample'),
      client: MockClient((request) async {
        final body = _answers[request.url.path] ?? _dated()[request.url.path];
        return http.Response(jsonEncode(body ?? const {}), body == null ? 404 : 200,
            headers: const {'content-type': 'application/json; charset=utf-8'});
      }),
    );

const Map<String, Object> _answers = {
  '/v1/me': {'id': 'sample', 'name': 'Μαρία'},
  '/v1/me/privacy': {'seen_layer': 2, 'find_layer': 2},
  '/v1/groups/mine': {
    'groups': [
      {
        'id': 'g',
        'name': 'Νοσοκομείο Κομοτηνής',
        'members': 18,
        'routes_this_week': 6,
        'code': 'ABC123',
      },
    ],
  },
};

String _in(Duration d) => clock().add(d).toUtc().toIso8601String();

/// The answers that carry a time, so the sample is never in the past.
Map<String, Object> _dated() => {
      '/v1/home': {
        'server_time': _in(Duration.zero),
        'user': {'id': 'sample', 'name': 'Μαρία'},
        'next_trip': {
          'id': 'sample',
          'role': 'passenger',
          'status': 'matched',
          'depart_earliest': _in(const Duration(hours: 20)),
          'depart_latest': _in(const Duration(hours: 21)),
          'pickup_label': 'Αλεξανδρούπολη · Λιμάνι',
          'destination_label': 'Κομοτηνή',
          'driver_name': 'Νίκος',
        },
      },
      '/v1/me/watches': {
        'watches': [
          {
            'id': 'sample',
            'origin': {'label': 'Αλεξανδρούπολη', 'lat': 40.85, 'lon': 25.87},
            'destination': {'label': 'Κομοτηνή', 'lat': 41.12, 'lon': 25.4},
          },
        ],
      },
    };

/// The trip the boarding chapter is drawn from.
TripDetail sampleTrip() => TripDetail.fromJson({
      'id': 'sample',
      'role': 'passenger',
      'status': 'matched',
      'depart_earliest': _in(const Duration(hours: 1)),
      'depart_latest': _in(const Duration(hours: 2)),
      'route_km': 65,
      'origin_label': 'Αλεξανδρούπολη',
      'destination_label': 'Κομοτηνή',
      'booking_id': 'sample',
      'driver': {
        'id': 'd',
        'name': 'Νίκος',
        'car_model': 'Yaris',
        'car_color': 'Κόκκινο',
        'car_plate': 'ΕΒΚ 4821',
      },
      'board': {'say': 'γαλάζιο', 'answer': 'καράβι'},
    });
