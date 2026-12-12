// JSON as the Go API sends it. Field names are the server's, from
// app/src/api/endpoints.ts in the Expo app.

const tripJson = {
  'id': 'occ1',
  'role': 'passenger',
  'depart_earliest': '2026-07-30T04:30:00Z',
  'depart_latest': '2026-07-30T05:00:00Z',
  'status': 'scheduled',
  'route_km': 17.0,
  'route_min': 20,
  'origin_label': 'Αλεξανδρούπολη',
  'destination_label': 'Φέρες',
  'price_eur': 3.5,
  'seats_free': 2,
  'route_polyline': '_dh|lA_suep@?_ibE?_ibE',
  'template_id': 't1',
  'weekday': 4,
  'booking_id': 'b1',
  'ends_at_port': false,
  'confirmed_by_me': false,
  'pickup_at': '2026-07-30T04:38:00Z',
  'drive_set_at': null,
  'driver': {
    'id': 'd1',
    'name': 'Νίκος',
    'photo_url': null,
    'rating': 4.8,
    'facebook_url': null,
    'instagram_url': null,
    'phone': '+306900000031',
    'car_model': 'Toyota Yaris',
    'car_color': 'λευκό',
    'car_plate': 'ΕΒΡ 4521',
  },
  'passengers': [
    {
      'id': 'p1',
      'name': 'Ελένη',
      'photo_url': null,
      'rating': null,
      'facebook_url': null,
      'instagram_url': null,
      'pickup': [25.85, 40.85],
      'dropoff': [26.0, 40.85],
    }
  ],
  'stops': [
    {
      'kind': 'pickup',
      'mine': true,
      'passenger_id': 'p1',
      'name': 'Ελένη',
      'label': 'Πλ. Δημαρχείου',
      'point': [25.85, 40.85],
      'at': '2026-07-30T04:38:00Z',
      'seats': 1,
      'luggage': null,
      'luggage_count': null,
    },
    {
      'kind': 'dropoff',
      'mine': true,
      'passenger_id': 'p1',
      'name': 'Ελένη',
      'label': 'Φέρες, ΚΤΕΛ',
      'point': [26.0, 40.85],
      'at': null,
      'seats': 1,
      'luggage': null,
      'luggage_count': null,
    }
  ],
};

const askJson = {
  'id': 'a1',
  'occurrence_id': 'occ1',
  'passenger_name': 'Μαρία',
  'passenger_photo_url': null,
  'passenger_rating': 4.8,
  'passenger_rating_count': 12,
  'shared_groups': <String>[],
  'luggage': 'cabin',
  'luggage_count': 1,
  'window_start': '2026-07-30T04:30:00Z',
  'window_end': '2026-07-30T05:00:00Z',
  'origin_label': 'Πλ. Δημαρχείου',
  'destination_label': 'Φέρες, ΚΤΕΛ',
  'detour_min': 6.4,
  'detour_km': 2.13,
  'price_eur': 3.5,
  'seats': 1,
  'depart_earliest': '2026-07-30T04:30:00Z',
  'expires_at': '2026-07-30T04:00:00Z',
};

const liveJson = {
  'opens': '2026-07-30T04:00:00Z',
  'closes': '2026-07-30T06:00:00Z',
  'positions': [
    {
      'user_id': 'd1',
      'name': 'Νίκος',
      'lat': 40.851,
      'lon': 25.83,
      'updated_at': '2026-07-30T04:15:00Z',
      'observed_at': '2026-07-30T04:14:50Z',
    }
  ],
  'driver_eta_min': 8,
  'eta_at': '2026-07-30T04:23:00Z',
};

const previewJson = {
  'routes': [
    {'polyline': '_dh|lA_suep@?_ibE?_ibE', 'km': 20.0, 'min': 20, 'via': null},
    {
      'polyline': '_dh|lA_suep@_ibE_ibE~hbE_ibE',
      'km': 26.0,
      'min': 25,
      'via': [25.9, 40.95]
    },
  ],
};

Map<String, Object?> messageJson(String id, String senderId, String senderName, String body) => {
      'id': id,
      'sender_id': senderId,
      'sender_name': senderName,
      'body': body,
      'created_at': '2026-07-30T04:00:00Z',
    };

