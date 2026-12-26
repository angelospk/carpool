import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../data/api.dart';
import '../../data/support.dart';
import '../me/page.dart';
import '../road/tokens.dart';
import '../road/widgets.dart';

/// «Τι κοστίζει η εφαρμογή»: the running costs the deployment states, a gift,
/// and the code. With no figures it writes none.
class SupportScreen extends StatefulWidget {
  const SupportScreen({super.key, required this.api, this.launcher});

  final Api api;
  final Future<bool> Function(Uri)? launcher;

  @override
  State<SupportScreen> createState() => _SupportScreenState();
}

class _SupportScreenState extends State<SupportScreen> with MeLoad<SupportScreen, Support> {
  @override
  Future<Support> read() => widget.api.support();

  Future<void> _open(String url) async {
    var opened = false;
    try {
      final uri = Uri.parse(url);
      opened = await (widget.launcher ??
          (u) => launchUrl(u, mode: LaunchMode.externalApplication))(uri);
    } catch (_) {}
    if (!opened && mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Δεν άνοιξε ο σύνδεσμος.')));
    }
  }

  String _eur(double v) =>
      v == v.roundToDouble() ? '${v.round()} €' : '${v.toStringAsFixed(2).replaceAll('.', ',')} €';

  @override
  Widget build(BuildContext context) {
    final r = Road.of(context);
    final support = data;
    const big = TextStyle(fontFamily: Road.condensed, fontWeight: FontWeight.w700);
    return MePage(
      title: 'Τι κοστίζει η εφαρμογή',
      loading: support == null,
      error: error,
      onRetry: load,
      children: [
        if (support != null) ...[
          for (final item in support.items)
            RoadRow(title: item.label, trailing: Text(_eur(item.eur), style: big.copyWith(fontSize: 20))),
          if (support.total case final total?)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Row(children: [
                const Expanded(
                  child: Text('Τον μήνα', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
                ),
                Text(_eur(total), style: big.copyWith(fontSize: 32)),
              ]),
            ),
          if (support.donateUrl.isNotEmpty) ...[
            const SizedBox(height: 20),
            const Text('Δώρο', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
            const Text('Όσα θες, όποτε θες, χωρίς αντάλλαγμα.', style: TextStyle(fontSize: 17)),
            const SizedBox(height: 10),
            RoadButton('Κάνε δωρεά',
                kind: RoadButtonKind.quiet, onPressed: () => _open(support.donateUrl)),
          ],
          const SizedBox(height: 16),
          Text('Όλα τα άλλα μένουν δωρεάν για όλους.', style: TextStyle(color: r.text2, fontSize: 15)),
          if (support.codeUrl.isNotEmpty)
            TextButton.icon(
              onPressed: () => _open(support.codeUrl),
              icon: RoadIcon('Link', color: r.link),
              label: const Text('Ο κώδικας είναι ανοιχτός στο GitHub'),
            ),
        ],
      ],
    );
  }
}
