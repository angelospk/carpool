part of 'api.dart';

/// Somebody without an account, waiting for this driver. No phone: that comes
/// only from [GuestApi.revealGuest].
class GuestRequest {
  const GuestRequest({
    required this.id,
    required this.name,
    required this.stop,
    required this.destination,
    required this.seats,
    required this.expiresAt,
    this.depart,
    this.amount,
  });

  factory GuestRequest.fromJson(Map<String, dynamic> j) => GuestRequest(
    id: j['id'] as String? ?? '',
    name: j['name'] as String? ?? '',
    stop: j['stop'] as String? ?? '',
    destination: j['destination'] as String? ?? '',
    seats: (j['seats'] as num?)?.toInt() ?? 1,
    expiresAt: DateTime.tryParse(j['expires_at'] as String? ?? ''),
    depart: DateTime.tryParse(j['depart'] as String? ?? ''),
    amount: (j['amount_eur'] as num?)?.toDouble(),
  );

  final String id, name, stop, destination;
  final int seats;
  final DateTime? expiresAt, depart;

  /// Null when the server holds no figure; zero is free.
  final double? amount;
}

extension GuestApi on Api {
  Future<List<GuestRequest>> pendingGuestRequests() async {
    final body = await _call('GET', '/v1/guest/requests');
    return [for (final x in _list(body, 'requests')) GuestRequest.fromJson(x)];
  }

  /// The guest's phone. The server writes down every time it is asked.
  Future<String> revealGuest(String id) async =>
      _map(await _call('POST', '/v1/guest/requests/$id/reveal'))['phone']
          as String? ??
      '';

  Future<void> acceptGuest(String id, String code) async {
    await _call('POST', '/v1/guest/requests/$id/accept', body: {'code': code});
  }

  Future<void> declineGuest(String id) async {
    await _call('POST', '/v1/guest/requests/$id/decline');
  }
}
