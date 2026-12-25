class GuestOption {
  const GuestOption({
    required this.destination,
    required this.depart,
    required this.seats,
    this.amount,
  });
  factory GuestOption.fromJson(Map<String, dynamic> j) => GuestOption(
    destination: j['destination'] as String? ?? '',
    depart: j['depart'] as String? ?? '',
    seats: (j['seats'] as num?)?.toInt() ?? 0,
    amount: (j['amount_eur'] as num?)?.toDouble(),
  );
  final String destination, depart;
  final int seats;
  final double? amount;
}

class GuestStop {
  const GuestStop({
    required this.slug,
    required this.label,
    required this.options,
  });
  factory GuestStop.fromJson(Map<String, dynamic> j) => GuestStop(
    slug: j['slug'] as String? ?? '',
    label: j['label'] as String? ?? '',
    options: [
      for (final x in (j['options'] as List? ?? const []))
        GuestOption.fromJson((x as Map).cast<String, dynamic>()),
    ],
  );
  final String slug, label;
  final List<GuestOption> options;
}

class GuestRequest {
  const GuestRequest({
    required this.id,
    required this.token,
    required this.status,
    required this.destination,
    required this.name,
    required this.seats,
    this.amount,
  });
  factory GuestRequest.fromJson(Map<String, dynamic> j) => GuestRequest(
    id: j['id'] as String? ?? '',
    token: j['token'] as String? ?? '',
    status: j['status'] as String? ?? '',
    destination: j['destination'] as String? ?? '',
    name: j['name'] as String? ?? '',
    seats: (j['seats'] as num?)?.toInt() ?? 1,
    amount: (j['amount_eur'] as num?)?.toDouble(),
  );
  final String id, token, status, destination, name;
  final int seats;
  final double? amount;
}
