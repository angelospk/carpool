import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

import '../core/geo.dart';
import 'models.dart';
import 'money.dart';

export 'money.dart';

part 'guest.dart';

/// The session tokens, as the app keeps them.
abstract class TokenStore {
  Future<({String access, String refresh})?> read();

  Future<void> write(String access, String refresh);

  Future<void> clear();
}

/// Tokens held in memory: for tests and for a session that must not survive.
class MemoryTokenStore implements TokenStore {
  MemoryTokenStore({String? access, String? refresh})
    : _pair = (access == null || refresh == null)
          ? null
          : (access: access, refresh: refresh);

  ({String access, String refresh})? _pair;

  @override
  Future<({String access, String refresh})?> read() async => _pair;

  @override
  Future<void> write(String access, String refresh) async {
    _pair = (access: access, refresh: refresh);
  }

  @override
  Future<void> clear() async {
    _pair = null;
  }
}

/// Tokens kept in the platform's secure storage.
class SecureTokenStore implements TokenStore {
  SecureTokenStore({FlutterSecureStorage? storage})
    : _storage = storage ?? const FlutterSecureStorage();

  static const String _accessKey = 'carpool_access_token';
  static const String _refreshKey = 'carpool_refresh_token';

  final FlutterSecureStorage _storage;
  ({String access, String refresh})? _pair;
  Future<({String access, String refresh})?>? _reading;
  bool _loaded = false;
  int _epoch = 0;

  @override
  Future<({String access, String refresh})?> read() async {
    if (_loaded) return _pair;
    final running = _reading;
    if (running != null) return running;
    final epoch = _epoch;
    final future = () async {
      final access = await _storage.read(key: _accessKey);
      final refresh = await _storage.read(key: _refreshKey);
      final pair = access == null || refresh == null
          ? null
          : (access: access, refresh: refresh);
      if (epoch == _epoch) {
        _pair = pair;
        _loaded = true;
        return pair;
      }
      return _loaded ? _pair : pair;
    }();
    _reading = future;
    try {
      return await future;
    } finally {
      if (identical(_reading, future)) _reading = null;
    }
  }

  @override
  Future<void> write(String access, String refresh) async {
    final epoch = ++_epoch;
    _loaded = false;
    _reading = null;
    _pair = null;
    await _storage.write(key: _accessKey, value: access);
    await _storage.write(key: _refreshKey, value: refresh);
    if (epoch == _epoch) {
      _pair = (access: access, refresh: refresh);
      _loaded = true;
    }
  }

  @override
  Future<void> clear() async {
    final epoch = ++_epoch;
    _loaded = false;
    _reading = null;
    _pair = null;
    await _storage.delete(key: _accessKey);
    await _storage.delete(key: _refreshKey);
    if (epoch == _epoch) {
      _pair = null;
      _loaded = true;
    }
  }
}

/// The Expo push token this installation last gave the server, kept so that
/// signing out can take it back.
abstract class PushTokenStore {
  Future<String?> read();

  Future<void> write(String token);

  Future<void> clear();
}

/// A push token held in memory: for tests, and for a build with no secure storage.
class MemoryPushTokenStore implements PushTokenStore {
  MemoryPushTokenStore([this._token]);

  String? _token;

  @override
  Future<String?> read() async => _token;

  @override
  Future<void> write(String token) async {
    _token = token;
  }

  @override
  Future<void> clear() async {
    _token = null;
  }
}

/// The push token in the platform's secure storage.
class SecurePushTokenStore implements PushTokenStore {
  SecurePushTokenStore({FlutterSecureStorage? storage})
    : _storage = storage ?? const FlutterSecureStorage();

  static const String _key = 'carpool_push_token';

  final FlutterSecureStorage _storage;

  @override
  Future<String?> read() async {
    final token = await _storage.read(key: _key);
    return (token == null || token.isEmpty) ? null : token;
  }

  @override
  Future<void> write(String token) => _storage.write(key: _key, value: token);

  @override
  Future<void> clear() => _storage.delete(key: _key);
}

/// What the server refused with: its envelope, as `{"error":{"code","message"}}`.
class ApiException implements Exception {
  const ApiException(this.status, this.code, this.message);

  final int status;
  final String code;
  final String message;

  @override
  String toString() => 'ApiException($status, $code): $message';
}

/// How many messages one chat read returns at most.
const messagePage = 50;

/// A ride already taken, as the home list shows it.
typedef PastRide = ({
  TripSummary trip,
  String driverName,
  String bookingId,
  bool confirmedByMe,
});

/// The JSON API, with the one refresh shared by every call that needs it.

