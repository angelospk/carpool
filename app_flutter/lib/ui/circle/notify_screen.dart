import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../data/api.dart';
import '../../data/models.dart';
import '../messages.dart';
import '../road/tokens.dart';
import '../road/widgets.dart';
import 'onion.dart';
import '../../data/voice_commands.dart';
import '../voice/voice_bar.dart';

/// Asks «Ποιοι να το μάθουν;» about the route or request at [path], when there
/// is anybody to tell. Nothing to show, or no answer: nothing happens.
Future<void> offerNotify(BuildContext context, Api api, String path) async {
  final Audience audience;
  try {
    audience = await api.audience(path);
  } catch (_) {
    return;
  }
  if (audience.isEmpty || !context.mounted) return;
  await Navigator.of(context).push<void>(MaterialPageRoute(
    builder: (_) => NotifyScreen(api: api, path: path, audience: audience),
  ));
}

String people(int n) => n == 1 ? '1 άτομο' : '$n άτομα';

class NotifyScreen extends StatefulWidget {
  const NotifyScreen({
    super.key,
    required this.api,
    required this.path,
    required this.audience,
  });

  final Api api;
  final String path;
  final Audience audience;

  @override
  State<NotifyScreen> createState() => _NotifyScreenState();
}

class _NotifyScreenState extends State<NotifyScreen> {
  late bool _favorites = widget.audience.favorites > 0;
  late final Set<String> _groups = {
    for (final g in widget.audience.groups)
      if (g.members > 0) g.id,
  };
  bool _busy = false;
  bool _copied = false;
  String? _error;

  Future<void> _send() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.api.announce(widget.path,
          favorites: _favorites, groupIds: _groups.toList());
      if (mounted) Navigator.pop(context);
    } catch (error) {
      if (mounted) setState(() => _error = failureText(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: widget.audience.message));
    if (mounted) setState(() => _copied = true);
  }

  @override
  Widget build(BuildContext context) {
    final r = Road.of(context);
    final audience = widget.audience;
    return Scaffold(
      // Who is picked; sending stays the button.
      bottomNavigationBar: voiceBar(context, widget.api,
          left: 'Μόνο στους αγαπημένους',
          right: 'Σε όλες τις ομάδες',
          local: {
            VoiceKind.favoritesOnly: () => setState(() {
                  _favorites = audience.favorites > 0;
                  _groups.clear();
                }),
            VoiceKind.allGroups: () => setState(() => _groups.addAll(
                [for (final g in audience.groups) if (g.members > 0) g.id])),
          }),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
                children: [
                  const RoadHead('Ποιοι να το μάθουν;'),
                  const SizedBox(height: 16),
                  Text('Θα λάβουν',
                      style: TextStyle(color: r.text2, fontSize: 15)),
                  const SizedBox(height: 6),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Container(
                      constraints: const BoxConstraints(maxWidth: 330),
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: r.fill,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Text(audience.message,
                          style: const TextStyle(fontSize: 17, height: 1.35)),
                    ),
                  ),
                  const SizedBox(height: 16),
                  if (audience.favorites > 0)
                    SwitchRow(
                      icon: 'Heart',
                      title: 'Αγαπημένοι',
                      sub: people(audience.favorites),
                      value: _favorites,
                      onChanged: (on) => setState(() => _favorites = on),
                    ),
                  for (final g in audience.groups)
                    if (g.members > 0)
                      SwitchRow(
                        icon: 'Users',
                        title: g.name,
                        sub: people(g.members),
                        value: _groups.contains(g.id),
                        onChanged: (on) => setState(
                            () => on ? _groups.add(g.id) : _groups.remove(g.id)),
                      ),
                  const SizedBox(height: 12),
                  RoadRow(
                    icon: 'Share2',
                    title: 'Βάλ’ το και στο Share the Ride',
                    sub: _copied
                        ? 'Το κείμενο αντιγράφηκε. Άνοιξε την ομάδα'
                        : 'Αντιγράφουμε το κείμενο, το επικολλάς εσύ',
                    onTap: _copy,
                    divider: false,
                  ),
                ],
              ),
            ),
            RoadFooter(children: [
              if (_error != null) ...[
                Text(_error!, style: TextStyle(color: r.bad)),
                const SizedBox(height: 8),
              ],
              RoadButton(
                'Πες το τους',
                onPressed: _favorites || _groups.isNotEmpty ? _send : null,
                busy: _busy,
              ),
              TextButton(
                onPressed: () => Navigator.pop(context),
                style: TextButton.styleFrom(minimumSize: const Size(64, 48)),
                child: const Text('Όχι τώρα'),
              ),
            ]),
          ],
        ),
      ),
    );
  }
}
