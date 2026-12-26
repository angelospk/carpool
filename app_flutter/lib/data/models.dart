import 'trip_models.dart';
import '../core/athens_time.dart';
import '../core/geo.dart';
import '../core/polyline.dart';
import 'circle.dart';

export 'circle.dart';
export 'trip_models.dart';

double _d(Object? value) => (value as num).toDouble();

double? _dn(Object? value) => value == null ? null : (value as num).toDouble();

DateTime _t(Object? value) => DateTime.parse(value as String).toUtc();

DateTime? _tn(Object? value) =>
    value == null ? null : DateTime.parse(value as String).toUtc();

/// [lon, lat] as the server sends points, or null when it sent nothing.
LatLon? _point(Object? value) {
  if (value is! List || value.length < 2) return null;
  return LatLon(_d(value[1]), _d(value[0]));
}

String? _s(Object? value) => value as String?;

/// One JSON object, with string keys, however the literal that built it was
/// typed.
Map<String, dynamic> _m(Object? value) =>
    Map<String, dynamic>.from(value as Map);

/// The person signed in.
class Me {
  const Me({
    required this.id,
    required this.phone,
    required this.name,
    this.contactPhone,
    this.photoUrl,
    this.homeRegionId,
    this.bio,
    this.rating,
    this.gender,
    this.womenOnly = false,
    this.womenOnlyNB = false,
  });

  factory Me.fromJson(Map<String, dynamic> json) => Me(
    id: json['id'] as String,
    phone: json['phone'] as String? ?? '',
    contactPhone: _s(json['contact_phone']),
    name: json['name'] as String? ?? '',
    photoUrl: _s(json['photo_url']),
    homeRegionId: _s(json['home_region_id']),
    bio: _s(json['bio']),
    rating: _dn(json['rating']),
    gender: _s(json['gender']),
    womenOnly: json['women_only'] as bool? ?? false,
    womenOnlyNB: json['women_only_nb'] as bool? ?? false,
  );

  final String id;
  final String phone;

  /// The number chosen to be called on. [phone] is empty for an account made
  /// with Google or Apple.
  final String? contactPhone;
  final String name;
  final String? photoUrl;
  final String? homeRegionId;
  final String? bio;
  final double? rating;

  /// female, male, non_binary or other; asked only for women-only cars.
  final String? gender;
  final bool womenOnly;
  final bool womenOnlyNB;
}

/// A settlement, with the municipality that tells two of the same name apart.
class Place {
  const Place({
    required this.id,
    required this.name,
    required this.area,
    required this.lat,
    required this.lon,
    this.kind = 'town',
  });

  factory Place.fromJson(Map<String, dynamic> json) => Place(
    id: json['id'] as String,
    name: json['name'] as String? ?? '',
    area: json['area'] as String? ?? '',
    lat: _d(json['lat']),
    lon: _d(json['lon']),
    kind: json['kind'] as String? ?? 'town',
  );

  final String id;
  final String name;
  final String area;
  final double lat;
  final double lon;
  final String kind;

  LatLon get point => LatLon(lat, lon);
}

/// Somebody else on a trip: the driver or a passenger.
class Participant {
  const Participant({
    required this.id,
    required this.name,
    this.photoUrl,
    this.rating,
    this.phone,
    this.carModel,
    this.carColor,
    this.carPlate,
    this.pickup,
    this.dropoff,
    this.seats,
    this.canRate = false,
    this.rated = false,
    this.finalPriceEur,
    this.revolutTag,
    this.irisPhone,
    this.bookingId,
    this.board,
    this.toPointM,
    this.comeToYou = false,
    this.trustMarked = false,
    this.channels = const [],
    this.channelPhone,
  });

  factory Participant.fromJson(Map<String, dynamic> json) => Participant(
    id: json['id'] as String,
    name: json['name'] as String? ?? '',
    photoUrl: _s(json['photo_url']),
    rating: _dn(json['rating']),
    // A number the two did not both open for calls is not offered for one.
    phone: (json['phone_channels'] as List?)?.contains('call') == false
        ? null
        : _s(json['phone']),
    carModel: _s(json['car_model']),
    carColor: _s(json['car_color']),
    carPlate: _s(json['car_plate']),
    pickup: _point(json['pickup']),
    dropoff: _point(json['dropoff']),
    seats: (json['seats'] as num?)?.toInt(),
    canRate: json['can_rate'] as bool? ?? false,
    rated: json['rated'] as bool? ?? false,
    finalPriceEur: _dn(json['final_price_eur']),
    revolutTag: _s(json['revolut_tag']),
    irisPhone: _s(json['iris_phone']),
    bookingId: _s(json['booking_id']),
    board: WordPair.fromJson(json['board']),
    toPointM: (json['to_point_m'] as num?)?.round(),
    comeToYou: json['come_to_you'] == true,
    trustMarked: json['trust_marked'] == true,
    channels: [for (final c in json['phone_channels'] as List? ?? const []) '$c'],
    channelPhone: _s(json['phone']),
  );

  /// A passenger as their driver sees them.
  final String? bookingId;
  final WordPair? board;
  final int? toPointM;
  final bool comeToYou;
  final bool trustMarked;

  /// The ways this number is open, and the number for them.
  final List<String> channels;
  final String? channelPhone;

  /// The bill per seat once they arrived, when the caller may see it.
  final double? finalPriceEur;

  /// How a driver is paid, sent to their own passengers.
  final String? revolutTag;
  final String? irisPhone;

  final String id;
  final String name;
  final String? photoUrl;
  final double? rating;
  final String? phone;
  final String? carModel;
  final String? carColor;
  final String? carPlate;
  final LatLon? pickup;
  final LatLon? dropoff;

  /// The seats a passenger booked.
  final int? seats;

  /// Whether the caller may still rate this person after the trip.
  final bool canRate;

  /// Whether the caller has already rated them.
  final bool rated;
}

