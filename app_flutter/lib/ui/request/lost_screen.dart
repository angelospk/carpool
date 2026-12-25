import 'dart:async';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../../core/athens_time.dart';
import '../../data/api.dart';
import '../../data/models.dart';
import '../items_screen.dart';
import '../messages.dart';
import '../road/drawings.dart';
import '../road/tokens.dart';
import '../road/widgets.dart';

/// Whether a request's answer never came, so it may or may not have arrived.
bool answerWasLost(Object error) =>
    error is TimeoutException ||
    error is http.ClientException ||
    (error is ApiException && const [502, 503, 504].contains(error.status));

/// «Το αίτημα δεν έφυγε». The same request is sent again: the server answers a
/// repeated journey with the request it already has, so sending twice never
/// asks twice. Pops the request id once it is through.
class LostScreen extends StatefulWidget {
  const LostScreen({
    super.key,
    required this.api,
    required this.journey,
    this.preferOccurrenceId,
    this.departAt,
  });

  final Api api;
  final JourneyQuery journey;
  final String? preferOccurrenceId;

  /// When the picked car leaves.
  final DateTime? departAt;

  @override
  State<LostScreen> createState() => _LostScreenState();
}

class _LostScreenState extends State<LostScreen> {
  CreateRequestResult? _sent;
  DateTime? _answerBy;
  bool _busy = false;
  String? _error;

  Future<void> _retry() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await widget.api
          .createRequest(widget.journey, preferOccurrenceId: widget.preferOccurrenceId);
      if (!mounted) return;
      setState(() {
        _sent = result;
        _busy = false;
      });
      final status = await widget.api.requestStatus(result.requestId);
      if (mounted) setState(() => _answerBy = status.askExpiresAt);
    } catch (error) {
      if (!mounted) return;
      // Once it is through, a failed read only leaves the time out.
      if (_sent != null) return;
      // A seat taken meanwhile is the options screen's to say.
      if (error is ApiException && error.code == 'no_seats') {
        Navigator.of(context).pop(error);
        return;
      }
      setState(() {
        _busy = false;
        _error = answerWasLost(error) ? 'Δεν απάντησε ο server.' : failureText(error);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = Road.of(context);
    final sent = _sent;
    final journey = widget.journey;
    final departAt = widget.departAt;
    final answerBy = _answerBy;
    final day = relativeDay(journey.windowStart)?.toLowerCase() ?? athensDay(journey.windowStart);
    final things = journey.things;
    final still = MediaQuery.disableAnimationsOf(context);
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
                children: [
                  RoadHead(sent == null ? 'Το αίτημα δεν έφυγε' : 'Έφυγε', back: sent == null),
                  const SizedBox(height: 4),
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      sent == null
                          ? 'Δεν απάντησε ο server. Ό,τι έγραψες είναι εδώ.'
                          : answerBy == null
                              ? ''
                              : 'Οι οδηγοί απαντούν έως ${athensHm(answerBy)}.',
                      style: const TextStyle(fontSize: 19, height: 1.35),
                    ),
                  ),
                  const SizedBox(height: 28),
                  _Gap(closed: sent != null, still: still),
                  const SizedBox(height: 12),
                  RoadRow(
                    icon: 'Flag',
                    title: '${journey.destination.name}, $day',
                    sub: departAt == null ? null : 'Με τον οδηγό των ${athensHm(departAt)}',
                  ),
                  if (thingsSummary(things) != 'Τι κουβαλάς;')
                    RoadRow(icon: 'Briefcase', title: thingsSummary(things)),
                  if (_error != null) Text(_error!, style: TextStyle(color: r.bad)),
                ],
              ),
            ),
            RoadFooter(children: [
              if (sent == null) ...[
                RoadButton('Ξαναστείλ’ το', busy: _busy, onPressed: _retry),
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  style: TextButton.styleFrom(foregroundColor: r.ink, minimumSize: const Size(64, 48)),
                  child: const Text('Άλλη επιλογή'),
                ),
              ] else
                RoadButton(
                  sent.asking ? 'Δες ποιοι απαντούν' : 'Δες το αίτημα',
                  onPressed: () => Navigator.of(context).pop(sent.requestId),
                ),
            ]),
          ],
        ),
      ),
    );
  }
}

/// A road with a gap: it closes once the request is through, and the car
/// crosses.
class _Gap extends StatelessWidget {
  const _Gap({required this.closed, required this.still});

  final bool closed;
  final bool still;

  @override
  Widget build(BuildContext context) {
    final time = still ? Duration.zero : const Duration(milliseconds: 1100);
    Widget road() => const DecoratedBox(decoration: BoxDecoration(color: Color(0xFF25344F)));
    return ExcludeSemantics(
      child: LayoutBuilder(builder: (context, box) {
        final w = box.maxWidth;
        return SizedBox(
          height: 70,
          child: Stack(
            children: [
              Positioned(left: 0, width: w * .36, bottom: 0, height: 22, child: road()),
              Positioned(right: 0, width: w * .36, bottom: 0, height: 22, child: road()),
              if (closed)
                Positioned(left: w * .36, width: w * .28, bottom: 0, height: 22, child: road()),
              AnimatedPositioned(
                duration: time,
                curve: const Cubic(.2, .8, .2, 1),
                left: closed ? w - 76 : w * .08,
                bottom: 18,
                child: const CarSide(width: 70),
              ),
            ],
          ),
        );
      }),
    );
  }
}
