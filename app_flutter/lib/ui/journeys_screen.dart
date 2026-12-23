import 'package:flutter/material.dart' hide Ink;

import '../core/athens_time.dart';
import '../data/api.dart';
import '../data/models.dart';
import 'messages.dart';
import 'theme.dart';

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
      appBar: AppBar(title: const Text('Διαδρομές μου'), automaticallyImplyLeading: false),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _load,
              color: Ink.night,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(18, 4, 18, 24),
                children: _rows(),
              ),
            ),
    );
  }

  List<Widget> _rows() {
    final upcoming = _upcoming;
    final requests = _requests;
    final past = _past;
    final notice = _notice;
    final nothing = (upcoming?.isEmpty ?? false) && (requests?.isEmpty ?? false) && (past?.isEmpty ?? false);
    return [
      if (notice != null) ...[
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(color: Ink.amberSoft, borderRadius: BorderRadius.circular(Ink.radiusControl)),
          child: Text(notice, style: const TextStyle(color: Ink.ink, fontSize: 13.5)),
        ),
        const SizedBox(height: 12),
      ],
      if (nothing)
        const Padding(
          padding: EdgeInsets.only(top: 24),
          child: Text(
            'Δεν έχεις διαδρομές ακόμα.',
            textAlign: TextAlign.center,
            style: TextStyle(color: Ink.muted, fontSize: 15),
          ),
        ),
      ..._section('ΕΠΟΜΕΝΕΣ', upcoming, _upcomingRow),
      ..._section('ΑΙΤΗΜΑΤΑ ΣΕ ΑΝΑΜΟΝΗ', requests, _requestRow),
      ..._section('ΙΣΤΟΡΙΚΟ', past, _pastRow),
    ];
  }

  List<Widget> _section<T>(String title, List<T>? items, Widget Function(T) row) {
    if (items != null && items.isEmpty) return const [];
    return [
      const SizedBox(height: 10),
      Text(
        title,
        style: const TextStyle(color: Ink.muted, fontSize: 11.5, fontWeight: FontWeight.w700, letterSpacing: 0.4),
      ),
      const SizedBox(height: 8),
      if (items == null)
        Row(
          children: [
            const Expanded(child: Text('Δεν φόρτωσε.', style: TextStyle(color: Ink.muted))),
            TextButton(onPressed: _load, child: const Text('Δοκίμασε ξανά')),
          ],
        )
      else
        for (final item in items)
          Padding(padding: const EdgeInsets.only(bottom: 8), child: row(item)),
    ];
  }

  Widget _card({required Widget child, VoidCallback? onTap}) => Material(
        color: Ink.paper,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: Ink.line),
        ),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          child: Padding(padding: const EdgeInsets.fromLTRB(14, 12, 12, 12), child: child),
        ),
      );

  Widget _lines(String title, String subtitle) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
          const SizedBox(height: 2),
          Text(subtitle, style: const TextStyle(color: Ink.muted, fontSize: 12)),
        ],
      );

  Widget _upcomingRow(TripSummary trip) {
    final role = trip.role == TripRole.driver ? 'Οδηγός' : 'Επιβάτης';
    return _card(
      onTap: widget.onOpenTrip == null ? null : () => widget.onOpenTrip!(trip.id),
      child: Row(
        children: [
          Text(athensHm(trip.departEarliest), style: monoStyle(size: 18, color: Ink.night)),
          const SizedBox(width: 12),
          Expanded(
            child: _lines(
              '${trip.originLabel} → ${trip.destinationLabel}',
              '${dayLine(trip.departEarliest)} · $role',
            ),
          ),
          const Icon(Icons.chevron_right_rounded, color: Ink.muted),
        ],
      ),
    );
  }

  Widget _requestRow(OpenRequest request) {
    return _card(
      onTap: widget.onOpenRequest == null ? null : () => widget.onOpenRequest!(request.id),
      child: Row(
        children: [
          Expanded(
            child: _lines(
              '${request.originLabel} → ${request.destinationLabel}',
              '${athensDay(request.windowStart)} · '
                  '${athensHm(request.windowStart)}–${athensHm(request.windowEnd)} · '
                  '${request.askingNow ? 'Περιμένεις απάντηση' : 'Ψάχνουμε θέση'}',
            ),
          ),
          const Icon(Icons.chevron_right_rounded, color: Ink.muted),
        ],
      ),
    );
  }

  Widget _pastRow(PastRide past) {
    final trip = past.trip;
    final status = switch (trip.status) {
      'completed' => ' · Ολοκληρώθηκε',
      'cancelled' => ' · Ακυρώθηκε',
      _ => past.confirmedByMe ? ' · Επιβεβαίωσες' : '',
    };
    final Widget? action = switch (trip.status) {
      'completed' => FilledButton(
          onPressed: _busy ? null : () => _again(past),
          style: FilledButton.styleFrom(
            backgroundColor: Ink.amberSoft,
            foregroundColor: Ink.night,
            minimumSize: const Size(0, 36),
            padding: const EdgeInsets.symmetric(horizontal: 12),
            textStyle: const TextStyle(fontFamily: Ink.sans, fontSize: 12.5, fontWeight: FontWeight.w700),
          ),
          child: const IconLabel(icon: Icon(Icons.repeat_rounded, size: 16), label: 'Ξανά'),
        ),
      'cancelled' => null,
      _ => past.confirmedByMe
          ? const OutlinedButton(
              onPressed: null,
              style: ButtonStyle(
                minimumSize: WidgetStatePropertyAll(Size(0, 36)),
                padding: WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 12)),
                textStyle: WidgetStatePropertyAll(TextStyle(fontFamily: Ink.sans, fontSize: 12.5, fontWeight: FontWeight.w700)),
              ),
              child: Text('Επιβεβαίωσες'),
            )
          : OutlinedButton(
              onPressed: _busy ? null : () => _complete(past),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, 36),
                padding: const EdgeInsets.symmetric(horizontal: 12),
                textStyle: const TextStyle(fontFamily: Ink.sans, fontSize: 12.5, fontWeight: FontWeight.w700),
              ),
              child: const Text('Ολοκληρώσαμε'),
            ),
    };
    return _card(
      onTap: widget.onOpenTrip == null ? null : () => widget.onOpenTrip!(trip.id),
      child: Row(
        children: [
          Expanded(
            child: _lines(
              '${trip.originLabel} → ${trip.destinationLabel}',
              '${athensDay(trip.departEarliest)} · ${past.driverName}$status',
            ),
          ),
          if (action != null) ...[const SizedBox(width: 8), Flexible(child: action)],
        ],
      ),
    );
  }
}