/// One pick-up or drop-off on the road, in road order.
class TripStop {
  const TripStop({
    required this.kind,
    required this.mine,
    this.passengerId,
    this.name,
    this.label,
    this.point,
    this.at,
  });

  factory TripStop.fromJson(Map<String, dynamic> json) => TripStop(
    kind: json['kind'] as String? ?? 'pickup',
    mine: json['mine'] as bool? ?? false,
    passengerId: _s(json['passenger_id']),
    name: _s(json['name']),
    label: _s(json['label']),
    point: _point(json['point']),
    at: _tn(json['at']),
  );

  final String kind;
  final bool mine;
  final String? passengerId;
  final String? name;
  final String? label;
  final LatLon? point;
  final DateTime? at;
}

/// Whether the caller drives this trip or rides in it.
enum TripRole { driver, passenger }

TripRole _role(String? value) =>
    value == 'driver' ? TripRole.driver : TripRole.passenger;

/// A departure as the list screens show it.
class TripSummary {
  const TripSummary({
    required this.id,
    required this.role,
    required this.departEarliest,
    required this.departLatest,
    required this.status,
    required this.routeKm,
    required this.originLabel,
    required this.destinationLabel,
    required this.priceEur,
    required this.seatsFree,
  });

  factory TripSummary.fromJson(Map<String, dynamic> json) => TripSummary(
    id: json['id'] as String,
    role: _role(json['role'] as String?),
    departEarliest: _t(json['depart_earliest']),
    departLatest: _t(json['depart_latest']),
    status: json['status'] as String? ?? '',
    routeKm: _d(json['route_km']),
    originLabel: json['origin_label'] as String? ?? '',
    destinationLabel: json['destination_label'] as String? ?? '',
    priceEur: _d(json['price_eur'] ?? 0),
    seatsFree: (json['seats_free'] as num?)?.toInt() ?? 0,
  );

  final String id;
  final TripRole role;
  final DateTime departEarliest;
  final DateTime departLatest;
  final String status;
  final double routeKm;
  final String originLabel;
  final String destinationLabel;
  final double priceEur;
  final int seatsFree;
}

/// A departure with everything the trip screen needs.
class TripDetail {
  const TripDetail({
    required this.summary,
    required this.routePolyline,
    required this.route,
    required this.driver,
    required this.passengers,
    required this.stops,
    this.routeMin,
    this.seatsTotal,
    this.bookingId,
    this.confirmedByMe = false,
    this.pickupAt,
    this.driveSetAt,
    this.driveEndedAt,
    this.finalPriceEur,
    this.paidSeats,
    this.board,
    this.plateConfirmed = false,
    this.comeToYou,
    this.trustMarked = false,
    this.raw = const {},
  });

  factory TripDetail.fromJson(Map<String, dynamic> json) {
    final polyline = json['route_polyline'] as String? ?? '';
    return TripDetail(
      summary: TripSummary.fromJson(json),
      routePolyline: polyline,
      route: decodePolyline6(polyline),
      routeMin: (json['route_min'] as num?)?.toInt(),
      seatsTotal: (json['seats_total'] as num?)?.toInt(),
      driver: Participant.fromJson(_m(json['driver'])),
      passengers: [
        for (final p in (json['passengers'] as List? ?? const []))
          Participant.fromJson(_m(p)),
      ],
      stops: [
        for (final s in (json['stops'] as List? ?? const []))
          TripStop.fromJson(_m(s)),
      ],
      bookingId: _s(json['booking_id']),
      confirmedByMe: json['confirmed_by_me'] as bool? ?? false,
      pickupAt: _tn(json['pickup_at']),
      driveSetAt: _tn(json['drive_set_at']),
      driveEndedAt: _tn(json['drive_ended_at']),
      finalPriceEur: _dn(json['final_price_eur']),
      paidSeats: json['final_breakdown'] is Map
          ? (_m(json['final_breakdown'])['passengers'] as num?)?.toInt()
          : null,
      board: WordPair.fromJson(json['board']),
      plateConfirmed: json['plate_confirmed'] == true,
      comeToYou: ComeToYou.fromJson(json['come_to_you']),
      trustMarked: json['trust_marked'] == true,
      raw: json,
    );
  }

  /// The passenger's own words, plate answer, fetch and check of this trip.
  final WordPair? board;
  final bool plateConfirmed;
  final ComeToYou? comeToYou;
  final bool trustMarked;

  /// The server's answer as it came, for the copy kept on the phone.
  final Map<String, dynamic> raw;

  /// The caller's own bill per seat, and how many seats shared the road.
  final double? finalPriceEur;
  final int? paidSeats;

  final TripSummary summary;
  final String routePolyline;
  final List<LatLon> route;
  final int? routeMin;

  /// All the seats the driver offers on this departure.
  final int? seatsTotal;
  final Participant driver;
  final List<Participant> passengers;
  final List<TripStop> stops;
  final String? bookingId;
  final bool confirmedByMe;
  final DateTime? pickupAt;
  final DateTime? driveSetAt;
  final DateTime? driveEndedAt;

  String get id => summary.id;
  TripRole get role => summary.role;
  DateTime get departEarliest => summary.departEarliest;
  DateTime get departLatest => summary.departLatest;
  String get status => summary.status;
  double get routeKm => summary.routeKm;
  String get originLabel => summary.originLabel;
  String get destinationLabel => summary.destinationLabel;
  double get priceEur => summary.priceEur;
  int get seatsFree => summary.seatsFree;

  /// The agreed pick-up both people on it see: [passengerId]'s, the caller's
  /// own as a passenger, or the driver's next one. Read from the server's
  /// stops, never worked out here.
  TripStop? meetingStop({String? passengerId}) {
    final pickups = [
      for (final stop in stops)
        if (stop.kind == 'pickup' && stop.point != null) stop,
    ];
    if (passengerId != null) {
      for (final stop in pickups) {
        if (stop.passengerId == passengerId) return stop;
      }
      return null;
    }
    if (role == TripRole.passenger) {
      for (final stop in pickups) {
        if (stop.mine) return stop;
      }
      return null;
    }
    final now = clock();
    for (final stop in pickups) {
      if (stop.at != null && !stop.at!.isBefore(now)) return stop;
    }
    return pickups.isEmpty ? null : pickups.first;
  }

