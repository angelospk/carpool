// The stateful fake backend the end-to-end scenarios run against, and the
// E2E rig that mounts the real CarpoolApp on top of it.
//
// Every answer is built around the current Europe/Athens time, so a scenario
// never goes stale. A scenario can also stage refusals, offline moments and
// what the app should not ask through FakeNet (net.on, net.offline, missing).
import 'dart:async';
import 'dart:convert';

import 'package:carpool/data/api.dart';
import 'package:carpool/platform/drive_tracker.dart';
import 'package:carpool/ui/voice/voice_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:timezone/timezone.dart' as tz;

import 'fixtures.dart';
import 'harness.dart';

class _ApiFailure implements Exception {
  const _ApiFailure(this.status, this.code, [this.message = 'x']);
  final int status;
  final String code;
  final String message;
}

class FakeUser {
  FakeUser({
    required this.id,
    required this.phone,
    required this.name,
    this.homePlaceId = 'pl-alex',
  });

  final String id;
  final String phone;
  String name;
  String homePlaceId;

  String get accessToken => 'access-$id';
  String get refreshToken => 'refresh-$id';
}

class FakeVehicle {
  FakeVehicle({
    required this.id,
    required this.userId,
    required this.make,
    required this.model,
    required this.fuel,
    required this.engineCc,
    required this.colour,
    required this.plate,
  });

  final String id;
  final String userId;
  final String make;
  final String model;
  final String fuel;
  final int engineCc;
  final String colour;
  final String plate;

  String get name => '$make $model';

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'label': name,
    'make': make,
    'model': model,
    'fuel': fuel,
    'engine_cc': engineCc,
    'colour': colour,
    'plate': plate,
    'consumption_l_100km': 6.2,
    'consumption_source': 'dataset',
    'consumption_capped': false,
    'is_default': true,
  };
}

class FakeTrip {
  FakeTrip({
    required this.id,
    required this.driverId,
    required this.originLabel,
    required this.destinationLabel,
    required this.originLon,
    required this.originLat,
    required this.destinationLon,
    required this.destinationLat,
    required this.routeKm,
    required this.routeMin,
    required this.polyline,
    required this.seats,
    required this.departEarliest,
    required this.departLatest,
    this.pricePerSeat = 3.5,
    this.templateId,
    this.status = 'scheduled',
    this.driverConfirmed = false,
    this.driveSetAt,
    this.driveEndedAt,
  });

  final String id;
  final String driverId;
  final String originLabel;
  final String destinationLabel;
  final double originLon;
  final double originLat;
  final double destinationLon;
  final double destinationLat;
  final double routeKm;
  final int routeMin;
  final String polyline;
  final int seats;
  final DateTime departEarliest;
  final DateTime departLatest;
  final double pricePerSeat;
  final String? templateId;
  String status;
  bool driverConfirmed;
  DateTime? driveSetAt;
  DateTime? driveEndedAt;
}

class FakeBooking {
  FakeBooking({
    required this.id,
    required this.tripId,
    required this.passengerId,
    required this.pickupLabel,
    required this.pickupLon,
    required this.pickupLat,
    required this.dropoffLabel,
    required this.dropoffLon,
    required this.dropoffLat,
    required this.pickupAt,
    required this.priceEur,
    required this.seats,
    this.requestId,
  });

  final String id;
  final String tripId;
  final String passengerId;
  final String pickupLabel;
  final double pickupLon;
  final double pickupLat;
  final String dropoffLabel;
  final double dropoffLon;
  final double dropoffLat;
  final DateTime pickupAt;
  final double priceEur;
  final int seats;
  final String? requestId;
  bool passengerConfirmed = false;
  bool cancelled = false;
}

class FakeRideRequest {
  FakeRideRequest({
    required this.id,
    required this.userId,
    required this.originLabel,
    required this.destinationLabel,
    required this.originLon,
    required this.originLat,
    required this.destinationLon,
    required this.destinationLat,
    required this.windowStart,
    required this.windowEnd,
    required this.seats,
    this.status = 'open',
  });

  final String id;
  final String userId;
  final String originLabel;
  final String destinationLabel;
  final double originLon;
  final double originLat;
  final double destinationLon;
  final double destinationLat;
  final DateTime windowStart;
  final DateTime windowEnd;
  final int seats;
  String status;
  String? askId;
  int driversAsked = 0;
  String? driverName;
  DateTime? askExpiresAt;
  String? occurrenceId;
  String? bookingId;
  DateTime? departEarliest;
}

class FakeAsk {
  FakeAsk({
    required this.id,
    required this.requestId,
    required this.tripId,
    required this.passengerId,
    required this.originLabel,
    required this.destinationLabel,
    required this.pickupLon,
    required this.pickupLat,
    required this.pickupAt,
    required this.windowStart,
    required this.windowEnd,
    required this.departEarliest,
    required this.expiresAt,
    required this.seats,
    this.detourMin = 6.4,
    this.detourKm = 2.13,
    this.priceEur = 3.5,
    this.status = 'pending',
  });

  final String id;
  final String requestId;
  final String tripId;
  final String passengerId;
  final String originLabel;
  final String destinationLabel;
  final double pickupLon;
  final double pickupLat;
  final DateTime pickupAt;
  final DateTime windowStart;
  final DateTime windowEnd;
  final DateTime departEarliest;
  final DateTime expiresAt;
  final int seats;
  final double detourMin;
  final double detourKm;
  final double priceEur;
  String status;
}

class FakeRoute {
  FakeRoute({
    required this.id,
    required this.driverId,
    required this.originLabel,
    required this.destinationLabel,
    required this.originLon,
    required this.originLat,
    required this.destinationLon,
    required this.destinationLat,
    required this.seats,
    required this.kind,
    required this.weekdays,
    required this.oneoffDate,
    required this.departEarliest,
    required this.departLatest,
    required this.routeKm,
    required this.via,
  });

  final String id;
  final String driverId;
  final String originLabel;
  final String destinationLabel;
  final double originLon;
  final double originLat;
  final double destinationLon;
  final double destinationLat;
  final int seats;
  final String kind;
  final List<int> weekdays;
  final String? oneoffDate;
  final String departEarliest;
  final String departLatest;
  final double routeKm;
  final List<double>? via;
  bool nudge = false;
  int linkOpens = 0;
}

class CarpoolBackend {
  /// What each booking said about the plate.
  final Map<String, bool> plateAnswers = {};

  CarpoolBackend({DateTime Function()? clock}) : _clock = clock ?? DateTime.now;

  final DateTime Function() _clock;

  /// Set before a request is made: require this invite code at sign-up.
  String? requiredInvite;

  /// When true, a new request asks a matching published trip straight away.
  bool autoAsk = true;

  int _seq = 0;

  /// A uuid-shaped id made of hex and hyphens, like the server's ids (the
  /// app's notification/deep-link router only accepts that shape).
  String _id(String prefix) {
    _seq++;
    final tag = (prefix.codeUnits.fold<int>(0, (n, c) => n + c) & 0xffff)
        .toRadixString(16)
        .padLeft(4, '0');
    final tail = _seq.toRadixString(16).padLeft(8, '0');
    return '00000000-0000-4000-8000-$tag$tail';
  }

  final usersByPhone = <String, FakeUser>{};
  final usersById = <String, FakeUser>{};
  final _byAccess = <String, FakeUser>{};
  final _byRefresh = <String, FakeUser>{};
  final _otpCodes = <String, String>{};
  final _signupTickets = <String, String>{};
  final vehicles = <String, List<FakeVehicle>>{};
  final routes = <String, FakeRoute>{};
  final trips = <String, FakeTrip>{};
  final bookings = <FakeBooking>[];
  final requests = <FakeRideRequest>[];
  final asks = <String, FakeAsk>{};
  final messages = <String, List<Map<String, Object?>>>{};
  final ratings = <String, int>{};
  final positions = <String, List<Map<String, Object?>>>{};
  final sharedRoutes = <String, Map<String, Object?>>{};

  /// The bodies of POST /v1/requests, in order, for asserting what the UI sent.
  final requestPosts = <Map<String, dynamic>>[];
  final publishedRoutes = <Map<String, dynamic>>[];
  final shareCalls = <String>[];

  DateTime get now => _clock().toUtc();

  /// The circle: one user's settings, travel answers, groups and messages.
  final payment = <String, Object?>{'revolut_tag': null, 'iris_phone': null};

  final privacy = <String, Object?>{
    'seen_layer': 3,
    'find_layer': 3,
    'verified_only': false,
    'ally': false,
    'allies_only': false,
  };
  var travelPrefs = <Object?>[];
  final groups = <Map<String, Object?>>[];
  final announcements = <Map<String, dynamic>>[];

  /// How many favourites the signed-in user has to tell.
  int favorites = 0;

  FakeUser seedUser({
    required String phone,
    required String name,
    String? id,
    String homePlaceId = 'pl-alex',
  }) {
    final existing = usersByPhone[phone];
    if (existing != null) {
      existing.name = name;
      existing.homePlaceId = homePlaceId;
      _registerTokens(existing);
      return existing;
    }
    final user = FakeUser(
      id: id ?? _id('u'),
      phone: phone,
      name: name,
      homePlaceId: homePlaceId,
    );
    usersByPhone[phone] = user;
    usersById[user.id] = user;
    _registerTokens(user);
    return user;
  }

