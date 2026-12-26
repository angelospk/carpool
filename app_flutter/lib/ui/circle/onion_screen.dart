import 'package:flutter/material.dart';

import '../../data/api.dart';
import '../../data/models.dart';
import '../guide/guide_screen.dart';
import '../messages.dart';
import '../road/tokens.dart';
import '../road/widgets.dart';
import 'onion.dart';

/// Which circle a ride's row is about.
enum CircleRole { driver, passenger }

/// «Με ποιους ταξιδεύω;». Without [ride] it edits the profile. With it, it
/// edits one search or route and pops what differs from the profile.
class OnionScreen extends StatefulWidget {
  const OnionScreen({
    super.key,
    required this.api,
    this.ride,
    this.role = CircleRole.passenger,
  });

  final Api api;
  final RideVisibility? ride;
  final CircleRole role;

  @override
  State<OnionScreen> createState() => _OnionScreenState();
}

const _subs = [
  'Όσους κράτησες μετά από ταξίδι',
  'Μαζί με τους αγαπημένους',
  'Όποιος έχει επαληθευμένο λογαριασμό',
];

class _OnionScreenState extends State<OnionScreen> {
  Privacy? _saved;
  Me? _me;
  String? _error;
  bool _busy = false;

  /// 0 is who finds me, 1 is whom I find.
  int _side = 0;
  List<int> _layers = [3, 3];
  bool _split = false;
  bool _verified = false;
  bool _women = false;
  bool _nb = false;
  bool _allies = false;

