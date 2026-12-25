import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/athens_time.dart';
import '../../data/api.dart';
import '../circle/onion_screen.dart';
import '../messages.dart';
import '../road/tokens.dart';
import '../road/widgets.dart';

Future<bool> _dial(Uri uri) => launchUrl(uri);

enum _Step { first, talked, code }

/// «Ο οδηγός απαντά»: talk first, then decide. The guest reads out four digits
/// on the call and the driver types them in.
class GuestReqScreen extends StatefulWidget {
  const GuestReqScreen({
    super.key,
    required this.api,
    this.poll = const Duration(seconds: 10),
    this.dial = _dial,
  });

  final Api api;
  final Duration poll;
  final Future<bool> Function(Uri) dial;

  @override
  State<GuestReqScreen> createState() => _GuestReqScreenState();
}

class _GuestReqScreenState extends State<GuestReqScreen> {
  final _code = TextEditingController();
  Timer? _timer;
  List<GuestRequest> _requests = const [];

  /// The request the step and the phone belong to.
  String? _open;
  _Step _step = _Step.first;
  String? _phone;
  String? _note;
  bool _busy = false;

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
    _code.dispose();
    super.dispose();
  }

  /// The one being talked to stays on screen while it is still waiting.
  GuestRequest? get _current =>
      _requests.where((r) => r.id == _open).firstOrNull ??
      _requests.firstOrNull;

  Future<void> _read() async {
    try {
      final list = await widget.api.pendingGuestRequests();
      if (!mounted) return;
      setState(() {
        _requests = list;
        if (_current?.id != _open) _reset(_current?.id);
      });
    } catch (e) {
      if (mounted && _requests.isEmpty) setState(() => _note = failureText(e));
    }
  }

  void _reset(String? id) {
    _open = id;
    _step = _Step.first;
    _phone = null;
    _code.clear();
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _note = null;
    });
    try {
      await action();
    } catch (e) {
      final code = e is ApiException ? e.code : '';
      _note = switch (code) {
        'guest_code' => 'Ο κωδικός δεν είναι σωστός',
        'guest_locked' => 'Πολλοί λάθος κωδικοί. Το αίτημα έκλεισε.',
        'guest_no_departure' ||
        'no_seats' => 'Δεν χωράει σε καμία διαδρομή σου τώρα.',
        _ => failureText(e),
      };
      if (code == 'guest_locked' || code == 'not_found') _open = null;
    }
    if (mounted) setState(() => _busy = false);
    await _read();
  }

  Future<void> _talk(GuestRequest g) => _run(() async {
    _open = g.id;
    final phone = await widget.api.revealGuest(g.id);
    // Gone, or another one is on screen by now: nobody is dialled.
    if (!mounted || _open != g.id) return;
    _phone = phone;
    _step = _Step.talked;
    await _call();
  });

  Future<void> _call() async {
    try {
      await widget.dial(Uri(scheme: 'tel', path: _phone));
    } catch (_) {
      // No dialler: the number is on the screen.
    }
  }

  Future<void> _decline(GuestRequest g) => _run(() async {
    await widget.api.declineGuest(g.id);
    _open = null;
  });

  Future<void> _accept(GuestRequest g) => _run(() async {
    await widget.api.acceptGuest(g.id, _code.text);
    _open = null;
    _note = 'Κλείστηκε: ${g.name}';
  });

  @override
  Widget build(BuildContext context) {
    final g = _current;
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
          child: g == null ? _empty() : _question(context, g),
        ),
      ),
    );
  }

  Widget _empty() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const RoadHead('Ο οδηγός απαντά'),
      Expanded(
        child: Center(
          child: Text(
            _note ?? 'Κανένα αίτημα τώρα',
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 22),
          ),
        ),
      ),
    ],
  );

  Widget _question(BuildContext context, GuestRequest g) {
    final r = Road.of(context);
    final amount = g.amount;
    // Everything scrolls, and the buttons sit at the bottom while there is
    // room: large text on a small phone must not push them off.
    return CustomScrollView(
      slivers: [
        SliverList.list(
          children: [
            RoadHead(
              _step == _Step.first ? 'Παίρνεις τον επισκέπτη;' : 'Τι είπατε;',
              trailing: g.expiresAt == null
                  ? null
                  : Text(
                      'έως ${athensHm(g.expiresAt!)}',
                      style: TextStyle(
                        color: r.link,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
            ),
            Card(
              color: r.fill,
              elevation: 0,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  children: [
                    Row(
                      children: [
                        CircleAvatar(
                          radius: 24,
                          backgroundColor: r.blueSoft,
                          foregroundColor: r.link,
                          child: Text(g.name.characters.take(1).toString()),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Επισκέπτης ${g.name}',
                                style: const TextStyle(
                                  fontSize: 19,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              Text(
                                'Χωρίς λογαριασμό και κριτικές',
                                style: TextStyle(color: r.text2),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    RoadRow(
                      icon: 'MapPin',
                      title: g.stop,
                      sub: g.seats > 1
                          ? '${g.destination} · ${g.seats} άτομα'
                          : g.destination,
                      trailing: g.depart == null
                          ? null
                          : _fitted(athensHm(g.depart!)),
                    ),
                    if (amount != null)
                      RoadRow(
                        icon: 'Coins',
                        title: 'Συνεισφορά',
                        trailing: _fitted(
                          amount == 0 ? 'δωρεάν' : 'έως ${_euros(amount)}',
                        ),
                      ),
                  ],
                ),
              ),
            ),
            TextButton.icon(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => OnionScreen(api: widget.api),
                ),
              ),
              icon: RoadIcon('Eye', color: r.link),
              label: const Text('Ποιοι με βρίσκουν'),
            ),
            if (_phone != null)
              TextButton.icon(
                onPressed: _call,
                icon: RoadIcon('Phone', color: r.link),
                label: Text(_phone!, style: _figure),
              ),
            if (_step == _Step.code)
              TextField(
                controller: _code,
                autofocus: true,
                keyboardType: TextInputType.number,
                textAlign: TextAlign.center,
                maxLength: 4,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                style: const TextStyle(fontSize: 32, letterSpacing: 12),
                decoration: const InputDecoration(
                  labelText: 'Κωδικός για τον οδηγό',
                ),
                onChanged: (_) => setState(() {}),
              ),
            if (_note != null)
              Semantics(
                liveRegion: true,
                child: Text(_note!, style: TextStyle(color: r.bad)),
              ),
          ],
        ),
        SliverFillRemaining(
          hasScrollBody: false,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.end,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: _buttons(g),
          ),
        ),
      ],
    );
  }

  List<Widget> _buttons(GuestRequest g) => _step == _Step.first
      ? [
          RoadButton(
            'Μίλα του πρώτα',
            icon: 'Phone',
            busy: _busy,
            onPressed: () => _talk(g),
          ),
          const SizedBox(height: 8),
          RoadButton(
            'Δεν μπορώ',
            kind: RoadButtonKind.quiet,
            busy: _busy,
            onPressed: () => _decline(g),
          ),
        ]
      : [
          RoadButton(
            'Τον παίρνω',
            busy: _busy,
            onPressed: _step == _Step.talked
                ? () => setState(() => _step = _Step.code)
                : (_code.text.length == 4 ? () => _accept(g) : null),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: RoadButton(
                  'Δεν το σήκωσε',
                  kind: RoadButtonKind.quiet,
                  busy: _busy,
                  onPressed: () => setState(() {
                    _step = _Step.first;
                    _code.clear();
                  }),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: RoadButton(
                  'Δεν κανονίσαμε',
                  kind: RoadButtonKind.quiet,
                  busy: _busy,
                  onPressed: () => _decline(g),
                ),
              ),
            ],
          ),
        ];
}

/// The figure at the end of a row, shrunk rather than pushing the words out.
Widget _fitted(String text) => ConstrainedBox(
  constraints: const BoxConstraints(maxWidth: 96),
  child: FittedBox(
    fit: BoxFit.scaleDown,
    child: Text(text, style: _figure),
  ),
);

const _figure = TextStyle(
  fontFamily: Road.condensed,
  fontSize: 20,
  fontWeight: FontWeight.w700,
);

String _euros(double v) =>
    '${v.toStringAsFixed(v == v.roundToDouble() ? 0 : 2).replaceAll('.', ',')} €';
