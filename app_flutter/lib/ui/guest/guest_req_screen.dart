import 'dart:async';

import 'package:flutter/material.dart';

import '../../data/api.dart';
import '../road/tokens.dart';

class GuestReqScreen extends StatefulWidget {
  const GuestReqScreen({
    super.key,
    required this.api,
    this.poll = const Duration(seconds: 10),
  });
  final Api api;
  final Duration poll;
  @override
  State<GuestReqScreen> createState() => _GuestReqScreenState();
}

class _GuestReqScreenState extends State<GuestReqScreen> {
  List<GuestRequest> requests = const [];
  Timer? timer;
  String? phone;
  String? message;
  bool busy = false;
  @override
  void initState() {
    super.initState();
    read();
    timer = Timer.periodic(widget.poll, (_) => read());
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  Future<void> read() async {
    try {
      final x = await widget.api.pendingGuestRequests();
      if (mounted) setState(() => requests = x);
    } catch (_) {}
  }

  Future<void> talk(GuestRequest x) async {
    setState(() => busy = true);
    try {
      final p = await widget.api.revealGuest(x.id);
      if (mounted) setState(() => phone = p);
    } catch (_) {
      if (mounted) setState(() => message = 'Δεν έγινε. Δοκίμασε ξανά');
    }
    if (mounted) setState(() => busy = false);
  }

  Future<void> answer(GuestRequest x, bool accept) async {
    var code = '';
    final value = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Πες τον τετραψήφιο κωδικό'),
        content: TextField(
          autofocus: true,
          keyboardType: TextInputType.number,
          maxLength: 4,
          onChanged: (v) => code = v,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('Άκυρο'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, code),
            child: const Text('Έλεγχος'),
          ),
        ],
      ),
    );
    if (value == null) return;
    setState(() => busy = true);
    try {
      await widget.api.answerGuest(x.id, value, accept: accept);
      if (mounted) {
        setState(
          () => message = accept ? 'Κλείστηκε η θέση' : 'Δεν κανονίστηκε',
        );
      }
      await read();
    } catch (_) {
      if (mounted) setState(() => message = 'Ο κωδικός δεν είναι σωστός');
    }
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final r = Road.of(context);
    final content = requests.isEmpty
        ? Center(
            child: Text(
              message ?? 'Κανένα αίτημα τώρα',
              style: const TextStyle(color: Colors.white, fontSize: 24),
              textAlign: TextAlign.center,
            ),
          )
        : ListView(
            children: [
              for (final x in requests)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: card(x, r),
                ),
            ],
          );
    return Theme(
      data: roadTheme(Brightness.dark),
      child: Scaffold(
        backgroundColor: Road.night,
        appBar: AppBar(
          backgroundColor: Road.night,
          foregroundColor: Colors.white,
          title: const Text('Ο οδηγός απαντά'),
        ),
        body: Padding(padding: const EdgeInsets.all(20), child: content),
      ),
    );
  }

  Widget card(GuestRequest x, Road r) => Card(
    color: r.fill,
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Παίρνεις τον ${x.name};',
            style: TextStyle(
              color: r.ink,
              fontSize: 23,
              fontWeight: FontWeight.bold,
            ),
          ),
          Text(
            '${x.destination} · ${x.seats} άτομα',
            style: TextStyle(color: r.text2, fontSize: 17),
          ),
          if (x.amount != null)
            Text(
              'Συνεισφορά έως ${x.amount!.toStringAsFixed(0)} €',
              style: TextStyle(color: r.text2),
            ),
          if (phone == null)
            FilledButton.icon(
              onPressed: busy ? null : () => talk(x),
              icon: const Icon(Icons.phone),
              label: const Text('Μίλα του πρώτα'),
            )
          else ...[
            Text(
              'Κινητό: $phone',
              style: TextStyle(color: r.ink, fontSize: 18),
            ),
            FilledButton(
              onPressed: busy ? null : () => answer(x, true),
              child: const Text('Τον παίρνω'),
            ),
            OutlinedButton(
              onPressed: busy ? null : () => answer(x, false),
              child: const Text('Δεν κανονίσαμε'),
            ),
          ],
        ],
      ),
    ),
  );
}
