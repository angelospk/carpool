import 'package:flutter/material.dart';

import '../../data/models.dart';
import '../road/widgets.dart';
import 'common.dart';

const quickReplies = ['Έφτασα', 'Αργώ 5′', 'Δεν σε βλέπω'];

/// The one other person on the chat, when there is exactly one.
Participant? counterpart(TripDetail trip) => trip.role == TripRole.passenger
    ? trip.driver
    : trip.passengers.length == 1
    ? trip.passengers.single
    : null;

/// «Ή μιλήστε αλλού»: only the channels both have opened, which is what the
/// server sends.
class TalkElsewhere extends StatelessWidget {
  const TalkElsewhere({super.key, required this.person, this.launcher});

  final Participant person;
  final Launcher? launcher;

  @override
  Widget build(BuildContext context) {
    final phone = person.channelPhone;
    if (phone == null) return const SizedBox.shrink();
    final digits = phone.replaceAll(RegExp(r'[^0-9]'), '');
    final links = {
      if (person.channels.contains('whatsapp'))
        'WhatsApp': Uri.parse('https://wa.me/$digits'),
      if (person.channels.contains('viber'))
        'Viber': Uri.parse('viber://chat?number=%2B$digits'),
    };
    if (links.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 16),
        const Text(
          'Ή μιλήστε αλλού',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final link in links.entries)
              RoadChip(
                link.key,
                on: false,
                onTap: () => open(
                  context,
                  launcher,
                  link.value,
                  'Δεν άνοιξε το ${link.key}',
                ),
              ),
          ],
        ),
        const Note('Τα έχετε βάλει και οι δύο. Θα δει τον αριθμό σου.'),
      ],
    );
  }
}
