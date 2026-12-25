import 'package:flutter/material.dart';

import '../messages.dart';
import '../road/tokens.dart';
import '../road/widgets.dart';

/// A screen under «Εγώ»: the question, what answers it, and at most a footer.
class MePage extends StatelessWidget {
  const MePage({
    super.key,
    required this.title,
    required this.children,
    this.back = true,
    this.trailing,
    this.footer,
    this.error,
    this.loading = false,
    this.onRetry,
  });

  final String title;
  final List<Widget> children;
  final bool back;
  final Widget? trailing;
  final Widget? footer;
  final String? error;
  final bool loading;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final r = Road.of(context);
    return Scaffold(
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                children: [
                  RoadHead(title, back: back, trailing: trailing),
                  const SizedBox(height: 8),
                  if (error != null) ...[
                    Text(error!, style: TextStyle(color: r.bad, fontSize: 16)),
                    if (onRetry != null)
                      TextButton(onPressed: onRetry, child: const Text('Δοκίμασε ξανά')),
                  ],
                  if (loading && error == null)
                    const Padding(
                      padding: EdgeInsets.all(24),
                      child: Center(child: CircularProgressIndicator()),
                    ),
                  ...children,
                ],
              ),
            ),
            ?footer,
          ],
        ),
      ),
    );
  }
}

/// Reads once when the screen opens and again on «Δοκίμασε ξανά», and says
/// what went wrong with a write.
mixin MeLoad<W extends StatefulWidget, T> on State<W> {
  T? data;
  String? error;
  int _reads = 0;

  Future<T> read();

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    final read_ = ++_reads;
    if (error != null) setState(() => error = null);
    try {
      final value = await read();
      if (mounted && read_ == _reads) setState(() => data = value);
    } catch (e) {
      if (mounted && read_ == _reads) setState(() => error = failureText(e));
    }
  }

  /// Writes, then reads what the server now has. False when it was refused.
  Future<bool> save(Future<void> Function() write) async {
    if (error != null) setState(() => error = null);
    try {
      await write();
    } catch (e) {
      final text = failureText(e);
      await load();
      if (mounted) setState(() => error = text);
      return false;
    }
    await load();
    return true;
  }
}
