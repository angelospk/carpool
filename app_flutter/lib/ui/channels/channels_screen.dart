import 'package:flutter/material.dart';

import '../../data/api.dart';
import '../../data/channels.dart';
import '../../data/contact.dart';
import '../circle/onion.dart';
import '../contact/contact_screen.dart';
import '../me/page.dart';
import '../messages.dart';
import '../road/tokens.dart';
import '../road/widgets.dart';

typedef _Page = ({Channels channels, Handles handles, SafetyContact? contact});

/// «Πώς σε βρίσκουν»: the ways that open once a seat is agreed.
class ChannelsScreen extends StatefulWidget {
  const ChannelsScreen({super.key, required this.api});

  final Api api;

  @override
  State<ChannelsScreen> createState() => _ChannelsScreenState();
}

class _ChannelsScreenState extends State<ChannelsScreen> with MeLoad<ChannelsScreen, _Page> {
  @override
  Future<_Page> read() async => (
        channels: await widget.api.channels(),
        handles: await widget.api.handles(),
        contact: await widget.api.safetyContact(),
      );

  /// What was asked for and the server may not have yet. Each change builds on
  /// it, and they are sent one at a time, so none undoes another.
  Channels? _wanted;
  Future<void> _writing = Future.value();
  int _writes = 0;

  void _set(Channels next) {
    final api = widget.api;
    final session = api.session;
    final write = ++_writes;
    setState(() {
      _wanted = next;
      error = null;
    });
    _writing = _writing.then((_) async {
      // Signed out meanwhile: this is not the next account's to send.
      if (session != api.session) return;
      String? refused;
      try {
        await api.setChannels(next);
      } catch (e) {
        refused = failureText(e);
      }
      if (!mounted || write != _writes) return;
      await load();
      if (!mounted || write != _writes) return;
      setState(() {
        // Kept only while saved but not yet read back.
        if (refused != null || error == null) _wanted = null;
        error = refused ?? error;
      });
    });
  }

  void _toggle(Channels c, String channel, bool on) => _set(
        (off: on ? ({...c.off}..remove(channel)) : {...c.off, channel}, hidden: c.hidden),
      );

  Future<void> _handle(String network, String title, String? now) async {
    final handle = await showDialog<String>(
      context: context,
      builder: (context) => _HandleDialog(title: title, initial: now ?? ''),
    );
    if (handle != null && mounted) await save(() => widget.api.setHandle(network, handle));
  }

  @override
  Widget build(BuildContext context) {
    final r = Road.of(context);
    final page = data;
    final children = <Widget>[
      const Text('Ανοίγουν μόνο αφού συμφωνήσετε, και μόνο όσα έχει βάλει και ο άλλος.',
          style: TextStyle(fontSize: 17)),
      const SizedBox(height: 8),
    ];
    if (page != null) {
      final c = _wanted ?? page.channels;
      Widget row(String channel, String title, String? value, {String? network}) {
        if (network != null && (value == null || value.isEmpty)) {
          return RoadRow(
              title: title,
              sub: 'Δεν το έχεις βάλει',
              onTap: () => _handle(network, title, value));
        }
        final toggle = SwitchRow(
          title: title,
          sub: value,
          value: !c.off.contains(channel),
          onChanged: c.hidden ? null : (on) => _toggle(c, channel, on),
        );
        if (network == null) return toggle;
        return Row(children: [
          Expanded(child: toggle),
          IconButton(
            tooltip: 'Άλλαξε: $title',
            onPressed: () => _handle(network, title, value),
            icon: const RoadIcon('Pencil', size: 20),
          ),
        ]);
      }

      children.addAll([
        row('call', 'Κλήση', page.handles.phone),
        row('whatsapp', 'WhatsApp', page.handles.phone),
        row('viber', 'Viber', page.handles.phone),
        row('messenger', 'Messenger', page.handles.facebook, network: 'facebook'),
        row('instagram', 'Instagram', page.handles.instagram, network: 'instagram'),
        const SizedBox(height: 20),
        const Text('Ποιος τα βλέπει', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
        const SizedBox(height: 8),
        Wrap(spacing: 8, children: [
          for (final (hidden, label) in const [(true, 'Κανείς'), (false, 'Παρέα μου')])
            RoadChip(label,
                on: c.hidden == hidden,
                onTap: () => _set((off: c.off, hidden: hidden))),
        ]),
        const SizedBox(height: 16),
        TextButton.icon(
          onPressed: () async {
            await Navigator.of(context).push<void>(
                MaterialPageRoute<void>(builder: (_) => ContactScreen(api: widget.api)));
            if (mounted) await load();
          },
          icon: RoadIcon('Heart', color: r.link),
          label: Text(page.contact == null
              ? 'Επαφή ασφαλείας'
              : 'Επαφή ασφαλείας: ${page.contact!.name}'),
        ),
      ]);
    }
    return MePage(
      title: 'Πώς σε βρίσκουν',
      loading: page == null,
      error: error,
      onRetry: load,
      children: children,
    );
  }
}

class _HandleDialog extends StatefulWidget {
  const _HandleDialog({required this.title, required this.initial});

  final String title;
  final String initial;

  @override
  State<_HandleDialog> createState() => _HandleDialogState();
}

class _HandleDialogState extends State<_HandleDialog> {
  late final _text = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.title),
        content: TextField(
          key: const Key('handle'),
          controller: _text,
          autocorrect: false,
          decoration: const InputDecoration(labelText: 'Όνομα χρήστη'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Άκυρο')),
          FilledButton(
              onPressed: () => Navigator.pop(context, _text.text.trim()),
              child: const Text('Έτοιμο')),
        ],
      );
}