class Api {
  Api({
    required String baseUrl,
    required this.tokens,
    http.Client? client,
    this.onSessionEnded,
    PushTokenStore? pushTokens,
  }) : _base = baseUrl.replaceAll(RegExp(r'/+$'), ''),
       _client = client ?? http.Client(),
       pushTokens = pushTokens ?? MemoryPushTokenStore();

  final String _base;
  final http.Client _client;
  final TokenStore tokens;
  final void Function()? onSessionEnded;

  /// The push token this phone gave the server; sign-out revokes it.
  final PushTokenStore pushTokens;

  /// Why the last sign-out could not take this phone's push token back at the
  /// server (offline, refused), or null when it did or had none to take back.
  /// The token stays with the old account there until the next sign-in on
  /// this phone moves it.
  String? lastPushRevokeError;

  /// True while [signOut] runs: no push token is registered or kept then.
  bool _signingOut = false;

  /// Push registrations on the wire; sign-out waits for them.
  final Set<Future<void>> _registering = {};

  /// Tokens whose registration landed at the server after sign-out began.
  final Set<String> _registeredLate = {};

  /// Tokens whose registration is still on the wire. Sign-out revokes them
  /// too, whether or not their answer has come back.
  final Set<String> _registeringTokens = {};

  /// The single refresh in flight, shared by every request that gets a 401.
  Future<bool>? _refreshing;

  /// The attempt id sent with a refresh token whose answer never arrived. The
  /// server rotates on the first use; a retry under a new id reads as a stolen
  /// token being replayed and ends every session of the family.
  String? _attemptToken;
  String? _attemptId;

  /// Bumped when one session ends here or another begins. An answer to a
  /// request sent under an older session is about somebody who is gone: it
  /// must not refresh, replay under, or end the session now on this phone.
  int _session = 0;

  /// Which session this phone is on; a background job started under one
  /// stops when it changes.
  int get session => _session;

  // ---------------------------------------------------------------- plumbing

  Future<http.Response> _send(
    String method,
    String path,
    Object? body,
    bool anonymous, [
    int? session,
  ]) async {
    final access = anonymous ? null : (await tokens.read())?.access;
    // The account changed while the token was being read: this request
    // belongs to the one that left, and must not go out as the new one.
    if (session != null && session != _session) throw _over;
    final request = http.Request(method, Uri.parse('$_base$path'));
    if (access != null) request.headers['authorization'] = 'Bearer $access';
    if (body is Uint8List) {
      // A photo goes as it is; the server reads the first bytes too.
      request.headers['content-type'] = body.length > 1 && body[0] == 0x89 ? 'image/png' : 'image/jpeg';
      request.bodyBytes = body;
    } else if (body != null) {
      request.headers['content-type'] = 'application/json; charset=utf-8';
      request.body = jsonEncode(body);
    }
    final streamed = await _client
        .send(request)
        .timeout(const Duration(seconds: 20));
    return http.Response.fromStream(streamed);
  }

  Object? _decode(http.Response response) {
    if (response.body.isEmpty) return null;
    try {
      return jsonDecode(utf8.decode(response.bodyBytes));
    } catch (_) {
      return null;
    }
  }

  ApiException _exception(http.Response response) {
    final body = _decode(response);
    if (body is Map) {
      final error = body['error'];
      if (error is Map) {
        return ApiException(
          response.statusCode,
          error['code'] as String? ?? 'unknown',
          error['message'] as String? ?? 'the request failed',
        );
      }
    }
    return ApiException(response.statusCode, 'unknown', 'the request failed');
  }

  Future<Object?> _call(
    String method,
    String path, {
    Object? body,
    bool anonymous = false,
  }) async => _decode(
    await _exchange(method, path, body: body, anonymous: anonymous),
  );

  /// Sends a request, refreshing the session once if the server says 401.
  Future<http.Response> _exchange(
    String method,
    String path, {
    Object? body,
    bool anonymous = false,
  }) async {
    final session = _session;
    var response = await _send(method, path, body, anonymous, session);
    if (response.statusCode == 401 && !anonymous) {
      if (session != _session) throw _over;
      final refreshed = await _refreshOnce();
      if (!refreshed || session != _session) throw _over;
      response = await _send(method, path, body, anonymous, session);
      if (response.statusCode == 401) {
        if (session != _session) throw _over;
        await tokens.clear();
        onSessionEnded?.call();
        throw _over;
      }
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw _exception(response);
    }
    return response;
  }

  /// A file behind the session, such as a photo.
  Future<Uint8List> bytes(String path) async =>
      (await _exchange('GET', path)).bodyBytes;

