import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../data/api.dart';
import '../../data/signin.dart';
import '../app_scope.dart';
import '../messages.dart';
import '../road/tokens.dart';
import '../road/widgets.dart';
import 'about_screen.dart';
import 'code_screen.dart';
import 'identity.dart';
import 'parts.dart';

/// Greek mobile numbers, as somebody types them, and as the server wants them.
///
/// E.164 with the +30 country code and no spaces. Everything the person might
/// type — "+30 690 000 0000", "00306900000000", "690 000 0000" — becomes the
/// same string, so a number is one account rather than three.
String? normaliseGreekMobile(String typed) {
  var text = typed.replaceAll(RegExp(r'[^0-9+]'), '');
  if (text.startsWith('+')) {
    text = text.substring(1);
  }
  if (text.startsWith('0030')) text = text.substring(4);
  if (text.startsWith('30') && text.length == 12) text = text.substring(2);
  if (text.length != 10) return null;
  if (!text.startsWith('6') && !text.startsWith('9')) return null;
  return '+30$text';
}

bool looksLikeGreekMobile(String typed) => normaliseGreekMobile(typed) != null;

/// The number as the screen shows it: «690 000 0000».
String formatGreekMobile(String typed) {
  final normalised = normaliseGreekMobile(typed);
  if (normalised == null) return typed;
  final digits = normalised.substring(3);
  return '${digits.substring(0, 3)} ${digits.substring(3, 6)} ${digits.substring(6)}';
}

/// The phone number, or Google and Apple.
class PhoneScreen extends StatefulWidget {
  const PhoneScreen({
    super.key,
    required this.api,
    this.identity = appIdentity,
  });

  final Api api;
  final IdentitySource identity;

  @override
  State<PhoneScreen> createState() => _PhoneScreenState();
}

class _PhoneScreenState extends State<PhoneScreen> {
  final TextEditingController _phone = TextEditingController();
  bool _busy = false;
  String? _error;

  bool get _valid => looksLikeGreekMobile(_phone.text);

  @override
  void dispose() {
    _phone.dispose();
    super.dispose();
  }

  /// One call at a time, its refusal shown under the field.
  Future<void> _run(Future<void> Function() call) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await call();
    } catch (error) {
      if (mounted) setState(() => _error = failureText(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _sendCode() async {
    final phone = normaliseGreekMobile(_phone.text);
    if (phone == null) return;
    await _run(() async {
      final devCode = await widget.api.requestOtp(phone);
      if (!mounted) return;
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) =>
              CodeScreen(api: widget.api, phone: phone, devCode: devCode),
        ),
      );
    });
  }

  Future<void> _signInWith(
    SignInProvider provider,
    IdentityProvider credential,
  ) => _run(() async {
    final IdentitySignInResult result;
    try {
      result = await SignInClient(widget.api).signIn(provider, credential);
    } on ApiException catch (error) {
      // A server with no verifier has no such route.
      if (error.status != 404) rethrow;
      if (mounted) {
        setState(
          () => _error = 'Η είσοδος με Google ή Apple δεν είναι διαθέσιμη.',
        );
      }
      return;
    }
    if (!mounted) return;
    if (result.hasSession) {
      AppScope.of(context).onSignedIn();
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => AboutScreen(
          api: widget.api,
          signupToken: result.signupToken!,
          identitySignup: true,
          initialName: result.displayName ?? '',
          contactPhone: normaliseGreekMobile(_phone.text),
        ),
      ),
    );
  });

  @override
  Widget build(BuildContext context) {
    final r = Road.of(context);
    final google = widget.identity(SignInProvider.google);
    final apple = widget.identity(SignInProvider.apple);
    Widget provider(String label, SignInProvider p, IdentityProvider c) =>
        RoadButton(
          label,
          kind: RoadButtonKind.quiet,
          onPressed: _busy ? null : () => _signInWith(p, c),
        );
    return AuthPage(
      body: [
        const RoadHead('Ποιο είναι το κινητό σου;'),
        const SizedBox(height: 8),
        Text(
          'Θα σου στείλουμε κωδικό με SMS. Ο αριθμός δεν φαίνεται σε κανέναν πριν συμφωνήσετε.',
          style: TextStyle(color: r.text2, fontSize: 17, height: 1.3),
        ),
        const SizedBox(height: 24),
        Builder(
          builder: (context) => TextField(
            controller: _phone,
            keyboardType: TextInputType.phone,
            autofocus: true,
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp(r'[0-9+ ]')),
            ],
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _sendCode(),
            style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w600),
            decoration:
                authFieldDecoration(
                  context,
                  error: _phone.text.trim().length > 4 && !_valid
                      ? 'Ελληνικό κινητό, 10 ψηφία'
                      : null,
                ).copyWith(
                  prefixIcon: const Padding(
                    padding: EdgeInsets.only(left: 16, right: 12),
                    child: Text('+30', style: TextStyle(fontSize: 30)),
                  ),
                  prefixIconConstraints: const BoxConstraints(),
                ),
          ),
        ),
        if (_error != null) AuthError(_error!),
      ],
      footer: [
        RoadButton(
          'Στείλε κωδικό',
          busy: _busy,
          onPressed: _valid ? _sendCode : null,
        ),
        if (google != null && apple != null) ...[
          AuthPair(
            provider('Google', SignInProvider.google, google),
            provider('Apple', SignInProvider.apple, apple),
          ),
          const SizedBox(height: 12),
          Text(
            'Και με αυτά, το κινητό το ζητάμε μία φορά',
            textAlign: TextAlign.center,
            style: TextStyle(color: r.text2, fontSize: 15),
          ),
        ],
      ],
    );
  }
}
