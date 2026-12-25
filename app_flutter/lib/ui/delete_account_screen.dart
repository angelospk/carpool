import 'package:flutter/material.dart' hide Ink;
import 'package:flutter/services.dart';

import '../data/api.dart';
import '../data/signin.dart';
import 'auth/identity.dart';
import 'messages.dart';
import 'theme.dart';
import 'appearance.dart';

/// The last step of deletion: the SMS code, and the button that ends it.
class DeleteAccountScreen extends StatefulWidget {
  const DeleteAccountScreen({
    super.key,
    required this.api,
    required this.onDeleted,
    this.identity = appIdentity,
  });

  final Api api;

  /// For an account with no login phone, which no SMS code can delete.
  final IdentitySource identity;

  /// Where a deleted account lands: the app's signed-out screen.
  final Future<void> Function() onDeleted;

  @override
  State<DeleteAccountScreen> createState() => _DeleteAccountScreenState();
}

class _DeleteAccountScreenState extends State<DeleteAccountScreen> {
  final TextEditingController _code = TextEditingController();

  bool _loading = true;
  bool _busy = false;
  String? _error;

  /// The server did not send a code, so the screen must not say it did.
  bool _sendFailed = false;

  /// No login phone: the proof is a new Google or Apple token.
  bool _byIdentity = false;

  @override
  void initState() {
    super.initState();
    _requestCode();
  }

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  /// Asks for the code once, and fills it in while the server is in dev mode.
  Future<void> _requestCode() async {
    try {
      final devCode = await widget.api.requestDeleteCode();
      if (!mounted) return;
      setState(() {
        if (devCode != null) _code.text = devCode;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _byIdentity =
            error is ApiException && error.code == 'identity_required';
        _sendFailed = !_byIdentity;
        if (!_byIdentity) _error = failureText(error);
      });
    }
  }

  bool get _ready => _code.text.length == 6 && !_busy;

  Future<void> _delete() async {
    if (!_ready) return;
    await _erase(() => widget.api.deleteAccount(_code.text));
  }

  Future<void> _deleteWith(SignInProvider provider) async {
    final credential = widget.identity(provider);
    if (_busy || credential == null) return;
    await _erase(
      () async => widget.api.deleteAccountWithIdentity(
        provider.name,
        await credential.identityToken(),
      ),
    );
  }

  Future<void> _erase(Future<void> Function() call) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await call();
      if (!mounted) return;
      await widget.onDeleted();
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _error = failureText(e));
    } catch (_) {
      if (!mounted) return;
      setState(() => _error = 'Κάτι πήγε στραβά');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  List<Widget> _identityButtons() {
    final buttons = <Widget>[
      for (final (provider, name) in const [
        (SignInProvider.google, 'Google'),
        (SignInProvider.apple, 'Apple'),
      ])
        if (widget.identity(provider) != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: FilledButton(
              onPressed: _busy ? null : () => _deleteWith(provider),
              child: Text('Διαγραφή με $name'),
            ),
          ),
    ];
    return buttons.isEmpty
        ? const [Text('Η διαγραφή από την εφαρμογή δεν είναι διαθέσιμη ακόμα.')]
        : buttons;
  }

  @override
  Widget build(BuildContext context) => LightOnly(builder: _page);

  Widget _page(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Διαγραφή λογαριασμού')),
      body: SafeArea(
        child: _loading
            ? const Padding(
                padding: EdgeInsets.all(24),
                child: Text('Φόρτωση…'),
              )
            : SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: Ink.redSoft,
                        borderRadius: BorderRadius.circular(Ink.radiusCard),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Icon(
                            Icons.warning_amber_rounded,
                            color: Ink.red,
                            size: 23,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Η διαγραφή είναι οριστική',
                                  style: TextStyle(
                                    color: Ink.red,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                const Text(
                                  'Μετά την επιβεβαίωση δεν γίνεται επαναφορά του λογαριασμού.',
                                  style: TextStyle(
                                    color: Ink.red,
                                    fontSize: 13,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (!_sendFailed && !_byIdentity) ...[
                      const SizedBox(height: 14),
                      const Card(
                        child: Padding(
                          padding: EdgeInsets.all(14),
                          child: Text('Σου στείλαμε κωδικό με SMS'),
                        ),
                      ),
                    ],
                    if (!_byIdentity) ...[
                    const SizedBox(height: 12),
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: TextField(
                          controller: _code,
                          keyboardType: TextInputType.number,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                            LengthLimitingTextInputFormatter(6),
                          ],
                          decoration: InputDecoration(
                            labelText: 'Κωδικός',
                            counterText: '${_code.text.length}/6',
                          ),
                          enabled: !_busy,
                          onChanged: (_) => setState(() {}),
                        ),
                      ),
                    ),
                    ],
                    if (_error != null) ...[
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: Ink.redSoft,
                          borderRadius: BorderRadius.circular(
                            Ink.radiusControl,
                          ),
                        ),
                        child: Text(
                          _error!,
                          style: const TextStyle(
                            color: Ink.red,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 20),
                    if (!_byIdentity)
                      FilledButton(
                        onPressed: _ready ? _delete : null,
                        child: const Text('Διαγραφή λογαριασμού'),
                      )
                    else
                      ..._identityButtons(),
                  ],
                ),
              ),
      ),
    );
  }
}
