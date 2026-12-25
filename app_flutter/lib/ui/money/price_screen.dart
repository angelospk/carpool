import 'package:flutter/material.dart';

import '../../data/api.dart';
import '../options_screen.dart' show euro;
import '../road/tokens.dart';
import '../road/widgets.dart';

/// The words of the offer's price row.
String priceLine(PriceChoice choice, TripCost? cost) => switch (choice.mode) {
      PriceMode.formula => cost == null
          ? 'Βγαίνει στο τέλος'
          : 'Βγαίνει στο τέλος. Με έναν επιβάτη, ${euro(cost.share(1))}',
      PriceMode.own => 'Έως ${euro(choice.own!)}, δική σου τιμή',
      PriceMode.contribution => 'Αποφασίζουν στο τέλος',
      PriceMode.free => 'Δωρεάν για όλους',
    };

/// How much each one puts in. Pops the [PriceChoice], or nothing on back.
class PriceScreen extends StatefulWidget {
  const PriceScreen({super.key, required this.choice, this.cost});

  final PriceChoice choice;

  /// What the drive costs in this car, when both ends are known.
  final TripCost? cost;

  @override
  State<PriceScreen> createState() => _PriceScreenState();
}

class _PriceScreenState extends State<PriceScreen> {
  late PriceMode _mode = widget.choice.mode;
  late double? _own = widget.choice.own;
  int _passengers = 2;

  TripCost? get _cost => widget.cost;

  /// The most a driver's own figure can be: the share with one passenger.
  double? get _ceiling {
    final share = _cost?.share(1);
    return share == null || share < 0.5 ? null : share;
  }

  double get _ownValue => (_own ?? _ceiling ?? 0.5).clamp(0.5, _ceiling ?? 200);

  PriceChoice get _choice => PriceChoice(_mode, own: _mode == PriceMode.own ? _ownValue : null);

  @override
  Widget build(BuildContext context) {
    final r = Road.of(context);
    final cost = _cost;
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
                children: [
                  const RoadHead('Πόσο βάζει ο καθένας;'),
                  if (cost != null) ...[
                    const SizedBox(height: 12),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        const Expanded(
                            child: Text('Η διαδρομή κοστίζει',
                                style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700))),
                        Text(euro(cost.total / 100),
                            style: const TextStyle(
                                fontFamily: Road.condensed, fontSize: 32, fontWeight: FontWeight.w700)),
                      ],
                    ),
                    Text(
                        cost.tollCents > 0
                            ? 'Καύσιμα ${euro(cost.fuelCents / 100)}, διόδια ${euro(cost.tollCents / 100)}'
                            : 'Καύσιμα ${euro(cost.fuelCents / 100)}',
                        style: TextStyle(color: r.text2, fontSize: 15)),
                    const SizedBox(height: 14),
                    _bar(r, cost),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        const Expanded(
                            child: Text('Επιβάτες', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700))),
                        SegmentedButton<int>(
                          segments: const [
                            ButtonSegment(value: 1, label: Text('1')),
                            ButtonSegment(value: 2, label: Text('2')),
                            ButtonSegment(value: 3, label: Text('3')),
                          ],
                          selected: {_passengers},
                          showSelectedIcon: false,
                          onSelectionChanged: (v) => setState(() => _passengers = v.first),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 6),
                  RadioGroup<PriceMode>(
                    groupValue: _mode,
                    onChanged: (mode) => setState(() => _mode = mode!),
                    child: Column(
                      children: [
                        const RadioListTile(
                            value: PriceMode.formula,
                            title: Text('Προτεινόμενο'),
                            subtitle: Text('Μοιράζεται ίσα, και σε σένα')),
                        RadioListTile(
                          value: PriceMode.own,
                          title: const Text('Δικό μου, πιο χαμηλό'),
                          subtitle: _mode == PriceMode.own || _own != null
                              ? Text('Έως ${euro(_ownValue)} ο καθένας')
                              : null,
                          // Without the cost there is nothing to stay under.
                          enabled: _ceiling != null || _own != null,
                        ),
                        if (_mode == PriceMode.own && (_ceiling ?? 0) > 1)
                          Slider(
                            value: _ownValue,
                            min: 0.5,
                            max: _ceiling!,
                            divisions: ((_ceiling! - 0.5) * 2).round(),
                            label: euro(_ownValue),
                            semanticFormatterCallback: euro,
                            onChanged: (v) => setState(() => _own = v),
                          ),
                        const RadioListTile(
                            value: PriceMode.contribution,
                            title: Text('Ό,τι θέλει ο καθένας'),
                            subtitle: Text('Βλέπει το κόστος και αποφασίζει στο τέλος')),
                        const RadioListTile(value: PriceMode.free, title: Text('Δωρεάν')),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            RoadFooter(children: [
              Text('Πάνω από το κόστος δεν γίνεται',
                  textAlign: TextAlign.center, style: TextStyle(color: r.text2, fontSize: 15)),
              const SizedBox(height: 10),
              RoadButton('Έτοιμο', onPressed: () => Navigator.pop(context, _choice)),
            ]),
          ],
        ),
      ),
    );
  }

  /// The cost cut between the driver and the passengers.
  Widget _bar(Road r, TripCost cost) {
    final share = switch (_mode) {
      PriceMode.free => 0.0,
      PriceMode.own => _ownValue < cost.share(_passengers) ? _ownValue : cost.share(_passengers),
      _ => cost.share(_passengers),
    };
    final unknown = _mode == PriceMode.contribution;
    final total = cost.total / 100;
    final shown = _mode == PriceMode.free ? 0 : _passengers;
    final mine = total - shown * share;
    Widget part(String who, String money, double weight, Color bg, Color fg) => Expanded(
          flex: (weight * 100).round().clamp(1, 1000000),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            child: DecoratedBox(
              decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(12)),
              child: SizedBox(
                height: 80,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(who, maxLines: 1, style: TextStyle(color: fg, fontSize: 14)),
                    Text(money,
                        maxLines: 1,
                        style: TextStyle(
                            color: fg,
                            fontFamily: Road.condensed,
                            fontSize: 22,
                            fontWeight: FontWeight.w700)),
                  ],
                ),
              ),
            ),
          ),
        );
    return Row(
      children: [
        part('Εσύ', unknown ? '?' : euro(mine), mine, r.fill, r.ink),
        for (var i = 0; i < shown; i++)
          part('Επιβάτης', unknown ? '?' : euro(share), share, unknown ? r.blueSoft : r.blue,
              unknown ? r.ink : Colors.white),
      ],
    );
  }
}