  /// The same call, for the reads and writes kept in their own files.
  Future<Object?> request(String method, String path, {Object? body}) =>
      _call(method, path, body: body);

  static const _over = ApiException(401, 'unauthorized', 'the session is over');

  /// A map body, or an empty map when the server sent nothing.
  Map<String, dynamic> _map(Object? body) {
    if (body is Map<String, dynamic>) return body;
    if (body is Map) return body.cast<String, dynamic>();
    return const {};
  }

  /// A list of maps under [key], or empty when the server sent nothing.
  List<Map<String, dynamic>> _list(Object? body, String key) {
    final value = _map(body)[key];
    if (value is! List) return const [];
    return [
      for (final item in value)
        if (item is Map) item.cast<String, dynamic>(),
    ];
  }

  /// Waits out a refresh on the wire, so that its answer cannot land on a
  /// session that changed meanwhile.
  Future<void> _settled() async {
    try {
      await _refreshing;
    } catch (_) {
      // A failed refresh changed nothing worth waiting for.
    }
  }

  /// Forgets the session on this phone.
  ///
  /// This phone's push token is taken back first, with the session that is
  /// leaving (the server reads the account from it). Then the local session
  /// goes; telling the server it is over is best effort. A refresh still on
  /// the wire is not waited for: its answer lands on a session that has moved
  /// on, and is dropped.
  Future<void> signOut() async {
    // New push registrations are refused from here until sign-out is over.
    _signingOut = true;
    try {
      await _revokePushToken();
      _session++;
      _refreshing = null;
      final stored = await tokens.read();
      await tokens.clear();
      if (stored == null || stored.refresh.isEmpty) return;
      try {
        await _client
            .post(
              Uri.parse('$_base/v1/auth/logout'),
              headers: const {
                'content-type': 'application/json; charset=utf-8',
              },
              body: jsonEncode({'refresh_token': stored.refresh}),
            )
            .timeout(const Duration(seconds: 5));
      } catch (_) {
        // The server could not be told; the session is gone here all the same.
      }
    } finally {
      _signingOut = false;
    }
  }

  /// `DELETE /v1/me/push-token` as the account that is leaving, then forgets
  /// the token here. Never throws: offline or refused, sign-out goes on, and
  /// the reason is kept in [lastPushRevokeError].
  ///
  /// A registration still on the wire is settled first: the server may take
  /// its token after any earlier look, and a revoke sent before it would
  /// leave the leaving account holding this phone.
  Future<void> _revokePushToken() async {
    lastPushRevokeError = null;
    if (_registering.isNotEmpty) {
      try {
        // Long enough for any request to give up on its own, so the revoke
        // below reaches the server after the registration it undoes.
        await Future.wait(
          _registering.toList(),
          eagerError: false,
        ).timeout(const Duration(seconds: 30));
      } catch (_) {
        // A registration that failed, or hangs, has nothing to revoke here.
      }
    }
    final revoke = <String>{..._registeredLate, ..._registeringTokens};
    _registeredLate.clear();
    try {
      final token = await pushTokens.read();
      if (token != null && token.isNotEmpty) revoke.add(token);
    } catch (error) {
      debugPrint('the push token could not be read for sign-out: $error');
    }
    if (revoke.isEmpty) return;
    if ((await tokens.read()) != null) {
      for (final token in revoke) {
        try {
          await _call(
            'DELETE',
            '/v1/me/push-token',
            body: {'token': token},
          ).timeout(const Duration(seconds: 5));
        } catch (error) {
          lastPushRevokeError = '$error';
          debugPrint('the push token was not revoked at the server: $error');
        }
      }
    }
    try {
      await pushTokens.clear();
    } catch (error) {
      debugPrint('the push token could not be forgotten here: $error');
    }
  }

  Future<bool> _refreshOnce() {
    final running = _refreshing;
    if (running != null) return running;
    final fresh = _refreshTokens();
    _refreshing = fresh;
    fresh.whenComplete(() {
      if (_refreshing == fresh) _refreshing = null;
    }).ignore();
    return fresh;
  }

