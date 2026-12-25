import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../core/athens_time.dart';
import '../data/api.dart';
import '../data/models.dart';
import 'drive_screen.dart';
import 'messages.dart';
import 'publish_screen.dart';
import 'road/tokens.dart';
import 'road/widgets.dart';
import 'voice/voice_bar.dart';

const List<String> _dayNames = ['Δευ', 'Τρί', 'Τετ', 'Πέμ', 'Παρ', 'Σάβ', 'Κυρ'];

const List<String> _longDays = [
  'Δευτέρα', 'Τρίτη', 'Τετάρτη', 'Πέμπτη', 'Παρασκευή', 'Σάββατο', 'Κυριακή',
];

const List<String> _months = [
  'Ιανουαρίου', 'Φεβρουαρίου', 'Μαρτίου', 'Απριλίου', 'Μαΐου', 'Ιουνίου',
  'Ιουλίου', 'Αυγούστου', 'Σεπτεμβρίου', 'Οκτωβρίου', 'Νοεμβρίου', 'Δεκεμβρίου',
];

String _longDate(DateTime d) =>
    '${_longDays[d.weekday - 1]} ${d.day} ${_months[d.month - 1]}';

/// The routes the caller published, each with the nudge switch and the way to
/// retire it.
class MyRoutesScreen extends StatefulWidget {
  const MyRoutesScreen({super.key, required this.api, this.share});

  final Api api;

  /// Hands a link to the system's share sheet; tests stand in for it.
  final Future<void> Function(String text)? share;

  @override
  State<MyRoutesScreen> createState() => _MyRoutesScreenState();
}

