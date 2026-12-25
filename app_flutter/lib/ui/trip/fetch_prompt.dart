import 'package:flutter/material.dart';

import '../../data/api.dart';
import '../../data/models.dart';
import '../road/widgets.dart';
import 'common.dart';
import 'fetch.dart';

/// On «Οδηγώ»: a passenger who is short of their point, offered as one row.
class FetchPrompt extends StatefulWidget {
  const FetchPrompt({
    super.key,
    required this.api,
    required this.tripId,
    this.version,
  });

  final Api api;
  final String tripId;

  /// A new value reads the trip again.
  final Object? version;

  @override
  State<FetchPrompt> createState() => _FetchPromptState();
}

class _FetchPromptState extends State<FetchPrompt> {
  Participant? _short;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(FetchPrompt oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.version != widget.version) _load();
  }

  Future<void> _load() async {
    try {
      final trip = await widget.api.trip(widget.tripId);
      if (mounted) {
        setState(() => _short = trip.passengers.where(canFetch).firstOrNull);
      }
    } catch (_) {
      // Driving goes on without the offer.
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = _short;
    if (p == null) return const SizedBox.shrink();
    final name = firstName(p.name);
    return RoadRow(
      icon: 'Navigation',
      title: p.comeToYou
          ? '$name σε περιμένει εκεί'
          : '$name είναι ${p.toPointM} μέτρα από το σημείο',
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) =>
              FetchScreen(api: widget.api, tripId: widget.tripId, passenger: p),
        ),
      ),
    );
  }
}
