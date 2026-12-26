import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../data/api.dart';
import '../../data/models.dart';
import '../circle/onion.dart' show SwitchRow;
import '../messages.dart';
import '../options_screen.dart' show euro;
import '../road/tokens.dart';
import '../road/widgets.dart';
import '../user_profile_screen.dart';

const _passengerTags = ['Στην ώρα του', 'Ήρεμη οδήγηση', 'Καλή παρέα', 'Ησυχία', 'Καθαρό αμάξι'];
const _driverTags = ['Στην ώρα του', 'Καλή παρέα', 'Ησυχία'];

/// After the ride: what each one pays, how it was, and whom to keep.
class AfterScreen extends StatefulWidget {
  const AfterScreen({super.key, required this.api, required this.trip, this.launch});

  final Api api;
  final TripDetail trip;

  /// Opens a payment app; replaced in tests.
  final Future<bool> Function(Uri)? launch;

  @override
  State<AfterScreen> createState() => _AfterScreenState();
}

class _AfterScreenState extends State<AfterScreen> {
  late TripDetail _trip = widget.trip;
  final Map<String, int> _stars = {};
  final Map<String, Set<String>> _tags = {};
  Set<String>? _favorites;
  bool _busy = false;
  String? _notice;

  bool get _passenger => _trip.role == TripRole.passenger;

  List<Participant> get _others => _passenger ? [_trip.driver] : _trip.passengers;

  @override
  void initState() {
    super.initState();
    _loadFavorites();
  }