const routeJson = {
  'id': 'r1',
  'origin_label': 'Αλεξανδρούπολη',
  'destination_label': 'Φέρες',
  'route_km': 17.0,
  'seats': 3,
  'pricing_mode': 'auto',
  'kind': 'weekly',
  'weekdays': [1, 2, 3, 4, 5],
  'depart_earliest': '07:30',
  'depart_latest': '08:00',
  'upcoming_trips': 2,
  'kept_trips': 1,
  'origin_lon': 25.87,
  'origin_lat': 40.85,
  'destination_lon': 26.17,
  'destination_lat': 40.89,
  'group_id': null,
  'vehicle_id': null,
  'luggage': 'small',
  'luggage_capacity': 2,
  'contribution_share': 1.0,
  'allow_stops': true,
  'detour_km': 3.0,
  'link_opens': 5,
  'nudge_when_leaving': false,
};

// GET /v1/home, the four answers of §3.5.

const homeUser = {'id': '44444444-4444-4444-8444-444444444444', 'name': 'Γιώργος Παπαδόπουλος'};

const homeEmptyJson = {
  'server_time': '2026-12-13T21:00:00+02:00',
  'user': homeUser,
  'next_trip': null,
  'pending_actions': <Object>[],
  'open_request': null,
};

const homeBookedJson = {
  'server_time': '2026-12-13T21:00:00+02:00',
  'user': homeUser,
  'next_trip': {
    'id': '33333333-3333-4333-8333-333333333333',
    'role': 'passenger',
    'status': 'matched',
    'request_id': '11111111-1111-4111-8111-111111111111',
    'booking_id': '22222222-2222-4222-8222-222222222222',
    'depart_earliest': '2026-12-14T07:30:00+02:00',
    'depart_latest': '2026-12-14T07:40:00+02:00',
    'pickup_at': '2026-12-14T07:35:00+02:00',
    'pickup_label': 'Αλεξανδρούπολη · Λιμάνι',
    'destination_label': 'Κομοτηνή · Κέντρο',
    'driver_name': 'Μαρία',
    'car_model': 'Toyota Yaris',
    'car_color': 'Λευκό',
    'seats': 1,
    'seats_free': 0,
    'passenger_count': 1,
    'price_eur': 2.37,
    'confirmed_by_me': false,
  },
  'pending_actions': <Object>[],
  'open_request': null,
};

const homeDriverAskingJson = {
  'server_time': '2026-12-13T21:00:00+02:00',
  'user': {'id': '55555555-5555-4555-8555-555555555555', 'name': 'Μαρία'},
  'next_trip': {
    'id': '33333333-3333-4333-8333-333333333333',
    'role': 'driver',
    'status': 'asking',
    'request_id': null,
    'booking_id': null,
    'depart_earliest': '2026-12-14T07:30:00+02:00',
    'depart_latest': '2026-12-14T07:40:00+02:00',
    'pickup_at': null,
    'pickup_label': 'Αλεξανδρούπολη',
    'destination_label': 'Κομοτηνή',
    'driver_name': null,
    'car_model': null,
    'car_color': null,
    'seats': 1,
    'seats_free': 1,
    'passenger_count': 0,
    'price_eur': null,
    'confirmed_by_me': false,
  },
  'pending_actions': [
    {
      'type': 'answer_ask',
      'ask_id': '66666666-6666-4666-8666-666666666666',
      'occurrence_id': '33333333-3333-4333-8333-333333333333',
      'passenger_name': 'Γιώργος',
      'seats': 1,
      'expires_at': '2026-12-13T21:25:00+02:00',
    }
  ],
  'open_request': null,
};

const homeWaitingJson = {
  'server_time': '2026-12-13T21:00:00+02:00',
  'user': homeUser,
  'next_trip': null,
  'pending_actions': <Object>[],
  'open_request': {
    'id': '11111111-1111-4111-8111-111111111111',
    'status': 'asking',
    'origin_label': 'Αλεξανδρούπολη · Λιμάνι',
    'destination_label': 'Κομοτηνή · Κέντρο',
    'window_start': '2026-12-14T07:15:00+02:00',
    'window_end': '2026-12-14T07:45:00+02:00',
    'seats': 1,
    'ask_expires_at': '2026-12-13T21:25:00+02:00',
    'booking_id': null,
    'occurrence_id': null,
  },
};

/// 2026-12-13 21:00 in Athens, the evening of the §3.5 fixtures.
final fixtureNow = DateTime.utc(2026, 12, 13, 19);
