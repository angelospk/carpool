import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../data/api.dart';
import '../../data/contact.dart';
import '../circle/onion.dart';
import '../me/page.dart';
import '../road/tokens.dart';
import '../road/widgets.dart';

typedef _Page = ({SafetyContact? contact});

/// «Ποιος να ξέρει;»: one person, and when the app reminds you to tell them.
class ContactScreen extends StatefulWidget {
  const ContactScreen({super.key, required this.api, this.launcher});

  final Api api;
  final Future<bool> Function(Uri)? launcher;

  @override
  State<ContactScreen> createState() => _ContactScreenState();
}

class _ContactScreenState extends State<ContactScreen> with MeLoad<ContactScreen, _Page> {
  final _name = TextEditingController();
  final _phone = TextEditingController();
  bool _editing = false;

  @override
  Future<_Page> read() async => (contact: await widget.api.safetyContact());

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    super.dispose();
  }

  Future<void> _keep(SafetyContact contact) => save(() => widget.api.setSafetyContact(contact));

  Future<void> _done() async {
    final old = data?.contact;
    final ok = await save(() => widget.api.setSafetyContact(SafetyContact(
          name: _name.text.trim(),
          phone: _phone.text.trim(),
          onStart: old?.onStart ?? true,
          onArrive: old?.onArrive ?? true,
          onLate: old?.onLate ?? false,
        )));
    if (ok && mounted) setState(() => _editing = false);
  }

  Future<void> _test(SafetyContact contact) async {
    var sent = false;
    try {
      sent = await (widget.launcher ?? launchUrl)(
          contact.sms('Δοκιμαστικό: σε έχω βάλει επαφή ασφαλείας στο Carpool.'));
    } catch (_) {}
    if (!sent && mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Δεν άνοιξαν τα μηνύματα.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = Road.of(context);
    final contact = data?.contact;
    final form = data != null && (contact == null || _editing);
    return MePage(
      title: 'Ποιος να ξέρει;',
      loading: data == null,
      error: error,
      onRetry: load,
      footer: data == null
          ? null
          : RoadFooter(children: [
              if (form)
                RoadButton('Έτοιμο', onPressed: _done)
              else
                RoadButton('Στείλε δοκιμαστικό',
                    kind: RoadButtonKind.quiet, onPressed: () => _test(contact!)),
            ]),
      children: [
        if (form) ...[
          TextField(
            key: const Key('contact-name'),
            controller: _name,
            decoration: const InputDecoration(labelText: 'Όνομα'),
          ),
          const SizedBox(height: 10),
          TextField(
            key: const Key('contact-phone'),
            controller: _phone,
            keyboardType: TextInputType.phone,
            decoration: const InputDecoration(labelText: 'Κινητό'),
          ),
        ] else if (contact != null) ...[
          RoadRow(
            title: contact.name,
            sub: contact.phone,
            trailing: TextButton(
              onPressed: () => setState(() {
                _name.text = contact.name;
                _phone.text = contact.phone;
                _editing = true;
              }),
              child: const Text('Άλλαξε'),
            ),
          ),
          const SizedBox(height: 16),
          SwitchRow(
            title: 'Όταν ξεκινάω',
            value: contact.onStart,
            onChanged: (v) => _keep(contact.copyWith(onStart: v)),
          ),
          SwitchRow(
            title: 'Όταν φτάνω',
            value: contact.onArrive,
            onChanged: (v) => _keep(contact.copyWith(onArrive: v)),
          ),
          SwitchRow(
            title: 'Αν αργήσω πάνω από 30′',
            sub: 'Πρώτα ρωτάμε εσένα',
            value: contact.onLate,
            onChanged: (v) => _keep(contact.copyWith(onLate: v)),
          ),
          const SizedBox(height: 8),
          Text('Η αρχική σου θυμίζει. Το μήνυμα φεύγει από το κινητό σου, όταν το στείλεις εσύ.',
              style: TextStyle(color: r.text2, fontSize: 15)),
          TextButton(
            onPressed: () => save(widget.api.removeSafetyContact),
            child: const Text('Βγάλε την επαφή'),
          ),
        ],
      ],
    );
  }
}
