import 'package:flutter/material.dart';

import '../../core/athens_time.dart';
import '../../data/api.dart';
import '../../data/radar.dart';
import '../circle/onion.dart';
import '../me/page.dart';
import '../road/tokens.dart';
import '../road/widgets.dart';
import '../search_screen.dart';
import 'scene.dart';
import 'watch_screen.dart';
import 'words.dart';

/// «Ραντάρ»: the ride found, and what is being looked for.
class RadarScreen extends StatefulWidget {
  const RadarScreen({super.key, required this.api, this.back = false, this.onRequested, this.refreshTick = 0});

  final Api api;

  /// Whether it was pushed, rather than being a tab.
  final bool back;
  final void Function(String requestId)? onRequested;

  /// Bumped when the tab should read again.
  final int refreshTick;

  @override
  State<RadarScreen> createState() => _RadarScreenState();
}

class _RadarScreenState extends State<RadarScreen> with MeLoad<RadarScreen, List<RadarWatch>> {
  @override
  Future<List<RadarWatch>> read() => widget.api.watches();

  @override
  void didUpdateWidget(covariant RadarScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.refreshTick != oldWidget.refreshTick) load();
  }

  Future<void> _add() async {
    final added = await Navigator.of(context)
        .push<bool>(MaterialPageRoute<bool>(builder: (_) => WatchScreen(api: widget.api)));
    if (added == true && mounted) await load();
  }

  /// «Με ενδιαφέρει»: the search, filled in. Nobody hears of it until asked.
  void _interested(RadarWatch watch, RadarHit hit) {
    Navigator.of(context).push<void>(MaterialPageRoute<void>(
      builder: (_) => SearchScreen(
        api: widget.api,
        onRequested: widget.onRequested,
        initialOrigin: watch.origin,
        initialDestination: watch.destination ?? hit.destination,
        initialDay: athensOf(hit.departAt),
        initialWindow: _around(hit.departAt),
      ),
    ));
  }

  (TimeOfDay, TimeOfDay) _around(DateTime at) {
    TimeOfDay time(DateTime t) => TimeOfDay(hour: athensOf(t).hour, minute: athensOf(t).minute);
    return (time(at.subtract(const Duration(minutes: 30))), time(at.add(const Duration(minutes: 30))));
  }

  Future<void> _remove(RadarWatch watch) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        content: const Text('Να μην το ψάχνω πια;'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Άκυρο')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Σβήσ’ το')),
        ],
      ),
    );
    if (yes == true && mounted) await save(() => widget.api.removeWatch(watch.id));
  }

  @override
  Widget build(BuildContext context) {
    final r = Road.of(context);
    final watches = data;
    // The soonest ride any watch found.
    (RadarWatch, RadarHit)? found;
    for (final w in watches ?? const <RadarWatch>[]) {
      for (final h in w.hits) {
        if (found == null || h.departAt.isBefore(found.$2.departAt)) found = (w, h);
      }
    }
    return MePage(
      title: 'Ραντάρ',
      back: widget.back,
      loading: watches == null,
      error: error,
      onRetry: load,
      children: [
        const RadarScene(),
        const SizedBox(height: 16),
        if (found case (final watch, final hit)) ...[
          Text('${hit.destination.name} ${onDay(hit.departAt)}.\nΠας μαζί;',
              style: const TextStyle(fontSize: 27, height: 1.2, fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          Text(
            'Κάποιος έχει ${freeSeats(hit.seatsFree)}. Μαθαίνει για σένα μόνο αν πεις ναι.',
            style: TextStyle(color: r.text2, fontSize: 16),
          ),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(child: RoadButton('Με ενδιαφέρει', onPressed: () => _interested(watch, hit))),
            const SizedBox(width: 10),
            Expanded(
              child: RoadButton('Όχι αυτή',
                  kind: RoadButtonKind.quiet,
                  onPressed: () => save(() => widget.api.dismissHit(watch.id, hit.occurrenceId))),
            ),
          ]),
          const SizedBox(height: 16),
        ],
        if (watches != null) ...[
          Row(children: [
            const Expanded(
              child: Text('Τι ψάχνω', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
            ),
            TextButton.icon(
              onPressed: _add,
              icon: RoadIcon('Plus', size: 20, color: r.link),
              label: const Text('Νέο'),
            ),
          ]),
          for (final w in watches)
            GestureDetector(
              key: ValueKey('watch-${w.id}'),
              onLongPress: () => _remove(w),
              child: Semantics(
                onLongPressHint: 'Σβήσ’ το',
                child: SwitchRow(
                  title: w.destination?.name ?? 'Έκπληξέ με',
                  sub: watchLine(w),
                  value: w.active,
                  onChanged: (on) => save(() => widget.api.setWatch(w.id, active: on)),
                ),
              ),
            ),
          if (watches.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text('Κράτα πατημένο για να το σβήσεις.',
                  style: TextStyle(color: r.text2, fontSize: 14)),
            ),
        ],
      ],
    );
  }
}