  /// The caller's own pick-up, if they are a passenger on this trip.
  TripStop? get myPickup {
    for (final stop in stops) {
      if (stop.kind == 'pickup' && stop.mine) return stop;
    }
    return null;
  }

  /// Who the caller is on this trip: the driver's id, or the passenger the
  /// pick-up marked as theirs.
  String? get myId {
    if (role == TripRole.driver) return driver.id;
    for (final stop in stops) {
      if (stop.mine && stop.passengerId != null) return stop.passengerId;
    }
    return null;
  }
}

/// Where somebody on the trip is now.
class LivePosition {
  const LivePosition({
    required this.userId,
    required this.name,
    required this.lat,
    required this.lon,
    required this.at,
  });

  factory LivePosition.fromJson(Map<String, dynamic> json) => LivePosition(
    userId: json['user_id'] as String,
    name: json['name'] as String? ?? '',
    lat: _d(json['lat']),
    lon: _d(json['lon']),
    at: _t(json['observed_at'] ?? json['updated_at']),
  );

  final String userId;
  final String name;
  final double lat;
  final double lon;

  /// When the phone took the fix; when it arrived, if the server has no fix time.
  final DateTime at;

  LatLon get point => LatLon(lat, lon);
}

/// Live sharing for one trip: open between [opens] and [closes].
class LiveState {
  const LiveState({
    required this.opens,
    required this.closes,
    required this.positions,
    this.driverEtaMin,
    this.etaAt,
  });

  factory LiveState.fromJson(Map<String, dynamic> json) => LiveState(
    opens: _t(json['opens']),
    closes: _t(json['closes']),
    positions: [
      for (final p in (json['positions'] as List? ?? const []))
        LivePosition.fromJson(_m(p)),
    ],
    driverEtaMin: (json['driver_eta_min'] as num?)?.toInt(),
    etaAt: _tn(json['eta_at']),
  );

  final DateTime opens;
  final DateTime closes;
  final List<LivePosition> positions;
  final int? driverEtaMin;
  final DateTime? etaAt;
}

/// Somebody asking for a seat on one of the caller's departures.
class PendingAsk {
  const PendingAsk({
    required this.id,
    required this.occurrenceId,
    required this.passengerName,
    required this.passengerRatingCount,
    required this.originLabel,
    required this.destinationLabel,
    required this.detourMin,
    required this.detourKm,
    required this.priceEur,
    required this.seats,
    required this.windowStart,
    required this.windowEnd,
    required this.departEarliest,
    required this.expiresAt,
    this.passengerRating,
    this.pickupLon,
    this.pickupLat,
    this.pickupAt,
    this.proposedLabel = '',
  });

  factory PendingAsk.fromJson(Map<String, dynamic> json) => PendingAsk(
    id: json['id'] as String,
    occurrenceId: json['occurrence_id'] as String? ?? '',
    passengerName: json['passenger_name'] as String? ?? '',
    passengerRating: _dn(json['passenger_rating']),
    passengerRatingCount:
        (json['passenger_rating_count'] as num?)?.toInt() ?? 0,
    originLabel: json['origin_label'] as String? ?? '',
    destinationLabel: json['destination_label'] as String? ?? '',
    detourMin: _d(json['detour_min'] ?? 0),
    detourKm: _d(json['detour_km'] ?? 0),
    priceEur: _d(json['price_eur'] ?? 0),
    seats: (json['seats'] as num?)?.toInt() ?? 1,
    windowStart: _t(json['window_start']),
    windowEnd: _t(json['window_end']),
    departEarliest: _t(json['depart_earliest']),
    expiresAt: _t(json['expires_at']),
    pickupLon: _dn(json['pickup_lon']),
    pickupLat: _dn(json['pickup_lat']),
    pickupAt: _tn(json['pickup_at']),
    proposedLabel: json['proposed_label'] as String? ?? '',
  );

  /// A meeting point proposed and not answered yet; empty for none.
  final String proposedLabel;
  final String id;
  final String occurrenceId;
  final String passengerName;
  final double? passengerRating;
  final int passengerRatingCount;
  final String originLabel;
  final String destinationLabel;
  final double detourMin;
  final double detourKm;
  final double priceEur;
  final int seats;
  final DateTime windowStart;
  final DateTime windowEnd;
  final DateTime departEarliest;
  final DateTime expiresAt;
  final double? pickupLon;
  final double? pickupLat;
  final DateTime? pickupAt;

  LatLon? get pickupPoint => pickupLat != null && pickupLon != null
      ? LatLon(pickupLat!, pickupLon!)
      : null;
}

/// A ride the caller asked for and is still waiting on.
class OpenRequest {
  const OpenRequest({
    required this.id,
    required this.originLabel,
    required this.destinationLabel,
    required this.windowStart,
    required this.windowEnd,
    required this.seats,
    required this.status,
    required this.driversAsked,
    required this.askingNow,
    this.askExpiresAt,
  });

  factory OpenRequest.fromJson(Map<String, dynamic> json) => OpenRequest(
    id: json['id'] as String,
    originLabel: json['origin_label'] as String? ?? '',
    destinationLabel: json['destination_label'] as String? ?? '',
    windowStart: _t(json['window_start']),
    windowEnd: _t(json['window_end']),
    seats: (json['seats'] as num?)?.toInt() ?? 1,
    status: json['status'] as String? ?? 'open',
    driversAsked: (json['drivers_asked'] as num?)?.toInt() ?? 0,
    askingNow: json['asking_now'] as bool? ?? false,
    askExpiresAt: _tn(json['ask_expires_at']),
  );

