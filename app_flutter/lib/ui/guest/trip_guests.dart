import 'dart:async';

import 'package:flutter/material.dart' hide Ink;
import 'package:url_launcher/url_launcher.dart';

import '../../data/api.dart';
import '../theme.dart';

Future<bool> _dial(Uri uri) => launchUrl(uri);

/// The guests of a departure, in the driver's trip. Read again every [poll],
/// so a guest who cancels is seen. When [alone] and nobody holds a seat it
/// says so.
class TripGuests extends StatefulWidget {
  const TripGuests({
    super.key,
    required this.api,
    required this.tripId,
    required this.alone,
    this.poll = const Duration(seconds: 30),
    this.dial = _dial,
  });

  final Api api;
  final String tripId;

  /// No passenger has a seat.
  final bool alone;
  final Duration poll;
  final Future<bool> Function(Uri) dial;

  @override
  State<TripGuests> createState() => _TripGuestsState();
}

class _TripGuestsState extends State<TripGuests> {
  Timer? _timer;
  List<TripGuest> _guests = const [];

  @override
  void initState() {
    super.initState();
    _read();
    _timer = Timer.periodic(widget.poll, (_) {
      final state = WidgetsBinding.instance.lifecycleState;
      if (state == null || state == AppLifecycleState.resumed) _read();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _read() async {
    try {
      final list = await widget.api.tripGuests(widget.tripId);
      if (mounted) setState(() => _guests = list);
    } catch (_) {
      // What was last read stays; the next poll asks again.
    }
  }

  Future<void> _call(String phone) async {
    try {
      await widget.dial(Uri(scheme: 'tel', path: phone));
    } catch (_) {
      // No dialler: the number is on the screen.
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (widget.alone && !_guests.any((g) => !g.cancelled))
        const Padding(
          padding: EdgeInsets.only(top: 4),
          child: Text('Κανείς ακόμα', style: TextStyle(color: Ink.muted)),
        ),
      for (final g in _guests) _row(g),
    ],
  );

  Widget _row(TripGuest g) {
    final phone = g.phone;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(g.name, style: const TextStyle(fontWeight: FontWeight.w700)),
              Text(
                g.cancelled
                    ? 'Ακύρωσε, δεν θα έρθει'
                    : 'Επισκέπτης · ${g.seats == 1 ? '1 θέση' : '${g.seats} θέσεις'}',
                style: TextStyle(
                  color: g.cancelled ? Ink.danger : Ink.muted,
                  fontSize: 13,
                ),
              ),
            ],
          ),
          if (phone != null)
            TextButton.icon(
              onPressed: () => _call(phone),
              icon: const Icon(Icons.call_outlined, size: 18),
              label: Text(phone),
            ),
        ],
      ),
    );
  }
}