  /// Rotates the tokens: true when they rotated, false when the session is
  /// over. Anything that does not end the session (a network error, a refusal
  /// other than 401/403, an unreadable answer) is thrown as what it was, with
  /// the tokens kept.
  Future<bool> _refreshTokens() async {
    final session = _session;
    final stored = await tokens.read();
    if (stored == null || stored.refresh.isEmpty) return false;
    if (_attemptToken != stored.refresh) {
      _attemptToken = stored.refresh;
      _attemptId = _newAttemptId();
    }
    final attemptId = _attemptId!;
    final response = await _client
        .post(
          Uri.parse('$_base/v1/auth/refresh'),
          headers: const {'content-type': 'application/json; charset=utf-8'},
          body: jsonEncode({
            'refresh_token': stored.refresh,
            'attempt_id': attemptId,
          }),
        )
        .timeout(const Duration(seconds: 12));
    // Signed out, or into another account, while this was on the wire: the
    // answer is about a session that no longer exists here.
    if ((await tokens.read())?.refresh != stored.refresh ||
        session != _session) {
      return false;
    }
    if (response.statusCode == 401 || response.statusCode == 403) {
      await tokens.clear();
      onSessionEnded?.call();
      return false;
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw _exception(response);
    }
    final body = _map(_decode(response));
    final access = body['access_token'];
    final refresh = body['refresh_token'];
    if (access is! String ||
        refresh is! String ||
        access.isEmpty ||
        refresh.isEmpty) {
      throw const ApiException(
        502,
        'unavailable',
        'the refresh answer was unreadable',
      );
    }
    _attemptToken = null;
    _attemptId = null;
    // No await between this check and the write: a sign-out after it clears
    // the store after the write, never before.
    if (session != _session) return false;
    await tokens.write(access, refresh);
    return true;
  }

  static final math.Random _random = math.Random.secure();

  String _newAttemptId() {
    final buffer = StringBuffer();
    for (var i = 0; i < 16; i++) {
      buffer.write(_random.nextInt(256).toRadixString(16).padLeft(2, '0'));
    }
    return buffer.toString();
  }

  // ------------------------------------------------------------------- auth

  /// When the last code asked for stops working, if the server said.
  DateTime? otpExpiresAt;

  Future<String?> requestOtp(String phone) async {
    final body = _map(
      await _call(
        'POST',
        '/v1/auth/otp/request',
        body: {'phone': phone},
        anonymous: true,
      ),
    );
    otpExpiresAt = DateTime.tryParse(body['expires_at'] as String? ?? '');
    return body['dev_code'] as String?;
  }

  Future<VerifyResult> verifyOtp(String phone, String code) async {
    final body = _map(
      await _call(
        'POST',
        '/v1/auth/otp/verify',
        body: {'phone': phone, 'code': code},
        anonymous: true,
      ),
    );
    final result = VerifyResult.fromJson(body);
    if (result.accessToken != null && result.refreshToken != null) {
      await _settled();
      _session++;
      await tokens.write(result.accessToken!, result.refreshToken!);
    }
    return result;
  }

  Future<void> completeSignup({
    required String signupToken,
    required String name,
    required String homePlaceId,
    required String dateOfBirth,
    String? inviteCode,
  }) async {
    final body = _map(
      await _call(
        'POST',
        '/v1/auth/signup/complete',
        body: {
          'signup_token': signupToken,
          'name': name,
          'home_place_id': homePlaceId,
          'date_of_birth': dateOfBirth,
          'invite_code': ?inviteCode,
        },
        anonymous: true,
      ),
    );
    final access = body['access_token'];
    final refresh = body['refresh_token'];
    if (access is String && refresh is String) {
      await _settled();
      _session++;
      await tokens.write(access, refresh);
    }
  }

  Future<Me> me() async => Me.fromJson(_map(await _call('GET', '/v1/me')));

  /// The home screen in one read: next trip, what waits for the caller, and
  /// the open request. Any failure throws; there is no empty answer for one.
  Future<HomeSnapshot> home() async {
    final body = await _call('GET', '/v1/home');
    if (body is! Map) {
      throw const ApiException(
        502,
        'unavailable',
        'the home answer was unreadable',
      );
    }
    try {
      return HomeSnapshot.fromJson(body.cast<String, dynamic>());
    } catch (_) {
      throw const ApiException(
        502,
        'unavailable',
        'the home answer was unreadable',
      );
    }
  }

  /// The home signs for a position. Two decimals, about a kilometre: the
  /// radius is 15 km, and a query string ends up in logs.
  Future<List<PopularPlace>> popularPlaces(double lat, double lon) async {
    final body = _map(await _call('GET',
        '/v1/places/popular?lat=${lat.toStringAsFixed(2)}&lon=${lon.toStringAsFixed(2)}'));
    return [
      for (final p in body['places'] as List? ?? const [])
        PopularPlace.fromJson((p as Map).cast<String, dynamic>()),
    ];
  }

  /// The SMS code that deletes the account, when the server is in dev mode.
  Future<String?> requestDeleteCode() async {
    final body = _map(await _call('POST', '/v1/me/delete-code'));
    return body['dev_code'] as String?;
  }

