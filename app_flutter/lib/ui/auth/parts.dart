import 'package:flutter/material.dart';

import '../road/tokens.dart';

/// The frame of the sign-in screens: the road theme, the question at the top,
/// the buttons at the bottom. It scrolls when the keyboard leaves no room.
class AuthPage extends StatelessWidget {
  const AuthPage({super.key, required this.body, required this.footer});

  final List<Widget> body;
  final List<Widget> footer;

  @override
  Widget build(BuildContext context) => Theme(
    data: roadTheme(Brightness.light),
    child: Scaffold(
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, box) => SingleChildScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: box.maxHeight),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: body,
                    ),
                    Padding(
                      padding: const EdgeInsets.only(top: 16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: footer,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// A refusal, in the words `failureText` chose.
class AuthError extends StatelessWidget {
  const AuthError(this.message, {super.key});

  final String message;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: Semantics(
      liveRegion: true,
      child: Text(
        message,
        style: TextStyle(
          color: Theme.of(context).colorScheme.error,
          fontSize: 16,
          fontWeight: FontWeight.w600,
        ),
      ),
    ),
  );
}

/// An outline all round that keeps the label inside the box, as `.field` does.
class _FieldBorder extends OutlineInputBorder {
  const _FieldBorder({super.borderRadius, super.borderSide});

  @override
  bool get isOutline => false;
}

/// The prototype's `.field`: filled, and outlined in blue while typed in.
InputDecoration authFieldDecoration(
  BuildContext context, {
  String? label,
  String? hint,
  String? error,
}) {
  final r = Road.of(context);
  InputBorder border(BorderSide side) =>
      _FieldBorder(borderRadius: BorderRadius.circular(14), borderSide: side);
  return InputDecoration(
    labelText: label,
    hintText: hint,
    errorText: error,
    errorMaxLines: 2,
    floatingLabelBehavior: hint == null ? null : FloatingLabelBehavior.always,
    filled: true,
    contentPadding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
    fillColor: r.fill,
    border: border(BorderSide.none),
    enabledBorder: border(BorderSide.none),
    focusedBorder: border(BorderSide(color: r.blue, width: 2)),
  );
}

/// Two quiet buttons side by side.
class AuthPair extends StatelessWidget {
  const AuthPair(this.left, this.right, {super.key});

  final Widget left;
  final Widget right;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 10),
    child: Row(
      children: [
        Expanded(child: left),
        const SizedBox(width: 10),
        Expanded(child: right),
      ],
    ),
  );
}
