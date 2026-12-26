import 'package:flutter/material.dart' hide Ink;

import '../data/api.dart';
import '../data/models.dart';
import 'trip/chat_extras.dart';
import 'trip/common.dart';
import 'trip_chat.dart';
import 'appearance.dart';

/// «Μήνυμα»: the chat of one trip, on its own screen.
class ChatScreen extends StatefulWidget {
  const ChatScreen({
    super.key,
    required this.api,
    required this.tripId,
    required this.myId,
    this.poll = const Duration(seconds: 10),
    this.launcher,
  });

  final Api api;
  final String tripId;
  final String? myId;
  final Duration poll;
  final Launcher? launcher;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  Participant? _other;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final trip = await widget.api.trip(widget.tripId);
      if (mounted) setState(() => _other = counterpart(trip));
    } catch (_) {
      // The chat works without the call button and the other channels.
    }
  }

  @override
  Widget build(BuildContext context) => LightOnly(builder: _page);

  Widget _page(BuildContext context) {
    final other = _other;
    final phone = other?.phone;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Μηνύματα'),
        actions: [
          if (phone != null)
            IconButton(
              tooltip: 'Κλήση',
              icon: const Icon(Icons.call_outlined),
              onPressed: () => open(context, widget.launcher, Uri(scheme: 'tel', path: phone),
                  'Δεν μπόρεσα να ανοίξω την κλήση'),
            ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 18),
          children: [
            TripChat(
              api: widget.api,
              tripId: widget.tripId,
              myId: widget.myId,
              poll: widget.poll,
              beforeComposer:
                  other == null ? null : TalkElsewhere(person: other, launcher: widget.launcher),
            ),
          ],
        ),
      ),
    );
  }
}