  Future<void> deleteAccount(String code) async {
    await _call('DELETE', '/v1/me', body: {'code': code});
  }

  // ------------------------------------------------------- google and apple

  /// A session (`access_token`, stored here) or, for somebody new, a
  /// `signup_token`. See docs/plan/signin-contract.md.
  Future<Map<String, dynamic>> signInWithIdentity(
    String provider,
    String identityToken,
  ) async {
    final body = _map(
      await _call(
        'POST',
        '/v1/auth/identity/$provider',
        body: {'identity_token': identityToken},
        anonymous: true,
      ),
    );
    await _startSession(body);
    return body;
  }

  Future<void> completeIdentitySignup({
    required String signupToken,
    required String name,
    required String homePlaceId,
    required String dateOfBirth,
    String? inviteCode,
  }) async {
    final body = _map(
      await _call(
        'POST',
        '/v1/auth/identity/signup/complete',
        body: {
          'signup_token': signupToken,
          'name': name,
          'home_place_id': homePlaceId,
          'date_of_birth': dateOfBirth,
          'invite_code': ?inviteCode,
        },
        anonymous: true,
      ),
    );
    await _startSession(body);
  }

  Future<void> _startSession(Map<String, dynamic> body) async {
    final access = body['access_token'] as String?;
    final refresh = body['refresh_token'] as String?;
    if (access == null || refresh == null) return;
    await _settled();
    _session++;
    await tokens.write(access, refresh);
  }

  Future<void> linkIdentity(String provider, String identityToken) async {
    await _call(
      'POST',
      '/v1/me/identities/$provider',
      body: {'identity_token': identityToken},
    );
  }

  /// The number to be called on; null removes it.
  Future<void> setContactPhone(String? phone) async {
    await _call('PUT', '/v1/me/contact-phone', body: {'phone': phone});
  }

  /// Erasure for an account with no login phone.
  Future<void> deleteAccountWithIdentity(
    String provider,
    String identityToken,
  ) async {
    await _call(
      'DELETE',
      '/v1/me',
      body: {'provider': provider, 'identity_token': identityToken},
    );
  }

  // --------------------------------------------------------------- blocking

  Future<void> block(String id) async {
    await _call('POST', '/v1/users/$id/block');
  }

  Future<void> unblock(String id) async {
    await _call('DELETE', '/v1/users/$id/block');
  }

  Future<List<BlockedUser>> blocks() async {
    final body = await _call('GET', '/v1/me/blocks');
    return [for (final u in _list(body, 'blocked')) BlockedUser.fromJson(u)];
  }

  Future<void> report(String id, String reason) async {
    await _call('POST', '/v1/users/$id/report', body: {'reason': reason});
  }

  // ------------------------------------------------------------------- chat

  /// The server sends at most [messagePage] messages, oldest first; [after]
  /// asks for the ones that came after it.
  Future<List<ChatMessage>> messages(
    String tripId, {
    ChatMessage? after,
  }) async {
    final cursor = after == null
        ? ''
        : '?after_time=${Uri.encodeQueryComponent(after.createdAt.toIso8601String())}'
              '&after_id=${Uri.encodeQueryComponent(after.id)}';
    final body = await _call('GET', '/v1/trips/$tripId/messages$cursor');
    return [for (final m in _list(body, 'messages')) ChatMessage.fromJson(m)];
  }

  Future<ChatMessage> sendMessage(String tripId, String body) async =>
      ChatMessage.fromJson(
        _map(
          await _call(
            'POST',
            '/v1/trips/$tripId/messages',
            body: {'body': body},
          ),
        ),
      );

  // --------------------------------------------------------- rate, cancel

  Future<void> rate(
    String tripId, {
    required String rateeId,
    required int stars,
    List<String> tags = const [],
  }) async {
    await _call(
      'POST',
      '/v1/trips/$tripId/rate',
      body: {'stars': stars, 'ratee_id': rateeId, if (tags.isNotEmpty) 'tags': tags},
    );
  }

  // ---------------------------------------------------------------- money

  /// What the caller's own car spends between two places, before sharing.
  Future<TripCost> myTripCost(Place origin, Place destination) async {
    final body = _map(await _call('POST', '/v1/estimates', body: {
      'origin_lon': origin.lon,
      'origin_lat': origin.lat,
      'destination_lon': destination.lon,
      'destination_lat': destination.lat,
      'my_car': true,
    }));
    return TripCost(
      fuelCents: (body['fuel_total_cents'] as num).toInt(),
      tollCents: (body['toll_total_cents'] as num).toInt(),
    );
  }

  Future<PaymentHandles> payment() async =>
      PaymentHandles.fromJson(_map(await _call('GET', '/v1/me/payment')));