  final String id;
  final String originLabel;
  final String destinationLabel;
  final DateTime windowStart;
  final DateTime windowEnd;
  final int seats;
  final String status;
  final int driversAsked;
  final bool askingNow;
  final DateTime? askExpiresAt;
}

/// What the server says about one request: its exact state, and, once a driver
/// accepted, the booking and trip it became.
class RequestStatus {
  const RequestStatus({
    required this.id,
    required this.status,
    required this.originLabel,
    required this.destinationLabel,
    required this.windowStart,
    required this.windowEnd,
    required this.seats,
    this.originLon,
    this.originLat,
    this.destinationLon,
    this.destinationLat,
    this.askExpiresAt,
    this.driverName,
    this.departEarliest,
    this.bookingId,
    this.occurrenceId,
    this.serverTime,
    this.asked = const [],
    this.proposal,
  });

  factory RequestStatus.fromJson(Map<String, dynamic> json) => RequestStatus(
    id: json['id'] as String,
    status: json['status'] as String? ?? 'open',
    originLabel: _label(json['origin_label'], 'Σημείο παραλαβής'),
    destinationLabel: _label(json['destination_label'], 'Προορισμός'),
    originLon: _dn(json['origin_lon']),
    originLat: _dn(json['origin_lat']),
    destinationLon: _dn(json['destination_lon']),
    destinationLat: _dn(json['destination_lat']),
    windowStart: _t(json['window_start']),
    windowEnd: _t(json['window_end']),
    seats: (json['seats'] as num?)?.toInt() ?? 1,
    askExpiresAt: _tn(json['ask_expires_at']),
    driverName: _s(json['driver_name']),
    departEarliest: _tn(json['depart_earliest']),
    bookingId: json['booking_id'] as String?,
    occurrenceId: json['occurrence_id'] as String?,
    serverTime: _tn(json['server_time']),
    proposal: json['proposal'] == null ? null : Proposal.fromJson(_m(json['proposal'])),
    asked: [
      for (final a in (json['asked'] as List? ?? const []))
        AskedDriver.fromJson(_m(a)),
    ],
  );

  /// A place name, or [fallback] when the server sent none.
  static String _label(Object? value, String fallback) =>
      value is String && value.trim().isNotEmpty ? value : fallback;

  final String id;

  /// `open`, `asking`, `matched`, `cancelled`, `expired` or `completed`.
  final String status;
  final String originLabel;
  final String destinationLabel;
  final double? originLon;
  final double? originLat;
  final double? destinationLon;
  final double? destinationLat;
  final DateTime windowStart;
  final DateTime windowEnd;
  final int seats;
  final DateTime? askExpiresAt;
  final String? driverName;
  final DateTime? departEarliest;
  final String? bookingId;
  final String? occurrenceId;
  final DateTime? serverTime;

  /// Who was asked, oldest first.
  final List<AskedDriver> asked;
  final Proposal? proposal;

  Place? get originPlace => originLat != null && originLon != null
      ? Place(
          id: 'req-origin-$id',
          name: originLabel,
          area: '',
          lat: originLat!,
          lon: originLon!,
          kind: 'place',
        )
      : null;

  Place? get destinationPlace =>
      destinationLat != null && destinationLon != null
      ? Place(
          id: 'req-dest-$id',
          name: destinationLabel,
          area: '',
          lat: destinationLat!,
          lon: destinationLon!,
          kind: 'place',
        )
      : null;

  bool get isMatched => status == 'matched' || status == 'completed';

  /// Nothing more will change: the screen stops asking.
  bool get isFinal => status != 'open' && status != 'asking';
}

/// A road the preview offers, with the via that makes it an alternative.
class RouteOption {
  const RouteOption({
    required this.line,
    required this.polyline,
    required this.km,
    required this.minutes,
    this.via,
  });

  factory RouteOption.fromJson(Map<String, dynamic> json) {
    final polyline = json['polyline'] as String? ?? '';
    return RouteOption(
      line: decodePolyline6(polyline),
      polyline: polyline,
      km: _d(json['km'] ?? 0),
      minutes: (json['min'] as num?)?.toInt() ?? 0,
      via: _point(json['via']),
    );
  }

  final List<LatLon> line;
  final String polyline;
  final double km;
  final int minutes;
  final LatLon? via;
}

/// What the publish form holds, ready to send.
class RouteDraft {
  const RouteDraft({
    required this.origin,
    required this.destination,
    required this.seats,
    required this.departEarliest,
    required this.departLatest,
    this.via,
    this.clearVia = false,
    this.oneoffDate,
    this.weekdays,
    this.luggage,
    this.keep = const {},
  });

  /// The boot size by size, when the driver said it.
  final LuggageItems? luggage;

  /// Terms an edit has to send back as they were: the server reads a missing
  /// field as its default, which would open a group's route to everybody.
  final Map<String, dynamic> keep;

  final Place origin;
  final Place destination;
  final LatLon? via;

  /// Send an explicit null `via` so an edit clears a saved alternative road.
  final bool clearVia;
  final int seats;
  final String? oneoffDate;
  final List<int>? weekdays;
  final String departEarliest;
  final String departLatest;

  Map<String, dynamic> toJson() {
    final recurring = weekdays != null && weekdays!.isNotEmpty;
    return {
      ...keep,
      if (luggage != null) 'luggage_items': luggage!.toJson(),
      'origin_lon': origin.lon,
      'origin_lat': origin.lat,
      'destination_lon': destination.lon,
      'destination_lat': destination.lat,
      'origin_label': origin.name,
      'destination_label': destination.name,
      'seats': seats,
      'kind': recurring ? 'recurring' : 'oneoff',
      if (recurring) 'weekdays': weekdays,
      if (!recurring && oneoffDate != null) 'oneoff_date': oneoffDate,
      'depart_earliest': departEarliest,
      'depart_latest': departLatest,
      if (via != null) 'via': [via!.lon, via!.lat],
      if (via == null && clearVia) 'via': null,
    };
  }
}

