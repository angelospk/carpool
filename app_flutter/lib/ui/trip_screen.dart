import 'dart:async';

import 'package:flutter/material.dart' hide Ink;
import 'package:geolocator/geolocator.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/athens_time.dart';
import '../core/format.dart';
import '../core/geo.dart';
import '../data/api.dart';
import '../data/models.dart';
import '../data/trip_cache.dart';
import 'chat_screen.dart';
import 'glyphs.dart';
import 'guest/trip_guests.dart';
import 'map/carpool_map.dart';
import 'map/map_spec.dart';
import 'meeting_point_screen.dart';
import 'messages.dart';
import 'money/after_screen.dart';
import 'theme.dart';
import 'trip/board_screen.dart';
import 'trip/offline_view.dart';
import 'trip/safety_screen.dart';
import 'trip/trip_extras.dart';
import 'trip/when.dart';
import 'trip_ticket.dart';
import 'user_profile_screen.dart';
import 'appearance.dart';

/// A trip as the person on it sees it: whether it is settled, when, where to
/// meet, with whom, and what to do. The map opens only from «Δες το σημείο».
class TripScreen extends StatefulWidget {
  const TripScreen({
    super.key,
    required this.api,
    required this.tripId,
    this.mapBuilder = carpoolMap,
    this.locate,
    this.share,
    this.livePoll = const Duration(seconds: 10),
    this.chatPoll = const Duration(seconds: 10),
    this.onStartDrive,
    this.onEndDrive,
    this.cache,
  });

  /// The copy for when there is no signal.
  final TripCache? cache;

  final Api api;
  final String tripId;

  /// The map of «Δες το σημείο».
  final MapBuilder mapBuilder;

  /// Where the person is now, or null when the phone will not say.
  final Future<LatLon?> Function()? locate;

  /// Shares a text; true when the sheet opened.
  final Future<void> Function(String text)? share;

  final Duration livePoll;

  /// How often the chat looks for new messages.
  final Duration chatPoll;

  /// Starts sharing the car's position: after «Φεύγω», and again when the
  /// screen opens on a drive the server still has running (the app was killed
  /// mid-drive and the tracker with it).
  final Future<void> Function(TripDetail trip)? onStartDrive;

  /// Stops sharing it, after «Τέλος διαδρομής».
  final Future<void> Function(TripDetail trip)? onEndDrive;

  @override
  State<TripScreen> createState() => _TripScreenState();
}

class _TripScreenState extends State<TripScreen> with WidgetsBindingObserver {
  TripDetail? _trip;
  LiveState? _live;
  LatLon? _me;
  bool _loading = true;
  bool _pollingLive = false;
  AppLifecycleState _lifecycle = AppLifecycleState.resumed;
  String? _error;
  bool _busy = false;
  bool _confirmed = false;

  /// Who is already kept; null until read, and then no switch is shown.
  Timer? _timer;

  /// The phone's copy, shown while the server cannot be reached.
  CachedTrip? _offline;

  /// The server has this passenger's position.
  bool _sharing = false;
  bool _keeping = false;