  Future<void> setPayment({required String revolutTag, required String irisPhone}) async {
    await _call('PUT', '/v1/me/payment',
        body: {'revolut_tag': revolutTag, 'iris_phone': irisPhone});
  }

  Future<void> cancelBooking(String bookingId) async {
    await _call('DELETE', '/v1/bookings/$bookingId');
  }

  Future<void> cancelTrip(String tripId) async {
    await _call('DELETE', '/v1/trips/$tripId');
  }

  // -------------------------------------------------------- the driver's routes

  Future<List<MyRoute>> myRoutes() async {
    final body = await _call('GET', '/v1/me/routes');
    return [for (final r in _list(body, 'routes')) MyRoute.fromJson(r)];
  }

  Future<void> setNudge(String id, bool on) async {
    await _call('PUT', '/v1/me/routes/$id/nudge', body: {'on': on});
  }

  /// The public link of one of the caller's routes, made on first use.
  Future<String> shareRoute(String id) async =>
      _map(await _call('POST', '/v1/me/routes/$id/share'))['url'] as String;

  Future<void> retireRoute(String id) async {
    await _call('DELETE', '/v1/me/routes/$id');
  }

  Future<PublishResult> updateRoute(String id, RouteDraft draft) async =>
      PublishResult.fromJson(
        _map(await _call('PUT', '/v1/me/routes/$id', body: draft.toJson())),
      );

  // ------------------------------------------------------------------ trips

  Future<List<TripSummary>> upcomingTrips() async {
    final body = await _call('GET', '/v1/trips/upcoming');
    return [for (final t in _list(body, 'trips')) TripSummary.fromJson(t)];
  }

  /// Rides the caller took as a passenger, newest first, with the driver's name
  /// and the booking that «Ξανά» repeats.
  Future<List<PastRide>> pastTrips() async {
    final body = await _call('GET', '/v1/trips/past');
    return [
      for (final t in _list(body, 'trips'))
        (
          trip: TripSummary.fromJson(t),
          driverName: t['driver_name'] as String? ?? '',
          bookingId: t['booking_id'] as String? ?? '',
          confirmedByMe: t['confirmed_by_me'] == true,
        ),
    ];
  }

  /// Asks the same driver about their next running of that ride. Nothing is
  /// booked: [asking] says whether a driver was asked at all.
  Future<({String requestId, bool asking})> again(String bookingId) async {
    final body = _map(await _call('POST', '/v1/bookings/$bookingId/again'));
    return (
      requestId: body['request_id'] as String? ?? '',
      asking: body['asking'] == true,
    );
  }

  Future<TripDetail> trip(String id) async =>
      TripDetail.fromJson(_map(await _call('GET', '/v1/trips/$id')));

  Future<LiveState> live(String id) async =>
      LiveState.fromJson(_map(await _call('GET', '/v1/trips/$id/live')));

  Future<void> putPosition(
    String id,
    double lat,
    double lon, {
    double? accuracyM,
    DateTime? observedAt,
  }) async {
    await _call(
      'PUT',
      '/v1/trips/$id/position',
      body: {
        'lat': lat,
        'lon': lon,
        'accuracy_m': ?accuracyM,
        if (observedAt != null)
          'observed_at': observedAt.toUtc().toIso8601String(),
      },
    );
  }

  Future<void> stopPosition(String id) async {
    await _call('DELETE', '/v1/trips/$id/position');
  }

  Future<void> startDrive(String id, DateTime departsAt) async {
    await _call(
      'POST',
      '/v1/trips/$id/drive',
      body: {'departs_at': departsAt.toUtc().toIso8601String()},
    );
  }

  Future<void> endDrive(String id) async {
    await _call('POST', '/v1/trips/$id/drive/end');
  }

  Future<void> confirmTrip(String id) async {
    await _call('POST', '/v1/trips/$id/confirm');
  }

  Future<SharedLink> shareTrip(String id) async =>
      SharedLink.fromJson(_map(await _call('POST', '/v1/trips/$id/share')));

  Future<void> revokeTripShare(String id) async {
    await _call('DELETE', '/v1/trips/$id/share');
  }

  // ------------------------------------------------------------------- asks

  Future<PendingAsk> ask(String id) async =>
      PendingAsk.fromJson(_map(await _call('GET', '/v1/asks/$id')));

  /// Who is waiting for an answer from this driver.
  Future<List<PendingAsk>> pendingAsks() async {
    final body = _map(await _call('GET', '/v1/asks/pending'));
    return [
      for (final a in body['asks'] as List? ?? const [])
        PendingAsk.fromJson((a as Map).cast<String, dynamic>()),
    ];
  }

