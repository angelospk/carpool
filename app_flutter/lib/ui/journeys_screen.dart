import 'package:flutter/material.dart';

import '../core/athens_time.dart';
import '../data/api.dart';
import '../data/models.dart';
import 'messages.dart';
import 'my_routes_screen.dart';
import 'road/tokens.dart';
import 'road/widgets.dart';

/// «Διαδρομές μου»: every trip still ahead, every request still open, and the
/// rides already taken, where «Ολοκληρώσαμε» and «Ξανά» live.
class JourneysScreen extends StatefulWidget {
  const JourneysScreen({
    super.key,
    required this.api,
    this.onOpenTrip,
    this.onOpenRequest,
    this.refreshTick = 0,
  });

  final Api api;
  final void Function(String id)? onOpenTrip;
  final void Function(String id)? onOpenRequest;

  /// Bumped by the home screen to read the lists again without losing state.
  final int refreshTick;

  @override
  State<JourneysScreen> createState() => _JourneysScreenState();
}

class _JourneysScreenState extends State<JourneysScreen> {
  /// Null while loading, and for a list that did not load: a list that failed
  /// is never shown as an empty one.
  List<TripSummary>? _upcoming;
  List<OpenRequest>? _requests;
  List<PastRide>? _past;
  bool _loading = true;

