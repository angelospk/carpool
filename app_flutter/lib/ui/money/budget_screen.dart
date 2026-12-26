import 'package:flutter/material.dart';

import '../../data/api.dart';
import '../../data/models.dart';
import '../options_screen.dart' show euro;
import '../road/tokens.dart';
import '../road/widgets.dart';

/// The row's words for a budget: «Δίνω ό,τι βγει».
String budgetLine(double? budget) => budget == null
    ? 'Δίνω ό,τι βγει'
    : budget == 0
        ? 'Μόνο δωρεάν'
        : 'Δίνω έως ${euro(budget)}';

/// How much the passenger gives. Pops `(budget: …)`, or nothing on back.
class BudgetScreen extends StatefulWidget {
  const BudgetScreen({super.key, required this.api, this.budget, this.journey});

  final Api api;
  final double? budget;

  /// The search as it stands, to count the cars each choice leaves; no count
  /// without it.
  final JourneyQuery? journey;

  @override
  State<BudgetScreen> createState() => _BudgetScreenState();
}

/// The slider's figure when the choice starts somewhere else.
const double _defaultLimit = 5;

class _BudgetScreenState extends State<BudgetScreen> {
  late int _mode = widget.budget == null ? 0 : (widget.budget == 0 ? 2 : 1);
  late double _limit = (widget.budget ?? 0) > 0 ? widget.budget!.clamp(1, 8) : _defaultLimit;

  /// Every car's ceiling for this search, without any budget.
  List<double>? _prices;

  @override
  void initState() {
    super.initState();
    _count();
  }

  Future<void> _count() async {
    final journey = widget.journey;
    if (journey == null) return;
    try {
      final found = await widget.api.options(journey.withBudget(null));
      if (mounted) {
        setState(() => _prices = [for (final c in found.cars) c.maxPriceEur ?? 0]);
      }
    } catch (_) {
      // No count, the choice still works.
    }
  }

  double? get _budget => switch (_mode) { 0 => null, 1 => _limit, _ => 0 };

  String? get _countLine {
    final prices = _prices;
    if (prices == null || prices.isEmpty) return null;
    final limit = _budget;
    final seen = limit == null ? prices.length : prices.where((p) => p <= limit).length;
    return seen == prices.length
        ? 'Βλέπεις και τις ${prices.length} διαδρομές'
        : 'Βλέπεις $seen από τις ${prices.length} διαδρομές';
  }

  @override
  Widget build(BuildContext context) {
    final r = Road.of(context);
    final count = _countLine;
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
                children: [
                  const RoadHead('Πόσο θέλεις να βάλεις;'),
                  if (count != null)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Semantics(
                        liveRegion: true,
                        child: Text(count,
                            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
                      ),
                    ),
                  RadioGroup<int>(
                    groupValue: _mode,
                    onChanged: (mode) => setState(() => _mode = mode!),
                    child: Column(
                      children: [
                        const RadioListTile(value: 0, title: Text('Ό,τι είναι'), subtitle: Text('Όλες οι διαδρομές')),
                        const RadioListTile(value: 1, title: Text('Έως ένα ποσό')),
                        if (_mode == 1)
                          Row(
                            children: [
                              Expanded(
                                child: Slider(
                                  value: _limit,
                                  min: 1,
                                  max: 8,
                                  divisions: 14,
                                  label: euro(_limit),
                                  semanticFormatterCallback: euro,
                                  onChanged: (v) => setState(() => _limit = v),
                                ),
                              ),
                              Text(euro(_limit),
                                  style: const TextStyle(
                                      fontFamily: Road.condensed, fontSize: 26, fontWeight: FontWeight.w700)),
                            ],
                          ),
                        const RadioListTile(
                            value: 2,
                            title: Text('Μόνο δωρεάν'),
                            subtitle: Text('Και όσες λένε «ό,τι θέλεις»')),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            RoadFooter(children: [
              Text('Μετράμε το πιο μεγάλο που μπορεί να βγει',
                  textAlign: TextAlign.center, style: TextStyle(color: r.text2, fontSize: 15)),
              const SizedBox(height: 10),
              RoadButton('Έτοιμο', onPressed: () => Navigator.pop(context, (budget: _budget))),
            ]),
          ],
        ),
      ),
    );
  }
}