  Future<String> acceptAsk(String id) async {
    final body = _map(await _call('POST', '/v1/asks/$id/accept'));
    return body['booking_id'] as String? ?? '';
  }

  Future<void> declineAsk(String id) async {
    await _call('POST', '/v1/asks/$id/decline');
  }

  /// The known stops of the settlement a point is in.
  Future<List<MeetingSpot>> meetingSpotsNear({required double lon, required double lat}) async {
    final near = _map(await _call('POST', '/v1/places/near', body: {'lon': lon, 'lat': lat}));
    final place = Place.fromJson(_map(near['place']));
    final body = await _call('GET', '/v1/places/points?place=${Uri.encodeQueryComponent(place.id)}');
    return [for (final p in _list(body, 'points')) MeetingSpot.fromJson(p)];
  }

  Future<void> proposePoint(String askId, MeetingSpot spot) async {
    await _call('POST', '/v1/asks/$askId/proposal',
        body: {'lon': spot.lon, 'lat': spot.lat, 'label': spot.name});
  }

  Future<void> acceptPoint(String requestId, String proposalId) async {
    await _call('POST', '/v1/requests/$requestId/proposal/accept', body: {'proposal_id': proposalId});
  }

  Future<void> rejectPoint(String requestId) async {
    await _call('DELETE', '/v1/requests/$requestId/proposal');
  }

  // --------------------------------------------------------------- requests

  Future<List<Place>> places(String q) async {
    final body = await _call(
      'GET',
      '/v1/places?q=${Uri.encodeQueryComponent(q)}',
      anonymous: true,
    );
    return [for (final p in _list(body, 'places')) Place.fromJson(p)];
  }

  /// The cars that could take [journey], asking nobody.
  Future<({List<CarOption> cars, Wider? wider})> options(JourneyQuery journey) async {
    final body = await _call('POST', '/v1/options', body: journey.toJson());
    final wider = body is Map ? body['wider'] : null;
    return (
      cars: [for (final o in _list(body, 'options')) CarOption.fromJson(o)],
      wider: wider is Map ? Wider.fromJson(wider.cast<String, dynamic>()) : null,
    );
  }

  // ------------------------------------------------------------ the circle

  /// The page a group's link and QR open.
  String groupLink(String code) => '$_base/j/$code';
  Future<Privacy> privacy() async =>
      Privacy.fromJson(_map(await _call('GET', '/v1/me/privacy')));

  /// Only the fields named change.
  Future<Privacy> setPrivacy(Map<String, dynamic> change) async =>
      Privacy.fromJson(_map(await _call('PUT', '/v1/me/privacy', body: change)));

  /// Gender and women-only live on the profile.
  Future<Me> updateProfile(Map<String, dynamic> change) async =>
      Me.fromJson(_map(await _call('PATCH', '/v1/me', body: change)));

  Future<void> setFavorite(String userId, {required bool on}) async {
    await _call(on ? 'PUT' : 'DELETE', '/v1/me/favorites/$userId');
  }

  Future<Set<String>> favoriteIds() async => {
    for (final f in _list(await _call('GET', '/v1/me/favorites'), 'favorites'))
      f['id'] as String,
  };

  Future<List<TravelPref>> travelPrefs() async => [
    for (final p in _list(await _call('GET', '/v1/me/travel-prefs'), 'prefs'))
      TravelPref.fromJson(p),
  ];

  /// The whole list: a topic left out is forgotten.
  Future<void> setTravelPrefs(List<TravelPref> prefs) async {
    await _call('PUT', '/v1/me/travel-prefs',
        body: {'prefs': [for (final p in prefs) p.toJson()]});
  }

  /// [path] is `routes/{id}` or `requests/{id}`.
  Future<Audience> audience(String path) async =>
      Audience.fromJson(_map(await _call('GET', '/v1/$path/announce')));

  Future<void> announce(String path,
      {required bool favorites, required List<String> groupIds}) async {
    await _call('POST', '/v1/$path/announce',
        body: {'favorites': favorites, 'group_ids': groupIds});
  }

  Future<List<Group>> myGroups() async => [
    for (final g in _list(await _call('GET', '/v1/groups/mine'), 'groups'))
      Group.fromJson(g),
  ];

  Future<Group> createGroup(String name) async => Group.fromJson(
      _map(await _call('POST', '/v1/groups', body: {'name': name})));

  Future<Group> joinGroup(String code) async => Group.fromJson(
      _map(await _call('POST', '/v1/groups/join', body: {'code': code})));

  Future<void> leaveGroup(String id) async {
    await _call('DELETE', '/v1/groups/$id/membership');
  }

