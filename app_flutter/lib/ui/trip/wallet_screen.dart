import 'package:flutter/material.dart';

import '../../data/api.dart';
import '../../data/trip_api.dart';
import '../me/page.dart';
import '../messages.dart';
import '../road/tokens.dart';
import '../road/widgets.dart';
import 'common.dart';
import 'trust_screen.dart';

/// «Είσαι όντως εσύ;»: one shows their Gov.gr Wallet, the other looks. We
/// see nothing and keep only that somebody looked.
class WalletScreen extends StatefulWidget {
  const WalletScreen({
    super.key,
    required this.api,
    required this.bookingId,
    required this.otherIsDriver,
    this.marked = false,
  });

  final Api api;
  final String bookingId;
  final bool otherIsDriver;

  /// The caller already marked the other person on this trip.
  final bool marked;

  @override
  State<WalletScreen> createState() => _WalletScreenState();
}

class _WalletScreenState extends State<WalletScreen> {
  late bool _marked = widget.marked;
  bool _looking = false;
  bool _busy = false;

  String get _other => widget.otherIsDriver ? 'στον οδηγό' : 'στον επιβάτη';
  String get _they => widget.otherIsDriver ? 'Ο οδηγός' : 'Ο επιβάτης';

  Future<void> _mark(bool same) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await widget.api.trustMark(widget.bookingId, same: same);
      if (!mounted) return;
      setState(() {
        _marked = same;
        _looking = false;
      });
    } catch (e) {
      if (mounted) say(context, failureText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = Road.of(context);
    Widget step(String icon, String text) => Container(
      constraints: const BoxConstraints(minHeight: 60),
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: r.fill,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          RoadIcon(icon),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
    return MePage(
      title: 'Είσαι όντως εσύ;',
      footer: RoadFooter(
        children: [
          if (_looking) ...[
            RoadButton(
              'Ναι, ίδιο πρόσωπο',
              busy: _busy,
              onPressed: () => _mark(true),
            ),
            const SizedBox(height: 8),
            RoadButton(
              'Όχι',
              kind: RoadButtonKind.quiet,
              onPressed: () => _mark(false),
            ),
          ] else ...[
            RoadButton(
              'Το σκάναρε',
              onPressed: () => Navigator.of(context).pushReplacement(
                MaterialPageRoute<void>(
                  builder: (_) => TrustScreen(api: widget.api),
                ),
              ),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              style: TextButton.styleFrom(minimumSize: const Size(0, 48)),
              child: const Text('Όχι τώρα'),
            ),
          ],
        ],
      ),
      children: [
        Note(
          '$_they σε ελέγχει με το Gov.gr Wallet, εδώ που είστε. '
          'Εμείς δεν βλέπουμε ούτε κρατάμε την ταυτότητα.',
        ),
        const SizedBox(height: 12),
        step('Check', 'Άνοιξες το Wallet σου'),
        Container(
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            border: Border.all(color: r.blue, width: 2),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            children: [
              Text(
                'Δείξε το QR $_other',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 14),
              RoadIcon('QrCode', size: 84, color: r.link),
              const Note(
                'Το QR είναι στο Wallet, όχι εδώ. Θα σου ζητήσει έγκριση.',
                align: TextAlign.center,
              ),
            ],
          ),
        ),
        step('Lock', 'Πες τον εξαψήφιο κωδικό'),
        const Note(
          'Με τρεις ελέγχους από διαφορετικούς ανθρώπους παίρνεις το σήμα «Διαπιστευμένος».',
        ),
        if (_marked)
          step('BadgeCheck', 'Σημείωσες ότι έλεγξες')
        else if (_looking)
          const Note('Το πρόσωπο στο Wallet είναι αυτό που έχεις μπροστά σου;')
        else
          TextButton(
            onPressed: () => setState(() => _looking = true),
            style: TextButton.styleFrom(minimumSize: const Size(0, 48)),
            child: const Text('Ελέγχω εγώ'),
          ),
      ],
    );
  }
}