  void _registerTokens(FakeUser user) {
    _byAccess[user.accessToken] = user;
    _byRefresh[user.refreshToken] = user;
  }

  ({String access, String refresh}) tokensFor(String phone) {
    final user = usersByPhone[phone];
    if (user == null) throw ArgumentError('no seeded user for $phone');
    _registerTokens(user);
    return (access: user.accessToken, refresh: user.refreshToken);
  }

  FakeVehicle addVehicle(
    FakeUser user, {
    String make = 'Toyota',
    String model = 'Yaris',
    String fuel = 'petrol',
    int engineCc = 1330,
    String colour = 'λευκό',
    String plate = 'ΕΒΡ 4521',
  }) {
    final vehicle = FakeVehicle(
      id: _id('v'),
      userId: user.id,
      make: make,
      model: model,
      fuel: fuel,
      engineCc: engineCc,
      colour: colour,
      plate: plate,
    );
    vehicles.putIfAbsent(user.id, () => []).add(vehicle);
    return vehicle;
  }

  FakeUser addDriver({
    required String phone,
    required String name,
    String make = 'Toyota',
    String model = 'Yaris',
    String colour = 'λευκό',
    String plate = 'ΕΒΡ 4521',
  }) {
    final user = seedUser(phone: phone, name: name);
    if (vehicles[user.id]?.isEmpty ?? true) {
      addVehicle(user, make: make, model: model, colour: colour, plate: plate);
    }
    return user;
  }

  FakeTrip seedTrip({
    required FakeUser driver,
    DateTime? departEarliest,
    DateTime? departLatest,
    int seats = 3,
    String originLabel = 'Αλεξανδρούπολη',
    String destinationLabel = 'Φέρες',
    double originLon = 25.8743,
    double originLat = 40.8476,
    double destinationLon = 26.1720,
    double destinationLat = 40.8960,
    double routeKm = 20.0,
    int routeMin = 20,
    String polyline = shortestPolyline,
    double pricePerSeat = 3.5,
    String? id,
    String? templateId,
    String status = 'scheduled',
    DateTime? driveSetAt,
    DateTime? driveEndedAt,
  }) {
    final earliest = (departEarliest ?? athensAt(1, 7, 30)).toUtc();
    final latest = departLatest == null
        ? earliest.add(const Duration(minutes: 30))
        : departLatest.toUtc();
    final trip = FakeTrip(
      id: id ?? _id('occ'),
      driverId: driver.id,
      originLabel: originLabel,
      destinationLabel: destinationLabel,
      originLon: originLon,
      originLat: originLat,
      destinationLon: destinationLon,
      destinationLat: destinationLat,
      routeKm: routeKm,
      routeMin: routeMin,
      polyline: polyline,
      seats: seats,
      departEarliest: earliest,
      departLatest: latest,
      pricePerSeat: pricePerSeat,
      templateId: templateId,
      status: status,
      driveSetAt: driveSetAt?.toUtc(),
      driveEndedAt: driveEndedAt?.toUtc(),
    );
    trips[trip.id] = trip;
    return trip;
  }

  FakeBooking addBooking({
    required FakeTrip trip,
    required FakeUser passenger,
    String pickupLabel = 'Πλ. Δημαρχείου',
    double pickupLon = 25.85,
    double pickupLat = 40.85,
    String? dropoffLabel,
    double? dropoffLon,
    double? dropoffLat,
    DateTime? pickupAt,
    int seats = 1,
    String? requestId,
    bool passengerConfirmed = false,
    bool driverConfirmed = false,
  }) {
    final booking = FakeBooking(
      id: _id('b'),
      tripId: trip.id,
      passengerId: passenger.id,
      pickupLabel: pickupLabel,
      pickupLon: pickupLon,
      pickupLat: pickupLat,
      dropoffLabel: dropoffLabel ?? trip.destinationLabel,
      dropoffLon: dropoffLon ?? trip.destinationLon,
      dropoffLat: dropoffLat ?? trip.destinationLat,
      pickupAt:
          (pickupAt ?? trip.departEarliest.add(const Duration(minutes: 8)))
              .toUtc(),
      priceEur: trip.pricePerSeat * seats,
      seats: seats,
      requestId: requestId,
    );
    bookings.add(booking);
    if (driverConfirmed) trip.driverConfirmed = true;
    booking.passengerConfirmed = passengerConfirmed;
    if (requestId != null) {
      final req = requests.where((r) => r.id == requestId).firstOrNull;
      if (req != null) {
        req
          ..status = 'matched'
          ..occurrenceId = trip.id
          ..bookingId = booking.id
          ..driverName = usersById[trip.driverId]?.name
          ..departEarliest = trip.departEarliest;
      }
    }
    return booking;
  }

  FakeAsk addAsk({
    required FakeTrip trip,
    required FakeUser passenger,
    String? originLabel,
    String? destinationLabel,
    double? pickupLon,
    double? pickupLat,
    DateTime? pickupAt,
    int seats = 1,
    Duration expiresIn = const Duration(minutes: 25),
  }) {
    final earliest = trip.departEarliest;
    final req = FakeRideRequest(
      id: _id('req'),
      userId: passenger.id,
      originLabel: originLabel ?? trip.originLabel,
      destinationLabel: destinationLabel ?? trip.destinationLabel,
      originLon: trip.originLon,
      originLat: trip.originLat,
      destinationLon: trip.destinationLon,
      destinationLat: trip.destinationLat,
      windowStart: earliest.subtract(const Duration(minutes: 15)),
      windowEnd: trip.departLatest,
      seats: seats,
    );
    requests.add(req);
    return _askForRequest(
      req,
      trip,
      pickupLon: pickupLon,
      pickupLat: pickupLat,
      pickupAt: pickupAt,
      expiresIn: expiresIn,
    );
  }

  FakeAsk _askForRequest(
    FakeRideRequest req,
    FakeTrip trip, {
    double? pickupLon,
    double? pickupLat,
    DateTime? pickupAt,
    Duration expiresIn = const Duration(minutes: 25),
  }) {
    final expiresAt = now.add(expiresIn);
    final ask = FakeAsk(
      id: _id('ask'),
      requestId: req.id,
      tripId: trip.id,
      passengerId: req.userId,
      originLabel: req.originLabel,
      destinationLabel: req.destinationLabel,
      pickupLon: pickupLon ?? req.originLon,
      pickupLat: pickupLat ?? req.originLat,
      pickupAt:
          (pickupAt ?? trip.departEarliest.add(const Duration(minutes: 8)))
              .toUtc(),
      windowStart: req.windowStart,
      windowEnd: req.windowEnd,
      departEarliest: trip.departEarliest,
      expiresAt: expiresAt,
      seats: req.seats,
      priceEur: trip.pricePerSeat * req.seats,
    );
    asks[ask.id] = ask;
    req
      ..status = 'asking'
      ..askId = ask.id
      ..driversAsked = 1
      ..askExpiresAt = expiresAt
      ..driverName = usersById[trip.driverId]?.name;
    if (expiresAt.isBefore(
      trip.departEarliest.subtract(const Duration(minutes: 30)),
    )) {
      // still valid; keeps the fixture honest about the window
    }
    return ask;
  }

  void seedSharedRoute(String token, [Map<String, Object?>? facts]) {
    sharedRoutes[token] = facts ?? sharedRouteFacts();
  }

  FakeTrip? tripOfAsk(FakeAsk ask) => trips[ask.tripId];
  FakeRideRequest? _requestById(String id) =>
      requests.where((r) => r.id == id).firstOrNull;

  /// The driver says yes to the request: booking, trip and matched status.
  FakeBooking matchRequest(String requestId) {
    final req = _requestById(requestId);
    if (req == null) throw ArgumentError('no request $requestId');
    final ask = asks[req.askId];
    final askTrip = ask == null ? null : trips[ask.tripId];
    if (ask == null || askTrip == null) {
      throw StateError('request $requestId has no ask for a seeded trip');
    }
    return _acceptAskInternal(ask, usersById[askTrip.driverId]!, request: req);
  }

  void expireRequest(String requestId) {
    final req = _requestById(requestId);
    if (req == null) throw ArgumentError('no request $requestId');
    req.status = 'expired';
  }

  FakeBooking _acceptAskInternal(
    FakeAsk ask,
    FakeUser driver, {
    FakeRideRequest? request,
  }) {
    final trip = trips[ask.tripId];
    if (trip == null) throw const _ApiFailure(404, 'not_found');
    if (trip.driverId != driver.id) throw const _ApiFailure(403, 'not_yours');
    if (ask.status != 'pending') throw const _ApiFailure(409, 'ask_closed');
    if (_seatsFree(trip) < ask.seats) throw const _ApiFailure(409, 'no_seats');
    final passenger = usersById[ask.passengerId]!;
    final booking = addBooking(
      trip: trip,
      passenger: passenger,
      pickupLabel: ask.originLabel,
      pickupLon: ask.pickupLon,
      pickupLat: ask.pickupLat,
      dropoffLabel: ask.destinationLabel,
      dropoffLon: trip.destinationLon,
      dropoffLat: trip.destinationLat,
      pickupAt: ask.pickupAt,
      seats: ask.seats,
      requestId: request?.id ?? ask.requestId,
    );
    ask.status = 'accepted';
    final req = request ?? _requestById(ask.requestId);
    if (req != null) {
      req
        ..status = 'matched'
        ..occurrenceId = trip.id
        ..bookingId = booking.id
        ..driverName = driver.name
        ..departEarliest = trip.departEarliest;
    }
    return booking;
  }