  Future<void> muteGroup(String id, {required bool muted}) async {
    await _call('PUT', '/v1/groups/$id/mute', body: {'muted': muted});
  }

  /// Asks for a seat. [preferOccurrenceId] is the car picked from the options:
  /// it is asked first, not alone.
  Future<CreateRequestResult> createRequest(
    JourneyQuery journey, {
    String? preferOccurrenceId,
  }) async {
    final body = _map(
      await _call(
        'POST',
        '/v1/requests',
        body: {
          ...journey.toJson(),
          if (journey.things.wheelchair) 'wheelchair': true,
          'prefer_occurrence_id': ?preferOccurrenceId,
        },
      ),
    );
    return CreateRequestResult.fromJson(body);
  }

  Future<Pet?> pet() async {
    final pet = _map(await _call('GET', '/v1/me/pet'))['pet'];
    return pet is Map<String, dynamic> ? Pet.fromJson(pet) : null;
  }

  Future<void> savePet(Pet pet) async {
    await _call('PUT', '/v1/me/pet', body: pet.toJson());
  }

  Future<void> deletePet() async {
    await _call('DELETE', '/v1/me/pet');
  }

  Future<List<OpenRequest>> myRequests() async {
    final body = await _call('GET', '/v1/requests/mine');
    return [for (final r in _list(body, 'requests')) OpenRequest.fromJson(r)];
  }

  Future<RequestStatus> requestStatus(String id) async =>
      RequestStatus.fromJson(_map(await _call('GET', '/v1/requests/$id')));

  Future<void> cancelRequest(String id) async {
    await _call('DELETE', '/v1/requests/$id');
  }

  // ------------------------------------------------------------------ roads

  Future<List<RouteOption>> routePreview(
    LatLon origin,
    LatLon destination,
  ) async {
    final body = await _call(
      'POST',
      '/v1/routes/preview',
      body: {
        'origin_lon': origin.lon,
        'origin_lat': origin.lat,
        'destination_lon': destination.lon,
        'destination_lat': destination.lat,
      },
    );
    return [for (final r in _list(body, 'routes')) RouteOption.fromJson(r)];
  }

  Future<PublishResult> publishRoute(RouteDraft draft) async =>
      PublishResult.fromJson(
        _map(await _call('POST', '/v1/routes', body: draft.toJson())),
      );

  Future<SharedRoute> sharedRoute(String token) async => SharedRoute.fromJson(
    _map(
      await _call(
        'GET',
        '/v1/shared-routes/${Uri.encodeComponent(token)}',
        anonymous: true,
      ),
    ),
  );

  // ------------------------------------------------------------------- me

  /// Gives the server this phone's push token for the account signed in now.
  /// Refused (silently) while a sign-out is under way.
  Future<void> registerPushToken(String token, String platform) {
    if (_signingOut) return Future.value();
    final registration = _registerPushToken(token, platform);
    _registering.add(registration);
    registration.whenComplete(() => _registering.remove(registration)).ignore();
    return registration;
  }

  Future<void> _registerPushToken(String token, String platform) async {
    final session = _session;
    _registeringTokens.add(token);
    try {
      await _call(
        'PUT',
        '/v1/me/push-token',
        body: {'token': token, 'platform': platform},
      );
    } on TimeoutException {
      // The server may have stored the token before the answer was lost:
      // sign-out must still revoke it.
      if (session == _session && _signingOut) {
        _registeredLate.add(token);
      }
      rethrow;
    } finally {
      _registeringTokens.remove(token);
    }
    if (session != _session) return;
    if (_signingOut) {
      // The server has it for an account that is leaving: sign-out revokes
      // it, and nothing is kept here.
      _registeredLate.add(token);
      return;
    }
    // Kept only once the server has it, for sign-out to take back.
    try {
      await pushTokens.write(token);
    } catch (error) {
      debugPrint('the push token could not be kept for sign-out: $error');
    }
  }

  /// The caller's cars. A person who is not a driver yet has none.
  Future<List<Vehicle>> vehicles() async {
    final body = await _call('GET', '/v1/me/vehicles');
    return [for (final v in _list(body, 'vehicles')) Vehicle.fromJson(v)];
  }

  Future<void> putDriver({
    required String make,
    required String model,
    required String fuel,
    required String plate,
    required String colour,
    int? engineCc,
  }) async {
    await _call(
      'PUT',
      '/v1/me/driver',
      body: {
        'make': make,
        'model': model,
        'fuel': fuel,
        'plate': plate,
        'colour': colour,
        'engine_cc': ?engineCc,
      },
    );
  }
}
