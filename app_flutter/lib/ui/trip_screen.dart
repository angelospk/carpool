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
import 'chat_screen.dart';
import 'glyphs.dart';
import 'map/carpool_map.dart';
import 'map/map_spec.dart';
import 'meeting_point_screen.dart';
import 'messages.dart';
import 'theme.dart';
import 'trip_ticket.dart';
import 'user_profile_screen.dart';
import 'circle/onion.dart' show SwitchRow;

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
  });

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
  bool _ratingBusy = false;
  final Map<String, int> _stars = {};

  /// Who is already kept; null until read, and then no switch is shown.
  Set<String>? _favorites;
  Timer? _timer;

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
      });
      _startPolling();
      unawaited(_loadFavorites(trip));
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
      if (!mounted) return;
      setState(() {
        _error = 'Κάτι πήγε στραβά';
        _loading = false;
      });
    }
  }

  Future<void> _loadFavorites(TripDetail trip) async {
    if (_ratingSection(trip).isEmpty) return;
    try {
      final ids = await widget.api.favoriteIds();
      if (mounted) setState(() => _favorites = ids);
    } catch (_) {
      // Rating works without the switch.
    }
  }

  Future<void> _setFavorite(String id, bool on) async {
    final favorites = _favorites!;
    setState(() => on ? favorites.add(id) : favorites.remove(id));
    try {
      await widget.api.setFavorite(id, on: on);
    } catch (e) {
      if (!mounted) return;
      setState(() => on ? favorites.remove(id) : favorites.add(id));
      _say(failureText(e));
    }
  }

  Widget _favoriteRow(Participant person) => SwitchRow(
        key: Key('favorite-${person.id}'),
        icon: 'Heart',
        title: 'Κράτα στους αγαπημένους',
        value: _favorites!.contains(person.id),
        onChanged: (on) => _setFavorite(person.id, on),
      );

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

  Future<void> _rate(TripDetail trip, String rateeId) async {
    final stars = _stars[rateeId];
    if (stars == null || _ratingBusy) return;
    setState(() => _ratingBusy = true);
    try {
      await widget.api.rate(trip.id, rateeId: rateeId, stars: stars);
      if (!mounted) return;
      await _refreshTrip();
    } catch (e) {
      if (!mounted) return;
      _say(failureText(e));
    } finally {
      if (mounted) setState(() => _ratingBusy = false);
    }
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
    } catch (_) {
      // The last state is still true enough; a reload will fix it.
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

  @override
  Widget build(BuildContext context) {
    final trip = _trip;
    final driver = trip?.role == TripRole.driver;
    return Scaffold(
      appBar: AppBar(title: Text(trip == null ? '' : (driver ? 'Η διαδρομή σου' : 'Η θέση σου'))),
      body: SafeArea(
        child: trip == null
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
      ..._ratingSection(trip),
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

  /// The people the caller may still rate, after the trip.
  Widget _ratingCard(TripDetail trip, List<Participant> toRate) {
    return Container(
      margin: const EdgeInsets.only(top: 20),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(
        color: Ink.paper,
        border: Border.all(color: Ink.line),
        borderRadius: BorderRadius.circular(Ink.radiusCard),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Align(
            alignment: Alignment.centerLeft,
            child: Text(
              'Βαθμολόγησε',
              style: TextStyle(color: Ink.ink, fontSize: 18, fontWeight: FontWeight.w700),
            ),
          ),
          const SizedBox(height: 10),
          for (final person in toRate) _ratingRow(trip, person),
        ],
      ),
    );
  }

  Widget _ratingRow(TripDetail trip, Participant person) {
    if (person.rated) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    person.name,
                    style: const TextStyle(color: Ink.ink, fontSize: 15, fontWeight: FontWeight.w600),
                  ),
                ),
                const Text('Βαθμολογήθηκε', style: TextStyle(color: Ink.muted, fontSize: 13)),
              ],
            ),
            if (_favorites != null) _favoriteRow(person),
          ],
        ),
      );
    }
    final chosen = _stars[person.id] ?? 0;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            person.name,
            style: const TextStyle(color: Ink.ink, fontSize: 15, fontWeight: FontWeight.w600),
          ),
          Wrap(
            children: [
              for (var n = 1; n <= 5; n++)
                IconButton(
                  key: Key('star-${person.id}-$n'),
                  tooltip: n == 1 ? '1 αστέρι' : '$n αστέρια',
                  icon: Icon(n <= chosen ? Icons.star_rounded : Icons.star_border_rounded),
                  color: n <= chosen ? Ink.amber : Ink.muted,
                  onPressed: _ratingBusy ? null : () => setState(() => _stars[person.id] = n),
                ),
            ],
          ),
          FilledButton(
            onPressed: chosen == 0 || _ratingBusy ? null : () => _rate(trip, person.id),
            child: const Text('Στείλε βαθμολογία'),
          ),
          if (_favorites != null) _favoriteRow(person),
        ],
      ),
    );
  }

  /// The rating card, when there is somebody to rate.
  List<Widget> _ratingSection(TripDetail trip) {
    final people = trip.role == TripRole.passenger ? [trip.driver] : trip.passengers;
    final toRate = [for (final p in people) if (p.canRate || p.rated) p];
    if (toRate.isEmpty) return const [];
    return [_ratingCard(trip, toRate)];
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
      if (trip.passengers.isEmpty)
        const Padding(
          padding: EdgeInsets.only(top: 4),
          child: Text('Κανείς ακόμα', style: TextStyle(color: Ink.muted)),
        ),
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