/// What a new route became on the server.
class PublishResult {
  const PublishResult({required this.templateId, this.firstOccurrenceId});

  factory PublishResult.fromJson(Map<String, dynamic> json) => PublishResult(
    templateId: json['template_id'] as String,
    firstOccurrenceId: _s(json['first_occurrence_id']),
  );

  final String templateId;
  final String? firstOccurrenceId;
}

/// The facts exposed by a public route link. The server intentionally omits
/// the driver's identity and coordinates.
class SharedRoute {
  const SharedRoute({
    required this.originLabel,
    required this.destinationLabel,
    required this.kind,
    required this.weekdays,
    required this.departEarliest,
    required this.departLatest,
    required this.seats,
    required this.forGroup,
    this.oneoffDate,
  });

  factory SharedRoute.fromJson(Map<String, dynamic> json) => SharedRoute(
    originLabel: json['origin_label'] as String? ?? '',
    destinationLabel: json['destination_label'] as String? ?? '',
    kind: json['kind'] as String? ?? '',
    weekdays: [
      for (final day in (json['weekdays'] as List? ?? const []))
        if (day is num) day.toInt(),
    ],
    oneoffDate: _s(json['oneoff_date']),
    departEarliest: json['depart_earliest'] as String? ?? '',
    departLatest: json['depart_latest'] as String? ?? '',
    seats: (json['seats'] as num?)?.toInt() ?? 0,
    forGroup: json['for_group'] as bool? ?? false,
  );

  final String originLabel;
  final String destinationLabel;
  final String kind;
  final List<int> weekdays;
  final String? oneoffDate;
  final String departEarliest;
  final String departLatest;
  final int seats;
  final bool forGroup;
}

/// A link to send somebody, and the token it carries.
class SharedLink {
  const SharedLink({required this.token, required this.url});

  factory SharedLink.fromJson(Map<String, dynamic> json) =>
      SharedLink(token: json['token'] as String, url: json['url'] as String);

  final String token;
  final String url;
}

/// What became of a seat request.
class CreateRequestResult {
  const CreateRequestResult({
    required this.requestId,
    required this.asking,
    this.askId,
  });

  factory CreateRequestResult.fromJson(Map<String, dynamic> json) =>
      CreateRequestResult(
        requestId: json['request_id'] as String,
        asking: json['asking'] as bool? ?? false,
        askId: _s(json['ask_id']),
      );

  final String requestId;
  final bool asking;
  final String? askId;
}

/// What the OTP step answered: tokens for an account, a signup ticket for a
/// number that is not one yet.
class VerifyResult {
  const VerifyResult({this.accessToken, this.refreshToken, this.signupToken});

  factory VerifyResult.fromJson(Map<String, dynamic> json) => VerifyResult(
    accessToken: _s(json['access_token']),
    refreshToken: _s(json['refresh_token']),
    signupToken: _s(json['signup_token']),
  );

  final String? accessToken;
  final String? refreshToken;
  final String? signupToken;
}

/// Somebody the caller has blocked.
class BlockedUser {
  const BlockedUser({required this.id, required this.name, this.photoUrl});

  factory BlockedUser.fromJson(Map<String, dynamic> json) => BlockedUser(
    id: json['id'] as String,
    name: json['name'] as String? ?? '',
    photoUrl: _s(json['photo_url']),
  );

  final String id;
  final String name;
  final String? photoUrl;
}

/// One line of a trip's chat.
class ChatMessage {
  const ChatMessage({
    required this.id,
    required this.senderId,
    required this.senderName,
    required this.body,
    required this.createdAt,
  });

  factory ChatMessage.fromJson(Map<String, dynamic> json) => ChatMessage(
    id: json['id'] as String,
    senderId: json['sender_id'] as String? ?? '',
    senderName: json['sender_name'] as String? ?? '',
    body: json['body'] as String? ?? '',
    createdAt: _t(json['created_at']),
  );

  final String id;
  final String senderId;
  final String senderName;
  final String body;
  final DateTime createdAt;
}

/// A route the caller published, as their own list shows it.
class MyRoute {
  const MyRoute({
    this.luggageItems,
    this.terms = const {},
    this.next,
    required this.id,
    required this.originLabel,
    required this.destinationLabel,
    required this.routeKm,
    required this.seats,
    required this.kind,
    required this.weekdays,
    required this.departEarliest,
    required this.departLatest,
    required this.upcomingTrips,
    required this.keptTrips,
    required this.linkOpens,
    required this.nudgeWhenLeaving,
    required this.origin,
    required this.destination,
    this.via,
    this.oneoffDate,
  });

  factory MyRoute.fromJson(Map<String, dynamic> json) => MyRoute(
    id: json['id'] as String,
    originLabel: json['origin_label'] as String? ?? '',
    destinationLabel: json['destination_label'] as String? ?? '',
    routeKm: _d(json['route_km'] ?? 0),
    seats: (json['seats'] as num?)?.toInt() ?? 1,
    kind: json['kind'] as String? ?? '',
    weekdays: [
      for (final day in (json['weekdays'] as List? ?? const []))
        if (day is num) day.toInt(),
    ],
    oneoffDate: _s(json['oneoff_date']),
    departEarliest: json['depart_earliest'] as String? ?? '',
    departLatest: json['depart_latest'] as String? ?? '',
    upcomingTrips: (json['upcoming_trips'] as num?)?.toInt() ?? 0,
    keptTrips: (json['kept_trips'] as num?)?.toInt() ?? 0,
    linkOpens: (json['link_opens'] as num?)?.toInt() ?? 0,
    nudgeWhenLeaving: json['nudge_when_leaving'] as bool? ?? false,
    origin: LatLon(_d(json['origin_lat'] ?? 0), _d(json['origin_lon'] ?? 0)),
    destination: LatLon(
      _d(json['destination_lat'] ?? 0),
      _d(json['destination_lon'] ?? 0),
    ),
    via: _point(json['via']),
    luggageItems: json['luggage_items'] is Map
        ? LuggageItems.fromJson((json['luggage_items'] as Map).cast<String, dynamic>())
        : null,
    terms: {
      for (final key in _termKeys)
        if (json[key] != null) key: json[key],
    },
    next: json['next_departure'] is Map
        ? NextDeparture.fromJson((json['next_departure'] as Map).cast<String, dynamic>())
        : null,
  );

