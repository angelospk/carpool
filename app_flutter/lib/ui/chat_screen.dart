import 'package:flutter/material.dart' hide Ink;

import '../data/api.dart';
import 'trip_chat.dart';

/// «Μήνυμα»: the chat of one trip, on its own screen.
class ChatScreen extends StatelessWidget {
  const ChatScreen({
    super.key,
    required this.api,
    required this.tripId,
    required this.myId,
    this.poll = const Duration(seconds: 10),
  });

  final Api api;
  final String tripId;
  final String? myId;
  final Duration poll;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Μηνύματα')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 18),
          children: [TripChat(api: api, tripId: tripId, myId: myId, poll: poll)],
        ),
      ),
    );
  }
}
