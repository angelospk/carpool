/// What slice 5 adds to the server's answers (docs/plan/trip-contract.md).
library;

/// The two words of one booking: the passenger says [say], the driver
/// answers [answer].
class WordPair {
  const WordPair(this.say, this.answer);

  static WordPair? fromJson(Object? json) {
    if (json is! Map) return null;
    final say = json['say'], answer = json['answer'];
    if (say is! String || answer is! String) return null;
    return WordPair(say, answer);
  }

  final String say;
  final String answer;
}

/// «Έρχομαι εγώ σε σένα»: how far the walk was that the car takes instead.
class ComeToYou {
  const ComeToYou(this.walkM, this.walkMin);

  static ComeToYou? fromJson(Object? json) {
    if (json is! Map) return null;
    final m = json['walk_m'], min = json['walk_min'];
    if (m is! num || min is! num) return null;
    return ComeToYou(m.round(), min.round());
  }

  final int walkM;
  final int walkMin;
}

/// Where the server says to get out.
class StopPlace {
  const StopPlace(this.label, this.lat, this.lon);

  final String label;
  final double lat;
  final double lon;
}

class TrustCheck {
  const TrustCheck(this.name, this.at);

  final String name;
  final DateTime at;
}

/// `GET /v1/me/trust`. A number the server did not send stays null.
class MyTrust {
  const MyTrust({
    required this.checks,
    required this.needed,
    required this.verified,
    this.checkedBy = const [],
    this.ratingsCount,
    this.ridesKept,
    this.ridesTotal,
  });

  factory MyTrust.fromJson(Map<String, dynamic> json) => MyTrust(
    checks: (json['checks'] as num?)?.toInt() ?? 0,
    needed: (json['needed'] as num?)?.toInt() ?? 0,
    verified: json['verified'] == true,
    checkedBy: [
      for (final c in (json['checked_by'] as List? ?? const []))
        if (c is Map &&
            c['name'] is String &&
            DateTime.tryParse('${c['at']}') != null)
          TrustCheck(c['name'] as String, DateTime.parse(c['at'] as String)),
    ],
    ratingsCount: (json['ratings_count'] as num?)?.toInt(),
    ridesKept: (json['rides_kept'] as num?)?.toInt(),
    ridesTotal: (json['rides_total'] as num?)?.toInt(),
  );

  final int checks;
  final int needed;
  final bool verified;
  final List<TrustCheck> checkedBy;
  final int? ratingsCount;
  final int? ridesKept;
  final int? ridesTotal;
}

/// What the registry says about a plate. Fuel is not in it.
class PlateInfo {
  const PlateInfo({
    this.make,
    this.model,
    this.engineCc,
    this.colour,
    this.firstYear,
    this.insured,
    this.kteoUntil,
  });

  factory PlateInfo.fromJson(Map<String, dynamic> json) => PlateInfo(
    make: json['make'] as String?,
    model: json['model'] as String?,
    engineCc: (json['engine_cc'] as num?)?.toInt(),
    colour: json['colour'] as String?,
    firstYear: (json['first_year'] as num?)?.toInt(),
    insured: json['insured'] as bool?,
    kteoUntil: DateTime.tryParse('${json['kteo_until']}'),
  );

  final String? make;
  final String? model;
  final int? engineCc;
  final String? colour;
  final int? firstYear;
  final bool? insured;
  final DateTime? kteoUntil;
}

/// One of the caller's own cars, with everything the car screen shows.
class GarageCar {
  const GarageCar({
    required this.id,
    required this.make,
    required this.model,
    required this.fuel,
    required this.colour,
    required this.plate,
    this.engineCc,
    this.confirmations,
    this.badge = false,
    this.ac,
    this.isDefault = false,
  });

  factory GarageCar.fromJson(Map<String, dynamic> json) => GarageCar(
    id: json['id'] as String,
    make: json['make'] as String? ?? '',
    model: json['model'] as String? ?? '',
    fuel: json['fuel'] as String? ?? '',
    colour: json['colour'] as String? ?? '',
    plate: json['plate'] as String? ?? '',
    engineCc: (json['engine_cc'] as num?)?.toInt(),
    confirmations: (json['plate_confirmations'] as num?)?.toInt(),
    badge: json['badge'] == true,
    ac: json['ac'] as bool?,
    isDefault: json['is_default'] == true,
  );

  final String id;
  final String make;
  final String model;
  final String fuel;
  final String colour;
  final String plate;
  final int? engineCc;
  final int? confirmations;
  final bool badge;
  final bool? ac;
  final bool isDefault;

  String get name => '$make $model'.trim();
}
