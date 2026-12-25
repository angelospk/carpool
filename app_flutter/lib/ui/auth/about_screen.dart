import 'package:flutter/material.dart';

import '../../data/api.dart';
import '../../data/models.dart';
import '../app_scope.dart';
import '../messages.dart';
import '../place_search.dart';
import '../road/tokens.dart';
import '../road/widgets.dart';
import 'parts.dart';

const List<String> _months = [
  'Ιανουαρίου',
  'Φεβρουαρίου',
  'Μαρτίου',
  'Απριλίου',
  'Μαΐου',
  'Ιουνίου',
  'Ιουλίου',
  'Αυγούστου',
  'Σεπτεμβρίου',
  'Οκτωβρίου',
  'Νοεμβρίου',
  'Δεκεμβρίου',
];

/// What is wrong with this birth date, or null. A date nobody was born on is
/// wrong; only a possible one can be too young.
String? birthDateProblem(DateTime born, DateTime now) {
  final today = DateTime(now.year, now.month, now.day);
  if (!born.isBefore(today) || born.year < 1900) {
    return 'Η ημερομηνία γέννησης δεν είναι σωστή.';
  }
  final adultOn = DateTime(born.year + 18, born.month, born.day);
  return adultOn.isAfter(today) ? 'Πρέπει να είσαι 18 ετών.' : null;
}

/// Joining, once the number or the Google or Apple account is proved. The
/// server decides whether this pilot needs an invite code, and it decides
/// whether the birthday is old enough.
class AboutScreen extends StatefulWidget {
  const AboutScreen({
    super.key,
    required this.api,
    required this.signupToken,
    this.identitySignup = false,
    this.initialName = '',
    this.contactPhone,
  });

  final Api api;
  final String signupToken;

  /// The ticket is from Google or Apple, not from a phone code.
  final bool identitySignup;
  final String initialName;

  /// A number typed before Google or Apple, kept as the one to be called on.
  final String? contactPhone;

  @override
  State<AboutScreen> createState() => _AboutScreenState();
}

class _AboutScreenState extends State<AboutScreen> {
  late final TextEditingController _name = TextEditingController(
    text: widget.initialName,
  );
  final TextEditingController _invite = TextEditingController();

  Place? _home;
  DateTime? _born;

  /// What the server calls it; null is «Δεν λέω», which sends nothing.
  String? _gender;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _invite.dispose();
    super.dispose();
  }

  String? get _dateProblem =>
      _born == null ? null : birthDateProblem(_born!, DateTime.now());

  bool get _ready =>
      _name.text.trim().isNotEmpty &&
      _home != null &&
      _born != null &&
      _dateProblem == null;

  Future<void> _pickHome() async {
    final place = await pickPlace(context, widget.api, title: 'Πόλη ή χωριό');
    if (place == null || !mounted) return;
    setState(() => _home = place);
  }

  Future<void> _pickBirthDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _born ?? DateTime(now.year - 25, now.month, now.day),
      firstDate: DateTime(1900),
      lastDate: now,
      helpText: 'Ημερομηνία γέννησης',
      initialEntryMode: DatePickerEntryMode.calendarOnly,
    );
    if (picked == null || !mounted) return;
    setState(() {
      _born = picked;
      _error = null;
    });
  }

  Future<void> _join() {
    final born = _born!;
    final date =
        '${born.year}-${born.month.toString().padLeft(2, '0')}-${born.day.toString().padLeft(2, '0')}';
    final code = _invite.text.trim().toUpperCase();
    final complete = widget.identitySignup
        ? widget.api.completeIdentitySignup
        : widget.api.completeSignup;
    return complete(
      signupToken: widget.signupToken,
      name: _name.text.trim(),
      homePlaceId: _home!.id,
      dateOfBirth: date,
      inviteCode: code.isEmpty ? null : code,
    );
  }

  Future<void> _submit() async {
    if (!_ready || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await _join();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        // The Google or Apple ticket has no code to ask for again.
        _error =
            widget.identitySignup &&
                error is ApiException &&
                error.code == 'invalid_token'
            ? 'Πέρασε η ώρα. Ξεκίνα ξανά.'
            : failureText(error);
      });
      return;
    }
    // The account exists now. What follows is optional, and a failure there
    // must not keep somebody out: it is said, and they go in.
    String? lost;
    try {
      if (_gender != null) {
        await widget.api.updateProfile({'gender': _gender});
      }
      final phone = widget.contactPhone;
      if (phone != null) await widget.api.setContactPhone(phone);
    } catch (error) {
      lost = failureText(error);
    }
    if (!mounted) return;
    if (lost != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(lost)));
    }
    AppScope.of(context).onSignedIn();
  }

  Widget _pick(String label, String? value, VoidCallback onTap) => Builder(
    builder: (context) {
      final r = Road.of(context);
      return Semantics(
        button: true,
        child: Material(
          color: r.fill,
          borderRadius: BorderRadius.circular(14),
          child: InkWell(
            onTap: _busy ? null : onTap,
            borderRadius: BorderRadius.circular(14),
            child: Container(
              constraints: const BoxConstraints(minHeight: 60),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(label, style: TextStyle(color: r.text2, fontSize: 14)),
                  if (value != null)
                    Text(
                      value,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );

  @override
  Widget build(BuildContext context) {
    final r = Road.of(context);
    final home = _home;
    final born = _born;
    final problem = _dateProblem;
    return AuthPage(
      body: [
        const RoadHead('Πώς σε λένε;'),
        const SizedBox(height: 20),
        Builder(
          builder: (context) => TextField(
            controller: _name,
            textCapitalization: TextCapitalization.words,
            onChanged: (_) => setState(() {}),
            decoration: authFieldDecoration(context, label: 'Όνομα'),
          ),
        ),
        const SizedBox(height: 10),
        _pick(
          'Πόλη ή χωριό',
          home == null
              ? null
              : home.area.isEmpty
              ? home.name
              : '${home.name} · ${home.area}',
          _pickHome,
        ),
        const SizedBox(height: 10),
        _pick(
          'Ημερομηνία γέννησης, δεν φαίνεται πουθενά',
          born == null
              ? null
              : '${born.day} ${_months[born.month - 1]} ${born.year}',
          _pickBirthDate,
        ),
        if (problem != null) AuthError(problem),
        const SizedBox(height: 10),
        Builder(
          builder: (context) => TextField(
            controller: _invite,
            textCapitalization: TextCapitalization.characters,
            autocorrect: false,
            decoration: authFieldDecoration(
              context,
              label: 'Κωδικός πρόσκλησης, αν έχεις',
              hint: 'Προαιρετικό',
            ),
          ),
        ),
        const SizedBox(height: 16),
        const Text(
          'Φύλο, αν θες',
          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final (value, label) in const [
              ('female', 'Γυναίκα'),
              ('male', 'Άντρας'),
              ('non_binary', 'Non-binary'),
              ('other', 'Άλλο'),
              (null, 'Δεν λέω'),
            ])
              RoadChip(
                label,
                on: _gender == value,
                onTap: () => setState(() => _gender = value),
              ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          'Δεν φαίνεται στο προφίλ. Το χρειάζεται μόνο το φίλτρο «Μόνο γυναίκες».',
          style: TextStyle(color: r.text2, fontSize: 15),
        ),
        if (_error != null) AuthError(_error!),
      ],
      footer: [
        RoadButton('Έτοιμο', busy: _busy, onPressed: _ready ? _submit : null),
      ],
    );
  }
}