  TripCache get _cache => widget.cache ?? TripCache.shared;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _lifecycle = state;
  }

  Future<LatLon?> _findMe() async {
    final locate = widget.locate;
    if (locate != null) return locate();
    try {
      final position = await Geolocator.getCurrentPosition();
      return LatLon(position.latitude, position.longitude);
    } catch (_) {
      return null;
    }
  }

  Future<void> _shareText(String text) async {
    final share = widget.share;
    if (share != null) {
      await share(text);
      return;
    }
    final box = context.findRenderObject() as RenderBox?;
    final origin = box != null && box.hasSize && !box.size.isEmpty
        ? box.localToGlobal(Offset.zero) & box.size
        : const Rect.fromLTWH(0, 0, 1, 1);
    await SharePlus.instance.share(
      ShareParams(text: text, sharePositionOrigin: origin),
    );
  }

  /// Keeps a passenger's trip on the phone, and sends what waited for signal.
  /// One at a time, so that a waiting message goes once.
  Future<void> _keep(TripDetail trip) async {
    if (trip.role != TripRole.passenger || _keeping) return;
    _keeping = true;
    final session = widget.api.session;
    final queued = (await _cache.read(trip.id))?.queued ?? const <String>[];
    for (final message in queued) {
      // Another account now: these are not theirs to send.
      if (session != widget.api.session) break;
      try {
        await widget.api.sendMessage(trip.id, message);
        await _cache.sent(trip.id, message);
      } catch (_) {
        break;
      }
    }
    // Signed out meanwhile: the copy was erased and stays erased.
    if (session == widget.api.session) await _cache.save(trip);
    _keeping = false;
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final trip = await widget.api.trip(widget.tripId);
      if (!mounted) return;
      setState(() {
        _trip = trip;
        _confirmed = trip.confirmedByMe;
        _loading = false;
        _offline = null;
      });
      unawaited(_keep(trip));
      _startPolling();
      if (trip.role == TripRole.driver && trip.driveSetAt != null && trip.driveEndedAt == null) {
        await widget.onStartDrive?.call(trip);
      }
      await _pollLive();
      final me = await _findMe();
      if (!mounted) return;
      if (me != null) setState(() => _me = me);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = failureText(e);
        _loading = false;
      });
    } catch (_) {
      // No answer at all: the phone's copy, if it has one.
      final cached = await _cache.read(widget.tripId);
      if (!mounted) return;
      final usable = cached != null && cached.trip.role == TripRole.passenger ? cached : null;
      setState(() {
        _offline = usable;
        _error = 'Κάτι πήγε στραβά';
        _loading = false;
      });
      if (usable != null) _retryLater();
    }
  }

  void _retryLater() {
    _timer?.cancel();
    if (widget.livePoll <= Duration.zero) return;
    _timer = Timer(widget.livePoll, _retry);
  }

  /// Looks for signal again, without taking the copy off the screen.
  Future<void> _retry() async {
    if (!mounted || _offline == null) return;
    try {
      await widget.api.trip(widget.tripId);
    } catch (e) {
      // The server answered: let the ordinary load say what it said.
      if (e is! ApiException || e.status >= 500) return _retryLater();
    }
    if (!mounted) return;
    setState(() => _offline = null);
    await _load();
  }

  Future<void> _queueMessage() async {
    await _cache.queue(widget.tripId, offlineMessage);
    final cached = await _cache.read(widget.tripId);
    if (mounted && cached != null) setState(() => _offline = cached);
  }

  /// While the car is coming, the driver is told how far from the point the
  /// passenger is; the server takes it only around the trip.
  Future<void> _sharePosition(TripDetail trip) async {
    if (trip.role != TripRole.passenger || !nearPickup(trip)) return;
    final me = await _findMe();
    if (me == null || !mounted) return;
    var sent = true;
    try {
      await widget.api.putPosition(trip.id, me.lat, me.lon);
    } catch (_) {
      sent = false;
    }
    if (mounted) {
      setState(() {
        _me = me;
        _sharing = sent;
      });
    }
  }

  void _startPolling() {
    _timer?.cancel();
    if (widget.livePoll <= Duration.zero) return;
    _timer = Timer.periodic(widget.livePoll, (_) => _pollLive());
  }

  Future<void> _pollLive() async {
    final trip = _trip;
    if (_pollingLive ||
        trip == null ||
        trip.status == 'cancelled' ||
        trip.status == 'completed' ||
        _lifecycle != AppLifecycleState.resumed ||
        !mounted ||
        ModalRoute.of(context)?.isCurrent == false) {
      return;
    }
    _pollingLive = true;
    // Who is coming to whom, and how far they are, change on the way.
    if (nearPickup(trip)) {
      unawaited(_refreshTrip());
      unawaited(_sharePosition(trip));
    }
    try {
      final live = await widget.api.live(widget.tripId);
      if (!mounted) return;
      setState(() => _live = live);
    } on ApiException catch (e) {
      if (e.status == 409 && e.code == 'not_sharing_now') {
        if (!mounted) return;
        final current = _live;
        if (current != null &&
            current.positions.isEmpty &&
            current.driverEtaMin == null) {
          return;
        }
        setState(() {
          _live = LiveState(
            opens: current?.opens ?? DateTime.now().toUtc(),
            closes: current?.closes ?? DateTime.now().toUtc(),
            positions: const [],
          );
        });
      }
      // Any other refusal leaves what we have; the next poll may work.
    } catch (_) {
      // A missing live call is not a reason to lose the trip.
    } finally {
      _pollingLive = false;
    }
  }

  LivePosition? get _driverPosition {
    final trip = _trip;
    final live = _live;
    if (trip == null || live == null) return null;
    for (final position in live.positions) {
      if (position.userId == trip.driver.id) return position;
    }
    return null;
  }

  void _say(String text) {
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _confirm(TripDetail trip) async {
    if (_busy || _confirmed) return;
    setState(() => _busy = true);
    try {
      await widget.api.confirmTrip(trip.id);
      if (!mounted) return;
      setState(() => _confirmed = true);
      await _refreshTrip();
    } catch (e) {
      if (!mounted) return;
      _say(failureText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Whether the trip has not started, so leaving it is still allowed.
  bool _before(TripDetail trip) => trip.status == 'scheduled' && trip.driveSetAt == null;

  Future<void> _openPerson(Participant person) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => UserProfileScreen(api: widget.api, userId: person.id, name: person.name),
      ),
    );
  }

  /// Leaves the seat: the server frees it and tells the driver.
  Future<void> _leaveTrip(TripDetail trip) async {
    final bookingId = trip.bookingId;
    if (bookingId == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        content: Text('Η θέση σου επιστρέφει και ο/η ${trip.driver.name} θα ειδοποιηθεί.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Άκυρο'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Ink.red),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Δεν θα έρθω'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted || _busy) return;
    setState(() => _busy = true);
    try {
      await widget.api.cancelBooking(bookingId);
      unawaited(_cache.remove(trip.id));
      if (!mounted) return;
      Navigator.of(context).pop();
    } on ApiException catch (e) {
      if (!mounted) return;
      _say(e.code == 'not_found' ? 'Η θέση αυτή δεν είναι πια δική σου' : failureText(e));
    } catch (e) {
      if (!mounted) return;
      _say(failureText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Calls the whole departure off, and says who will hear about it.
  Future<void> _cancelTrip(TripDetail trip) async {
    final count = trip.passengers.length;
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        content: Text(
          count == 0
              ? 'Η διαδρομή αυτή δεν θα γίνει.'
              : count == 1
                  ? 'Η διαδρομή δεν θα γίνει. Θα ειδοποιηθεί 1 επιβάτης.'
                  : 'Η διαδρομή δεν θα γίνει. Θα ειδοποιηθούν $count επιβάτες.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Άκυρο'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Ink.red),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Ακύρωση διαδρομής'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted || _busy) return;
    setState(() => _busy = true);
    try {
      await widget.api.cancelTrip(trip.id);
      if (!mounted) return;
      _say('Η διαδρομή ακυρώθηκε');
      await _refreshTrip();
    } catch (e) {
      if (!mounted) return;
      _say(failureText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _shareTrip(TripDetail trip) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final link = await widget.api.shareTrip(trip.id);
      final car = [trip.driver.carModel, trip.driver.carPlate]
          .whereType<String>()
          .where((part) => part.isNotEmpty)
          .join(' ');
      final text =
          'Είμαι στη διαδρομή ${trip.originLabel} → ${trip.destinationLabel} '
          'με ${trip.driver.name}${car.isEmpty ? '' : ' ($car)'}. '
          'Δες πού είμαστε: ${link.url}';
      await _shareText(text);
    } on ApiException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(failureText(e))));
    } catch (_) {
      messenger.showSnackBar(const SnackBar(content: Text('Δεν μπόρεσα να μοιραστώ τη διαδρομή')));
    }
  }

  Future<void> _call(TripDetail trip) async {
    final phone = trip.driver.phone;
    if (phone == null) return;
    final uri = Uri(scheme: 'tel', path: phone);
    try {
      final launched = await launchUrl(uri);
      if (!launched && mounted) {
        _say('Δεν μπόρεσα να ανοίξω την κλήση');
      }
    } catch (_) {
      if (mounted) _say('Δεν μπόρεσα να ανοίξω την κλήση');
    }
  }

  Future<void> _startDrive(TripDetail trip) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await widget.api.startDrive(trip.id, DateTime.now().toUtc());
      if (!mounted) return;
      setState(() => _busy = false);
      await widget.onStartDrive?.call(trip);
      if (!mounted) return;
      await _refreshTrip();
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failureText(e))));
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failureText(e))));
    }
  }

  /// Re-reads the trip after a change the server made, so the sheet follows.
  Future<void> _refreshTrip() async {
    try {
      final trip = await widget.api.trip(widget.tripId);
      if (!mounted) return;
      setState(() => _trip = trip);
      unawaited(_keep(trip));
    } on ApiException {
      // The last state is still true enough; a reload will fix it.
    } catch (_) {
      // No signal: a passenger gets the phone's copy, as on opening.
      final cached = await _cache.read(widget.tripId);
      if (!mounted || cached == null || cached.trip.role != TripRole.passenger) {
        return;
      }
      setState(() => _offline = cached);
      _retryLater();
    }
  }

  Future<void> _endDrive(TripDetail trip) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await widget.api.endDrive(trip.id);
      await widget.onEndDrive?.call(trip);
      if (!mounted) return;
      setState(() => _busy = false);
      await _refreshTrip();
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failureText(e))));
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failureText(e))));
    }
  }

  void _openPoint(TripDetail trip, {String? passengerId}) {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => MeetingPointScreen(
        api: widget.api,
        tripId: trip.id,
        trip: trip,
        passengerId: passengerId,
        mapBuilder: widget.mapBuilder,
      ),
    ));
  }

  void _openChat(TripDetail trip) {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => ChatScreen(api: widget.api, tripId: trip.id, myId: trip.myId, poll: widget.chatPoll),
    ));
  }

  /// The state of this trip for the caller, in the six words of §3.4.
  TripState _state(TripDetail trip) {
    if (trip.status == 'cancelled') return TripState.cancelled;
    if (trip.status == 'completed') return TripState.completed;
    if (trip.role == TripRole.driver && trip.passengers.isEmpty) return TripState.open;
    return TripState.matched;
  }

  /// «Ολοκληρώσαμε» is offered once the car could have left.
  bool _canComplete(TripDetail trip) =>
      trip.driveSetAt != null ||
      !clock().toUtc().isBefore(trip.departLatest.toUtc());

  void _openSafety(TripDetail trip) {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => SafetyScreen(api: widget.api, trip: trip, locate: _findMe),
    ));
  }

  /// Whether the car's last position is at the caller's point.
  bool get _driverHere {
    final car = _driverPosition;
    final point = _trip?.myPickup?.point;
    return car != null && point != null && metersBetween(LatLon(car.lat, car.lon), point) <= 100;
  }

  @override
  Widget build(BuildContext context) => LightOnly(builder: _page);

  Widget _page(BuildContext context) {
    final trip = _trip;
    final driver = trip?.role == TripRole.driver;
    final offline = _offline;
    return Scaffold(
      appBar: AppBar(
        title: Text(offline != null
            ? 'Χωρίς σήμα'
            : trip == null
                ? ''
                : (driver ? 'Η διαδρομή σου' : 'Η θέση σου')),
        actions: [
          if (offline == null && trip != null && !_cancelled(trip) && trip.status != 'completed')
            IconButton(
              tooltip: 'Ασφάλεια',
              icon: const Icon(Icons.shield_outlined),
              onPressed: () => _openSafety(trip),
            ),
        ],
      ),
      body: SafeArea(
        child: offline != null
            ? OfflineView(
                cached: offline,
                onQueue: _queueMessage,
                onRetry: _retry,
                onBoard: () => Navigator.of(context).push(MaterialPageRoute<void>(
                  builder: (_) => BoardScreen(api: widget.api, trip: offline.trip),
                )),
              )
            : trip == null
            ? Center(child: _loading ? const CircularProgressIndicator() : _errorBox())
            : ListView(
                padding: const EdgeInsets.fromLTRB(18, 4, 18, 24),
                children: driver ? _driverBody(trip) : _passengerBody(trip),
              ),
      ),
    );
  }

  Widget _errorBox() {
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(_error ?? 'Δεν βρέθηκε η διαδρομή', textAlign: TextAlign.center, style: const TextStyle(color: Ink.muted)),
          const SizedBox(height: 14),
          OutlinedButton(onPressed: _load, child: const Text('Ξανά')),
        ],
      ),
    );
  }

  /// Whether the whole departure was called off: then there is nothing to do on it.
  bool _cancelled(TripDetail trip) => trip.status == 'cancelled';

  /// «Δες το σημείο», then «Μήνυμα» and the way out, then what comes after.
  List<Widget> _actions(TripDetail trip, {required Widget? leave, String? passengerId}) {
    final cancelled = _cancelled(trip);
    final point = trip.meetingStop(passengerId: passengerId);
    final talk = !cancelled && (trip.role == TripRole.passenger || trip.passengers.isNotEmpty);
    return [
      if (point != null && !cancelled) ...[
        const SizedBox(height: 18),
        FilledButton(
          onPressed: () => _openPoint(trip, passengerId: passengerId),
          child: const IconLabel(icon: Icon(Icons.map_outlined, color: Ink.amber, size: 20), label: 'Δες το σημείο'),
        ),
      ],
      if (talk || leave != null) ...[
        const SizedBox(height: 10),
        Row(
          children: [
            if (talk)
              Expanded(
                child: OutlinedButton(
                  onPressed: () => _openChat(trip),
                  child: const IconLabel(icon: Icon(Icons.chat_bubble_outline_rounded, size: 17), label: 'Μήνυμα'),
                ),
              ),
            if (talk && leave != null) const SizedBox(width: 10),
            if (leave != null) Expanded(child: leave),
          ],
        ),
      ],
      if (!cancelled && _canComplete(trip)) ...[
        const SizedBox(height: 12),
        _confirmButton(trip),
      ],
      ..._afterSection(trip),
    ];
  }

  Widget _danger(String text, VoidCallback onPressed, {IconData? icon}) => OutlinedButton(
        style: OutlinedButton.styleFrom(foregroundColor: Ink.danger),
        onPressed: _busy ? null : onPressed,
        child: icon == null ? Text(text, textAlign: TextAlign.center) : IconLabel(icon: Icon(icon, size: 17), label: text),
      );

  // ---------------------------------------------------------------- passenger

  List<Widget> _passengerBody(TripDetail trip) {
    final state = _state(trip);
    final pickup = trip.myPickup;
    final when = pickup?.at ?? trip.pickupAt ?? trip.departEarliest;
    final live = _live;
    final driverPosition = _driverPosition;
    final near = relativeDay(when)?.toLowerCase();
    final car = [trip.driver.carModel, trip.driver.carColor]
        .whereType<String>()
        .where((part) => part.isNotEmpty)
        .join(' · ');
    final (pickName, pickArea) = _split(pickup?.label ?? trip.originLabel);

    return [
      if (state == TripState.matched) ...[
        const SizedBox(height: 6),
        const Center(child: _Burst()),
        const SizedBox(height: 14),
        const Text(
          'Έχεις θέση!',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800, letterSpacing: -0.4),
        ),
        const SizedBox(height: 4),
        Text(
          '${_first(trip.driver.name)} σε περιμένει ${near ?? 'στις ${athensDay(when)}'}.',
          textAlign: TextAlign.center,
          style: const TextStyle(color: Ink.muted, fontSize: 13),
        ),
      ] else
        Center(child: StatusPill(role: TicketRole.passenger, state: state)),
      const SizedBox(height: 16),
      Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: Ink.paper,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: Ink.line),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'ΠΑΡΑΛΑΒΗ · ${(relativeDay(when) ?? athensDay(when)).toUpperCase()}',
                          style: const TextStyle(color: Ink.muted, fontSize: 11, fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(height: 4),
                        Text(athensHm(when), style: monoStyle(size: 30, color: Ink.night, letterSpacing: -0.9)),
                      ],
                    ),
                  ),
                  if (state == TripState.matched) const _Locked(),
                ],
              ),
            ),
            _divider(),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
              child: Row(
                children: [
                  const Icon(Icons.place_outlined, color: Ink.amberIcon, size: 18),
                  const SizedBox(width: 10),
                  Expanded(child: _twoLines(pickName, pickArea)),
                ],
              ),
            ),
            _divider(),
            InkWell(
              key: Key('person-${trip.driver.id}'),
              onTap: () => _openPerson(trip.driver),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                child: Row(
                  children: [
                    Avatar(initials: TicketParty(name: trip.driver.name).shownInitials, amber: true, size: 30),
                    const SizedBox(width: 10),
                    Expanded(child: _twoLines(trip.driver.name, car.isEmpty ? null : car)),
                    if (trip.driver.carPlate != null) ...[
                      const SizedBox(width: 8),
                      Flexible(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerRight,
                          child: PlateChip(plate: trip.driver.carPlate!),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
      if (driverPosition != null && live?.driverEtaMin != null) ...[
        const SizedBox(height: 10),
        _liveLine('${_first(trip.driver.name)} φτάνει ${etaText(live!.driverEtaMin!)}'),
      ],
      if (_me != null && pickup?.point != null) ...[
        const SizedBox(height: 6),
        _liveLine('Περπάτα ${walkText(metersBetween(_me!, pickup!.point!))}', icon: Icons.directions_walk_rounded),
      ],
      ...passengerNow(
        context,
        api: widget.api,
        trip: trip,
        me: _me,
        driverHere: _driverHere,
        sharing: _sharing && nearPickup(trip),
        onChat: () => _openChat(trip),
        onBack: _refreshTrip,
      ),
      ..._actions(
        trip,
        leave: !_cancelled(trip) && _before(trip) && trip.bookingId != null
            ? _danger('Δεν θα έρθω', () => _leaveTrip(trip))
            : null,
      ),
      if (!_cancelled(trip)) ...[
        const SizedBox(height: 8),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            TextButton.icon(
              onPressed: () => _shareTrip(trip),
              icon: const Icon(Icons.ios_share_rounded, size: 17),
              label: const Text('Μοιράσου'),
            ),
            if (trip.driver.phone != null)
              TextButton.icon(
                onPressed: () => _call(trip),
                icon: const Icon(Icons.call_outlined, size: 17),
                label: const Text('Κλήση'),
              ),
          ],
        ),
      ],
    ];
  }

  Widget _divider() => const Divider(height: 1, indent: 14, endIndent: 14);

  Widget _twoLines(String title, String? subtitle) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
          if (subtitle != null && subtitle.isNotEmpty)
            Text(subtitle, style: const TextStyle(color: Ink.muted, fontSize: 11, fontWeight: FontWeight.w500)),
        ],
      );

  Widget _liveLine(String text, {IconData icon = Icons.directions_car_outlined}) => Row(
        children: [
          Icon(icon, size: 16, color: Ink.green),
          const SizedBox(width: 8),
          Expanded(child: Text(text, style: const TextStyle(color: Ink.ink, fontSize: 13, fontWeight: FontWeight.w600))),
        ],
      );

  Widget _confirmButton(TripDetail trip) {
    return OutlinedButton(
      onPressed: _confirmed || _busy ? null : () => _confirm(trip),
      child: IconLabel(
        icon: Icon(_confirmed ? Icons.check_rounded : Icons.flag_outlined, size: 17),
        label: _confirmed ? 'Επιβεβαιώθηκε' : 'Ολοκληρώσαμε',
      ),
    );
  }

  /// The way to the screen after the ride: the bill and how it was.
  List<Widget> _afterSection(TripDetail trip) {
    final people = trip.role == TripRole.passenger ? [trip.driver] : trip.passengers;
    final billed = trip.finalPriceEur != null || people.any((p) => p.finalPriceEur != null);
    if (!billed && !people.any((p) => p.canRate || p.rated)) return const [];
    return [
      const SizedBox(height: 20),
      FilledButton(
        key: const Key('after-ride'),
        onPressed: () => _openAfter(trip),
        child: const Text('Πώς ήταν;'),
      ),
    ];
  }

  Future<void> _openAfter(TripDetail trip) async {
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => AfterScreen(api: widget.api, trip: trip),
    ));
    if (mounted) await _refreshTrip();
  }

  // ------------------------------------------------------------------- driver

  List<Widget> _driverBody(TripDetail trip) {
    final state = _state(trip);
    final total = trip.seatsTotal ?? (trip.seatsFree + trip.passengers.fold<int>(0, (n, p) => n + (p.seats ?? 1)));
    final taken = (total - trip.seatsFree).clamp(0, total);
    final routeMin = trip.routeMin;

    final timeline = <_Step>[
      _Step(time: athensHm(trip.departEarliest), title: 'Αφετηρία', place: trip.originLabel),
      for (final stop in trip.stops)
        if (stop.kind == 'pickup' || stop.kind == 'dropoff')
          _Step(
            time: stop.at == null ? '' : athensHm(stop.at!),
            title: stop.kind == 'pickup' ? 'Παραλαβή' : 'Αποβίβαση',
            place: stop.label ?? '',
            pickup: stop.kind == 'pickup',
            passenger: stop.kind == 'pickup' ? _passenger(trip, stop.passengerId) : null,
          ),
      _Step(
        time: routeMin == null ? '' : athensHm(trip.departEarliest.add(Duration(minutes: routeMin))),
        title: 'Άφιξη',
        place: trip.destinationLabel,
        end: true,
      ),
    ];

    final Widget? leave;
    if (_cancelled(trip) || !_before(trip)) {
      leave = null;
    } else {
      leave = _danger('Ακύρωση', () => _cancelTrip(trip), icon: Icons.close_rounded);
    }

    return [
      Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                StatusPill(role: TicketRole.driver, state: state),
                const SizedBox(height: 8),
                Text(athensHm(trip.departEarliest), style: monoStyle(size: 40, color: Ink.night, letterSpacing: -1.2)),
                const SizedBox(height: 4),
                Text(dayLine(trip.departEarliest).toUpperCase(),
                    style: const TextStyle(color: Ink.muted, fontSize: 11.5, fontWeight: FontWeight.w700)),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Wrap(
                spacing: 2,
                children: [for (var i = 0; i < total.clamp(0, 8); i++) SeatGlyph(filled: i < taken)],
              ),
              const SizedBox(height: 4),
              Text('$taken / $total ΘΕΣΕΙΣ',
                  style: const TextStyle(color: Ink.muted, fontSize: 11.5, fontWeight: FontWeight.w700)),
            ],
          ),
        ],
      ),
      const SizedBox(height: 16),
      for (var i = 0; i < timeline.length; i++) _timelineRow(trip, timeline[i], last: i == timeline.length - 1),
      TripGuests(api: widget.api, tripId: trip.id, alone: trip.passengers.isEmpty),
      ..._actions(trip, leave: leave),
      if (!_cancelled(trip)) ...[
        if (trip.driveSetAt == null) ...[
          const SizedBox(height: 10),
          OutlinedButton(onPressed: _busy ? null : () => _startDrive(trip), child: const Text('Φεύγω τώρα')),
        ] else if (trip.driveEndedAt == null) ...[
          const SizedBox(height: 10),
          OutlinedButton(onPressed: _busy ? null : () => _endDrive(trip), child: const Text('Τέλος διαδρομής')),
        ],
      ],
    ];
  }

  Participant? _passenger(TripDetail trip, String? id) {
    for (final p in trip.passengers) {
      if (p.id == id) return p;
    }
    return null;
  }

  Widget _timelineRow(TripDetail trip, _Step step, {required bool last}) {
    final passenger = step.passenger;
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 46,
            child: Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                step.time,
                style: monoStyle(size: 12.5, color: step.pickup ? Ink.amberIcon : Ink.ink),
              ),
            ),
          ),
          SizedBox(
            width: 20,
            child: Column(
              children: [
                Container(
                  width: 12,
                  height: 12,
                  margin: const EdgeInsets.only(top: 3),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: step.pickup ? Ink.amber : (step.end ? Ink.night : Ink.cream),
                    border: Border.all(color: step.pickup ? Ink.amber : Ink.night, width: 3),
                  ),
                ),
                if (!last) Expanded(child: Container(width: 2, color: Ink.line)),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(step.title, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
                  if (step.place.isNotEmpty)
                    Text(step.place, style: const TextStyle(color: Ink.muted, fontSize: 11.5)),
                  if (passenger != null) ...[
                    const SizedBox(height: 8),
                    _passengerChip(trip, passenger),
                    ...driverNow(context,
                        api: widget.api, trip: trip, passenger: passenger, onBack: _refreshTrip),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _passengerChip(TripDetail trip, Participant passenger) {
    final seats = passenger.seats ?? 1;
    return Material(
      color: Ink.paper,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Ink.radiusControl),
        side: const BorderSide(color: Ink.line),
      ),
      child: InkWell(
        key: Key('person-${passenger.id}'),
        onTap: () => _openPerson(passenger),
        borderRadius: BorderRadius.circular(Ink.radiusControl),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 8, 8, 8),
          child: Row(
            children: [
              Avatar(initials: TicketParty(name: passenger.name).shownInitials, size: 30),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '${passenger.name} · ${seats == 1 ? '1 θέση' : '$seats θέσεις'}',
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                ),
              ),
              IconButton.filled(
                tooltip: 'Μήνυμα',
                onPressed: () => _openChat(trip),
                style: IconButton.styleFrom(
                  backgroundColor: Ink.night,
                  foregroundColor: Ink.amber,
                  minimumSize: const Size(32, 32),
                  fixedSize: const Size(32, 32),
                  padding: EdgeInsets.zero,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                icon: const Icon(Icons.chat_bubble_outline_rounded, size: 16),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One line of the driver's timeline.
class _Step {
  const _Step({
    required this.time,
    required this.title,
    required this.place,
    this.pickup = false,
    this.end = false,
    this.passenger,
  });

  final String time;
  final String title;
  final String place;
  final bool pickup;
  final bool end;
  final Participant? passenger;
}

/// 'Αλεξανδρούπολη · Λιμάνι' as the place and its area.
(String, String?) _split(String label) {
  final parts = label.split(' · ').where((p) => p.trim().isNotEmpty).toList();
  if (parts.length < 2) return (label, null);
  return (parts.last, parts.sublist(0, parts.length - 1).join(' · '));
}

String _first(String name) =>
    name.trim().split(RegExp(r'\s+')).firstWhere((w) => w.isNotEmpty, orElse: () => name);

/// The seat is held: it does not move unless somebody cancels.
class _Locked extends StatelessWidget {
  const _Locked();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(7, 5, 9, 5),
      decoration: BoxDecoration(color: Ink.greenSoft, borderRadius: BorderRadius.circular(999)),
      child: const Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.verified_user_outlined, size: 15, color: Ink.green),
          SizedBox(width: 5),
          Text('Κλειδωμένη', style: TextStyle(color: Ink.green, fontSize: 11.5, fontWeight: FontWeight.w700)),
        ],
      ),
    );
  }
}

/// The moment the seat is yours: a green check with a little light around it.
class _Burst extends StatelessWidget {
  const _Burst();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 72,
      height: 72,
      margin: const EdgeInsets.all(10),
      decoration: const BoxDecoration(
        color: Ink.green,
        shape: BoxShape.circle,
        boxShadow: [BoxShadow(color: Ink.greenSoft, spreadRadius: 10)],
      ),
      child: const Icon(Icons.check_rounded, color: Colors.white, size: 40),
    );
  }
}
