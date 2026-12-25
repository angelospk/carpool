import 'package:flutter/material.dart';

import '../../core/athens_time.dart';
import '../../data/api.dart';
import '../../data/news.dart';
import '../me/page.dart';
import '../radar/radar_screen.dart';
import '../road/tokens.dart';
import '../road/widgets.dart';

/// «Ειδοποιήσεις»: what waits first, then what happened, by day. What lapsed
/// does not open.
class NewsScreen extends StatefulWidget {
  const NewsScreen({super.key, required this.api, this.onOpenAsk, this.onOpenTrip, this.onOpenMe});

  final Api api;
  final void Function(String askId)? onOpenAsk;
  final void Function(String tripId)? onOpenTrip;

  /// Where a review is read: the profile.
  final VoidCallback? onOpenMe;

  @override
  State<NewsScreen> createState() => _NewsScreenState();
}

class _NewsScreenState extends State<NewsScreen> with MeLoad<NewsScreen, List<NewsItem>> {
  @override
  Future<List<NewsItem>> read() => widget.api.news();

  String _when(DateTime at) => '${relativeDay(at) ?? athensDayMonth(at)} ${athensHm(at)}';

  Widget _row(NewsItem item) {
    final r = Road.of(context);
    final depart = item.departAt == null ? '' : _when(item.departAt!);
    VoidCallback? open(void Function(String)? to) => to == null ? null : () => to(item.id);
    final (String icon, String title, String sub, VoidCallback? onTap) = switch (item.kind) {
      'ask' => (
          'Hand',
          '${item.name} ζητά θέση',
          item.until == null ? depart : '$depart, απάντησε έως ${athensHm(item.until!)}',
          open(widget.onOpenAsk),
        ),
      'ask_expired' => (
          'Clock',
          'Αίτημα από ${item.name}',
          'Έληξε στις ${athensHm(item.at!)}',
          null,
        ),
      'watch' => (
          'Radar',
          'Θέση για ${item.place}',
          depart,
          () => Navigator.of(context).push<void>(
                MaterialPageRoute<void>(builder: (_) => RadarScreen(api: widget.api, back: true)),
              ),
        ),
      'arrived' => ('Check', 'Φτάσατε: ${item.place}', 'Πες πώς πήγε', open(widget.onOpenTrip)),
      'auto_yes' => (
          'Repeat',
          'Ο κανόνας σου είπε ναι: ${item.name}',
          depart,
          open(widget.onOpenTrip),
        ),
      'auto_no' => ('Repeat', 'Ο κανόνας σου είπε όχι: ${item.name}', depart, null),
      'cancelled' => ('X', 'Η διαδρομή ακυρώθηκε', '${item.place}, $depart', null),
      _ => (
          'Star',
          'Νέα κριτική',
          '«${item.tags.join(', ')}»',
          widget.onOpenMe,
        ),
    };
    final row = RoadRow(icon: icon, title: title, sub: sub, onTap: onTap);
    // What can no longer be answered reads as past.
    return item.kind == 'ask_expired'
        ? DefaultTextStyle.merge(style: TextStyle(color: r.text2), child: row)
        : row;
  }

  @override
  Widget build(BuildContext context) {
    final r = Road.of(context);
    final items = data;
    final rows = <Widget>[];
    String? day;
    for (final item in items ?? const <NewsItem>[]) {
      final at = item.at;
      final label = at == null ? null : relativeDay(at) ?? athensDayMonth(at);
      if (label != null && label != day) {
        rows.add(Padding(
          padding: const EdgeInsets.only(top: 16),
          child: Text(label,
              style: TextStyle(color: r.text2, fontSize: 15, fontWeight: FontWeight.w600)),
        ));
        day = label;
      }
      rows.add(_row(item));
    }
    return MePage(
      title: 'Ειδοποιήσεις',
      loading: items == null,
      error: error,
      onRetry: load,
      children: rows,
    );
  }
}
