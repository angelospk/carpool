import 'package:flutter/material.dart';

import '../../data/api.dart';
import '../../data/models.dart';
import '../contact/contact_screen.dart';
import '../me/page.dart';
import '../road/widgets.dart';
import 'common.dart';

/// Whether this open request had a seat that was taken back: somebody had
/// said yes, and it is looking again.
bool lostASeat(RequestStatus status) =>
    (status.status == 'open' || status.status == 'asking') &&
    status.asked.any((a) => a.status == 'accepted');

/// «Δίχτυ»: the driver called it off and the request is already asking again.
class NetView extends StatelessWidget {
  const NetView({
    super.key,
    required this.api,
    required this.status,
    required this.onOtherWay,
  });

  final Api api;
  final RequestStatus status;

  /// «Βρήκα άλλον τρόπο»: the request is over.
  final VoidCallback onOtherWay;

  @override
  Widget build(BuildContext context) {
    final asking = status.asked.where((a) => a.status == 'pending').length;
    return MePage(
      title: 'Ο οδηγός ακύρωσε',
      footer: RoadFooter(
        children: [
          RoadButton(
            'Βρήκα άλλον τρόπο',
            kind: RoadButtonKind.quiet,
            onPressed: onOtherWay,
          ),
          TextButton.icon(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => ContactScreen(api: api)),
            ),
            style: TextButton.styleFrom(minimumSize: const Size(0, 48)),
            icon: const RoadIcon('Phone'),
            label: const Text('Να με πάρει κάποιος δικός μου'),
          ),
        ],
      ),
      children: [
        Big(switch (asking) {
          0 => 'Ψάχνουμε ήδη άλλον οδηγό',
          1 => 'Ρωτάμε ήδη 1 οδηγό που περνά',
          _ => 'Ρωτάμε ήδη $asking οδηγούς που περνούν',
        }),
      ],
    );
  }
}
