import 'dart:async';

import 'package:flutter/material.dart' hide Ink;

import '../core/athens_time.dart';
import '../data/api.dart';
import '../data/models.dart';
import 'road/widgets.dart';
import 'theme.dart';
import 'trip/chat_extras.dart';

/// The chat of one trip: what was said, and a box to say more.
///
/// It sits inside the trip screen's list, so it lays itself out in a column and
/// never takes a scroll view of its own.
class TripChat extends StatefulWidget {
  const TripChat({
    super.key,
    required this.api,
    required this.tripId,
    required this.myId,
    this.poll = const Duration(seconds: 10),
    this.beforeComposer,
  });

  /// What sits between the messages and the box.
  final Widget? beforeComposer;

  final Api api;
  final String tripId;

  /// The caller on this trip; their own messages carry no name.
  final String? myId;

  final Duration poll;

  @override
  State<TripChat> createState() => _TripChatState();
}

class _TripChatState extends State<TripChat> with WidgetsBindingObserver {
  final TextEditingController _draft = TextEditingController();
  List<ChatMessage> _messages = const [];
  bool _loaded = false;
  bool _sending = false;
  bool _loading = false;

  /// The last message a read returned. A message sent from here is not one:
  /// somebody else's, sent a moment before it, may not have been read yet.
  ChatMessage? _cursor;
  String? _error;
  Timer? _timer;
  AppLifecycleState _lifecycle = AppLifecycleState.resumed;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _load();
    });
    if (widget.poll > Duration.zero) {
      _timer = Timer.periodic(widget.poll, (_) => _load());
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _draft.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _lifecycle = state;
  }

  /// Reads the messages after the last one on screen, page by page, until the
  /// server has no more. A failure keeps what is already on screen.
  Future<void> _load() async {
    if (_loading ||
        _lifecycle != AppLifecycleState.resumed ||
        !mounted ||
        ModalRoute.of(context)?.isCurrent == false) {
      return;
    }
    _loading = true;
    try {
      while (true) {
        final page = await widget.api.messages(widget.tripId, after: _cursor);
        if (!mounted) return;
        if (page.isNotEmpty) _cursor = page.last;
        if (page.isEmpty && _loaded) break;
        setState(() {
          _messages = _merge(_messages, page);
          _loaded = true;
        });
        if (page.length < messagePage) break;
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => _loaded = true);
    } finally {
      _loading = false;
    }
  }

  /// [old] plus whatever in [fetched] it does not have yet, in the server's
  /// order: by time, then id.
  List<ChatMessage> _merge(List<ChatMessage> old, List<ChatMessage> fetched) {
    final ids = {for (final message in old) message.id};
    final all = [
      ...old,
      for (final message in fetched)
        if (!ids.contains(message.id)) message,
    ];
    all.sort((a, b) {
      final byTime = a.createdAt.compareTo(b.createdAt);
      return byTime != 0 ? byTime : a.id.compareTo(b.id);
    });
    return all;
  }

  /// Sends [quick], or what is in the box.
  Future<void> _send([String? quick]) async {
    final text = quick ?? _draft.text.trim();
    if (text.isEmpty || _sending) return;
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      final sent = await widget.api.sendMessage(widget.tripId, text);
      if (!mounted) return;
      setState(() {
        _messages = _merge(_messages, [sent]);
        if (quick == null) _draft.clear();
        _error = null;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _error = 'Το μήνυμα δεν στάλθηκε. Πάτα «Στείλε» ξανά.');
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Container(
              width: 34,
              height: 34,
              alignment: Alignment.center,
              decoration: const BoxDecoration(
                color: Ink.amberSoft,
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.forum_outlined,
                size: 19,
                color: Ink.amberIcon,
              ),
            ),
            const SizedBox(width: 10),
            const Expanded(
              child: Text(
                'Συνομιλία',
                style: TextStyle(
                  color: Ink.ink,
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        if (!_loaded) const _ChatState(message: 'Φόρτωση…'),
        for (final message in _messages) _bubble(message),
        const SizedBox(height: 6),
        ?widget.beforeComposer,
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final reply in quickReplies)
              RoadChip(reply, on: false, onTap: _sending ? null : () => _send(reply)),
          ],
        ),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(
            color: Ink.paper,
            borderRadius: BorderRadius.circular(Ink.radiusCard),
            border: Border.all(color: Ink.line),
          ),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final field = _composerField();
              final send = ValueListenableBuilder<TextEditingValue>(
                valueListenable: _draft,
                builder: (context, value, child) =>
                    _sendButton(value.text.trim().isNotEmpty && !_sending),
              );
              if (constraints.maxWidth < 360) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    field,
                    Align(alignment: Alignment.centerRight, child: send),
                  ],
                );
              }
              return Row(
                children: [
                  Expanded(child: field),
                  const SizedBox(width: 4),
                  send,
                ],
              );
            },
          ),
        ),
        if (_error != null) ...[
          const SizedBox(height: 8),
          _ChatError(message: _error!),
        ],
      ],
    );
  }

  Widget _composerField() {
    return TextField(
      controller: _draft,
      enabled: !_sending,
      textInputAction: TextInputAction.send,
      decoration: const InputDecoration(
        hintText: 'Γράψε μήνυμα…',
        border: InputBorder.none,
        enabledBorder: InputBorder.none,
        focusedBorder: InputBorder.none,
        contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 9),
      ),
      onSubmitted: (_) =>
          _draft.text.trim().isNotEmpty && !_sending ? _send() : null,
    );
  }

  Widget _sendButton(bool canSend) {
    return FilledButton(
      style: FilledButton.styleFrom(
        minimumSize: const Size(0, 44),
        padding: const EdgeInsets.symmetric(horizontal: 8),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Ink.radiusControl),
        ),
      ),
      onPressed: canSend ? () => _send() : null,
      child: const Text('Στείλε'),
    );
  }

  Widget _bubble(ChatMessage message) {
    final mine = message.senderId == widget.myId;
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
        constraints: const BoxConstraints(maxWidth: 280),
        decoration: BoxDecoration(
          color: mine ? Ink.night : Ink.paper,
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(Ink.radiusControl),
            topRight: const Radius.circular(Ink.radiusControl),
            bottomLeft: Radius.circular(mine ? Ink.radiusControl : 4),
            bottomRight: Radius.circular(mine ? 4 : Ink.radiusControl),
          ),
          border: mine ? null : Border.all(color: Ink.line),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (!mine) ...[
              Text(
                message.senderName,
                style: const TextStyle(
                  color: Ink.night2,
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 2),
            ],
            Text(
              message.body,
              style: TextStyle(
                color: mine ? Ink.onAccent : Ink.ink,
                fontSize: 15,
                height: 1.25,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              athensHm(message.createdAt),
              style: monoStyle(
                size: 10,
                color: mine ? const Color(0xB3FFFFFF) : Ink.muted,
                weight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ChatState extends StatelessWidget {
  const _ChatState({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        message,
        style: const TextStyle(color: Ink.muted, fontSize: 13),
      ),
    );
  }
}

class _ChatError extends StatelessWidget {
  const _ChatError({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
      decoration: BoxDecoration(
        color: Ink.redSoft,
        borderRadius: BorderRadius.circular(Ink.radiusControl),
        border: Border.all(color: Ink.red.withValues(alpha: 0.2)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.error_outline_rounded, size: 18, color: Ink.red),
          const SizedBox(width: 7),
          Expanded(
            child: Text(
              message,
              style: const TextStyle(
                color: Ink.red,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