  static const _termKeys = [
    'pricing_mode',
    'group_id',
    'visibility',
    'vehicle_id',
    'luggage',
    'luggage_capacity',
    'contribution_share',
    'own_price_eur',
    'allow_stops',
    'detour_km',
    'detour_min',
  ];

  final LuggageItems? luggageItems;

  /// What an edit sends back unchanged.
  final Map<String, dynamic> terms;
  final NextDeparture? next;

  final String id;
  final String originLabel;
  final String destinationLabel;
  final double routeKm;
  final int seats;
  final String kind;

  /// ISO weekdays: 1 is Monday, 7 is Sunday.
  final List<int> weekdays;

  /// The one day of a one-off, as 'YYYY-MM-DD'.
  final String? oneoffDate;
  final String departEarliest;
  final String departLatest;
  final int upcomingTrips;

  /// Trips with passengers already in them; retiring leaves them alone.
  final int keptTrips;
  final int linkOpens;
  final bool nudgeWhenLeaving;
  final LatLon origin;
  final LatLon destination;

  /// The alternative road's via point, when the route uses one.
  final LatLon? via;

  /// The same route with the nudge switched on or off, for the local echo of
  /// the call that just went out.
  MyRoute withNudge(bool on) => MyRoute(
    luggageItems: luggageItems,
    terms: terms,
    next: next,
    id: id,
    originLabel: originLabel,
    destinationLabel: destinationLabel,
    routeKm: routeKm,
    seats: seats,
    kind: kind,
    weekdays: weekdays,
    oneoffDate: oneoffDate,
    departEarliest: departEarliest,
    departLatest: departLatest,
    upcomingTrips: upcomingTrips,
    keptTrips: keptTrips,
    linkOpens: linkOpens,
    nudgeWhenLeaving: on,
    origin: origin,
    destination: destination,
    via: via,
  );
}

/// The next trip on the home screen (`next_trip` of `GET /v1/home`).
class HomeTrip {
  const HomeTrip({
    required this.id,
    required this.role,
    required this.status,
    required this.departEarliest,
    required this.departLatest,
    required this.seats,
    required this.seatsFree,
    required this.passengerCount,
    required this.confirmedByMe,
    this.requestId,
    this.bookingId,
    this.pickupAt,
    this.pickupLabel,
    this.destinationLabel,
    this.driverName,
    this.carModel,
    this.carColor,
    this.priceEur,
  });

  factory HomeTrip.fromJson(Map<String, dynamic> json) => HomeTrip(
    id: json['id'] as String,
    role: _role(json['role'] as String?),
    status: json['status'] as String? ?? 'open',
    requestId: _s(json['request_id']),
    bookingId: _s(json['booking_id']),
    departEarliest: _t(json['depart_earliest']),
    departLatest: _t(json['depart_latest']),
    pickupAt: _tn(json['pickup_at']),
    pickupLabel: _s(json['pickup_label']),
    destinationLabel: _s(json['destination_label']),
    driverName: _s(json['driver_name']),
    carModel: _s(json['car_model']),
    carColor: _s(json['car_color']),
    seats: (json['seats'] as num?)?.toInt() ?? 1,
    seatsFree: (json['seats_free'] as num?)?.toInt() ?? 0,
    passengerCount: (json['passenger_count'] as num?)?.toInt() ?? 0,
    priceEur: _dn(json['price_eur']),
    confirmedByMe: json['confirmed_by_me'] as bool? ?? false,
  );

  final String id;
  final TripRole role;

  /// One of the six states of §3.4.
  final String status;
  final String? requestId;
  final String? bookingId;
  final DateTime departEarliest;
  final DateTime departLatest;
  final DateTime? pickupAt;
  final String? pickupLabel;
  final String? destinationLabel;
  final String? driverName;
  final String? carModel;
  final String? carColor;
  final int seats;
  final int seatsFree;
  final int passengerCount;
  final double? priceEur;
  final bool confirmedByMe;
}

/// A passenger waiting for the caller's yes or no (`pending_actions`).
class HomeAction {
  const HomeAction({
    required this.type,
    required this.askId,
    required this.occurrenceId,
    required this.passengerName,
    required this.seats,
    required this.expiresAt,
  });

  factory HomeAction.fromJson(Map<String, dynamic> json) => HomeAction(
    type: json['type'] as String? ?? 'answer_ask',
    askId: json['ask_id'] as String,
    occurrenceId: json['occurrence_id'] as String? ?? '',
    passengerName: json['passenger_name'] as String? ?? '',
    seats: (json['seats'] as num?)?.toInt() ?? 1,
    expiresAt: _t(json['expires_at']),
  );

  final String type;
  final String askId;
  final String occurrenceId;
  final String passengerName;
  final int seats;
  final DateTime expiresAt;
}

/// One of the caller's recent passenger routes (`recent_routes` of `GET /v1/home`).
class RecentRoute {
  const RecentRoute({
    required this.bookingId,
    required this.originLabel,
    required this.destinationLabel,
    required this.originLon,
    required this.originLat,
    required this.destinationLon,
    required this.destinationLat,
    required this.driverName,
    required this.lastDepart,
  });

  factory RecentRoute.fromJson(Map<String, dynamic> json) => RecentRoute(
    bookingId: json['booking_id'] as String? ?? '',
    originLabel: json['origin_label'] as String? ?? '',
    destinationLabel: json['destination_label'] as String? ?? '',
    originLon: _d(json['origin_lon'] ?? 0),
    originLat: _d(json['origin_lat'] ?? 0),
    destinationLon: _d(json['destination_lon'] ?? 0),
    destinationLat: _d(json['destination_lat'] ?? 0),
    driverName: json['driver_name'] as String? ?? '',
    lastDepart: _t(json['last_depart']),
  );