  List<FakeBooking> _activeBookings(FakeTrip trip) =>
      bookings.where((b) => b.tripId == trip.id && !b.cancelled).toList();

  int _seatsFree(FakeTrip trip) =>
      trip.seats - _activeBookings(trip).fold<int>(0, (n, b) => n + b.seats);

  bool _participant(FakeTrip trip, FakeUser user) =>
      trip.driverId == user.id ||
      bookings.any((b) => b.tripId == trip.id && b.passengerId == user.id);

  bool _windowOverlaps(FakeTrip trip, DateTime start, DateTime end) =>
      !trip.departEarliest.isAfter(end) && !trip.departLatest.isBefore(start);

  DateTime _liveOpens(FakeTrip trip) =>
      trip.departEarliest.subtract(const Duration(minutes: 30));

  DateTime _liveCloses(FakeTrip trip) =>
      trip.departLatest.add(Duration(minutes: trip.routeMin + 60));

  bool _liveOpen(FakeTrip trip) {
    if (trip.status == 'cancelled') return false;
    final at = now;
    return !at.isBefore(_liveOpens(trip)) && at.isBefore(_liveCloses(trip));
  }

  bool _driveOngoing(FakeTrip trip) =>
      trip.driveSetAt != null && trip.driveEndedAt == null;

  bool _isPast(FakeTrip trip) {
    if (_driveOngoing(trip)) return false;
    final arrival = trip.departEarliest.add(Duration(minutes: trip.routeMin));
    return !arrival.isAfter(now);
  }

  bool _isUpcoming(FakeTrip trip) {
    if (trip.status == 'completed' || trip.status == 'cancelled') return false;
    if (_driveOngoing(trip)) return true;
    return !_isPast(trip);
  }

  void install(FakeNet net) {
    net.on(r'/v1/', (r) => _dispatch(r));
  }

  // What the screens under «Εγώ», the radar and the news read and write.
  List<String> music = [];
  List<Object?> answerRules = [];
  Map<String, Object?> channels = {'off': <Object>[], 'hidden': false};
  Map<String, Object?>? safetyContact;

  http.Response? _meScreens(String method, String path, Map<String, dynamic> body) {
    switch ('$method $path') {
      case 'GET /v1/me/news':
        return json({'items': <Object>[]});
      case 'GET /v1/me/watches':
        return json({'watches': <Object>[]});
      case 'PUT /v1/me/music':
        music = [...(body['items'] as List).cast<String>()];
        return json({'items': music, 'shared': <Object>[]});
      case 'GET /v1/me/music':
        return json({'items': music, 'shared': <Object>[]});
      case 'PUT /v1/me/rules':
        answerRules = body['rules'] as List;
        continue read;
      read:
      case 'GET /v1/me/rules':
        return json({
          'rules': answerRules,
          'last_week': {'yes': 0, 'no': 0},
        });
      case 'GET /v1/me/channels':
        return json(channels);
      case 'PUT /v1/me/channels':
        channels = body;
        return noContent();
      case 'GET /v1/me/safety-contact':
        return json({'contact': safetyContact});
      case 'PUT /v1/me/safety-contact':
        safetyContact = body;
        return noContent();
      case 'DELETE /v1/me/safety-contact':
        safetyContact = null;
        return noContent();
      case 'GET /v1/support':
        return json({
          'items': <Object>[],
          'total_eur': null,
          'donate_url': '',
          'code_url': 'https://example.org/code',
        });
    }
    return null;
  }

  FutureOr<http.Response?> _dispatch(http.BaseRequest r) {
    try {
      return _route(r);
    } on _ApiFailure catch (e) {
      return errorResponse(e.status, e.code, e.message);
    }
  }

  Map<String, dynamic> _body(http.BaseRequest r) {
    if (r is! http.Request) return const {};
    if (r.body.isEmpty) return const {};
    final decoded = jsonDecode(r.body);
    if (decoded is Map) return decoded.cast<String, dynamic>();
    return const {};
  }

  FakeUser _user(http.BaseRequest r) {
    final auth = r.headers['authorization'] ?? r.headers['Authorization'] ?? '';
    if (!auth.startsWith('Bearer ')) {
      throw const _ApiFailure(
        401,
        'unauthorized',
        'a bearer token is required',
      );
    }
    final user = _byAccess[auth.substring(7)];
    if (user == null) {
      throw const _ApiFailure(
        401,
        'unauthorized',
        'a bearer token is required',
      );
    }
    return user;
  }