  bool get _forRide => widget.ride != null;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final privacy = await widget.api.privacy();
      final me = await widget.api.me();
      if (!mounted) return;
      final ride = widget.ride;
      setState(() {
        _saved = privacy;
        _me = me;
        _side = widget.role == CircleRole.driver ? 0 : 1;
        _layers = [privacy.seenLayer, privacy.findLayer];
        if (ride?.layer != null) _layers[_side] = ride!.layer!;
        _split = !_forRide && privacy.seenLayer != privacy.findLayer;
        if (!_forRide && !_split) _side = 0;
        _verified = ride?.verifiedOnly ?? privacy.verifiedOnly;
        _women = ride?.womenOnly ?? me.womenOnly;
        _nb = me.womenOnlyNB;
        _allies = ride?.alliesOnly ?? privacy.alliesOnly;
      });
    } catch (error) {
      if (mounted) setState(() => _error = failureText(error));
    }
  }

  void _pick(int layer) => setState(() {
        if (_forRide || _split) {
          _layers[_side] = layer;
        } else {
          _layers = [layer, layer];
        }
      });

  /// Women-only needs a declared gender; asked the first time only.
  Future<void> _toggleWomen(bool on) async {
    var me = _me!;
    if (on && (me.gender ?? '').isEmpty) {
      final gender = await showDialog<String>(
        context: context,
        builder: (context) => SimpleDialog(
          title: const Text(
              'Προαιρετικό. Δεν το βλέπει κανείς άλλος· χρειάζεται μόνο για το «Μόνο γυναίκες».',
              style: TextStyle(fontSize: 17)),
          children: [
            for (final (value, label) in const [
              ('female', 'Γυναίκα'),
              ('male', 'Άνδρας'),
              ('non_binary', 'Non-binary'),
              ('other', 'Άλλο'),
            ])
              SimpleDialogOption(
                onPressed: () => Navigator.pop(context, value),
                child: Text(label, style: const TextStyle(fontSize: 17)),
              ),
          ],
        ),
      );
      if (gender == null || !mounted) return;
      try {
        me = await widget.api.updateProfile({'gender': gender});
      } catch (error) {
        if (mounted) setState(() => _error = failureText(error));
        return;
      }
      if (!mounted) return;
      setState(() => _me = me);
      if (gender != 'female' && gender != 'non_binary') return;
    }
    setState(() {
      _women = on;
      // A non-binary person travels in such a car only by saying so.
      if (on && me.gender == 'non_binary') _nb = true;
    });
  }

  Future<void> _done() async {
    final saved = _saved!;
    final me = _me!;
    if (_forRide) {
      final base = _side == 0 ? saved.seenLayer : saved.findLayer;
      Navigator.pop(
        context,
        RideVisibility(
          layer: _layers[_side] == base ? null : _layers[_side],
          verifiedOnly: _verified == saved.verifiedOnly ? null : _verified,
          womenOnly: _women == me.womenOnly ? null : _women,
          alliesOnly: _allies == saved.alliesOnly ? null : _allies,
        ),
      );
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (_women != me.womenOnly || _nb != me.womenOnlyNB) {
        await widget.api.updateProfile({'women_only': _women, 'women_only_nb': _nb});
      }
      await widget.api.setPrivacy({
        'seen_layer': _layers[0],
        'find_layer': _layers[1],
        'verified_only': _verified,
        'allies_only': _allies,
      });
      if (mounted) Navigator.pop(context);
    } catch (error) {
      if (mounted) setState(() => _error = failureText(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = Road.of(context);
    final me = _me;
    final layer = _layers[_side];
    // In one search there is nothing to declare on the profile.
    final women = me != null &&
        ((me.gender ?? '').isEmpty
            ? !_forRide
            : me.gender == 'female' ||
                (me.gender == 'non_binary' && (!_forRide || me.womenOnlyNB)));
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(20, 8, 20, 0),
              child: RoadHead('Με ποιους ταξιδεύω;',
                  trailing: HelpButton(GuideChapter.circle, api: widget.api)),
            ),
            Expanded(
              child: _saved == null
                  ? Center(
                      child: _error == null
                          ? const CircularProgressIndicator()
                          : Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(_error!, textAlign: TextAlign.center),
                                TextButton(
                                    onPressed: _load,
                                    child: const Text('Δοκίμασε ξανά')),
                              ],
                            ),
                    )
                  : ListView(
                      padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
                      children: [
                        if (_split) ...[
                          Row(
                            children: [
                              for (final (i, label)
                                  in const ['Με βρίσκουν', 'Βρίσκω'].indexed)
                                Expanded(
                                  child: Padding(
                                    padding: EdgeInsets.only(left: i == 0 ? 0 : 8),
                                    child: RoadChip(label,
                                        on: _side == i,
                                        onTap: () => setState(() => _side = i)),
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 8),
                        ],
                        Center(child: Onion(layer)),
                        const SizedBox(height: 4),
                        for (var k = 0; k < 4; k++)
                          Semantics(
                            inMutuallyExclusiveGroup: true,
                            checked: layer == k + 1,
                            child: InkWell(
                              onTap: () => _pick(k + 1),
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(minHeight: 56),
                                child: Row(
                                  children: [
                                    Container(
                                      width: 24,
                                      height: 24,
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        border: Border.all(
                                          color: layer == k + 1
                                              ? r.blue
                                              : const Color(0xFF7A889D),
                                          width: layer == k + 1 ? 8 : 2,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(layerNames[k],
                                              style: const TextStyle(
                                                  fontWeight: FontWeight.w600,
                                                  fontSize: 17)),
                                          Text(
                                            k < 3
                                                ? _subs[k]
                                                : _side == 0
                                                    ? 'Και επισκέπτες από QR ή σύνδεσμο'
                                                    : 'Οδηγοί επισκέπτες, χωρίς έλεγχο',
                                            style: TextStyle(
                                                color: r.text2, fontSize: 15),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        const SizedBox(height: 16),
                        Text('Μόνο με',
                            style: TextStyle(
                                color: r.text2,
                                fontSize: 15,
                                fontWeight: FontWeight.w700)),
                        SwitchRow(
                          icon: 'BadgeCheck',
                          title: 'Ελεγμένη ταυτότητα',
                          sub: 'Οι δικοί σου περνούν πάντα',
                          value: _verified,
                          onChanged: (on) => setState(() => _verified = on),
                        ),
                        if (women)
                          SwitchRow(
                            icon: 'Shield',
                            title: 'Γυναίκες',
                            sub: 'Όλοι στο αμάξι, όπως το δηλώνουν',
                            value: _women,
                            onChanged: _toggleWomen,
                          ),
                        if (women && _women && !_forRide && me.gender == 'female')
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            child: Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                RoadChip('Μόνο γυναίκες',
                                    on: !_nb,
                                    onTap: () => setState(() => _nb = false)),
                                RoadChip('Και non-binary',
                                    on: _nb,
                                    onTap: () => setState(() => _nb = true)),
                              ],
                            ),
                          ),
                        SwitchRow(
                          icon: 'Heart',
                          title: 'Συμμάχους ΛΟΑΤΚΙ+',
                          sub: 'Κανείς δεν μαθαίνει ότι το άναψες',
                          value: _allies,
                          onChanged: (on) => setState(() {
                            if (on && !_saved!.ally) {
                              _error = 'Πρώτα πες ότι είσαι σύμμαχος, στο «Ταξιδεύω έτσι».';
                            } else {
                              _allies = on;
                              _error = null;
                            }
                          }),
                        ),
                        if (!_forRide)
                          SwitchRow(
                            title: 'Άλλο για όσους βρίσκω εγώ',
                            sub: 'Χωρίζει το ποιος με βρίσκει',
                            value: _split,
                            onChanged: (on) => setState(() {
                              _split = on;
                              if (!on) {
                                _layers = [_layers[0], _layers[0]];
                                _side = 0;
                              }
                            }),
                          ),
                      ],
                    ),
            ),
            if (_saved != null)
              RoadFooter(children: [
                if (_error != null) ...[
                  Text(_error!, style: TextStyle(color: r.bad)),
                  const SizedBox(height: 8),
                ],
                RoadButton('Έτοιμο', onPressed: _done, busy: _busy),
              ]),
          ],
        ),
      ),
    );
  }
}
