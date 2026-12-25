import 'package:flutter/material.dart';

import '../../data/api.dart';
import '../messages.dart';
import '../road/tokens.dart';
import '../road/widgets.dart';

/// How a driver is paid. Their passengers see it after the ride; the app does
/// not handle or check any money.
class PaymentScreen extends StatefulWidget {
  const PaymentScreen({super.key, required this.api});

  final Api api;

  @override
  State<PaymentScreen> createState() => _PaymentScreenState();
}

class _PaymentScreenState extends State<PaymentScreen> {
  final _revolut = TextEditingController();
  final _iris = TextEditingController();
  bool _loaded = false;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _revolut.dispose();
    _iris.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final handles = await widget.api.payment();
      if (!mounted) return;
      _revolut.text = handles.revolutTag ?? '';
      _iris.text = handles.irisPhone ?? '';
      setState(() => _loaded = true);
    } catch (error) {
      if (mounted) setState(() => _error = failureText(error));
    }
  }

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.api.setPayment(revolutTag: _revolut.text, irisPhone: _iris.text);
      if (mounted) Navigator.pop(context);
    } catch (error) {
      if (mounted) setState(() => _error = failureText(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = Road.of(context);
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
                children: [
                  const RoadHead('Πώς με πληρώνουν'),
                  Text('Τα βλέπουν μόνο οι επιβάτες σου, στο τέλος. Η εφαρμογή δεν πιάνει χρήματα.',
                      style: TextStyle(color: r.text2, fontSize: 16)),
                  const SizedBox(height: 14),
                  TextField(
                    key: const Key('pay-iris'),
                    controller: _iris,
                    enabled: _loaded,
                    keyboardType: TextInputType.phone,
                    decoration: const InputDecoration(labelText: 'Κινητό για IRIS'),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    key: const Key('pay-revolut'),
                    controller: _revolut,
                    enabled: _loaded,
                    autocorrect: false,
                    decoration: const InputDecoration(labelText: 'Revolut, το όνομα χρήστη'),
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 10),
                    Text(_error!, style: TextStyle(color: r.bad)),
                    if (!_loaded) TextButton(onPressed: _load, child: const Text('Δοκίμασε ξανά')),
                  ],
                ],
              ),
            ),
            RoadFooter(children: [
              RoadButton('Έτοιμο', busy: _busy, onPressed: _loaded ? _save : null),
            ]),
          ],
        ),
      ),
    );
  }
}