  http.Response? _route(http.BaseRequest r) {
    final method = r.method.toUpperCase();
    final path = r.url.path;
    final body = _body(r);

    if (method == 'POST' && path == '/v1/auth/otp/request') {
      final phone = body['phone'] as String? ?? '';
      if (phone.isEmpty) throw const _ApiFailure(400, 'invalid_request');
      _otpCodes[phone] = '123456';
      return json({
        'dev_code': '123456',
        'expires_at': iso(now.add(const Duration(minutes: 5))),
      });
    }
    if (method == 'POST' && path == '/v1/auth/otp/verify') {
      final phone = body['phone'] as String? ?? '';
      final code = body['code'] as String? ?? '';
      if (phone.isEmpty || code != (_otpCodes[phone] ?? '')) {
        throw const _ApiFailure(401, 'invalid_code', 'wrong or expired code');
      }
      final existing = usersByPhone[phone];
      if (existing != null) {
        _registerTokens(existing);
        return json({
          'access_token': existing.accessToken,
          'refresh_token': existing.refreshToken,
          'expires_at': iso(now.add(const Duration(minutes: 15))),
        });
      }
      final ticket = 'signup-${++_seq}';
      _signupTickets[ticket] = phone;
      return json({
        'signup_token': ticket,
        'expires_at': iso(now.add(const Duration(minutes: 10))),
      });
    }
    if (method == 'POST' && path.startsWith('/v1/auth/identity/')) {
      if (!path.endsWith('/signup/complete')) {
        // Nobody linked yet: a ticket, as for a new account.
        return json({'signup_token': 'identity-${++_seq}', 'display_name': ''});
      }
      final user = seedUser(
        phone: '',
        name: body['name'] as String? ?? '',
        homePlaceId: body['home_place_id'] as String? ?? 'pl-alex',
      );
      return json({
        'access_token': user.accessToken,
        'refresh_token': user.refreshToken,
        'expires_at': iso(now.add(const Duration(minutes: 15))),
      });
    }
    if (method == 'POST' && path == '/v1/auth/signup/complete') {
      final ticket = body['signup_token'] as String? ?? '';
      final phone = _signupTickets[ticket];
      if (phone == null) {
        throw const _ApiFailure(401, 'invalid_token', 'expired signup');
      }
      final name = (body['name'] as String? ?? '').trim();
      if (name.isEmpty) throw const _ApiFailure(400, 'invalid_name');
      final born = DateTime.tryParse(body['date_of_birth'] as String? ?? '');
      if (born == null) throw const _ApiFailure(400, 'invalid_birth_date');
      final today = nowAthens();
      var age = today.year - born.year;
      if (today.month < born.month ||
          (today.month == born.month && today.day < born.day)) {
        age--;
      }
      if (age < 18) throw const _ApiFailure(400, 'underage');
      final invite = (body['invite_code'] as String? ?? '')
          .trim()
          .toUpperCase();
      final required = requiredInvite?.toUpperCase();
      if (required != null && required.isNotEmpty) {
        if (invite.isEmpty) throw const _ApiFailure(403, 'invite_required');
        if (invite != required) throw const _ApiFailure(403, 'invite_invalid');
      }
      final user = seedUser(
        phone: phone,
        name: name,
        homePlaceId: body['home_place_id'] as String? ?? 'pl-alex',
      );
      _signupTickets.remove(ticket);
      return json({
        'access_token': user.accessToken,
        'refresh_token': user.refreshToken,
        'expires_at': iso(now.add(const Duration(minutes: 15))),
      });
    }
    if (method == 'POST' && path == '/v1/auth/refresh') {
      final refresh = body['refresh_token'] as String? ?? '';
      final user = _byRefresh[refresh];
      if (user == null) throw const _ApiFailure(401, 'invalid_token');
      _registerTokens(user);
      return json({
        'access_token': user.accessToken,
        'refresh_token': user.refreshToken,
        'expires_at': iso(now.add(const Duration(minutes: 15))),
      });
    }
    if (method == 'POST' && path == '/v1/auth/logout') {
      final refresh = body['refresh_token'] as String? ?? '';
      if (refresh.isNotEmpty) _byRefresh.remove(refresh);
      return noContent();
    }
    final mine = _meScreens(method, path, body);
    if (mine != null) return mine;
    if (method == 'GET' && path == '/v1/me') {
      final user = _user(r);
      return json({
        'id': user.id,
        'phone': user.phone,
        'name': user.name,
        'photo_url': null,
        'home_region_id': null,
        'bio': null,
        'rating': 4.8,
      });
    }
    // Slice 5, as docs/plan/trip-contract.md says.
    if (method == 'GET' && path == '/v1/me/trust') {
      _user(r);
      return json({'checks': 0, 'needed': 3, 'verified': false, 'checked_by': <Object>[]});
    }
    if (method == 'GET' && path == '/v1/places/points') {
      return json({'points': <Object>[]});
    }
    if (method == 'POST' && path == '/v1/places/near') {
      throw const _ApiFailure(404, 'not_found');
    }
    final boarding =
        RegExp(r'^/v1/bookings/([^/]+)/(plate-confirm|stop-request)$').firstMatch(path);
    if (boarding != null && method == 'POST') {
      final user = _user(r);
      final booking = boarding.group(1)!;
      if (!bookings.any((x) => x.id == booking && x.passengerId == user.id)) {
        throw const _ApiFailure(404, 'not_found');
      }
      if (boarding.group(2) == 'stop-request') return json({'stop': null});
      plateAnswers[booking] = body['matches'] == true;
      return noContent();
    }
    if (method == 'GET' && path == '/v1/me/vehicles') {
      final user = _user(r);
      return json({
        'vehicles': [
          for (final v in vehicles[user.id] ?? const <FakeVehicle>[])
            v.toJson(),
        ],
      });
    }
    if (method == 'PUT' && path == '/v1/me/driver') {
      final user = _user(r);
      final make = (body['make'] as String? ?? '').trim();
      final model = (body['model'] as String? ?? '').trim();
      final plate = (body['plate'] as String? ?? '').trim();
      if (make.isEmpty || model.isEmpty) {
        throw const _ApiFailure(
          400,
          'invalid_request',
          'a make and a model are required',
        );
      }
      if (plate.isEmpty) {
        throw const _ApiFailure(400, 'invalid_request', 'a plate is required');
      }
      final vehicle = FakeVehicle(
        id: _id('v'),
        userId: user.id,
        make: make,
        model: model,
        fuel: body['fuel'] as String? ?? 'petrol',
        engineCc: (body['engine_cc'] as num?)?.toInt() ?? 0,
        colour: (body['colour'] as String? ?? '').trim(),
        plate: plate,
      );
      vehicles.putIfAbsent(user.id, () => []).add(vehicle);
      return json(vehicle.toJson());
    }
    if (method == 'GET' && path == '/v1/places') {
      final q = r.url.queryParameters['q'] ?? '';
      return json({'places': _searchPlaces(q)});
    }
    if (method == 'GET' && path == '/v1/places/popular') {
      _user(r);
      return json({'places': <Object>[]});
    }
    if (method == 'GET' && path == '/v1/asks/pending') {
      final user = _user(r);
      return json({
        'asks': [
          for (final ask in asks.values)
            if (ask.status == 'pending' && trips[ask.tripId]?.driverId == user.id) _askJson(ask),
        ],
      });
    }
    if (method == 'GET' && path == '/v1/home') {
      final user = _user(r);
      return json(_homeJson(user));
    }
    if (method == 'POST' && path == '/v1/routes/preview') {
      _user(r);
      return json({'routes': previewRoutes});
    }
    if (method == 'POST' && path == '/v1/routes') {
      final user = _user(r);
      return _publishRoute(user, body);
    }
    if (method == 'GET' && path == '/v1/me/routes') {
      final user = _user(r);
      return json({
        'routes': [
          for (final route in routes.values)
            if (route.driverId == user.id) _myRouteJson(route),
        ],
      });
    }
    final nudge = RegExp(r'^/v1/me/routes/([^/]+)/nudge$').firstMatch(path);
    if (nudge != null && method == 'PUT') {
      final user = _user(r);
      final route = routes[nudge.group(1)];
      if (route == null || route.driverId != user.id) {
        throw const _ApiFailure(404, 'not_found');
      }
      route.nudge = body['on'] == true;
      return json(<String, Object?>{});
    }
    final editRoute = RegExp(r'^/v1/me/routes/([^/]+)$').firstMatch(path);
    if (editRoute != null && method == 'PUT') {
      final user = _user(r);
      final route = routes[editRoute.group(1)];
      if (route == null || route.driverId != user.id) {
        throw const _ApiFailure(404, 'not_found');
      }
      return json({'template_id': route.id, 'first_occurrence_id': null});
    }
    if (editRoute != null && method == 'DELETE') {
      final user = _user(r);
      final route = routes[editRoute.group(1)];
      if (route == null || route.driverId != user.id) {
        throw const _ApiFailure(404, 'not_found');
      }
      routes.remove(route.id);
      return noContent();
    }
    if (method == 'POST' && path == '/v1/options') {
      _user(r);
      final visibility = body['visibility'];
      final layer = (visibility is Map ? visibility['layer'] : null) as int? ??
          privacy['find_layer']! as int;
      return json({
        'options': <Object>[],
        if (layer < 3) 'wider': {'layer': layer + 1, 'verified_only': false},
      });
    }
    if (method == 'POST' && path == '/v1/estimates') {
      _user(r);
      return json({'fuel_total_cents': 1200, 'toll_total_cents': 0});
    }
    if (path == '/v1/me/payment') {
      _user(r);
      if (method == 'PUT') payment.addAll(body);
      return json(payment);
    }
    if (path == '/v1/me/privacy') {
      _user(r);
      if (method == 'PUT') privacy.addAll(body);
      return json(privacy);
    }
    if (path == '/v1/me/travel-prefs') {
      _user(r);
      if (method == 'PUT') {
        travelPrefs = body['prefs'] as List<Object?>;
        return noContent();
      }
      return json({'prefs': travelPrefs});
    }
    if (method == 'GET' && path == '/v1/me/favorites') {
      _user(r);
      return json({'favorites': <Object>[]});
    }
    if (method == 'GET' && path == '/v1/groups/mine') {
      _user(r);
      return json({'groups': groups});
    }
    if (method == 'POST' && path == '/v1/groups/join') {
      _user(r);
      final group = <String, Object?>{
        'id': _id('group'),
        'name': 'Νοσοκομείο',
        'members': 18,
        'routes_this_week': 6,
      };
      groups.add(group);
      return json(group);
    }
    final announce =
        RegExp(r'^/v1/(routes|requests)/([^/]+)/announce$').firstMatch(path);
    if (announce != null) {
      _user(r);
      if (method == 'POST') {
        announcements.add({'path': path, ...body});
        return noContent();
      }
      return json({
        'message': 'Πάω Φέρες. Θες μία;',
        'favorites': favorites,
        'groups': <Object>[],
      });
    }
    if (method == 'GET' && path == '/v1/me/pet') {
      _user(r);
      return json({'pet': null});
    }
    if (method == 'POST' && path == '/v1/requests') {
      final user = _user(r);
      return _createRequest(user, body);
    }
    if (method == 'GET' && path == '/v1/requests/mine') {
      final user = _user(r);
      return json({
        'requests': [
          for (final req in requests.reversed)
            if (req.userId == user.id &&
                (req.status == 'open' || req.status == 'asking'))
              {
                'id': req.id,
                'origin_label': req.originLabel,
                'destination_label': req.destinationLabel,
                'window_start': iso(req.windowStart),
                'window_end': iso(req.windowEnd),
                'seats': req.seats,
                'status': req.status,
                'drivers_asked': req.driversAsked,
                'asking_now': req.status == 'asking',
              },
        ],
      });
    }
    final requestPath = RegExp(r'^/v1/requests/([^/]+)$').firstMatch(path);
    if (requestPath != null && method == 'GET') {
      final user = _user(r);
      final req = _requestById(requestPath.group(1)!);
      if (req == null || req.userId != user.id) {
        throw const _ApiFailure(404, 'not_found');
      }
      return json(_requestStatusJson(req));
    }
    if (requestPath != null && method == 'DELETE') {
      final user = _user(r);
      final req = _requestById(requestPath.group(1)!);
      if (req == null || req.userId != user.id) {
        throw const _ApiFailure(404, 'not_found');
      }
      req.status = 'cancelled';
      return noContent();
    }
    final answerAsk = RegExp(r'^/v1/asks/([^/]+)/(accept|decline)$')
        .firstMatch(path);
    final getAsk = RegExp(r'^/v1/asks/([^/]+)$').firstMatch(path);
    if (getAsk != null && method == 'GET') {
      final user = _user(r);
      final ask = asks[getAsk.group(1)];
      final askTrip = ask == null ? null : trips[ask.tripId];
      if (ask == null ||
          askTrip == null ||
          askTrip.driverId != user.id ||
          ask.status == 'expired' ||
          ask.status == 'declined') {
        throw const _ApiFailure(404, 'not_found');
      }
      return json(_askJson(ask));
    }
    if (answerAsk != null && method == 'POST') {
      final user = _user(r);
      final ask = asks[answerAsk.group(1)];
      if (ask == null) throw const _ApiFailure(404, 'not_found');
      final trip = trips[ask.tripId];
      if (trip == null || trip.driverId != user.id) {
        throw const _ApiFailure(404, 'not_found');
      }
      if (answerAsk.group(2) == 'accept') {
        if (ask.expiresAt.isBefore(now)) {
          ask.status = 'expired';
          throw const _ApiFailure(409, 'ask_expired');
        }
        final booking = _acceptAskInternal(ask, user);
        return json({'booking_id': booking.id});
      }
      ask.status = 'declined';
      final req = _requestById(ask.requestId);
      if (req != null) {
        req.status = 'open';
        req.askId = null;
        req.askExpiresAt = null;
      }
      return noContent();
    }
    if (method == 'GET' && path == '/v1/trips/upcoming') {
      final user = _user(r);
      return json({'trips': _upcomingTrips(user)});
    }
    if (method == 'GET' && path == '/v1/trips/past') {
      final user = _user(r);
      return json({'trips': _pastTrips(user)});
    }
    final tripPath = RegExp(r'^/v1/trips/([^/]+)$').firstMatch(path);
    if (tripPath != null && method == 'GET') {
      final user = _user(r);
      final trip = trips[tripPath.group(1)];
      if (trip == null) throw const _ApiFailure(404, 'not_found');
      return json(_tripDetailJson(trip, user));
    }
    if (tripPath != null && method == 'DELETE') {
      final user = _user(r);
      final trip = trips[tripPath.group(1)];
      if (trip == null || trip.driverId != user.id) {
        throw const _ApiFailure(404, 'not_found');
      }
      trip.status = 'cancelled';
      return noContent();
    }
    final tripSub = RegExp(
      r'^/v1/trips/([^/]+)/(live|messages|position|drive|drive/end|confirm|share|rate|guests)$',
    ).firstMatch(path);
    if (tripSub != null) {
      final user = _user(r);
      final tripId = tripSub.group(1)!;
      final action = tripSub.group(2)!;
      final trip = trips[tripId];
      if (trip == null) throw const _ApiFailure(404, 'not_found');
      if (action == 'guests' && method == 'GET') {
        if (trip.driverId != user.id) throw const _ApiFailure(404, 'not_found');
        return json({'guests': <Object>[]});
      }
      if (action == 'live' && method == 'GET') {
        if (!_participant(trip, user)) {
          throw const _ApiFailure(404, 'not_found');
        }
        return json(_liveJson(trip));
      }
      if (action == 'messages' && method == 'GET') {
        if (!_participant(trip, user)) {
          throw const _ApiFailure(404, 'not_found');
        }
        return json({'messages': _messagesPage(tripId, r.url)});
      }
      if (action == 'messages' && method == 'POST') {
        if (!_participant(trip, user)) {
          throw const _ApiFailure(404, 'not_found');
        }
        final text = (body['body'] as String? ?? '').trim();
        if (text.isEmpty) throw const _ApiFailure(400, 'invalid_request');
        final message = {
          'id': _id('m'),
          'sender_id': user.id,
          'sender_name': user.name,
          'body': text,
          'created_at': iso(now),
        };
        messages.putIfAbsent(tripId, () => []).add(message);
        return json(message, 201);
      }
      if (action == 'position' && method == 'PUT') {
        if (!_participant(trip, user)) {
          throw const _ApiFailure(404, 'not_found');
        }
        if (!_liveOpen(trip) ||
            (trip.driverId == user.id && trip.driveEndedAt != null)) {
          throw const _ApiFailure(409, 'not_sharing_now');
        }
        positions.putIfAbsent(tripId, () => []).add({
          'user_id': user.id,
          'name': user.name,
          'lat': body['lat'],
          'lon': body['lon'],
          'updated_at': iso(now),
          'observed_at': body['observed_at'] as String? ?? iso(now),
        });
        return noContent();
      }
      if (action == 'position' && method == 'DELETE') {
        if (!_participant(trip, user)) {
          throw const _ApiFailure(404, 'not_found');
        }
        positions.remove(tripId);
        return noContent();
      }
      if (action == 'drive' && method == 'POST') {
        if (trip.driverId != user.id) throw const _ApiFailure(403, 'not_yours');
        trip.driveSetAt = now;
        return json({'departs_at': iso(trip.driveSetAt!)});
      }
      if (action == 'drive/end' && method == 'POST') {
        if (trip.driverId != user.id) throw const _ApiFailure(403, 'not_yours');
        trip.driveEndedAt = now;
        return noContent();
      }
      if (action == 'confirm' && method == 'POST') {
        final wasPassenger = _confirmBy(user, trip);
        if (!wasPassenger && trip.driverId != user.id) {
          throw const _ApiFailure(404, 'not_found');
        }
        _maybeComplete(trip);
        return noContent();
      }
      if (action == 'share' && method == 'POST') {
        final isPassenger = bookings.any(
          (b) => b.tripId == tripId && b.passengerId == user.id && !b.cancelled,
        );
        if (!isPassenger) {
          throw const _ApiFailure(403, 'passengers_only');
        }
        shareCalls.add(tripId);
        final token = 't-${trip.id}';
        return json({
          'token': token,
          'url': 'https://carpool.haroldpoi.dev/t/$token',
        });
      }
      if (action == 'share' && method == 'DELETE') {
        final isPassenger = bookings.any(
          (b) => b.tripId == tripId && b.passengerId == user.id,
        );
        if (!isPassenger) {
          throw const _ApiFailure(403, 'passengers_only');
        }
        return noContent();
      }
      if (action == 'rate' && method == 'POST') {
        if (!_participant(trip, user)) {
          throw const _ApiFailure(404, 'not_found');
        }
        if (trip.status != 'completed') {
          throw const _ApiFailure(409, 'not_completed');
        }
        final ratee = body['ratee_id'] as String? ?? '';
        final stars = (body['stars'] as num?)?.toInt() ?? 0;
        if (ratee.isEmpty || stars < 1 || stars > 5) {
          throw const _ApiFailure(400, 'invalid_request');
        }
        ratings['$tripId:${user.id}:$ratee'] = stars;
        return http.Response('', 201);
      }
    }
    final cancelBooking = RegExp(r'^/v1/bookings/([^/]+)$').firstMatch(path);
    if (cancelBooking != null && method == 'DELETE') {
      final user = _user(r);
      final booking = bookings
          .where((b) => b.id == cancelBooking.group(1))
          .firstOrNull;
      if (booking == null || booking.passengerId != user.id) {
        throw const _ApiFailure(404, 'not_found');
      }
      final trip = trips[booking.tripId];
      if (trip != null &&
          (trip.departEarliest.isBefore(now) || trip.driveSetAt != null)) {
        throw const _ApiFailure(409, 'departed');
      }
      booking.cancelled = true;
      return noContent();
    }
    final again = RegExp(r'^/v1/bookings/([^/]+)/again$').firstMatch(path);
    if (again != null && method == 'POST') {
      final user = _user(r);
      final booking = bookings.where((b) => b.id == again.group(1)).firstOrNull;
      if (booking == null || booking.passengerId != user.id) {
        throw const _ApiFailure(409, 'nothing_to_repeat');
      }
      final trip = trips[booking.tripId];
      if (trip == null) throw const _ApiFailure(409, 'nothing_to_repeat');
      final next =
          trips.values
              .where(
                (t) =>
                    t.driverId == trip.driverId &&
                    t.templateId != null &&
                    t.templateId == trip.templateId &&
                    t.status == 'scheduled' &&
                    t.departEarliest.isAfter(now) &&
                    _seatsFree(t) >= booking.seats &&
                    !bookings.any(
                      (b) => b.tripId == t.id && b.passengerId == user.id,
                    ),
              )
              .toList()
            ..sort((a, b) => a.departEarliest.compareTo(b.departEarliest));
      if (next.isEmpty) throw const _ApiFailure(409, 'nothing_to_repeat');
      final target = next.first;
      final req = FakeRideRequest(
        id: _id('req'),
        userId: user.id,
        originLabel: trip.originLabel,
        destinationLabel: trip.destinationLabel,
        originLon: trip.originLon,
        originLat: trip.originLat,
        destinationLon: trip.destinationLon,
        destinationLat: trip.destinationLat,
        windowStart: target.departEarliest.subtract(const Duration(hours: 1)),
        windowEnd: target.departLatest.add(const Duration(hours: 1)),
        seats: booking.seats,
      );
      requests.add(req);
      final ask = _askForRequest(req, target);
      return json({'request_id': req.id, 'ask_id': ask.id, 'asking': true});
    }
    final shared = RegExp(r'^/v1/shared-routes/([^/]+)$').firstMatch(path);
    if (shared != null && method == 'GET') {
      final facts = sharedRoutes[shared.group(1)];
      if (facts == null) throw const _ApiFailure(404, 'not_found');
      return json(facts);
    }
    if (method == 'GET' && path == '/v1/me/blocks') {
      _user(r);
      return json({'blocked': <Object>[]});
    }
    final block = RegExp(r'^/v1/users/([^/]+)/(block|report)$')
        .firstMatch(path);
    if (block != null) {
      _user(r);
      return noContent();
    }
    if (method == 'PUT' && path == '/v1/me/push-token') {
      _user(r);
      return noContent();
    }
    if (method == 'DELETE' && path == '/v1/me/push-token') {
      _user(r);
      return noContent();
    }
    if (method == 'POST' && path == '/v1/me/delete-code') {
      _user(r);
      return json({'dev_code': '123456'});
    }
    if (method == 'DELETE' && path == '/v1/me') {
      _user(r);
      return noContent();
    }
    return null;
  }

