import 'package:flutter/material.dart' hide Ink;

import '../data/api.dart';
import '../data/models.dart';
import 'app_scope.dart';
import 'blocked_screen.dart';
import 'circle/groups_screen.dart';
import 'circle/onion.dart';
import 'circle/onion_screen.dart';
import 'circle/prefs_screen.dart';
import 'delete_account_screen.dart';
import 'driver_setup_screen.dart';
import 'money/payment_screen.dart';
import 'glyphs.dart';
import 'my_routes_screen.dart';
import 'trip_ticket.dart';
import 'theme.dart';

/// Somebody signed in: who they are, and the two things they can do from here.
class ProfileScreen extends StatefulWidget {
  const ProfileScreen({
    super.key,
    required this.api,
    this.onSignOut,
    this.refreshTick = 0,
  });

  final Api api;

  /// Bumped by the home screen to read the profile again without losing state.
  final int refreshTick;

  /// Where signing out lands. The app's own root screen when it is wired to
  /// one; a popped screen when it is not.
  final Future<void> Function()? onSignOut;

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  Me? _me;
  Privacy? _privacy;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant ProfileScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.refreshTick != oldWidget.refreshTick) _load();
  }

  Future<void> _load() async {
    try {
      final me = await widget.api.me();
      if (!mounted) return;
      setState(() => _me = me);
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = 'Δεν φόρτωσε το προφίλ σου.');
      return;
    }
    await _loadPrivacy();
  }

  Future<void> _loadPrivacy() async {
    try {
      final privacy = await widget.api.privacy();
      if (mounted) setState(() => _privacy = privacy);
    } catch (_) {
      // The card says nothing about who finds you rather than guess.
    }
  }

  Future<void> _open(Widget screen) async {
    await Navigator.of(context)
        .push<void>(MaterialPageRoute<void>(builder: (_) => screen));
    if (mounted) await _loadPrivacy();
  }

  Future<void> _openDriverSetup() async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => DriverSetupScreen(api: widget.api),
      ),
    );
    if (saved == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Το αυτοκίνητο αποθηκεύτηκε.')),
      );
    }
  }

  Future<void> _openMyRoutes() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(builder: (_) => MyRoutesScreen(api: widget.api)),
    );
  }

  Future<void> _openBlocked() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(builder: (_) => BlockedScreen(api: widget.api)),
    );
  }

  /// What signing out does, once somebody has said yes or deleted the account.
  Future<void> _leave() async {
    final onSignOut = widget.onSignOut;
    if (onSignOut != null) {
      await onSignOut();
      return;
    }
    final scope = AppScope.maybeOf(context);
    await widget.api.signOut();
    if (!mounted) return;
    if (scope != null) {
      scope.onSignedOut();
    } else {
      Navigator.of(context).pop();
    }
  }

  Future<void> _signOut() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Αποσύνδεση'),
        content: const Text('Θα χρειαστείς νέο κωδικό SMS για να ξαναμπείς.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Κράτα με'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Αποσύνδεση'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await _leave();
  }

  Future<void> _deleteAccount() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Διαγραφή λογαριασμού;'),
        content: const Text(
          'Ο λογαριασμός σου θα διαγραφεί για πάντα και δεν γίνεται επαναφορά. '
          'Θα σου στείλουμε κωδικό με SMS για να το επιβεβαιώσεις.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Άκυρο'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Διαγραφή λογαριασμού'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => DeleteAccountScreen(api: widget.api, onDeleted: _leave),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final me = _me;
    return Scaffold(
      appBar: AppBar(title: const Text('Το προφίλ σου')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: [
            if (_error != null)
              _messageCard(_error!, color: Ink.redSoft, textColor: Ink.red)
            else if (me == null)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: Text('Φόρτωση…')),
              )
            else ...[
              _profileHeader(me),
              const SizedBox(height: 22),
              const _SectionLabel('ΡΥΘΜΙΣΕΙΣ'),
              const SizedBox(height: 8),
              _menuCard(
                icon: const Icon(Icons.visibility_outlined, color: Ink.muted),
                title: 'Το κρεμμύδι μου',
                subtitle: _privacy == null
                    ? null
                    : 'Σε βρίσκουν ${layerPeople(_privacy!.seenLayer)}',
                onTap: () => _open(OnionScreen(api: widget.api)),
              ),
              const SizedBox(height: 8),
              _menuCard(
                icon: const Icon(Icons.tune_rounded, color: Ink.muted),
                title: 'Ταξιδεύω έτσι',
                onTap: () => _open(PrefsScreen(api: widget.api)),
              ),
              const SizedBox(height: 8),
              _menuCard(
                icon: const Icon(Icons.group_outlined, color: Ink.muted),
                title: 'Ομάδες',
                onTap: () => _open(GroupsScreen(api: widget.api)),
              ),
              const SizedBox(height: 8),
              _menuCard(
                icon: const WheelGlyph(size: 22),
                title: 'Το αυτοκίνητό μου',
                subtitle: 'Μάρκα, μοντέλο, καύσιμο, πινακίδα',
                onTap: _openDriverSetup,
              ),
              const SizedBox(height: 8),
              _menuCard(
                icon: const Icon(Icons.route_rounded, color: Ink.amberIcon),
                title: 'Οι αγγελίες μου',
                onTap: _openMyRoutes,
              ),
              const SizedBox(height: 8),
              _menuCard(
                icon: const Icon(Icons.payments_outlined, color: Ink.muted),
                title: 'Πώς με πληρώνουν',
                onTap: () => _open(PaymentScreen(api: widget.api)),
              ),
              const SizedBox(height: 8),
              _menuCard(
                icon: const Icon(Icons.block_rounded, color: Ink.muted),
                title: 'Αποκλεισμένοι',
                onTap: _openBlocked,
              ),
              const SizedBox(height: 22),
              const _SectionLabel('ΛΟΓΑΡΙΑΣΜΟΣ'),
              const SizedBox(height: 8),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      OutlinedButton(
                        onPressed: _signOut,
                        child: const Text('Αποσύνδεση'),
                      ),
                      const SizedBox(height: 6),
                      TextButton(
                        onPressed: _deleteAccount,
                        style: TextButton.styleFrom(
                          foregroundColor: Ink.danger,
                        ),
                        child: const Text('Διαγραφή λογαριασμού'),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _profileHeader(Me me) {
    final displayName = me.name.isEmpty ? 'Χωρίς όνομα' : me.name;
    final initials = displayName
        .trim()
        .split(RegExp(r'\s+'))
        .where((word) => word.isNotEmpty)
        .take(2)
        .map((word) => word.characters.first)
        .join()
        .toUpperCase();
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Avatar(initials: initials.isEmpty ? '?' : initials, size: 58),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    displayName,
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    me.phone,
                    style: const TextStyle(color: Ink.muted, fontSize: 13),
                  ),
                  if (me.rating != null) ...[
                    const SizedBox(height: 10),
                    _ratingBadge(me.rating!),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _ratingBadge(double rating) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
    decoration: BoxDecoration(
      color: Ink.amberSoft,
      borderRadius: BorderRadius.circular(999),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Icon(Icons.star_rounded, size: 16, color: Ink.amberIcon),
        const SizedBox(width: 4),
        Text(
          rating.toStringAsFixed(1),
          style: monoStyle(size: 12, color: Ink.amberInk),
        ),
      ],
    ),
  );

  Widget _menuCard({
    required Widget icon,
    required String title,
    String? subtitle,
    required VoidCallback onTap,
  }) {
    return Card(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(Ink.radiusCard),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              SizedBox(width: 28, child: Center(child: icon)),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    if (subtitle != null) ...[
                      const SizedBox(height: 3),
                      Text(
                        subtitle,
                        style: const TextStyle(color: Ink.muted, fontSize: 12),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              const Icon(Icons.chevron_right_rounded, color: Ink.muted),
            ],
          ),
        ),
      ),
    );
  }

  Widget _messageCard(
    String message, {
    required Color color,
    required Color textColor,
  }) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(Ink.radiusCard),
    ),
    child: Text(
      message,
      style: TextStyle(color: textColor, fontWeight: FontWeight.w600),
    ),
  );
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.label);

  final String label;

  @override
  Widget build(BuildContext context) => Text(
    label,
    style: const TextStyle(
      color: Ink.muted,
      fontSize: 11.5,
      fontWeight: FontWeight.w800,
      letterSpacing: 0.6,
    ),
  );
}
