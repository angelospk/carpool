/// Who finds whom: the circle, the filters, how somebody travels, the groups
/// and the message to one's own (IDEAS §1).
library;

/// The person's circle, both ways, with the filters that go with it.
class Privacy {
  const Privacy({
    this.seenLayer = 3,
    this.findLayer = 3,
    this.verifiedOnly = false,
    this.ally = false,
    this.alliesOnly = false,
  });

  factory Privacy.fromJson(Map<String, dynamic> json) => Privacy(
    seenLayer: (json['seen_layer'] as num?)?.toInt() ?? 3,
    findLayer: (json['find_layer'] as num?)?.toInt() ?? 3,
    verifiedOnly: json['verified_only'] as bool? ?? false,
    ally: json['ally'] as bool? ?? false,
    alliesOnly: json['allies_only'] as bool? ?? false,
  );

  final int seenLayer;
  final int findLayer;
  final bool verifiedOnly;
  final bool ally;
  final bool alliesOnly;
}

/// What one search or route says differently from the profile. Null means
/// "as the profile says".
class RideVisibility {
  const RideVisibility({this.layer, this.verifiedOnly, this.womenOnly, this.alliesOnly});

  factory RideVisibility.fromJson(Map<String, dynamic> json) => RideVisibility(
    layer: (json['layer'] as num?)?.toInt(),
    verifiedOnly: json['verified_only'] as bool?,
    womenOnly: json['women_only'] as bool?,
    alliesOnly: json['allies_only'] as bool?,
  );

  final int? layer;
  final bool? verifiedOnly;
  final bool? womenOnly;
  final bool? alliesOnly;

  bool get isEmpty =>
      layer == null && verifiedOnly == null && womenOnly == null && alliesOnly == null;

  Map<String, dynamic> toJson() => {
    'layer': ?layer,
    'verified_only': ?verifiedOnly,
    'women_only': ?womenOnly,
    'allies_only': ?alliesOnly,
  };
}

/// The next layer out, when the circle found nothing and it would.
class Wider {
  const Wider({required this.layer, required this.verifiedOnly});

  factory Wider.fromJson(Map<String, dynamic> json) => Wider(
    layer: (json['layer'] as num).toInt(),
    verifiedOnly: json['verified_only'] as bool? ?? false,
  );

  final int layer;
  final bool verifiedOnly;
}

/// One answer under «Ταξιδεύω έτσι».
class TravelPref {
  const TravelPref({required this.topic, required this.value, required this.must});

  factory TravelPref.fromJson(Map<String, dynamic> json) => TravelPref(
    topic: json['topic'] as String,
    value: (json['value'] as num).toInt(),
    must: json['must'] as bool? ?? false,
  );

  final String topic;
  final int value;
  final bool must;

  Map<String, dynamic> toJson() => {'topic': topic, 'value': value, 'must': must};
}

/// A circle somebody already belongs to.
class Group {
  const Group({
    required this.id,
    required this.name,
    required this.members,
    this.role = 'member',
    this.code,
    this.muted = false,
    this.routesThisWeek = 0,
  });

  factory Group.fromJson(Map<String, dynamic> json) => Group(
    id: json['id'] as String,
    name: json['name'] as String? ?? '',
    members: (json['members'] as num?)?.toInt() ?? 0,
    role: json['role'] as String? ?? 'member',
    code: json['code'] as String?,
    muted: json['muted'] as bool? ?? false,
    routesThisWeek: (json['routes_this_week'] as num?)?.toInt() ?? 0,
  );

  final String id;
  final String name;
  final int members;
  final String role;

  /// Only an admin is told the code.
  final String? code;
  final bool muted;
  final int routesThisWeek;
}

/// Who can be told about a ride, and the words they will read.
class Audience {
  const Audience({required this.message, required this.favorites, required this.groups});

  factory Audience.fromJson(Map<String, dynamic> json) => Audience(
    message: json['message'] as String? ?? '',
    favorites: (json['favorites'] as num?)?.toInt() ?? 0,
    groups: [
      for (final g in json['groups'] as List? ?? const [])
        Group.fromJson((g as Map).cast<String, dynamic>()),
    ],
  );

  final String message;
  final int favorites;
  final List<Group> groups;

  bool get isEmpty => favorites == 0 && groups.every((g) => g.members == 0);
}