  // --------------------------------------------------------------- places

  List<Map<String, Object>> _searchPlaces(String query) {
    final q = _fold(query.trim());
    if (q.isEmpty) return const [];
    return [
      for (final place in places)
        if (_fold(place['name']! as String).contains(q) ||
            _fold(place['area']! as String).contains(q))
          place,
    ];
  }

  String _fold(String value) {
    const accented = 'άέήίόύώϊϋΐΰ';
    const plain = 'αεηιουωιυιυ';
    var out = value.toLowerCase();
    for (var i = 0; i < accented.length; i++) {
      out = out.replaceAll(accented[i], plain[i]);
    }
    return out;
  }

  // --------------------------------------------------------------- requests

  http.Response _createRequest(FakeUser user, Map<String, dynamic> body) {
    final req = FakeRideRequest(
      id: _id('req'),
      userId: user.id,
      originLabel: body['origin_label'] as String? ?? '',
      destinationLabel: body['destination_label'] as String? ?? '',
      originLon: (body['origin_lon'] as num).toDouble(),
      originLat: (body['origin_lat'] as num).toDouble(),
      destinationLon: (body['destination_lon'] as num).toDouble(),
      destinationLat: (body['destination_lat'] as num).toDouble(),
      windowStart: DateTime.parse(body['window_start'] as String).toUtc(),
      windowEnd: DateTime.parse(body['window_end'] as String).toUtc(),
      seats: (body['seats'] as num?)?.toInt() ?? 1,
    );
    requests.add(req);
    requestPosts.add(body);
    if (autoAsk) {
      final trip = trips.values
          .where(
            (t) =>
                t.status == 'scheduled' &&
                t.driverId != user.id &&
                _seatsFree(t) >= req.seats &&
                _isUpcoming(t) &&
                _windowOverlaps(t, req.windowStart, req.windowEnd),
          )
          .firstOrNull;
      if (trip != null) {
        _askForRequest(req, trip);
      }
    }
    return json({
      'request_id': req.id,
      'asking': req.status == 'asking',
      if (req.askId != null) 'ask_id': req.askId,
    }, 201);
  }

