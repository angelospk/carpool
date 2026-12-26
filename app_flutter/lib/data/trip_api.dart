/// The calls of slice 5 (docs/plan/trip-contract.md).
library;

import 'dart:typed_data';

import 'api.dart';
import 'trip_models.dart';

extension TripApi on Api {
  Future<Map<String, dynamic>> _object(
    String method,
    String path, {
    Object? body,
  }) async =>
      (await request(method, path, body: body) as Map).cast<String, dynamic>();

  Future<void> confirmPlate(String bookingId, {required bool matches}) =>
      request(
        'POST',
        '/v1/bookings/$bookingId/plate-confirm',
        body: {'matches': matches},
      );

  /// «Θέλω να κατέβω»: the nearby stop, or null when there is none.
  Future<StopPlace?> requestStop(String bookingId) async {
    final body = await _object('POST', '/v1/bookings/$bookingId/stop-request');
    final stop = body['stop'];
    if (stop is! Map) return null;
    return StopPlace(
      stop['label'] as String? ?? '',
      (stop['lat'] as num).toDouble(),
      (stop['lon'] as num).toDouble(),
    );
  }

  Future<ComeToYou?> comeToYou(String bookingId) async => ComeToYou.fromJson(
    await request('POST', '/v1/bookings/$bookingId/come-to-you'),
  );

  Future<void> cancelComeToYou(String bookingId) =>
      request('DELETE', '/v1/bookings/$bookingId/come-to-you');

  Future<void> trustMark(String bookingId, {required bool same}) => request(
    'POST',
    '/v1/bookings/$bookingId/trust-mark',
    body: {'same': same},
  );

  Future<MyTrust> myTrust() async =>
      MyTrust.fromJson(await _object('GET', '/v1/me/trust'));

  Future<PlateInfo> lookUpPlate(String plate) async => PlateInfo.fromJson(
    await _object('GET', '/v1/vehicles/plate/${Uri.encodeComponent(plate)}'),
  );

  Future<List<GarageCar>> garage() async {
    final body = await _object('GET', '/v1/me/vehicles');
    return [
      for (final v in body['vehicles'] as List? ?? const [])
        GarageCar.fromJson((v as Map).cast<String, dynamic>()),
    ];
  }

  Future<void> addCar({
    required String make,
    required String model,
    required String fuel,
    required String plate,
    required String colour,
    int? engineCc,
    bool? ac,
  }) => request(
    'POST',
    '/v1/me/vehicles',
    body: {
      'make': make,
      'model': model,
      'fuel': fuel,
      'plate': plate,
      'colour': colour,
      'engine_cc': ?engineCc,
      'ac': ?ac,
    },
  );

  /// The first photo of a meeting point: raw JPEG or PNG.
  Future<void> putPointPhoto(String pointId, Uint8List bytes) => request(
    'PUT',
    '/v1/places/points/photo?point=${Uri.encodeQueryComponent(pointId)}',
    body: bytes,
  );
}
