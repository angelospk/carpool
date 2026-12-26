import 'package:flutter/material.dart' hide Ink;

import '../data/api.dart';
import '../data/models.dart';
import 'messages.dart';
import 'theme.dart';
import 'trip_ticket.dart';
import 'appearance.dart';

/// Everybody the caller has blocked, and the way back.
class BlockedScreen extends StatefulWidget {
  const BlockedScreen({super.key, required this.api});

  final Api api;

  @override
  State<BlockedScreen> createState() => _BlockedScreenState();
}

class _BlockedScreenState extends State<BlockedScreen> {
  List<BlockedUser> _blocked = const [];
  bool _loading = true;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final blocked = await widget.api.blocks();
      if (!mounted) return;
      setState(() {
        _blocked = blocked;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = failureText(error);
        _loading = false;
      });
    }
  }

  Future<void> _unblock(BlockedUser user) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await widget.api.unblock(user.id);
      if (!mounted) return;
      await _load();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(failureText(error))));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => LightOnly(builder: _page);

  Widget _page(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Αποκλεισμένοι')),
      body: SafeArea(
        child: _loading
            ? const Padding(
                padding: EdgeInsets.all(24),
                child: Text('Φόρτωση…'),
              )
            : _error != null
            ? Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _callout(_error!, color: Ink.redSoft, textColor: Ink.red),
                    const SizedBox(height: 12),
                    OutlinedButton(
                      onPressed: _load,
                      child: const Text('Δοκίμασε ξανά'),
                    ),
                  ],
                ),
              )
            : _blocked.isEmpty
            ? const Padding(
                padding: EdgeInsets.fromLTRB(24, 32, 24, 24),
                child: Text(
                  'Δεν έχεις αποκλείσει κανέναν.',
                  textAlign: TextAlign.center,
                ),
              )
            : ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                children: [
                  for (final user in _blocked)
                    Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                Avatar(
                                  initials: _initials(user.name),
                                  size: 44,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Text(
                                    user.name.isEmpty ? 'Χρήστης' : user.name,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 16,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Align(
                              alignment: Alignment.centerRight,
                              child: TextButton.icon(
                                onPressed: _busy ? null : () => _unblock(user),
                                icon: const Icon(Icons.undo_rounded, size: 18),
                                label: const Text('Άρση αποκλεισμού'),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
      ),
    );
  }

  String _initials(String value) {
    final name = value.isEmpty ? 'Χρήστης' : value;
    final initials = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((word) => word.isNotEmpty)
        .take(2)
        .map((word) => word.characters.first)
        .join()
        .toUpperCase();
    return initials.isEmpty ? '?' : initials;
  }

  Widget _callout(
    String text, {
    required Color color,
    required Color textColor,
  }) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(Ink.radiusCard),
    ),
    child: Text(
      text,
      style: TextStyle(color: textColor, fontWeight: FontWeight.w600),
    ),
  );
}
