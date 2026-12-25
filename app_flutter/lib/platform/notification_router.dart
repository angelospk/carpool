import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../data/models.dart';

/// What a tapped notification says, read from its `data`.
///
/// The server's payload (`version` 1) names an `event` and the ids it is
/// about; older notifications carry only `ask_id` or `occurrence_id`. Every id
/// is checked for shape here, because it becomes part of a path.
class NotificationTap {
  const NotificationTap({
    this.event = '',
    this.idempotencyKey = '',
    this.requestId = '',
    this.askId = '',
    this.occurrenceId = '',
  });

  /// Reads a payload, whichever way it arrived.
  ///
  /// Through Expo the server's data is a JSON string under 'body'; a
  /// notification the app drew itself has the fields at the top level.
  factory NotificationTap.fromData(Map<String, dynamic> data) {
    final fields = _fieldsOf(data);
    return NotificationTap(
      event: _text(fields['event'], 64),
      idempotencyKey: _text(fields['idempotency_key'], 200),
      requestId: _id(fields['request_id']),
      askId: _id(fields['ask_id']),
      occurrenceId: _id(fields['occurrence_id']),
    );
  }

  final String event;
  final String idempotencyKey;

  /// Each id is empty when the payload had none or had a malformed one.
  final String requestId;
  final String askId;
  final String occurrenceId;

  static final RegExp _idShape = RegExp(r'^[0-9a-fA-F-]{1,64}$');

  static String _id(Object? value) =>
      value is String && _idShape.hasMatch(value) ? value : '';

  static String _text(Object? value, int max) =>
      value is String && value.length <= max ? value : '';

  static Map<String, dynamic> _fieldsOf(Map<String, dynamic> data) {
    final body = data['body'];
    if (body is String && body.isNotEmpty) {
      try {
        final decoded = jsonDecode(body);
        if (decoded is Map) return decoded.cast<String, dynamic>();
      } catch (_) {
        // Not JSON, so it is somebody's text: no ids in it.
      }
    }
    return data;
  }
}

enum _Session { loading, ready, ended }

/// Turns a tap into a screen, once the session can say which one.
///
/// A route is `'/ask/<id>'`, `'/trip/<id>'`, `'/request/<id>'`, `'/guest'`, or `''` for
/// the home screen.
///
/// A tap that arrives while the stored session is still being read waits, and
/// opens when [sessionReady] is called; when [sessionEnded] is called instead
/// it is dropped, as is any tap that arrives while nobody is signed in.
class TapRouter {
  TapRouter({required this.readRequest, required this.open});

  /// The server's current word on a request (`GET /v1/requests/{id}`).
  final Future<RequestStatus> Function(String requestId) readRequest;

  /// Navigates; called at most once per tap.
  final void Function(String route) open;

  _Session _session = _Session.loading;

  /// Bumped when a session ends, so a read that was out for the old one opens
  /// nothing for the next.
  int _generation = 0;

  /// The latest tap that came before the session was known: the person's last
  /// intent, not a pile of screens.
  NotificationTap? _waiting;

  /// Idempotency keys being acted on now.
  final Set<String> _inFlight = {};

  /// Idempotency keys already navigated for, with the server's word.
  final Set<String> _handled = {};

  void handle(Map<String, dynamic> data) {
    final tap = NotificationTap.fromData(data);
    switch (_session) {
      case _Session.ended:
        return;
      case _Session.loading:
        _waiting = tap;
      case _Session.ready:
        _dispatch(tap);
    }
  }

  void sessionReady() {
    if (_session == _Session.ready) return;
    _session = _Session.ready;
    final waiting = _waiting;
    _waiting = null;
    if (waiting != null) _dispatch(waiting);
  }

  void sessionEnded() {
    _session = _Session.ended;
    _generation++;
    _waiting = null;
    _inFlight.clear();
    _handled.clear();
  }

  void _dispatch(NotificationTap tap) {
    final key = tap.idempotencyKey;
    if (key.isNotEmpty && (_handled.contains(key) || !_inFlight.add(key))) return;
    final generation = _generation;
    _routeOf(tap).then((resolved) {
      if (generation != _generation) return; // the sets were cleared with it
      if (key.isNotEmpty) _inFlight.remove(key);
      if (_session != _Session.ready) return;
      open(resolved.route);
      // Only an answer the server gave settles the tap. After a failed read
      // the payload's own screen is the best guess, and a later tap, with the
      // network back, may still do better.
      if (key.isNotEmpty && resolved.settled) _handled.add(key);
    }, onError: (Object error) {
      if (generation == _generation && key.isNotEmpty) _inFlight.remove(key);
    });
  }

  Future<({String route, bool settled})> _routeOf(NotificationTap tap) async {
    switch (tap.event) {
      case 'ask_created':
        return (route: _ask(tap.askId), settled: true);
      case 'guest_waiting':
        return (route: '/guest', settled: true);
      case 'guest_cancelled':
        return (route: _trip(tap.occurrenceId), settled: true);
      case 'watch_hit':
      case 'rule_accepted':
        // Neither names a screen of its own here: the home screen, whose bell
        // lists both.
        return (route: '', settled: true);
      case 'meeting_proposed':
        return (
          route: tap.requestId.isEmpty ? '' : '/request/${tap.requestId}',
          settled: true
        );
      case 'booking_confirmed':
      case 'booking_cancelled_for_passenger':
        // The server decides what is current: a late cancellation must not
        // show an old booking when a newer one replaced it.
        return _current(tap);
      case 'booking_cancelled_for_driver':
        // The trip screen shows the booking cancelled.
        return (route: _trip(tap.occurrenceId), settled: true);
      default:
        // No event, or one this app does not know: the old routing.
        if (tap.askId.isNotEmpty) return (route: _ask(tap.askId), settled: true);
        return (route: _trip(tap.occurrenceId), settled: true);
    }
  }

  /// Where the request in the payload stands now: its trip once matched, its
  /// own screen otherwise, also when the server could not be read. The
  /// payload's trip is used only when the payload names no request.
  Future<({String route, bool settled})> _current(NotificationTap tap) async {
    final fallback = _trip(tap.occurrenceId);
    if (tap.requestId.isEmpty) return (route: fallback, settled: true);
    try {
      final status = await readRequest(tap.requestId);
      final trip = status.occurrenceId;
      if (status.isMatched && trip != null && NotificationTap._idShape.hasMatch(trip)) {
        return (route: _trip(trip), settled: true);
      }
      return (route: '/request/${tap.requestId}', settled: true);
    } catch (error) {
      debugPrint('the notification\'s request could not be read: ${error.runtimeType}');
      // The request screen reads it again itself; the payload's trip may be
      // stale.
      return (route: '/request/${tap.requestId}', settled: false);
    }
  }

  static String _ask(String id) => id.isEmpty ? '' : '/ask/$id';
  static String _trip(String id) => id.isEmpty ? '' : '/trip/$id';
}
