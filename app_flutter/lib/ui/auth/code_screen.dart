import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/athens_time.dart';
import '../../data/api.dart';
import '../app_scope.dart';
import '../messages.dart';
import '../road/drawings.dart';
import '../road/tokens.dart';
import '../road/widgets.dart';
import 'about_screen.dart';
import 'parts.dart';
import 'phone_screen.dart';

/// Six digits, and then either a session or a ticket to finish signing up.
class CodeScreen extends StatefulWidget {
  const CodeScreen({
    super.key,
    required this.api,
    required this.phone,
    this.devCode,
  });

  final Api api;
  final String phone;

  /// Present only when the server runs with DEV_MODE and hands the code back
  /// instead of texting it. Then the field starts full, and the tester is not
  /// sent to a log file they cannot reach.
  final String? devCode;

  @override
  State<CodeScreen> createState() => _CodeScreenState();
}

class _CodeScreenState extends State<CodeScreen>
    with SingleTickerProviderStateMixin {
  late final TextEditingController _code = TextEditingController(
    text: widget.devCode ?? '',
  );

  /// The car crossing the road the six boxes became.
  late final AnimationController _drive = AnimationController(
    vsync: this,
    duration: Road.scene,
  );

  bool _busy = false;
  bool _right = false;
  String? _error;

  @override
  void dispose() {
    _code.dispose();
    _drive.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_code.text.length != 6 || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await widget.api.verifyOtp(widget.phone, _code.text);
      if (!mounted) return;
      setState(() => _right = true);
      if (!MediaQuery.disableAnimationsOf(context)) {
        await _drive.forward(from: 0);
        if (!mounted) return;
      }
      if (result.signupToken != null) {
        setState(() => _right = false);
        Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) =>
                AboutScreen(api: widget.api, signupToken: result.signupToken!),
          ),
        );
        return;
      }
      // The tokens are already stored by verifyOtp; this only says where to go.
      AppScope.of(context).onSignedIn();
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = failureText(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _resend() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final devCode = await widget.api.requestOtp(widget.phone);
      if (!mounted) return;
      if (devCode != null) _code.text = devCode;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Σου στείλαμε νέο κωδικό.')));
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = failureText(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Six boxes drawn under one invisible field, so paste and autofill work.
  Widget _cells(Road r) => SizedBox(
    height: 68,
    child: Stack(
      children: [
        Positioned.fill(
          child: ExcludeSemantics(
            child: Row(
              children: [
                for (var k = 0; k < 6; k++) ...[
                  if (k > 0) const SizedBox(width: 8),
                  Expanded(
                    child: Container(
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: r.fill,
                        borderRadius: BorderRadius.circular(12),
                        border: k == _code.text.length
                            ? Border.all(color: r.blue, width: 2)
                            : null,
                      ),
                      child: FittedBox(
                        child: Text(
                          k < _code.text.length ? _code.text[k] : '',
                          style: const TextStyle(
                            fontSize: 34,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        Positioned.fill(
          child: TextSelectionTheme(
            // Nothing of the field itself may show over the boxes.
            data: const TextSelectionThemeData(
              selectionColor: Colors.transparent,
              selectionHandleColor: Colors.transparent,
            ),
            child: Semantics(
              label: 'Κωδικός',
              child: TextField(
                controller: _code,
                autofocus: true,
                expands: true,
                maxLines: null,
                showCursor: false,
                keyboardType: TextInputType.number,
                autofillHints: const [AutofillHints.oneTimeCode],
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(6),
                ],
                style: const TextStyle(color: Colors.transparent),
                onChanged: (_) => setState(() {}),
                onSubmitted: (_) => _submit(),
                decoration: const InputDecoration(border: InputBorder.none),
              ),
            ),
          ),
        ),
      ],
    ),
  );

  Widget _road() => ExcludeSemantics(
    child: Container(
      height: 68,
      clipBehavior: Clip.hardEdge,
      decoration: BoxDecoration(
        color: Road.inkLight,
        borderRadius: BorderRadius.circular(8),
      ),
      child: AnimatedBuilder(
        animation: _drive,
        builder: (context, _) => Stack(
          children: [
            Align(
              alignment: Alignment(-1.4 + 2.8 * _drive.value, 0),
              child: const CarSide(width: 60),
            ),
          ],
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final r = Road.of(context);
    final expires = widget.api.otpExpiresAt;
    final quietly = _busy ? null : _resend;
    return PopScope(
      canPop: !_right,
      child: AuthPage(
        body: [
          const RoadHead('Γράψε τον κωδικό'),
          const SizedBox(height: 8),
          Text(
            [
              'Στάλθηκε στο ${formatGreekMobile(widget.phone)}.',
              if (expires != null) 'Ισχύει έως ${athensHm(expires)}.',
            ].join(' '),
            style: TextStyle(color: r.text2, fontSize: 17),
          ),
          const SizedBox(height: 28),
          if (_right) ...[
            _road(),
            const SizedBox(height: 8),
            Text(
              'Σωστός. Πάμε.',
              style: TextStyle(
                color: r.link,
                fontSize: 17,
                fontWeight: FontWeight.w600,
              ),
            ),
          ] else
            _cells(r),
          if (_error != null) AuthError(_error!),
        ],
        footer: [
          RoadButton(
            'Συνέχεια',
            busy: _busy,
            onPressed: _code.text.length == 6 ? _submit : null,
          ),
          AuthPair(
            RoadButton(
              'Στείλε νέο',
              kind: RoadButtonKind.quiet,
              onPressed: quietly,
            ),
            RoadButton(
              'Άλλος αριθμός',
              kind: RoadButtonKind.quiet,
              onPressed: _busy ? null : () => Navigator.of(context).maybePop(),
            ),
          ),
        ],
      ),
    );
  }
}
