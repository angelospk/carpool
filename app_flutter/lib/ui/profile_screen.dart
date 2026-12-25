import 'package:flutter/material.dart' hide Ink;

import '../data/api.dart';
import '../data/contact.dart';
import '../data/models.dart';
import '../data/rules.dart';
import 'app_scope.dart';
import 'auth/identity.dart';
import 'auth/link_identity.dart';
import 'blocked_screen.dart';
import 'circle/groups_screen.dart';
import 'circle/onion.dart';
import 'circle/onion_screen.dart';
import 'circle/prefs_screen.dart';
import 'guide/guide_screen.dart';
import 'channels/channels_screen.dart';
import 'music/music_screen.dart';
import 'road/widgets.dart';
import 'rules/rules_screen.dart';
import 'support/support_screen.dart';
import 'delete_account_screen.dart';
import 'driver_setup_screen.dart';
import 'money/payment_screen.dart';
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
    this.identity = appIdentity,
  });

  final IdentitySource identity;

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

  /// The summaries under the rows; a row without one says nothing.
  String? _travel;
  String? _rules;
  String? _safety;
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
    await Future.wait([_loadPrivacy(), _loadSummaries()]);
  }

  Future<void> _loadSummaries() async {
    Future<void> one(Future<String?> Function() read, void Function(String?) set) async {
      try {
        final value = await read();
        if (mounted) setState(() => set(value));
      } catch (_) {
        // The row opens its screen without a summary.
      }
    }

    await Future.wait([
      one(() async => travelSummary(await widget.api.travelPrefs()), (v) => _travel = v),
      one(() async {
        final on = (await widget.api.rules()).rules.where((r) => r.enabled).length;
        return on == 0 ? null : (on == 1 ? '1 ενεργός' : '$on ενεργοί');
      }, (v) => _rules = v),
      one(() async {
        final contact = await widget.api.safetyContact();
        return contact == null ? null : 'Επαφή ασφαλείας: ${contact.name}';
      }, (v) => _safety = v),
    ]);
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
              _row('Eye', 'Το κρεμμύδι μου',
                  _privacy == null ? null : 'Σε βρίσκουν ${layerPeople(_privacy!.seenLayer)}',
                  () => _open(OnionScreen(api: widget.api))),
              _row('Navigation', 'Τι μπορώ να κάνω', null, () => _open(GuideScreen(api: widget.api))),
              _row('Settings', 'Ταξιδεύω έτσι', _travel, () => _open(PrefsScreen(api: widget.api))),
              _row('Music', 'Μουσική', null, () => _open(MusicScreen(api: widget.api))),
              _row('Repeat', 'Οι κανόνες μου', _rules, () => _open(RulesScreen(api: widget.api))),
              _row('Car', 'Το αμάξι μου', null, _openDriverSetup),
              _row('Phone', 'Επικοινωνία και επαφή ασφαλείας', _safety,
                  () => _open(ChannelsScreen(api: widget.api))),
              _row('Users', 'Ομάδες', null, () => _open(GroupsScreen(api: widget.api))),
              _row('Route', 'Οι αγγελίες μου', null, _openMyRoutes),
              _row('Coins', 'Πώς με πληρώνουν', null, () => _open(PaymentScreen(api: widget.api))),
              _row('Heart', 'Στήριξε το έργο', null, () => _open(SupportScreen(api: widget.api))),
              _row('Ban', 'Αποκλεισμένοι', null, _openBlocked),
              const SizedBox(height: 22),
              const _SectionLabel('ΛΟΓΑΡΙΑΣΜΟΣ'),
              const SizedBox(height: 8),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      LinkIdentity(api: widget.api, identity: widget.identity),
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

  Widget _row(String icon, String title, String? sub, VoidCallback onTap) =>
      RoadRow(icon: icon, title: title, sub: sub, onTap: onTap);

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

/// «Χωρίς κάπνισμα, ησυχία»: the two answers that say most, or null.
String? travelSummary(List<TravelPref> prefs) {
  const words = {
    'smoking': ['χωρίς κάπνισμα', 'κάπνισμα σε στάση', 'καπνίζω'],
    'talk': ['ησυχία', 'λίγη κουβέντα', 'πολλή κουβέντα'],
    'pets': ['χωρίς ζώα', 'ζώα σε κλουβί', 'ζώα ναι'],
    'music': ['χωρίς μουσική', 'μουσική σιγά', 'μουσική δυνατά'],
  };
  final said = [
    for (final entry in words.entries)
      for (final p in prefs)
        if (p.topic == entry.key) entry.value[p.value],
  ].take(2).join(', ');
  if (said.isEmpty) return null;
  return said[0].toUpperCase() + said.substring(1);
}
