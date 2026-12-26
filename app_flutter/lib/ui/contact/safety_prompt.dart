import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/athens_time.dart';
import '../../data/api.dart';
import '../../data/contact.dart';
import '../../data/models.dart';
import '../road/widgets.dart';
import 'message.dart';

/// How long before leaving «Πες ... ότι ξεκινάς» shows, and how late is late.
const _before = Duration(minutes: 30);
const _late = Duration(minutes: 30);

enum _Moment { start, arrive, late }

/// The row on the home screen that writes the message to the safety contact
/// when its time comes. The phone sends it, and only when tapped.
class SafetyPrompt extends StatefulWidget {
  const SafetyPrompt({
    super.key,
    required this.api,
    required this.tripId,
    required this.departs,
    required this.myName,
    this.version,
    this.launcher,
  });

  /// A new value reads the contact and the trip again.
  final Object? version;
  final Api api;
  final String tripId;
  final DateTime departs;
  final String myName;
  final Future<bool> Function(Uri)? launcher;

  @override
  State<SafetyPrompt> createState() => _SafetyPromptState();
}

class _SafetyPromptState extends State<SafetyPrompt> {
  SafetyContact? _contact;
  TripDetail? _trip;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant SafetyPrompt oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.version != widget.version) _load();
  }

  Future<void> _load() async {
    // Away from the trip there is nothing to say, so nothing is read.
    final now = clock();
    if (now.isBefore(widget.departs.subtract(_before)) ||
        now.isAfter(widget.departs.add(const Duration(days: 1)))) {
      return;
    }
    try {
      final contact = await widget.api.safetyContact();
      final trip = contact == null ? null : await widget.api.trip(widget.tripId);
      if (mounted) {
        setState(() {
          _contact = contact;
          _trip = trip;
        });
      }
    } catch (_) {
      // The home screen works without the row.
    }
  }

  _Moment? _moment(SafetyContact contact, TripDetail trip) {
    final now = clock();
    final departs = trip.summary.departEarliest;
    final minutes = trip.routeMin;
    final arrives = departs.add(Duration(minutes: minutes ?? 0));
    if (trip.summary.status == 'cancelled' || now.isBefore(departs.subtract(_before))) return null;
    // With no route there is no arrival time, only the start.
    if (minutes == null) {
      return contact.onStart && !now.isAfter(departs) ? _Moment.start : null;
    }
    if (contact.onLate && now.isAfter(arrives.add(_late)) && trip.summary.status != 'completed') {
      return _Moment.late;
    }
    if (contact.onArrive && !now.isBefore(arrives)) return _Moment.arrive;
    if (contact.onStart && now.isBefore(arrives)) return _Moment.start;
    return null;
  }

  Future<void> _send(SafetyContact contact, TripDetail trip, _Moment moment) async {
    final me = widget.myName.trim().split(RegExp(r'\s+')).first;
    var text = moment == _Moment.arrive ? '$me έφτασε: ${trip.summary.destinationLabel}.' : null;
    if (text == null) {
      final passenger = trip.summary.role == TripRole.passenger;
      String? link;
      // Only a passenger has a link to share where they are.
      if (passenger) {
        try {
          link = (await widget.api.shareTrip(widget.tripId)).url;
        } catch (_) {}
      }
      text = safetyMessage(me: widget.myName, trip: trip, passenger: passenger, link: link);
      if (moment == _Moment.late) text = '$me αργεί. $text';
    }
    final launch = widget.launcher ?? launchUrl;
    var sent = false;
    try {
      sent = await launch(contact.sms(text));
    } catch (_) {}
    if (!sent && mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Δεν άνοιξαν τα μηνύματα.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final contact = _contact;
    final trip = _trip;
    if (contact == null || trip == null) return const SizedBox.shrink();
    final moment = _moment(contact, trip);
    if (moment == null) return const SizedBox.shrink();
    return RoadRow(
      icon: 'Heart',
      title: switch (moment) {
        _Moment.start => 'Πες σε ${contact.name} ότι ξεκινάς',
        _Moment.arrive => 'Πες σε ${contact.name} ότι έφτασες',
        _Moment.late => 'Αργείς; Πες το σε ${contact.name}',
      },
      onTap: () => _send(contact, trip, moment),
    );
  }
}