  Future<void> _loadFavorites() async {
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
    } catch (error) {
      if (!mounted) return;
      setState(() => on ? favorites.remove(id) : favorites.add(id));
      _say(failureText(error));
    }
  }

  void _say(String text) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));

  /// Sends every person given stars, then reads the trip again so each shows
  /// as rated; a failure leaves the rest to be sent again.
  Future<void> _send() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      for (final person in _others) {
        final stars = _stars[person.id];
        if (stars == null || !person.canRate) continue;
        await widget.api.rate(_trip.id,
            rateeId: person.id, stars: stars, tags: [...?_tags[person.id]]);
      }
    } catch (error) {
      if (mounted) _say(failureText(error));
    }
    try {
      final trip = await widget.api.trip(_trip.id);
      if (mounted) {
        setState(() {
          _trip = trip;
          _stars.clear();
        });
      }
    } catch (error) {
      if (mounted) _say(failureText(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _again(String bookingId) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final result = await widget.api.again(bookingId);
      _notice = result.asking
          ? 'Ζητήθηκε από τον οδηγό'
          : 'Δεν υπάρχει επόμενη διαδρομή με ελεύθερη θέση';
    } catch (error) {
      _notice = failureText(error);
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _pay(Participant driver, {required bool iris}) async {
    if (iris) {
      await Clipboard.setData(ClipboardData(text: driver.irisPhone!));
      if (mounted) _say('Αντιγράφηκε το ${driver.irisPhone}. Άνοιξε την τράπεζά σου.');
      return;
    }
    final launch = widget.launch ??
        (uri) => launchUrl(uri, mode: LaunchMode.externalApplication);
    final opened = await launch(Uri.https('revolut.me', '/${driver.revolutTag}'));
    if (!opened && mounted) _say('Δεν άνοιξε το Revolut');
  }

  @override
  Widget build(BuildContext context) {
    final r = Road.of(context);
    final canSend = _others.any((p) => p.canRate && _stars[p.id] != null);
    final bookingId = _trip.bookingId;
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
                children: [
                  RoadSign(
                    place: _trip.destinationLabel,
                    flat: true,
                    leading: IconButton(
                      tooltip: 'Πίσω',
                      onPressed: () => Navigator.maybePop(context),
                      icon: const RoadIcon('ArrowLeft', color: Colors.white, size: 24),
                    ),
                  ),
                  const SizedBox(height: 12),
                  _passenger ? _myShare(r) : _theirShares(r),
                  for (final person in _others) ..._rating(r, person),
                  if (_passenger && bookingId != null) ...[
                    RoadRow(
                      icon: 'Repeat',
                      title: 'Ξανά την επόμενη φορά',
                      sub: _notice,
                      onTap: _busy ? null : () => _again(bookingId),
                    ),
                  ],
                ],
              ),
            ),
            RoadFooter(children: [
              for (final person in _others.take(1))
                TextButton.icon(
                  onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) =>
                        UserProfileScreen(api: widget.api, userId: person.id, name: person.name),
                  )),
                  icon: const RoadIcon('Lock', size: 20),
                  label: const Text('Κάτι με έκανε να νιώσω άβολα'),
                ),
              const SizedBox(height: 8),
              RoadButton('Στείλε', busy: _busy, onPressed: canSend ? _send : null),
            ]),
          ],
        ),
      ),
    );
  }

  Widget _card(Road r, List<Widget> children) => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          border: Border.all(color: r.line),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
      );

  static const _big = TextStyle(fontFamily: Road.condensed, fontSize: 32, fontWeight: FontWeight.w700);

  Widget _myShare(Road r) {
    final perSeat = _trip.finalPriceEur;
    if (perSeat == null) return const SizedBox.shrink();
    // The server bills per seat, and only our own row carries a bill here.
    final mine = _trip.passengers.where((p) => p.finalPriceEur != null).firstOrNull;
    final booked = mine?.seats ?? 1;
    final share = perSeat * booked;
    final ceiling = _trip.priceEur * booked;
    final seats = _trip.paidSeats;
    final driver = _trip.driver;
    return _card(r, [
      Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Το μερίδιό σου', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                if (seats != null)
                  Text(seats == 1 ? 'Ένας επιβάτης' : 'Ήσασταν $seats επιβάτες',
                      style: TextStyle(color: r.text2, fontSize: 15)),
              ],
            ),
          ),
          if (ceiling > share) ...[
            Text(euro(ceiling),
                style: TextStyle(
                    color: r.text2, fontSize: 20, decoration: TextDecoration.lineThrough)),
            const SizedBox(width: 8),
          ],
          Text(share == 0 ? 'Δωρεάν' : euro(share), style: _big),
        ],
      ),
      if (share > 0 || ceiling == 0) ...[
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (driver.irisPhone != null)
              RoadChip('IRIS', on: false, onTap: () => _pay(driver, iris: true)),
            if (driver.revolutTag != null)
              RoadChip('Revolut', on: false, onTap: () => _pay(driver, iris: false)),
            RoadChip('Μετρητά', on: false, onTap: () => _say('Στο χέρι, όταν κατέβεις.')),
          ],
        ),
      ],
    ]);
  }

  Widget _theirShares(Road r) {
    final paying = [for (final p in _trip.passengers) if (p.finalPriceEur != null) p];
    if (paying.isEmpty) return const SizedBox.shrink();
    return _card(r, [
      for (final p in paying)
        Row(
          children: [
            Expanded(child: Text(p.name, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700))),
            Text(euro(p.finalPriceEur! * (p.seats ?? 1)), style: _big),
          ],
        ),
    ]);
  }

  List<Widget> _rating(Road r, Participant person) {
    if (!person.canRate && !person.rated) return const [];
    final chosen = _stars[person.id] ?? 0;
    return [
      const SizedBox(height: 20),
      Text('Πώς ήταν;', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
      Text(person.name, style: TextStyle(color: r.text2, fontSize: 16)),
      if (person.rated)
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 8),
          child: Text('Βαθμολογήθηκε'),
        )
      else ...[
        Wrap(
          children: [
            for (var n = 1; n <= 5; n++)
              IconButton(
                key: Key('star-${person.id}-$n'),
                tooltip: n == 1 ? '1 στα 5' : '$n στα 5',
                iconSize: 40,
                icon: Icon(n <= chosen ? Icons.star_rounded : Icons.star_border_rounded),
                color: n <= chosen ? r.link : r.text2,
                onPressed: _busy ? null : () => setState(() => _stars[person.id] = n),
              ),
          ],
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final tag in _passenger ? _passengerTags : _driverTags)
              RoadChip(
                tag,
                on: _tags[person.id]?.contains(tag) ?? false,
                onTap: () => setState(() {
                  final picked = _tags.putIfAbsent(person.id, () => {});
                  picked.contains(tag) ? picked.remove(tag) : picked.add(tag);
                }),
              ),
          ],
        ),
      ],
      if (_favorites != null)
        SwitchRow(
          key: Key('favorite-${person.id}'),
          icon: 'Heart',
          title: 'Κράτα στους αγαπημένους',
          value: _favorites!.contains(person.id),
          onChanged: (on) => _setFavorite(person.id, on),
        ),
    ];
  }
}