  Map<String, Object?> _requestStatusJson(FakeRideRequest req) => {
    'id': req.id,
    'status': req.status,
    'origin_label': req.originLabel,
    'destination_label': req.destinationLabel,
    'origin_lon': req.originLon,
    'origin_lat': req.originLat,
    'destination_lon': req.destinationLon,
    'destination_lat': req.destinationLat,
    'window_start': iso(req.windowStart),
    'window_end': iso(req.windowEnd),
    'seats': req.seats,
    'ask_expires_at': req.askExpiresAt == null ? null : iso(req.askExpiresAt!),
    'driver_name': req.driverName,
    'depart_earliest': req.departEarliest == null
        ? null
        : iso(req.departEarliest!),
    'booking_id': req.bookingId,
    'occurrence_id': req.occurrenceId,
    'server_time': iso(now),
  };

  // ------------------------------------------------------------------ asks

  Map<String, Object?> _askJson(FakeAsk ask) {
    final passenger = usersById[ask.passengerId];
    return {
      'id': ask.id,
      'occurrence_id': ask.tripId,
      'passenger_name': passenger?.name ?? 'Επιβάτης',
      'passenger_photo_url': null,
      'passenger_rating': 4.8,
      'passenger_rating_count': 12,
      'shared_groups': <String>[],
      'luggage': 'cabin',
      'luggage_count': 1,
      'window_start': iso(ask.windowStart),
      'window_end': iso(ask.windowEnd),
      'origin_label': ask.originLabel,
      'destination_label': ask.destinationLabel,
      'detour_min': ask.detourMin,
      'detour_km': ask.detourKm,
      'price_eur': ask.priceEur,
      'seats': ask.seats,
      'depart_earliest': iso(ask.departEarliest),
      'expires_at': iso(ask.expiresAt),
      'pickup_lon': ask.pickupLon,
      'pickup_lat': ask.pickupLat,
      'pickup_at': iso(ask.pickupAt),
    };
  }

  // ------------------------------------------------------------------ home

  Map<String, Object?> _homeJson(FakeUser user) {
    final recent = <Map<String, Object?>>[];
    final candidates = <Map<String, Object?>>[];
    Map<String, Object?>? openRequest;
    for (final req in requests.reversed) {
      if (req.userId == user.id &&
          (req.status == 'open' || req.status == 'asking')) {
        openRequest = _requestStatusJson(req);
        break;
      }
    }
    final pending = <Map<String, Object?>>[];
    for (final ask in asks.values) {
      if (ask.status != 'pending') continue;
      final trip = trips[ask.tripId];
      if (trip == null || trip.driverId != user.id) continue;
      if (ask.expiresAt.isBefore(now)) continue;
      pending.add({
        'type': 'answer_ask',
        'ask_id': ask.id,
        'occurrence_id': trip.id,
        'passenger_name': usersById[ask.passengerId]?.name ?? 'Επιβάτης',
        'seats': ask.seats,
        'expires_at': iso(ask.expiresAt),
      });
    }
    for (final trip in trips.values) {
      final active = _activeBookings(trip);
      if (trip.driverId == user.id && _isUpcoming(trip)) {
        final asksForTrip = asks.values
            .where((a) => a.tripId == trip.id && a.status == 'pending')
            .toList();
        final matched = active.isNotEmpty;
        final status = matched
            ? 'matched'
            : asksForTrip.isNotEmpty
            ? 'asking'
            : 'open';
        final booking = active.isEmpty ? null : active.first;
        candidates.add({
          'earliest': trip.departEarliest,
          'json': <String, Object?>{
            'id': trip.id,
            'role': 'driver',
            'status': status,
            'request_id': null,
            'booking_id': null,
            'depart_earliest': iso(trip.departEarliest),
            'depart_latest': iso(trip.departLatest),
            'pickup_at': booking == null ? null : iso(booking.pickupAt),
            'pickup_label': booking?.pickupLabel ?? trip.originLabel,
            'destination_label': trip.destinationLabel,
            'driver_name': null,
            'car_model': null,
            'car_color': null,
            'seats': trip.seats,
            'seats_free': _seatsFree(trip),
            'passenger_count': active.length,
            'price_eur': null,
            'confirmed_by_me': trip.driverConfirmed,
          },
        });
      }
      for (final booking in bookings) {
        if (booking.passengerId != user.id || booking.cancelled) continue;
        if (booking.tripId != trip.id) continue;
        final upcoming = _isUpcoming(trip) && trip.driverId != user.id;
        if (upcoming) {
          final driver = usersById[trip.driverId]!;
          final vehicle = vehicles[driver.id]?.firstOrNull;
          candidates.add({
            'earliest': trip.departEarliest,
            'json': <String, Object?>{
              'id': trip.id,
              'role': 'passenger',
              'status': 'matched',
              'request_id': booking.requestId,
              'booking_id': booking.id,
              'depart_earliest': iso(trip.departEarliest),
              'depart_latest': iso(trip.departLatest),
              'pickup_at': iso(booking.pickupAt),
              'pickup_label': booking.pickupLabel,
              'destination_label': booking.dropoffLabel,
              'driver_name': driver.name,
              'car_model': vehicle?.name ?? 'Toyota Yaris',
              'car_color': vehicle?.colour ?? 'λευκό',
              'seats': booking.seats,
              'seats_free': _seatsFree(trip),
              'passenger_count': _activeBookings(trip).length,
              'price_eur': booking.priceEur,
              'confirmed_by_me': booking.passengerConfirmed,
            },
          });
        } else {
          final driver = usersById[trip.driverId]!;
          final status = booking.cancelled || trip.status == 'cancelled'
              ? 'cancelled'
              : trip.status == 'completed'
              ? 'completed'
              : trip.status;
          recent.add({
            'booking_id': booking.id,
            'origin_label': trip.originLabel,
            'destination_label': trip.destinationLabel,
            'origin_lon': trip.originLon,
            'origin_lat': trip.originLat,
            'destination_lon': trip.destinationLon,
            'destination_lat': trip.destinationLat,
            'driver_name': driver.name,
            'last_depart': iso(trip.departEarliest),
          });
          if (status == 'cancelled' || status == 'completed') {
            // keep the past ride in recent routes, as the server does
          }
        }
      }
    }
    candidates.sort(
      (a, b) =>
          (a['earliest'] as DateTime).compareTo(b['earliest'] as DateTime),
    );
    final nextTrip = candidates.isEmpty
        ? null
        : candidates.first['json'] as Map<String, Object?>;
    return {
      'server_time': iso(now),
      'user': {'id': user.id, 'name': user.name},
      'next_trip': nextTrip,
      'pending_actions': pending,
      // The home's own server_time covers it; the server sends none here.
      'open_request': openRequest?..remove('server_time'),
      'recent_routes': recent.take(3).toList(),
    };
  }

