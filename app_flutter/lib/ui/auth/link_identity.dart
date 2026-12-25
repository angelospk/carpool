import 'package:flutter/material.dart';

import '../../data/api.dart';
import '../../data/signin.dart';
import '../messages.dart';
import 'identity.dart';

/// Adds Google or Apple to the account already signed in, so that it can be
/// signed in to that way too. A provider with no SDK here has no button.
class LinkIdentity extends StatefulWidget {
  const LinkIdentity({super.key, required this.api, this.identity = appIdentity});

  final Api api;
  final IdentitySource identity;

  @override
  State<LinkIdentity> createState() => _LinkIdentityState();
}

class _LinkIdentityState extends State<LinkIdentity> {
  static const _names = {
    SignInProvider.google: 'Google',
    SignInProvider.apple: 'Apple',
  };

  /// Linked from this screen: `GET /v1/me` does not say which already are.
  final _linked = <SignInProvider>{};
  bool _busy = false;
  String? _error;

  Future<void> _link(SignInProvider provider, IdentityProvider credential) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await SignInClient(widget.api).link(provider, credential);
      _linked.add(provider);
    } catch (e) {
      _error = failureText(e);
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final entry in _names.entries)
        if (widget.identity(entry.key) case final credential?) ...[
          OutlinedButton(
            onPressed: _busy || _linked.contains(entry.key)
                ? null
                : () => _link(entry.key, credential),
            child: Text(
              _linked.contains(entry.key)
                  ? 'Συνδέθηκε με ${entry.value}'
                  : 'Σύνδεση με ${entry.value}',
            ),
          ),
          const SizedBox(height: 6),
        ],
      if (_error != null)
        Semantics(
          liveRegion: true,
          child: Text(
            _error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ),
    ],
  );
}
