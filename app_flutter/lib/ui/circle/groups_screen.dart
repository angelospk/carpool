import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../data/api.dart';
import '../../data/models.dart';
import '../guide/guide_screen.dart';
import '../messages.dart';
import '../road/tokens.dart';
import '../road/widgets.dart';
import 'notify_screen.dart' show people;

/// «18 άτομα, 6 διαδρομές αυτή την εβδομάδα».
String groupLine(Group g) {
  final routes = g.routesThisWeek == 1 ? '1 διαδρομή' : '${g.routesThisWeek} διαδρομές';
  return '${people(g.members)}, $routes αυτή την εβδομάδα';
}

/// «Ομάδες»: the circles somebody belongs to, and the way into one. [joinCode]
/// comes from a link: it is filled in, and joining is still a tap.
class GroupsScreen extends StatefulWidget {
  const GroupsScreen({super.key, required this.api, this.joinCode});

  final Api api;
  final String? joinCode;

  @override
  State<GroupsScreen> createState() => _GroupsScreenState();
}

class _GroupsScreenState extends State<GroupsScreen> {
  late final _code = TextEditingController(text: widget.joinCode);
  List<Group>? _groups;
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final groups = await widget.api.myGroups();
      if (mounted) setState(() => _groups = groups);
    } catch (error) {
      if (mounted) setState(() => _error = failureText(error));
    }
  }

  /// One change at a time, and the list read again after it.
  Future<bool> _change(Future<Object?> Function() send) async {
    if (_busy) return false;
    setState(() {
      _busy = true;
      _error = null;
    });
    var done = false;
    try {
      await send();
      done = true;
      await _load();
    } catch (error) {
      if (mounted) setState(() => _error = failureText(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    return done;
  }

  Future<void> _join() async {
    final code = _code.text.trim();
    if (code.isEmpty) return;
    if (await _change(() => widget.api.joinGroup(code)) && mounted) _code.clear();
  }

  Future<void> _create() async {
    final name = await showDialog<String>(
      context: context,
      builder: (_) => const _NameDialog(),
    );
    if (name == null || name.isEmpty || !mounted) return;
    await _change(() => widget.api.createGroup(name));
  }

  Future<void> _leave(Group g) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Φεύγεις από την ομάδα «${g.name}»;'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Άκυρο')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Φεύγω')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await _change(() => widget.api.leaveGroup(g.id));
  }

  Future<void> _copyLink(String code) async {
    await Clipboard.setData(ClipboardData(text: widget.api.groupLink(code)));
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('Ο σύνδεσμος αντιγράφηκε.')));
  }

  Future<void> _showQr(Group g) => showDialog<void>(
        context: context,
        builder: (context) => Dialog(
          backgroundColor: Colors.white,
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(g.name,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                        color: Road.inkLight,
                        fontSize: 19,
                        fontWeight: FontWeight.w700)),
                const SizedBox(height: 12),
                SizedBox.square(
                  dimension: 220,
                  child: QrImageView(
                    data: widget.api.groupLink(g.code!),
                    semanticsLabel: 'QR της ομάδας',
                  ),
                ),
                const SizedBox(height: 8),
                SelectableText(g.code!,
                    style: const TextStyle(
                        color: Road.inkLight,
                        fontFamily: Road.condensed,
                        fontSize: 26,
                        fontWeight: FontWeight.w700)),
              ],
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final r = Road.of(context);
    final groups = _groups;
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
          children: [
            RoadHead('Ομάδες', trailing: HelpButton(GuideChapter.colleagues, api: widget.api)),
            const SizedBox(height: 12),
            if (groups == null)
              Center(
                child: _error == null
                    ? const CircularProgressIndicator()
                    : TextButton(
                        onPressed: () {
                          setState(() => _error = null);
                          _load();
                        },
                        child: const Text('Δοκίμασε ξανά')),
              )
            else
              for (final g in groups) _card(r, g),
            const SizedBox(height: 12),
            TextField(
              key: const Key('group-code'),
              controller: _code,
              autocorrect: false,
              textCapitalization: TextCapitalization.characters,
              onSubmitted: (_) => _join(),
              decoration: InputDecoration(
                labelText: 'Έχεις κωδικό ομάδας;',
                hintText: 'Γράψε τον εδώ',
                suffixIcon: IconButton(
                  tooltip: 'Μπες στην ομάδα',
                  onPressed: _busy ? null : _join,
                  icon: const RoadIcon('ArrowRight'),
                ),
              ),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(_error!, style: TextStyle(color: r.bad)),
              ),
            const SizedBox(height: 8),
            RoadButton('Νέα ομάδα',
                icon: 'Plus',
                kind: RoadButtonKind.quiet,
                onPressed: _busy ? null : _create),
          ],
        ),
      ),
    );
  }

  Widget _card(Road r, Group g) => Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.fromLTRB(16, 8, 8, 16),
        decoration: BoxDecoration(
          border: Border.all(color: r.line),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(g.name,
                      style: const TextStyle(
                          fontSize: 19, fontWeight: FontWeight.w700)),
                ),
                PopupMenuButton<String>(
                  tooltip: 'Επιλογές για ${g.name}',
                  onSelected: (choice) => choice == 'mute'
                      ? _change(() => widget.api.muteGroup(g.id, muted: !g.muted))
                      : _leave(g),
                  itemBuilder: (_) => [
                    PopupMenuItem(
                      value: 'mute',
                      child: Text(g.muted ? 'Άνοιξε τις ειδοποιήσεις' : 'Σίγαση'),
                    ),
                    const PopupMenuItem(
                        value: 'leave', child: Text('Φύγε από την ομάδα')),
                  ],
                ),
              ],
            ),
            Text(groupLine(g), style: TextStyle(color: r.text2, fontSize: 15)),
            if (g.muted)
              Text('Σε σίγαση', style: TextStyle(color: r.text2, fontSize: 15)),
            if (g.code != null) ...[
              const SizedBox(height: 12),
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Row(
                  children: [
                    Expanded(
                      child: RoadButton('Σύνδεσμος',
                          icon: 'Link',
                          kind: RoadButtonKind.quiet,
                          onPressed: () => _copyLink(g.code!)),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: RoadButton('Δείξε QR',
                          icon: 'QrCode',
                          kind: RoadButtonKind.quiet,
                          onPressed: () => _showQr(g)),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      );
}

class _NameDialog extends StatefulWidget {
  const _NameDialog();

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  final _name = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _done() => Navigator.pop(context, _name.text.trim());

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Νέα ομάδα'),
        content: TextField(
          key: const Key('group-name'),
          controller: _name,
          autofocus: true,
          maxLength: 60,
          onSubmitted: (_) => _done(),
          decoration: const InputDecoration(labelText: 'Όνομα'),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context), child: const Text('Άκυρο')),
          FilledButton(onPressed: _done, child: const Text('Φτιάξε την')),
        ],
      );
}