  // ------------------------------------------------------------ trips & past

  List<Map<String, Object?>> _upcomingTrips(FakeUser user) {
    final out = <Map<String, Object?>>[];
    for (final trip in trips.values) {
      if (!_isUpcoming(trip)) continue;
      if (trip.driverId == user.id) {
        out.add({
          'id': trip.id,
          'role': 'driver',
          'depart_earliest': iso(trip.departEarliest),
          'depart_latest': iso(trip.departLatest),
          'status': trip.status,
          'route_km': trip.routeKm,
          'origin_label': trip.originLabel,
          'destination_label': trip.destinationLabel,
          'price_eur': 0,
          'seats_free': _seatsFree(trip),
          'seats': trip.seats,
          'template_id': trip.templateId,
        });
        continue;
      }
      final booking = bookings
          .where(
            (b) =>
                b.tripId == trip.id && b.passengerId == user.id && !b.cancelled,
          )
          .firstOrNull;
      if (booking == null) continue;
      out.add({
        'id': trip.id,
        'role': 'passenger',
        'depart_earliest': iso(trip.departEarliest),
        'depart_latest': iso(trip.departLatest),
        'status': trip.status,
        'route_km': trip.routeKm,
        'origin_label': trip.originLabel,
        'destination_label': trip.destinationLabel,
        'price_eur': booking.priceEur,
        'seats_free': _seatsFree(trip),
        'seats': booking.seats,
        'template_id': trip.templateId,
      });
    }
    out.sort(
      (a, b) =>
          DateTime.parse(a['depart_earliest'] as String)
              .compareTo(DateTime.parse(b['depart_earliest'] as String)),
    );
    return out;
  }

  List<Map<String, Object?>> _pastTrips(FakeUser user) {
    final out = <Map<String, Object?>>[];
    for (final booking in bookings) {
      if (booking.passengerId != user.id) continue;
      final trip = trips[booking.tripId];
      if (trip == null) continue;
      if (_isUpcoming(trip) && !booking.cancelled) continue;
      final driver = usersById[trip.driverId]!;
      final status = booking.cancelled || trip.status == 'cancelled'
          ? 'cancelled'
          : trip.status == 'completed'
          ? 'completed'
          : trip.status;
      out.add({
        'id': trip.id,
        'booking_id': booking.id,
        'role': 'passenger',
        'depart_earliest': iso(trip.departEarliest),
        'depart_latest': iso(trip.departLatest),
        'status': status,
        'route_km': trip.routeKm,
        'origin_label': trip.originLabel,
        'destination_label': trip.destinationLabel,
        'price_eur': booking.priceEur,
        'seats_free': _seatsFree(trip),
        'seats': booking.seats,
        'driver_name': driver.name,
        'origin_lon': trip.originLon,
        'origin_lat': trip.originLat,
        'destination_lon': trip.destinationLon,
        'destination_lat': trip.destinationLat,
        'confirmed_by_me': booking.passengerConfirmed,
      });
    }
    out.sort(
      (a, b) =>
          DateTime.parse(b['depart_earliest'] as String)
              .compareTo(DateTime.parse(a['depart_earliest'] as String)),
    );
    return out;
  }

  bool _possibleRatee(String tripId, String rater, String ratee) =>
      ratings.containsKey('$tripId:$rater:$ratee');

  String _tripStatusFor(FakeTrip trip, FakeBooking? booking) {
    if (booking?.cancelled == true || trip.status == 'cancelled') {
      return 'cancelled';
    }
    return trip.status;
  }

  Map<String, Object?> _tripDetailJson(FakeTrip trip, FakeUser caller) {
    final isDriver = trip.driverId == caller.id;
    final ownBooking = isDriver
        ? null
        : bookings
              .where(
                (b) =>
                    b.tripId == trip.id &&
                    b.passengerId == caller.id &&
                    !b.cancelled,
              )
              .firstOrNull;
    if (!isDriver && ownBooking == null) {
      final cancelledOwn = bookings
          .where(
            (b) =>
                b.tripId == trip.id &&
                b.passengerId == caller.id &&
                b.cancelled,
          )
          .firstOrNull;
      if (cancelledOwn == null) throw const _ApiFailure(404, 'not_found');
      // A cancelled booking still answers its trip as cancelled for the
      // passenger whose seat just went back.
      return _tripDetailForBooking(trip, caller, cancelledOwn, isDriver: false);
    }
    if (isDriver) {
      return _tripDetailForBooking(trip, caller, null, isDriver: true);
    }
    return _tripDetailForBooking(trip, caller, ownBooking, isDriver: false);
  }

  Map<String, Object?> _tripDetailForBooking(
    FakeTrip trip,
    FakeUser caller,
    FakeBooking? own, {
    required bool isDriver,
  }) {
    final driver = usersById[trip.driverId]!;
    final vehicle = vehicles[driver.id]?.firstOrNull;
    final active = _activeBookings(trip);
    final completed = trip.status == 'completed';
    final driverRated = _possibleRatee(trip.id, caller.id, driver.id);
    final passengers = <Map<String, Object?>>[];
    for (final b in active) {
      final p = usersById[b.passengerId]!;
      passengers.add({
        'id': p.id,
        'name': p.name,
        'photo_url': null,
        'rating': 4.8,
        'facebook_url': null,
        'instagram_url': null,
        'pickup': [b.pickupLon, b.pickupLat],
        'dropoff': [b.dropoffLon, b.dropoffLat],
        'seats': b.seats,
        'can_rate': completed && !_possibleRatee(trip.id, caller.id, p.id),
        'rated': _possibleRatee(trip.id, caller.id, p.id),
      });
    }
    final stops = <Map<String, Object?>>[];
    for (final b in active) {
      final p = usersById[b.passengerId]!;
      final mine = !isDriver && b.passengerId == caller.id;
      stops.add({
        'kind': 'pickup',
        'mine': mine,
        'passenger_id': p.id,
        'name': p.name,
        'label': b.pickupLabel,
        'point': [b.pickupLon, b.pickupLat],
        'at': iso(b.pickupAt),
        'seats': b.seats,
      });
      stops.add({
        'kind': 'dropoff',
        'mine': mine,
        'passenger_id': p.id,
        'name': p.name,
        'label': b.dropoffLabel,
        'point': [b.dropoffLon, b.dropoffLat],
        'at': null,
        'seats': b.seats,
      });
    }
    if (!isDriver && own != null && own.cancelled) {
      active.clear();
    }
    return {
      'id': trip.id,
      'role': isDriver ? 'driver' : 'passenger',
      'depart_earliest': iso(trip.departEarliest),
      'depart_latest': iso(trip.departLatest),
      'status': _tripStatusFor(trip, own),
      'route_km': trip.routeKm,
      'route_min': trip.routeMin,
      'origin_label': trip.originLabel,
      'destination_label': trip.destinationLabel,
      'route_polyline': trip.polyline,
      'template_id': trip.templateId,
      'price_eur': isDriver
          ? (active.isEmpty ? trip.pricePerSeat : active.first.priceEur)
          : (own?.priceEur ?? trip.pricePerSeat),
      'seats_free': _seatsFree(trip),
      'seats_total': trip.seats,
      'booking_id': own?.id,
      if (own != null) 'board': {'say': 'γαλάζιο', 'answer': 'καράβι'},
      if (own != null) 'plate_confirmed': plateAnswers.containsKey(own.id),
      'ends_at_port': false,
      if (completed && own != null) 'final_price_eur': own.priceEur,
      if (completed && own != null) 'final_breakdown': {'passengers': active.length},
      'confirmed_by_me': isDriver
          ? trip.driverConfirmed
          : (own?.passengerConfirmed ?? false),
      'pickup_at': own == null ? null : iso(own.pickupAt),
      'drive_set_at': trip.driveSetAt == null ? null : iso(trip.driveSetAt!),
      'drive_ended_at': trip.driveEndedAt == null
          ? null
          : iso(trip.driveEndedAt!),
      'driver': {
        'id': driver.id,
        'name': driver.name,
        'photo_url': null,
        'rating': 4.8,
        'facebook_url': null,
        'instagram_url': null,
        // Nobody is sent their own number back.
        if (!isDriver) 'phone': '+306900000031',
        'car_model': vehicle?.name ?? 'Toyota Yaris',
        'car_color': vehicle?.colour ?? 'λευκό',
        'car_plate': vehicle?.plate ?? 'ΕΒΡ 4521',
        'can_rate': completed && !isDriver && !driverRated,
        'rated': !isDriver && driverRated,
      },
      'passengers': passengers,
      'stops': stops,
    };
  }

  bool _confirmBy(FakeUser user, FakeTrip trip) {
    if (trip.driverId == user.id) {
      trip.driverConfirmed = true;
      return false;
    }
    var found = false;
    for (final b in bookings) {
      if (b.tripId == trip.id && b.passengerId == user.id && !b.cancelled) {
        b.passengerConfirmed = true;
        found = true;
      }
    }
    if (!found) throw const _ApiFailure(404, 'not_found');
    return true;
  }

