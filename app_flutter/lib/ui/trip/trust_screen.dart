import 'package:flutter/material.dart';

import '../../core/athens_time.dart';
import '../../data/api.dart';
import '../../data/models.dart';
import '../../data/trip_api.dart';
import '../me/page.dart';
import '../messages.dart';
import '../road/tokens.dart';
import '../road/widgets.dart';
import 'common.dart';
import 'wallet_screen.dart';

/// «11 Δεκεμβρίου», without the weekday.
String _date(DateTime at) => athensDayMonth(at).split(' ').skip(1).join(' ');

typedef _Page = ({MyTrust trust, bool phone});

/// «Εμπιστοσύνη»: who checked you, shown to you alone.
class TrustScreen extends StatefulWidget {
  const TrustScreen({super.key, required this.api});

  final Api api;

  @override
  State<TrustScreen> createState() => _TrustScreenState();
}

class _TrustScreenState extends State<TrustScreen>
    with MeLoad<TrustScreen, _Page> {
  bool _busy = false;

  @override
  Future<_Page> read() async {
    final trust = await widget.api.myTrust();
    var phone = false;
    try {
      phone = (await widget.api.me()).phone.isNotEmpty;
    } catch (_) {}
    return (trust: trust, phone: phone);
  }

  /// The check of the next trip that has somebody to do it.
  Future<void> _ask() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      for (final next in await widget.api.upcomingTrips()) {
        final trip = await widget.api.trip(next.id);
        final passenger = trip.role == TripRole.passenger;
        final booking = passenger
            ? trip.bookingId
            : trip.passengers.map((p) => p.bookingId).nonNulls.firstOrNull;
        if (booking == null || !mounted) continue;
        await Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => WalletScreen(
              api: widget.api,
              bookingId: booking,
              otherIsDriver: passenger,
            ),
          ),
        );
        return;
      }
      if (mounted) say(context, 'Δεν έχεις επόμενο ταξίδι ακόμα.');
    } catch (e) {
      if (mounted) say(context, failureText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = Road.of(context);
    final page = data;
    final t = page?.trust;
    final left = t == null ? 0 : t.needed - t.checks;
    final community = t == null
        ? ''
        : [
            if (t.ratingsCount != null) '${t.ratingsCount} κριτικές',
            if (t.ridesKept != null && t.ridesTotal != null)
              '${t.ridesKept} στα ${t.ridesTotal} ραντεβού',
          ].join(', ');
    return MePage(
      title: 'Εμπιστοσύνη',
      loading: page == null,
      error: error,
      onRetry: load,
      footer: t == null
          ? null
          : RoadFooter(
              children: [
                RoadButton(
                  'Ζήτα έλεγχο στο επόμενο ταξίδι',
                  busy: _busy,
                  onPressed: _ask,
                ),
              ],
            ),
      children: [
        if (t != null) ...[
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: const Color(0xFF0E1F3F),
              borderRadius: BorderRadius.circular(18),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Σε έλεγξαν ${t.checks} από ${t.needed}',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 19,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    for (var i = 0; i < t.needed && i < 10; i++)
                      Expanded(
                        child: Container(
                          height: 12,
                          margin: const EdgeInsets.symmetric(horizontal: 4),
                          decoration: BoxDecoration(
                            color: i < t.checks
                                ? Colors.white
                                : const Color(0xFF2C3B58),
                            borderRadius: BorderRadius.circular(6),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 14),
                Text(
                  t.verified || left <= 0
                      ? 'Έχεις το σήμα «Διαπιστευμένος».'
                      : '${left == 1 ? 'Ένας' : '$left'} ακόμα και παίρνεις το σήμα «Διαπιστευμένος».',
                  style: const TextStyle(
                    color: Color(0xFFD5DEEC),
                    fontSize: 16,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          if (page!.phone)
            const RoadRow(
              icon: 'Check',
              title: 'Κινητό',
              sub: 'Επιβεβαιώθηκε με SMS',
            ),
          if (community.isNotEmpty)
            RoadRow(icon: 'Check', title: 'Κοινότητα', sub: community),
          if (t.checkedBy.isNotEmpty)
            RoadRow(
              icon: 'Clock',
              title: 'Ταυτότητα με Wallet',
              sub: [for (final c in t.checkedBy) '${c.name} ${_date(c.at)}']
                  .join(', '),
            ),
          const SizedBox(height: 4),
          Text(
            'Οι άλλοι βλέπουν μόνο το σήμα, όχι ποιος σε έλεγξε. Ισχύει έναν χρόνο. '
            'Δείχνει ποιος είσαι, όχι ότι οδηγείς καλά.',
            style: TextStyle(color: r.text2, fontSize: 16, height: 1.35),
          ),
        ],
      ],
    );
  }
}