  final String bookingId;
  final String originLabel;
  final String destinationLabel;
  final double originLon;
  final double originLat;
  final double destinationLon;
  final double destinationLat;
  final String driverName;
  final DateTime lastDepart;

  Place get originPlace => Place(
    id: 'recent-origin-$bookingId',
    name: originLabel,
    area: '',
    lat: originLat,
    lon: originLon,
    kind: 'place',
  );

  Place get destinationPlace => Place(
    id: 'recent-dest-$bookingId',
    name: destinationLabel,
    area: '',
    lat: destinationLat,
    lon: destinationLon,
    kind: 'place',
  );
}

/// Everything the home screen shows, from one consistent read (`GET /v1/home`).
class HomeSnapshot {
  const HomeSnapshot({
    required this.serverTime,
    required this.userId,
    required this.userName,
    this.nextTrip,
    this.pendingActions = const [],
    this.openRequest,
    this.recentRoutes = const [],
  });

  factory HomeSnapshot.fromJson(Map<String, dynamic> json) {
    final user = json['user'] is Map
        ? _m(json['user'])
        : const <String, dynamic>{};
    final trip = json['next_trip'];
    final request = json['open_request'];
    return HomeSnapshot(
      serverTime: _t(json['server_time']),
      userId: user['id'] as String? ?? '',
      userName: user['name'] as String? ?? '',
      nextTrip: trip is Map ? HomeTrip.fromJson(_m(trip)) : null,
      pendingActions: [
        for (final a in (json['pending_actions'] as List? ?? const []))
          if (a is Map) HomeAction.fromJson(_m(a)),
      ],
      openRequest: request is Map ? RequestStatus.fromJson(_m(request)) : null,
      recentRoutes: [
        for (final r in (json['recent_routes'] as List? ?? const []))
          if (r is Map) RecentRoute.fromJson(_m(r)),
      ],
    );
  }

  final DateTime serverTime;
  final String userId;
  final String userName;
  final HomeTrip? nextTrip;
  final List<HomeAction> pendingActions;
  final RequestStatus? openRequest;
  final List<RecentRoute> recentRoutes;

  /// Nothing to show but the two roles.
  bool get isEmpty =>
      nextTrip == null && pendingActions.isEmpty && openRequest == null;
}

/// One of the driver's cars, as their own garage lists it.
class Vehicle {
  const Vehicle({
    required this.id,
    required this.name,
    required this.isDefault,
    this.colour,
    this.plate,
  });

  factory Vehicle.fromJson(Map<String, dynamic> json) => Vehicle(
    id: json['id'] as String,
    name:
        json['name'] as String? ??
        [json['make'], json['model']].whereType<String>().join(' '),
    colour: _s(json['colour']),
    plate: _s(json['plate']),
    isDefault: json['is_default'] as bool? ?? false,
  );

  final String id;

  /// Make and model: 'Toyota Yaris'.
  final String name;
  final String? colour;
  final String? plate;
  final bool isDefault;
}

/// A home sign: a place real routes reach from where the phone is.
class PopularPlace {
  const PopularPlace({
    required this.label,
    required this.lat,
    required this.lon,
    required this.km,
    this.ridesLastMonth,
  });

  factory PopularPlace.fromJson(Map<String, dynamic> json) => PopularPlace(
        label: json['label'] as String,
        lat: (json['lat'] as num).toDouble(),
        lon: (json['lon'] as num).toDouble(),
        km: (json['km'] as num).toInt(),
        ridesLastMonth: (json['rides_last_month'] as num?)?.toInt(),
      );

  final String label;
  final double lat;
  final double lon;
  final int km;

  /// Null under three different people: then no number is shown.
  final int? ridesLastMonth;

  Place get place =>
      Place(id: 'popular-$label', name: label, area: '', lat: lat, lon: lon);
}

/// What somebody is bringing, as the items screen counts it.
class Things {
  const Things({
    this.pack = 0,
    this.carry = 0,
    this.suitcase = 0,
    this.bulky = 0,
    this.pet = false,
    this.wheelchair = false,
  });

  final int pack;
  final int carry;
  final int suitcase;
  final int bulky;
  final bool pet;
  final bool wheelchair;

  /// What goes in the boot: a rucksack stays at the feet.
  int get bootCount => carry + suitcase + bulky;

  /// The biggest thing, which is what a driver says they can take.
  String get luggage => bulky > 0
      ? 'bulky'
      : suitcase > 0
          ? 'suitcase'
          : carry > 0
              ? 'cabin'
              : 'none';
}

/// A journey as the search sends it.
class JourneyQuery {
  const JourneyQuery({
    required this.origin,
    required this.destination,
    required this.windowStart,
    required this.windowEnd,
    required this.seats,
    this.things = const Things(),
    this.latestArrival,
    this.visibility = const RideVisibility(),
    this.budget,
  });

  final Place origin;
  final Place destination;
  final DateTime windowStart;
  final DateTime windowEnd;
  final int seats;
  final Things things;
  final DateTime? latestArrival;

  /// Who this one search looks among, when not as the profile says.
  final RideVisibility visibility;

  /// The most a seat may cost: null anything, 0 only free cars.
  final double? budget;

  JourneyQuery withBudget(double? budget) => JourneyQuery(
        origin: origin,
        destination: destination,
        windowStart: windowStart,
        windowEnd: windowEnd,
        seats: seats,
        things: things,
        latestArrival: latestArrival,
        visibility: visibility,
        budget: budget,
      );

  /// The same journey at other instants, for another day.
  JourneyQuery moved(DateTime start, DateTime end, DateTime? arrival) => JourneyQuery(
        origin: origin,
        destination: destination,
        windowStart: start,
        windowEnd: end,
        seats: seats,
        things: things,
        latestArrival: arrival,
        visibility: visibility,
        budget: budget,
      );