  void _maybeComplete(FakeTrip trip) {
    if (trip.status != 'scheduled') return;
    final active = _activeBookings(trip);
    if (trip.driverConfirmed &&
        active.isNotEmpty &&
        active.every((b) => b.passengerConfirmed)) {
      trip.status = 'completed';
    }
  }

  Map<String, Object?> _liveJson(FakeTrip trip) {
    final list = positions[trip.id] ?? const <Map<String, Object?>>[];
    final driver = usersById[trip.driverId];
    final out = [
      for (final p in list)
        {
          'user_id': p['user_id'],
          'name': driver?.name ?? p['name'],
          'lat': p['lat'],
          'lon': p['lon'],
          'updated_at': p['updated_at'],
          'observed_at': p['observed_at'],
        },
    ];
    return {
      'opens': iso(_liveOpens(trip)),
      'closes': iso(_liveCloses(trip)),
      'positions': out,
      'driver_eta_min': out.isEmpty ? null : 8,
      'eta_at': out.isEmpty ? null : iso(now.add(const Duration(minutes: 8))),
    };
  }

  List<Map<String, Object?>> _messagesPage(String tripId, Uri url) {
    final all = [...(messages[tripId] ?? const <Map<String, Object?>>[])];
    all.sort((a, b) {
      final byTime = DateTime.parse(a['created_at'] as String)
          .compareTo(DateTime.parse(b['created_at'] as String));
      return byTime != 0
          ? byTime
          : (a['id'] as String).compareTo(b['id'] as String);
    });
    final afterTime = DateTime.tryParse(
      url.queryParameters['after_time'] ?? '',
    );
    final afterId = url.queryParameters['after_id'] ?? '';
    if (afterTime == null && afterId.isEmpty) return all;
    return [
      for (final m in all)
        if (afterTime == null ||
            DateTime.parse(m['created_at'] as String).isAfter(afterTime) ||
            (DateTime.parse(m['created_at'] as String) == afterTime &&
                (m['id'] as String).compareTo(afterId) > 0))
          m,
    ];
  }

  // ---------------------------------------------------------------- routes

  http.Response _publishRoute(FakeUser user, Map<String, dynamic> body) {
    if (vehicles[user.id]?.isEmpty ?? true) {
      throw const _ApiFailure(409, 'no_vehicle', 'add your car first');
    }
    publishedRoutes.add(body);
    final via = body['via'] is List
        ? [for (final n in body['via'] as List) (n as num).toDouble()]
        : null;
    final route = FakeRoute(
      id: _id('route'),
      driverId: user.id,
      originLabel: body['origin_label'] as String? ?? '',
      destinationLabel: body['destination_label'] as String? ?? '',
      originLon: (body['origin_lon'] as num).toDouble(),
      originLat: (body['origin_lat'] as num).toDouble(),
      destinationLon: (body['destination_lon'] as num).toDouble(),
      destinationLat: (body['destination_lat'] as num).toDouble(),
      seats: (body['seats'] as num?)?.toInt() ?? 3,
      kind: body['kind'] as String? ?? 'oneoff',
      weekdays: [
        for (final d in (body['weekdays'] as List? ?? const []))
          (d as num).toInt(),
      ],
      oneoffDate: body['oneoff_date'] as String?,
      departEarliest: body['depart_earliest'] as String? ?? '07:30',
      departLatest: body['depart_latest'] as String? ?? '08:00',
      routeKm: via == null ? 20.0 : 26.0,
      via: via,
    );
    routes[route.id] = route;
    final trip = _tripFromRoute(route);
    return json({
      'template_id': route.id,
      'route_km': trip.routeKm,
      'ends_at_port': false,
      'first_occurrence_id': trip.id,
    }, 201);
  }

  FakeTrip _tripFromRoute(FakeRoute route) {
    final start = _parseHm(route.departEarliest);
    final end = _parseHm(route.departLatest);
    var day = athensDay(1);
    if (route.kind == 'oneoff' && route.oneoffDate != null) {
      final parsed = DateTime.tryParse(route.oneoffDate!);
      if (parsed != null) {
        day = DateTime.utc(parsed.year, parsed.month, parsed.day);
      }
    } else if (route.kind == 'recurring' && route.weekdays.isNotEmpty) {
      day = athensDay(1);
      for (var i = 0; i < 7; i++) {
        final candidate = athensDay(i);
        final weekday = DateTime.utc(
          candidate.year,
          candidate.month,
          candidate.day,
        ).weekday;
        if (route.weekdays.contains(weekday)) {
          day = candidate;
          break;
        }
      }
    }
    var earliest = tz.TZDateTime(
      athensZone,
      day.year,
      day.month,
      day.day,
      start.$1,
      start.$2,
    ).toUtc();
    if (!earliest.isAfter(now)) {
      final next = athensDay(1);
      earliest = tz.TZDateTime(
        athensZone,
        next.year,
        next.month,
        next.day,
        start.$1,
        start.$2,
      ).toUtc();
      day = next;
    }
    final latest = tz.TZDateTime(
      athensZone,
      day.year,
      day.month,
      day.day,
      end.$1,
      end.$2,
    ).toUtc();
    final driver = usersById[route.driverId]!;
    return seedTrip(
      driver: driver,
      departEarliest: earliest,
      departLatest: latest,
      seats: route.seats,
      originLabel: route.originLabel,
      destinationLabel: route.destinationLabel,
      originLon: route.originLon,
      originLat: route.originLat,
      destinationLon: route.destinationLon,
      destinationLat: route.destinationLat,
      routeKm: route.routeKm,
      routeMin: route.routeKm >= 25 ? 25 : 20,
      polyline: route.via == null ? shortestPolyline : alternativePolyline,
      templateId: route.id,
    );
  }

  (int, int) _parseHm(String value) {
    final parts = value.split(':');
    if (parts.length != 2) return (7, 30);
    return (int.tryParse(parts[0]) ?? 7, int.tryParse(parts[1]) ?? 30);
  }

  Map<String, Object?> _myRouteJson(FakeRoute route) {
    final tripsOfRoute = trips.values
        .where((t) => t.templateId == route.id)
        .toList();
    return {
      'id': route.id,
      'origin_label': route.originLabel,
      'destination_label': route.destinationLabel,
      'route_km': route.routeKm,
      'seats': route.seats,
      'pricing_mode': 'auto',
      'kind': route.kind,
      'weekdays': route.weekdays,
      'oneoff_date': route.oneoffDate,
      'depart_earliest': route.departEarliest,
      'depart_latest': route.departLatest,
      'upcoming_trips': tripsOfRoute.where(_isUpcoming).length,
      'kept_trips': 0,
      'origin_lon': route.originLon,
      'origin_lat': route.originLat,
      'destination_lon': route.destinationLon,
      'destination_lat': route.destinationLat,
      'group_id': null,
      'vehicle_id': vehicles[route.driverId]?.firstOrNull?.id,
      'luggage': 'small',
      'luggage_capacity': 2,
      'contribution_share': 1.0,
      'allow_stops': true,
      'detour_km': 3.0,
      'link_opens': route.linkOpens,
      'nudge_when_leaving': route.nudge,
      'via': route.via,
    };
  }
}

/// One mounted end-to-end scenario: the fake network, the backend, the memory
/// stores and the app's test seams.
class E2E {
  E2E(this.t, {CarpoolBackend? backend, this.voice})
    : backend = backend ?? CarpoolBackend() {
    net = FakeNet();
    this.backend.install(net);
    tokens = MemoryTokenStore();
    pushTokens = MemoryPushTokenStore();
    map = MapRecorder();
    links = LinkController();
    DriveTracker.memory = MemoryDriveMemory();
  }

  final WidgetTester t;
  final CarpoolBackend backend;

  /// A scenario about the voice gives its own; the others have none.
  final VoiceService? voice;
  late final FakeNet net;
  late final MemoryTokenStore tokens;
  late final MemoryPushTokenStore pushTokens;
  late final MapRecorder map;
  late final LinkController links;

  String? lastSharedText;
  int shareCalls = 0;

  Future<void> _share(String text) async {
    lastSharedText = text;
    shareCalls++;
  }

  Future<void> mount() => pumpCarpoolApp(
    t,
    net: net,
    tokens: tokens,
    pushTokens: pushTokens,
    mapBuilder: map.build,
    links: links,
    shareText: _share,
    voice: voice,
  );

  Future<void> relaunch() => relaunchCarpoolApp(
    t,
    net: net,
    tokens: tokens,
    pushTokens: pushTokens,
    mapBuilder: map.build,
    links: links,
    shareText: _share,
  );

  Future<void> startSignedOut() async {
    await tokens.clear();
    await mount();
  }

  Future<void> startSignedIn(String phone, {String? name}) async {
    backend.seedUser(phone: phone, name: name ?? phone);
    final pair = backend.tokensFor(phone);
    await tokens.write(pair.access, pair.refresh);
    await mount();
  }

  Future<void> switchTo(String phone, {String? name}) async {
    backend.seedUser(phone: phone, name: name ?? phone);
    final pair = backend.tokensFor(phone);
    await tokens.write(pair.access, pair.refresh);
    await relaunch();
  }
}