  /// One «Ξανά» or «Ολοκληρώσαμε» at a time, so a second tap sends nothing.
  bool _busy = false;
  String? _notice;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant JourneysScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.refreshTick != oldWidget.refreshTick) _load();
  }

  Future<T?> _soft<T>(Future<T> call) async {
    try {
      return await call;
    } catch (_) {
      return null;
    }
  }

  Future<void> _load() async {
    final generation = ++_generation;
    final upcoming = _soft(widget.api.upcomingTrips());
    final requests = _soft(widget.api.myRequests());
    final past = _soft(widget.api.pastTrips());
    final results = (await upcoming, await requests, await past);
    if (!mounted || generation != _generation) return;
    setState(() {
      _upcoming = results.$1;
      _requests = results.$2;
      _past = results.$3;
      _loading = false;
    });
  }

  /// «Ολοκληρώσαμε»: this person says the ride happened. It is completed once
  /// both sides have said so.
  Future<void> _complete(PastRide past) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _notice = null;
    });
    String notice;
    try {
      await widget.api.confirmTrip(past.trip.id);
      notice = 'Το σημειώσαμε. Ολοκληρώνεται μόλις το πει και ο/η ${past.driverName}.';
    } catch (e) {
      notice = failureText(e);
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _notice = notice;
    });
    await _load();
  }

  /// «Ξανά»: a new, separate request to the same driver for their next
  /// running of that ride. The old booking is left as it was.
  Future<void> _again(PastRide past) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _notice = null;
    });
    String notice;
    var ok = false;
    try {
      final result = await widget.api.again(past.bookingId);
      ok = true;
      notice = result.asking ? 'Ζητήθηκε από τον οδηγό' : 'Δεν υπάρχει επόμενη διαδρομή με ελεύθερη θέση';
    } catch (e) {
      notice = failureText(e);
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _notice = notice;
    });
    if (ok) await _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : Column(
                children: [
                  Expanded(
                    child: RefreshIndicator(
                      onRefresh: _load,
                      child: ListView(
                        padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                        children: _rows(),
                      ),
                    ),
                  ),
                  RoadFooter(children: [
                    RoadRow(
                      icon: 'Car',
                      title: 'Οι αγγελίες μου',
                      divider: false,
                      onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                        builder: (_) => MyRoutesScreen(api: widget.api),
                      )),
                    ),
                  ]),
                ],
              ),
      ),
    );
  }

  List<Widget> _rows() {
    final r = Road.of(context);
    final upcoming = _upcoming;
    final requests = _requests;
    final past = _past;
    final notice = _notice;
    final nothing = (upcoming?.isEmpty ?? false) && (requests?.isEmpty ?? false) && (past?.isEmpty ?? false);
    return [
      const RoadHead('Διαδρομές', back: false),
      const SizedBox(height: 12),
      if (notice != null)
        Container(
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: r.fill, borderRadius: BorderRadius.circular(14)),
          child: Text(notice, style: const TextStyle(fontSize: 16)),
        ),
      if (nothing)
        Padding(
          padding: const EdgeInsets.only(top: 24),
          child: Text(
            'Δεν έχεις διαδρομές ακόμα.',
            textAlign: TextAlign.center,
            style: TextStyle(color: r.text2, fontSize: 17),
          ),
        ),
      // What is coming has no title: the signs say it.
      ..._section(null, upcoming, _upcomingRow),
      ..._section('Περιμένουν απάντηση', requests, _requestRow),
      ..._section('Έγιναν', past, _pastRow),
    ];
  }

  List<Widget> _section<T>(String? title, List<T>? items, Widget Function(T) row) {
    if (items != null && items.isEmpty) return const [];
    final r = Road.of(context);
    return [
      if (title != null)
        Padding(
          padding: const EdgeInsets.only(top: 24),
          child: Semantics(
            header: true,
            child: Text(title,
                style: TextStyle(color: r.text2, fontSize: 15, fontWeight: FontWeight.w700)),
          ),
        ),
      if (items == null)
        Row(
          children: [
            Expanded(child: Text('Δεν φόρτωσε.', style: TextStyle(color: r.text2))),
            TextButton(onPressed: _load, child: const Text('Δοκίμασε ξανά')),
          ],
        )
      else
        for (final item in items) row(item),
    ];
  }

  Widget _upcomingRow(TripSummary trip) {
    final r = Road.of(context);
    final role = trip.role == TripRole.driver ? 'Οδηγός' : 'Επιβάτης';
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          RoadSign(
            place: trip.destinationLabel,
            right: athensHm(trip.departEarliest),
            flat: true,
            onTap: widget.onOpenTrip == null ? null : () => widget.onOpenTrip!(trip.id),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(2, 8, 2, 0),
            child: Text(
              '${dayLine(trip.departEarliest)} · από ${trip.originLabel} · $role',
              style: TextStyle(color: r.text2, fontSize: 16),
            ),
          ),
        ],
      ),
    );
  }

  Widget _requestRow(OpenRequest request) {
    final start = request.windowStart;
    final day = relativeDay(start) ?? athensDay(start);
    final until = request.askExpiresAt;
    final asked = switch (request.driversAsked) {
      1 => 'Ένας οδηγός',
      2 => 'Δύο οδηγοί',
      3 => 'Τρεις οδηγοί',
      4 => 'Τέσσερις οδηγοί',
      final n => '$n οδηγοί',
    };
    return RoadRow(
      icon: 'Clock',
      title: '${request.destinationLabel}, $day ${athensHm(start)}',
      sub: request.askingNow && request.driversAsked > 0
          ? [asked, if (until != null) 'έως ${athensHm(until)}'].join(', ')
          : 'Ψάχνουμε θέση',
      onTap: widget.onOpenRequest == null ? null : () => widget.onOpenRequest!(request.id),
    );
  }

  Widget _pastRow(PastRide past) {
    final trip = past.trip;
    final day = athensOf(trip.departEarliest);
    final Widget? action = switch (trip.status) {
      'completed' => _chip('Ξανά', _busy ? null : () => _again(past)),
      'cancelled' => null,
      _ => past.confirmedByMe
          ? _chip('Επιβεβαίωσες', null)
          : _chip('Ολοκληρώσαμε', _busy ? null : () => _complete(past)),
    };
    return RoadRow(
      icon: switch (trip.status) { 'completed' => 'Check', 'cancelled' => 'X', _ => 'Clock' },
      title: '${trip.destinationLabel}, ${day.day} ${_monthsOf[day.month - 1]}',
      sub: trip.status == 'cancelled'
          ? 'Ακυρώθηκε'
          : trip.role == TripRole.driver
              ? 'Οδήγησες'
              : 'Οδηγός: ${past.driverName}',
      trailing: action,
      chevron: false,
      onTap: widget.onOpenTrip == null ? null : () => widget.onOpenTrip!(trip.id),
    );
  }

  Widget _chip(String label, VoidCallback? onTap) =>
      RoadChip(label, on: false, onTap: onTap);
}

const List<String> _monthsOf = [
  'Ιανουαρίου', 'Φεβρουαρίου', 'Μαρτίου', 'Απριλίου', 'Μαΐου', 'Ιουνίου', 'Ιουλίου',
  'Αυγούστου', 'Σεπτεμβρίου', 'Οκτωβρίου', 'Νοεμβρίου', 'Δεκεμβρίου', //
];