  JourneyQuery copyWith({Things? things, RideVisibility? visibility}) => JourneyQuery(
        origin: origin,
        destination: destination,
        windowStart: windowStart,
        windowEnd: windowEnd,
        seats: seats,
        latestArrival: latestArrival,
        things: things ?? this.things,
        visibility: visibility ?? this.visibility,
        budget: budget,
      );

  Map<String, dynamic> toJson() => {
        'origin_lon': origin.lon,
        'origin_lat': origin.lat,
        'destination_lon': destination.lon,
        'destination_lat': destination.lat,
        'origin_label': origin.name,
        'destination_label': destination.name,
        'window_start': windowStart.toUtc().toIso8601String(),
        'window_end': windowEnd.toUtc().toIso8601String(),
        'seats': seats,
        if (things.bootCount > 0) 'luggage': things.luggage,
        if (things.bootCount > 0) 'luggage_count': things.bootCount.clamp(1, 4),
        if (things.pet) 'pet': true,
        if (!visibility.isEmpty) 'visibility': visibility.toJson(),
        'budget_eur': ?budget,
        if (latestArrival != null) 'latest_arrival': latestArrival!.toUtc().toIso8601String(),
      };
}

/// One car that could take a journey. Nobody is named before they are asked.
class CarOption {
  const CarOption({
    required this.occurrenceId,
    required this.departAt,
    required this.arriveAt,
    required this.fits,
    this.maxPriceEur,
    this.ratingAverage,
    this.ratingCount = 0,
  });

  factory CarOption.fromJson(Map<String, dynamic> json) => CarOption(
        occurrenceId: json['occurrence_id'] as String,
        departAt: _t(json['depart_at']),
        arriveAt: _t(json['arrive_at']),
        fits: json['fits'] as bool? ?? true,
        maxPriceEur: _dn(json['max_price_eur']),
        ratingAverage: _dn(json['rating_average']),
        ratingCount: (json['rating_count'] as num?)?.toInt() ?? 0,
      );

  final String occurrenceId;
  final DateTime departAt;
  final DateTime arriveAt;

  /// The most the seat costs; null is free.
  final double? maxPriceEur;
  final bool fits;
  final double? ratingAverage;
  final int ratingCount;
}

/// The card of the animal that travels with somebody.
class Pet {
  const Pet({
    required this.species,
    required this.size,
    this.name = '',
    this.caged = false,
    this.note = '',
  });

  factory Pet.fromJson(Map<String, dynamic> json) => Pet(
        species: json['species'] as String? ?? 'other',
        size: json['size'] as String? ?? 'small',
        name: json['name'] as String? ?? '',
        caged: json['caged'] as bool? ?? false,
        note: json['note'] as String? ?? '',
      );

  /// `dog`, `cat` or `other`.
  final String species;

  /// `small`, `medium` or `large`.
  final String size;
  final String name;
  final bool caged;
  final String note;

  Map<String, dynamic> toJson() =>
      {'species': species, 'size': size, 'name': name, 'caged': caged, 'note': note};
}

/// One driver a request was put to, without a name.
/// Another place to meet, proposed by a driver who was asked.
class Proposal {
  const Proposal({required this.id, required this.label, required this.walkM});

  factory Proposal.fromJson(Map<String, dynamic> json) => Proposal(
        id: json['id'] as String,
        label: json['label'] as String? ?? '',
        walkM: (json['walk_m'] as num?)?.toInt() ?? 0,
      );

  final String id;
  final String label;
  final int walkM;
}

/// A landmark of a settlement where a car can stop.
class MeetingSpot {
  const MeetingSpot({required this.name, required this.lat, required this.lon, this.id, this.photoUrl});

  factory MeetingSpot.fromJson(Map<String, dynamic> json) => MeetingSpot(
        id: _s(json['id']),
        photoUrl: _s(json['photo_url']),
        name: json['name'] as String? ?? '',
        lat: _d(json['lat']),
        lon: _d(json['lon']),
      );

  final String name;
  final double lat;
  final double lon;
  final String? id;
  final String? photoUrl;
}

class AskedDriver {
  const AskedDriver({required this.status, required this.departAt});

  factory AskedDriver.fromJson(Map<String, dynamic> json) => AskedDriver(
        status: json['status'] as String? ?? 'pending',
        departAt: _t(json['depart_at']),
      );

  /// `pending`, `accepted`, `declined`, `expired` or `cancelled`.
  final String status;
  final DateTime departAt;
}

/// A boot, size by size. A smaller bag may go in a larger place.
class LuggageItems {
  const LuggageItems({this.suitcases = 0, this.cabins = 0, this.bulky = 0});

  factory LuggageItems.fromJson(Map<String, dynamic> json) => LuggageItems(
        suitcases: (json['suitcases'] as num?)?.toInt() ?? 0,
        cabins: (json['cabins'] as num?)?.toInt() ?? 0,
        bulky: (json['bulky'] as num?)?.toInt() ?? 0,
      );

  final int suitcases;
  final int cabins;
  final int bulky;

  Map<String, dynamic> toJson() =>
      {'suitcases': suitcases, 'cabins': cabins, 'bulky': bulky};
}

/// The first departure of a route still to come, and who is in it.
class NextDeparture {
  const NextDeparture({
    required this.occurrenceId,
    required this.departsAt,
    required this.seatsFree,
    this.passengers = const [],
  });

  factory NextDeparture.fromJson(Map<String, dynamic> json) => NextDeparture(
        occurrenceId: json['occurrence_id'] as String,
        departsAt: DateTime.parse(json['departs_at'] as String),
        seatsFree: (json['seats_free'] as num?)?.toInt() ?? 0,
        passengers: [
          for (final name in (json['passengers'] as List? ?? const [])) '$name',
        ],
      );

  final String occurrenceId;
  final DateTime departsAt;
  final int seatsFree;
  final List<String> passengers;
}
