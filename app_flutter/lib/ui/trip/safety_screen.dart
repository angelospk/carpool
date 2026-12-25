import 'package:flutter/material.dart';

import '../../core/geo.dart';
import '../../data/api.dart';
import '../../data/contact.dart';
import '../../data/models.dart';
import '../../data/trip_api.dart';
import '../contact/contact_screen.dart';
import '../contact/message.dart';
import '../me/page.dart';
import '../messages.dart';
import '../road/tokens.dart';
import '../road/widgets.dart';
import '../user_profile_screen.dart';
import 'common.dart';

/// «Ασφάλεια»: 112 first, then what the person can do without anybody being
/// told more than they need. Nothing moves here, on purpose.
class SafetyScreen extends StatefulWidget {
  const SafetyScreen({
    super.key,
    required this.api,
    required this.trip,
    this.locate,
    this.launcher,
  });

  final Api api;
  final TripDetail trip;
  final Future<LatLon?> Function()? locate;
  final Launcher? launcher;

  @override
  State<SafetyScreen> createState() => _SafetyScreenState();
}

class _SafetyScreenState extends State<SafetyScreen> {
  SafetyContact? _contact;
  StopPlace? _stop;
  bool _asked = false;
  bool _busy = false;

  TripDetail get _trip => widget.trip;
  bool get _passenger => _trip.role == TripRole.passenger;

  @override
  void initState() {
    super.initState();
    _loadContact();
  }

  Future<void> _loadContact() async {
    try {
      final contact = await widget.api.safetyContact();
      if (mounted) setState(() => _contact = contact);
    } catch (_) {
      // 112 and the rest work without it.
    }
  }

  Future<void> _send() async {
    final contact = _contact;
    if (contact == null) {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => ContactScreen(api: widget.api)),
      );
      return _loadContact();
    }
    LatLon? here;
    try {
      here = await widget.locate?.call().timeout(const Duration(seconds: 5));
    } catch (_) {}
    var me = '';
    try {
      me = (await widget.api.me().timeout(const Duration(seconds: 3))).name;
    } catch (_) {}
    if (!mounted) return;
    final text = [
      if (me.isEmpty)
        'Είμαι εδώ:'
      else
        safetyMessage(me: me, trip: _trip, passenger: _passenger),
      if (here != null) 'https://maps.google.com/?q=${here.lat},${here.lon}',
    ].join(' ');
    await open(
      context,
      widget.launcher,
      contact.sms(text),
      'Δεν άνοιξαν τα μηνύματα.',
    );
  }

  Future<void> _getOut() async {
    final booking = _trip.bookingId;
    if (booking == null || _busy) return;
    setState(() => _busy = true);
    try {
      final stop = await widget.api.requestStop(booking);
      if (mounted) {
        setState(() {
          _stop = stop;
          _asked = true;
        });
      }
    } catch (e) {
      if (mounted) say(context, failureText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// The person on the other seat; a driver with more than one says which.
  Future<Participant?> _who() async {
    if (_passenger) return _trip.driver;
    final people = _trip.passengers;
    if (people.length < 2) return people.firstOrNull;
    return showDialog<Participant>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Για ποιον;'),
        children: [
          for (final p in people)
            SimpleDialogOption(
              onPressed: () => Navigator.of(context).pop(p),
              child: Text(p.name),
            ),
        ],
      ),
    );
  }

  Future<void> _report() async {
    final person = await _who();
    if (person == null || !mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => UserProfileScreen(
          api: widget.api,
          userId: person.id,
          name: person.name,
        ),
      ),
    );
  }

  Future<void> _block() async {
    final person = await _who();
    if (person == null || !mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        content: const Text('Να μην ξαναταιριάξετε;'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Άκυρο'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Ναι'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await widget.api.block(person.id);
      if (mounted) say(context, 'Δεν θα ξαναταιριάξετε');
    } catch (e) {
      if (mounted) say(context, failureText(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = Road.of(context);
    final stop = _stop;
    final other = _passenger ? 'ο οδηγός' : 'ο συνεπιβάτης';
    Widget row(String icon, String title, String? sub, VoidCallback onTap) =>
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 76),
          child: RoadRow(
            icon: icon,
            title: title,
            sub: sub,
            onTap: onTap,
            chevron: true,
          ),
        );
    return MePage(
      title: 'Ασφάλεια',
      children: [
        Material(
          color: const Color(0xFFB42318),
          borderRadius: BorderRadius.circular(18),
          child: InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: () => open(
              context,
              widget.launcher,
              Uri(scheme: 'tel', path: '112'),
              'Δεν μπόρεσα να ανοίξω την κλήση',
            ),
            child: const Padding(
              padding: EdgeInsets.all(20),
              child: Row(
                children: [
                  RoadIcon('Phone', size: 34, color: Colors.white),
                  SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '112',
                          style: TextStyle(
                            fontFamily: Road.condensed,
                            color: Colors.white,
                            fontSize: 44,
                            height: 1,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          'Κάλεσε τώρα',
                          style: TextStyle(color: Colors.white, fontSize: 17),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        row(
          'Send',
          'Στείλε πού είμαι',
          _contact == null
              ? 'Βάλε πρώτα επαφή ασφαλείας'
              : 'Σε ${_contact!.name}, με SMS',
          _send,
        ),
        if (_passenger && _trip.bookingId != null)
          row(
            'Hand',
            'Θέλω να κατέβω',
            'Το λέμε στον οδηγό και δείχνουμε κοντινή στάση',
            _getOut,
          ),
        if (_asked)
          if (stop == null)
            const Note('Το είπαμε στον οδηγό. Δεν βρέθηκε κοντινή στάση.')
          else ...[
            Note('Το είπαμε στον οδηγό. Κοντινή στάση: ${stop.label}'),
            RoadButton(
              'Άνοιξε στο Google Maps',
              kind: RoadButtonKind.quiet,
              onPressed: () => open(
                context,
                widget.launcher,
                mapsUri(stop.lat, stop.lon, 'walking'),
                'Δεν άνοιξαν οι Χάρτες Google',
              ),
            ),
          ],
        row('Flag', 'Αναφορά', 'Δεν το μαθαίνει $other', _report),
        row('Ban', 'Μην ξαναταιριάξουμε', null, _block),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: r.fill,
            borderRadius: BorderRadius.circular(16),
          ),
          child: const Text(
            'Δεν παρακολουθούμε το ταξίδι και δεν στέλνουμε βοήθεια. Σε κίνδυνο κάλεσε το 112.',
            style: TextStyle(fontSize: 17, height: 1.35),
          ),
        ),
      ],
    );
  }
}