class _MyRoutesScreenState extends State<MyRoutesScreen> {
  List<MyRoute> _routes = const [];
  final Set<String> _nudging = {};
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final routes = await widget.api.myRoutes();
      if (!mounted) return;
      setState(() {
        _routes = routes;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = failureText(error);
        _loading = false;
      });
    }
  }

  Future<void> _setNudge(MyRoute route, bool on) async {
    final index = _routes.indexWhere((r) => r.id == route.id);
    if (index < 0 || _nudging.contains(route.id)) return;
    final before = route.nudgeWhenLeaving;
    setState(() {
      _nudging.add(route.id);
      _routes = [
        for (final r in _routes) r.id == route.id ? r.withNudge(on) : r,
      ];
    });
    try {
      await widget.api.setNudge(route.id, on);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _routes = [
          for (final r in _routes) r.id == route.id ? r.withNudge(before) : r,
        ];
      });
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(failureText(error))));
    } finally {
      if (mounted) setState(() => _nudging.remove(route.id));
    }
  }

  Future<void> _retire(MyRoute route) async {
    final kept = route.keptTrips;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Απόσυρση διαδρομής;'),
        content: Text(
          kept > 0
              ? 'Η διαδρομή δεν θα προσφέρεται πια και τα άδεια δρομολόγιά της '
                    'ακυρώνονται. Μένουν $kept με επιβάτες: ακύρωσέ τα από το '
                    'καθένα αν χρειάζεται, για να ειδοποιηθούν.'
              : 'Η διαδρομή δεν θα προσφέρεται πια και τα προγραμματισμένα '
                    'δρομολόγιά της ακυρώνονται.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Άκυρο'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Απόσυρση'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await widget.api.retireRoute(route.id);
      if (!mounted) return;
      await _load();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(failureText(error))));
    }
  }

  Future<void> _new() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => PublishScreen(api: widget.api)),
    );
    if (mounted) await _load();
  }

  Future<void> _send(MyRoute route) async {
    try {
      final url = await widget.api.shareRoute(route.id);
      final share = widget.share ??
          (text) async {
            await SharePlus.instance.share(ShareParams(text: text));
          };
      await share(url);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(failureText(error))));
    }
  }

  Future<void> _edit(MyRoute route) async {
    final origin = Place(
      id: 'route-${route.id}-origin',
      name: route.originLabel,
      area: '',
      lat: route.origin.lat,
      lon: route.origin.lon,
      kind: 'place',
    );
    final destination = Place(
      id: 'route-${route.id}-destination',
      name: route.destinationLabel,
      area: '',
      lat: route.destination.lat,
      lon: route.destination.lon,
      kind: 'place',
    );
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PublishScreen(
          api: widget.api,
          initialOrigin: origin,
          initialDestination: destination,
          editingRouteId: route.id,
          initialSeats: route.seats,
          initialWeekdays: route.weekdays,
          initialOneoffDate: route.oneoffDate,
          initialDepartEarliest: route.departEarliest,
          initialDepartLatest: route.departLatest,
          initialVia: route.via,
          initialLuggage: route.luggageItems,
          keep: route.terms,
        ),
      ),
    );
    if (mounted) await _load();
  }

  /// «Δευτέρα έως Παρασκευή», «Παρασκευή 8 Ιανουαρίου».
  String _when(MyRoute route) {
    final days = [
      for (final d in route.weekdays)
        if (d >= 1 && d <= 7) d,
    ]..sort();
    if (days.join() == '1234567') return 'Κάθε μέρα';
    if (days.join() == '12345') return 'Δευτέρα έως Παρασκευή';
    if (days.isNotEmpty) return days.map((d) => _dayNames[d - 1]).join(', ');
    final date = DateTime.tryParse(route.oneoffDate ?? '');
    return date == null ? '' : _longDate(date);
  }

  /// «Αύριο: Μαρία, μένουν 2 θέσεις».
  String? _nextLine(MyRoute route) {
    final next = route.next;
    if (next == null) return null;
    final seats = next.seatsFree == 1 ? 'θέση' : 'θέσεις';
    if (next.passengers.isEmpty) return 'Κανείς ακόμα, ${next.seatsFree} $seats';
    final at = athensOf(next.departsAt);
    final now = athensNow();
    final days = DateTime.utc(at.year, at.month, at.day)
        .difference(DateTime.utc(now.year, now.month, now.day))
        .inDays;
    final day = switch (days) { 0 => 'Σήμερα', 1 => 'Αύριο', _ => _longDate(at) };
    final left = next.seatsFree == 0
        ? 'γεμάτο'
        : '${next.seatsFree == 1 ? 'μένει' : 'μένουν'} ${next.seatsFree} $seats';
    return '$day: ${next.passengers.join(', ')}, $left';
  }

  String _opened(int opens) => switch (opens) {
        0 => 'Τον σύνδεσμο δεν τον άνοιξε κανείς ακόμα',
        1 => 'Τον σύνδεσμο τον άνοιξαν 1 φορά',
        _ => 'Τον σύνδεσμο τον άνοιξαν $opens φορές',
      };

  /// The route leaving today, which «Ξεκινάω τώρα» drives.
  MyRoute? get _today {
    MyRoute? first;
    for (final route in _routes) {
      final next = route.next;
      if (next == null) continue;
      final now = athensNow();
      final at = athensOf(next.departsAt);
      if (at.year != now.year || at.month != now.month || at.day != now.day) continue;
      if (first == null || next.departsAt.isBefore(first.next!.departsAt)) first = route;
    }
    return first;
  }

  @override
  Widget build(BuildContext context) {
    final r = Road.of(context);
    final today = _today;
    return Scaffold(
      bottomNavigationBar: voiceBar(context, widget.api,
          left: 'Αύριο δεν πάω', right: 'Φεύγω τώρα'),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
              child: RoadHead(
                'Οι αγγελίες μου',
                trailing: IconButton(
                  tooltip: 'Νέα διαδρομή',
                  style: IconButton.styleFrom(backgroundColor: r.fill),
                  onPressed: _new,
                  icon: const RoadIcon('Plus'),
                ),
              ),
            ),
            Expanded(
              child: _loading
                  ? const Center(child: Text('Φόρτωση…'))
                  : _error != null
                      ? ListView(
                          padding: const EdgeInsets.all(20),
                          children: [
                            Text(_error!, style: TextStyle(color: r.bad)),
                            const SizedBox(height: 12),
                            RoadButton('Δοκίμασε ξανά',
                                kind: RoadButtonKind.quiet, onPressed: _load),
                          ],
                        )
                      : _routes.isEmpty
                          ? const Padding(
                              padding: EdgeInsets.fromLTRB(24, 32, 24, 24),
                              child: Text('Δεν έχεις δημοσιεύσει διαδρομές',
                                  textAlign: TextAlign.center),
                            )
                          : ListView(
                              padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
                              children: [for (final route in _routes) _card(r, route)],
                            ),
            ),
            if (today != null)
              RoadFooter(children: [
                RoadButton(
                  'Ξεκινάω τώρα',
                  onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) => DriveScreen(
                      api: widget.api,
                      tripId: today.next!.occurrenceId,
                      destination: today.destinationLabel,
                      departs: today.next!.departsAt,
                    ),
                  )),
                ),
              ]),
          ],
        ),
      ),
    );
  }

  Widget _card(Road r, MyRoute route) {
    final next = _nextLine(route);
    Widget chip(String icon, String label, VoidCallback onPressed) => TextButton.icon(
          style: TextButton.styleFrom(
            backgroundColor: r.fill,
            foregroundColor: r.ink,
            minimumSize: const Size(0, 44),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
          onPressed: onPressed,
          icon: RoadIcon(icon, size: 18, color: r.ink),
          label: Text(label),
        );
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        border: Border.all(color: r.line),
        borderRadius: BorderRadius.circular(16),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          RoadSign(place: route.destinationLabel, right: route.departEarliest, square: true),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(_when(route),
                    style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
                Text('Από ${route.originLabel}', style: TextStyle(color: r.text2)),
                if (next != null) Text(next, style: TextStyle(color: r.text2)),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    chip('Share2', 'Στείλε', () => _send(route)),
                    chip('Pencil', 'Άλλαξε', () => _edit(route)),
                    TextButton(
                      style: TextButton.styleFrom(
                          foregroundColor: r.bad, minimumSize: const Size(0, 44)),
                      onPressed: () => _retire(route),
                      child: const Text('Απόσυρση'),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(_opened(route.linkOpens), style: TextStyle(color: r.text2, fontSize: 15)),
                RoadRow(
                  title: 'Πες μου όταν κάποιος στον δρόμο μου περιμένει',
                  divider: false,
                  trailing: Switch(
                    value: route.nudgeWhenLeaving,
                    onChanged: _nudging.contains(route.id) ? null : (on) => _setNudge(route, on),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
