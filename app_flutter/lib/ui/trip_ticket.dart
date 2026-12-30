import 'dart:math' as math;

import 'package:flutter/material.dart' hide Ink;

import 'glyphs.dart';
import 'theme.dart';

/// Whose ticket this is.
enum TicketRole { passenger, driver }

/// The six states of a trip as one person sees it (§3.4). The screen decides
/// the state; the ticket only shows it.
enum TripState { open, asking, matched, cancelled, expired, completed }

/// The status line for a state, in the words of §3.4.
String tripStatusText(TicketRole role, TripState state) {
  final passenger = role == TicketRole.passenger;
  return switch (state) {
    TripState.open => passenger ? 'Ψάχνουμε θέση' : 'Η διαδρομή δημοσιεύτηκε',
    TripState.asking => passenger ? 'Περιμένεις απάντηση' : 'Σου ζητούν θέση',
    TripState.matched => passenger ? 'Έχεις θέση' : 'Έχεις επιβάτη',
    TripState.cancelled => passenger ? 'Η κράτηση ακυρώθηκε' : 'Η διαδρομή ακυρώθηκε',
    TripState.expired => passenger ? 'Δεν βρέθηκε θέση' : 'Η αναχώρηση πέρασε χωρίς κράτηση',
    TripState.completed => passenger ? 'Φτάσατε' : 'Η διαδρομή ολοκληρώθηκε',
  };
}

/// The one main action for a state (§3.4, «Κύρια ενέργεια»), as a button label.
String tripActionText(TicketRole role, TripState state) {
  final passenger = role == TicketRole.passenger;
  return switch (state) {
    TripState.open => passenger ? 'Δες το αίτημα' : 'Δες τη διαδρομή',
    TripState.asking => passenger ? 'Δες το αίτημα' : 'Απάντησε',
    TripState.matched => 'Δες το σημείο',
    TripState.cancelled => 'Νέα διαδρομή',
    TripState.expired => passenger ? 'Ψάξε ξανά' : 'Ξανά',
    TripState.completed => 'Ξανά',
  };
}

IconData _actionIcon(TicketRole role, TripState state) => switch (state) {
      TripState.open => Icons.visibility_outlined,
      TripState.asking =>
        role == TicketRole.driver ? Icons.mark_chat_unread_outlined : Icons.visibility_outlined,
      TripState.matched => Icons.map_outlined,
      TripState.cancelled => Icons.add_road_rounded,
      TripState.expired || TripState.completed => Icons.repeat_rounded,
    };

/// The person on the other side of the trip.
class TicketParty {
  const TicketParty({required this.name, this.initials, this.car, this.plate});

  final String name;

  /// Shown in the avatar; the first letters of [name] when not given.
  final String? initials;

  /// Make, model and colour, as one line.
  final String? car;
  final String? plate;

  String get shownInitials {
    final given = initials;
    if (given != null && given.isNotEmpty) return given;
    final words = name.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty);
    return words.take(2).map((w) => w.characters.first).join().toUpperCase();
  }
}

/// The trip as a ticket: when, from where to where, with whom, and whether it
/// is settled. Every field is already formatted by the screen; the ticket
/// decides nothing but how it looks.
class TripTicket extends StatelessWidget {
  const TripTicket({
    super.key,
    required this.role,
    required this.state,
    required this.dayText,
    required this.timeText,
    required this.fromName,
    required this.toName,
    this.timeCaption,
    this.fromArea,
    this.toArea,
    this.durationText,
    this.party,
    this.amountText,
    this.amountCaption,
    this.staleSince,
    this.onRetry,
    this.onAction,
  });

  final TicketRole role;
  final TripState state;

  /// 'Αύριο · Δευ 14 Δεκ'.
  final String dayText;

  /// The big time: '07:35', or a window '07:00–08:00'.
  final String timeText;

  /// What the time is: 'παραλαβή · σε 10 ώρες'.
  final String? timeCaption;

  final String fromName;
  final String? fromArea;
  final String toName;
  final String? toArea;

  /// '~45′'.
  final String? durationText;

  final TicketParty? party;

  /// '2,37 €'.
  final String? amountText;

  /// 'συνεισφορά'.
  final String? amountCaption;

  /// When the last good answer came, if this is not fresh: 'χθες 21:02'. The
  /// ticket then fades and says so, but never disappears.
  final String? staleSince;

  /// Try again, from the stale banner.
  final VoidCallback? onRetry;

  /// The main action of the state; no button without it.
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final stale = staleSince;
    Widget ticket = _Ticket(ticket: this);
    if (stale != null) {
      ticket = Opacity(
        opacity: 0.92,
        child: ColorFiltered(colorFilter: _desaturate, child: ticket),
      );
    }
    final action = onAction;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (stale != null) ...[
          StaleBanner(since: stale, onRetry: onRetry),
          const SizedBox(height: 12),
        ],
        ticket,
        if (action != null) ...[
          const SizedBox(height: 12),
          FilledButton(
            onPressed: action,
            child: IconLabel(
              icon: Icon(_actionIcon(role, state), size: 20, color: Ink.amber),
              label: tripActionText(role, state),
            ),
          ),
        ],
      ],
    );
  }
}

/// Colours at 55% saturation, like the CSS `saturate(.55)`.
const ColorFilter _desaturate = ColorFilter.matrix(<double>[
  0.6844, 0.3218, 0.0438, 0, 0, //
  0.0956, 0.9106, 0.0438, 0, 0, //
  0.0956, 0.3218, 0.6326, 0, 0, //
  0, 0, 0, 1, 0, //
]);

class _Ticket extends StatelessWidget {
  const _Ticket({required this.ticket});

  final TripTicket ticket;

  @override
  Widget build(BuildContext context) {
    final t = ticket;
    final party = t.party;
    final hasBottom = party != null || t.amountText != null;
    final stale = t.staleSince != null;
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: const BoxDecoration(
        borderRadius: BorderRadius.all(Radius.circular(Ink.radiusTile)),
        gradient: LinearGradient(
          // 155° in CSS: from the top left, a little past the vertical.
          begin: Alignment(-0.42, -1),
          end: Alignment(0.42, 1),
          colors: [Ink.night, Ink.night2],
        ),
      ),
      child: Stack(
        children: [
          // Contour lines, faint, like a map of the hills the road crosses.
          if (!stale)
            const Positioned.fill(
              child: IgnorePointer(
                child: RepaintBoundary(
                  child: CustomPaint(
                    painter: _TopoPainter(),
                    isComplex: true,
                    willChange: false,
                  ),
                ),
              ),
            ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
                child: _Top(ticket: t),
              ),
              if (hasBottom) ...[
                const _Perforation(),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                  child: _Bottom(party: party, amount: t.amountText, caption: t.amountCaption),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

class _Top extends StatelessWidget {
  const _Top({required this.ticket});

  final TripTicket ticket;

  @override
  Widget build(BuildContext context) {
    final t = ticket;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: double.infinity,
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              StatusPill(role: t.role, state: t.state, onDark: true),
              Text(
                t.dayText,
                style: const TextStyle(color: Color(0xB3FFFFFF), fontSize: 12, fontWeight: FontWeight.w500),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.end,
          spacing: 6,
          children: [
            _Clock(t.timeText),
            if (t.timeCaption != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 3),
                child: Text(
                  t.timeCaption!,
                  style: const TextStyle(color: Color(0xA6FFFFFF), fontSize: 12, fontWeight: FontWeight.w500),
                ),
              ),
          ],
        ),
        const SizedBox(height: 16),
        _Stops(
          fromName: t.fromName,
          fromArea: t.fromArea,
          toName: t.toName,
          toArea: t.toArea,
          duration: t.durationText,
        ),
      ],
    );
  }
}

/// From and to, joined by a dashed line, with the time it takes.
class _Stops extends StatelessWidget {
  const _Stops({
    required this.fromName,
    required this.fromArea,
    required this.toName,
    required this.toArea,
    required this.duration,
  });

  final String fromName;
  final String? fromArea;
  final String toName;
  final String? toArea;
  final String? duration;

  Widget _place(String name, String? area) => Wrap(
        crossAxisAlignment: WrapCrossAlignment.end,
        spacing: 6,
        children: [
          Text(
            name,
            style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w600),
          ),
          if (area != null && area.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 1),
              child: Text(
                area,
                style: const TextStyle(fontSize: 12, color: Color(0x99FFFFFF), fontWeight: FontWeight.w500),
              ),
            ),
        ],
      );

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(children: [
          const SizedBox(
            width: 18,
            height: 18,
            child: CustomPaint(painter: RouteLinePainter(RoutePart.origin)),
          ),
          const SizedBox(width: 12),
          Expanded(child: _place(fromName, fromArea)),
        ]),
        Row(children: [
          const SizedBox(
            width: 18,
            height: 24,
            child: CustomPaint(painter: RouteLinePainter(RoutePart.connector)),
          ),
          const SizedBox(width: 12),
          if (duration != null)
            Text(duration!, style: monoStyle(size: 12, color: const Color(0x99FFFFFF), weight: FontWeight.w500)),
        ]),
        Row(children: [
          const SizedBox(
            width: 18,
            child: PinGlyph(size: 18, color: Ink.amber, dot: Ink.night),
          ),
          const SizedBox(width: 12),
          Expanded(child: _place(toName, toArea)),
        ]),
      ],
    );
  }
}

enum RoutePart { origin, connector }

/// The gutter of the stops: an amber ring where the trip starts, then a
/// dashed road fading down towards the pin where it ends.
class RouteLinePainter extends CustomPainter {
  const RouteLinePainter(this.part, {this.lineEnd = const Color(0x59FFFFFF)});

  final RoutePart part;

  /// What the dashes fade to: white on the ticket, darker on paper.
  final Color lineEnd;

  @override
  void paint(Canvas canvas, Size size) {
    final x = size.width / 2;
    switch (part) {
      case RoutePart.origin:
        final c = size.center(Offset.zero);
        canvas.drawCircle(c, 8, Paint()..color = const Color(0x26F5A524));
        canvas.drawCircle(
          c,
          4.6,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.4
            ..color = Ink.amber,
        );
        canvas.drawCircle(c, 1.6, Paint()..color = Ink.amber);
      case RoutePart.connector:
        final dash = Paint()
          ..strokeWidth = 2
          ..strokeCap = StrokeCap.round;
        const length = 3.0;
        const gap = 4.0;
        for (var y = 2.0; y < size.height - 1; y += length + gap) {
          final share = y / size.height;
          dash.color = Color.lerp(const Color(0xB3F5A524), lineEnd, share)!;
          canvas.drawLine(Offset(x, y), Offset(x, math.min(y + length, size.height - 1)), dash);
        }
    }
  }

  @override
  bool shouldRepaint(RouteLinePainter old) => old.part != part || old.lineEnd != lineEnd;
}

/// The big time, in mono with the colon and dash pulled in: '07:35' at 44,
/// a window '07:00–08:00' at 34. One text, so it reads and is found as one.
class _Clock extends StatelessWidget {
  const _Clock(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final window = text.contains('–') || text.contains('-');
    final size = window ? 34.0 : 44.0;
    final base = -0.03 * size;
    double spacing(int i) {
      final here = text[i];
      final next = i + 1 < text.length ? text[i + 1] : '';
      if (here == ':' || next == ':') return -0.14 * size;
      if (here == '–' || next == '–' || here == '-' || next == '-') return -0.08 * size;
      return base;
    }

    final spans = <TextSpan>[];
    var start = 0;
    for (var i = 1; i <= text.length; i++) {
      if (i == text.length || spacing(i) != spacing(start)) {
        spans.add(TextSpan(
          text: text.substring(start, i),
          style: TextStyle(letterSpacing: spacing(start)),
        ));
        start = i;
      }
    }
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: Text.rich(
        TextSpan(children: spans),
        maxLines: 1,
        softWrap: false,
        style: monoStyle(size: size, color: Ink.amber),
      ),
    );
  }
}

/// Contour lines round a hill in the top right.
class _TopoPainter extends CustomPainter {
  const _TopoPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width - 34, 26);
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = const Color(0x12FFFFFF);
    for (var k = 0; k < 9; k++) {
      final r = 22.0 + k * 19;
      final contour = Path();
      for (var i = 0; i <= 72; i++) {
        final a = 2 * math.pi * i / 72;
        final wobble = 1 +
            0.09 * math.sin(3 * a + k * 0.7) +
            0.05 * math.sin(5 * a + 1.1 + k * 0.3) +
            0.03 * math.sin(9 * a + k);
        final p = c + Offset(math.cos(a) * r * wobble * 1.25, math.sin(a) * r * wobble);
        if (i == 0) {
          contour.moveTo(p.dx, p.dy);
        } else {
          contour.lineTo(p.dx, p.dy);
        }
      }
      contour.close();
      canvas.drawPath(contour, line);
    }
  }

  @override
  bool shouldRepaint(_TopoPainter old) => false;
}

/// The tear line: a dashed rule with a notch bitten out of each side.
class _Perforation extends StatelessWidget {
  const _Perforation();

  @override
  Widget build(BuildContext context) {
    final background = Theme.of(context).scaffoldBackgroundColor;
    return SizedBox(
      height: 20,
      child: CustomPaint(painter: _NotchPainter(background)),
    );
  }
}

class _NotchPainter extends CustomPainter {
  const _NotchPainter(this.background);

  final Color background;

  @override
  void paint(Canvas canvas, Size size) {
    final y = size.height / 2;
    final dash = Paint()
      ..color = const Color(0x2EFFFFFF)
      ..strokeWidth = 2;
    for (var x = 24.0; x < size.width - 24; x += 10) {
      canvas.drawLine(Offset(x, y), Offset((x + 6).clamp(0, size.width - 24), y), dash);
    }
    final notch = Paint()..color = background;
    canvas.drawCircle(Offset(0, y), 10, notch);
    canvas.drawCircle(Offset(size.width, y), 10, notch);
  }

  @override
  bool shouldRepaint(_NotchPainter old) => old.background != background;
}

class _Bottom extends StatelessWidget {
  const _Bottom({required this.party, required this.amount, required this.caption});

  final TicketParty? party;
  final String? amount;
  final String? caption;

  @override
  Widget build(BuildContext context) {
    final p = party;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        if (p != null) ...[
          Avatar(initials: p.shownInitials, amber: true),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  p.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w600),
                ),
                if (p.car != null)
                  Text(
                    p.car!,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Color(0xA6FFFFFF), fontSize: 12, fontWeight: FontWeight.w500),
                  ),
                if (p.plate != null) ...[
                  const SizedBox(height: 5),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: PlateChip(plate: p.plate!),
                  ),
                ],
              ],
            ),
          ),
        ] else
          const Spacer(),
        if (amount != null) ...[
          const SizedBox(width: 12),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              AnimatedSwitcher(
                duration: (MediaQuery.maybeDisableAnimationsOf(context) ?? false)
                    ? Duration.zero
                    : const Duration(milliseconds: 260),
                switchInCurve: Curves.easeOutCubic,
                switchOutCurve: Curves.easeIn,
                transitionBuilder: (child, animation) => FadeTransition(
                  opacity: animation,
                  child: SlideTransition(
                    position: Tween<Offset>(
                      begin: const Offset(0, 0.25),
                      end: Offset.zero,
                    ).animate(animation),
                    child: child,
                  ),
                ),
                child: Text(
                  amount!,
                  key: ValueKey<String>(amount!),
                  style: monoStyle(size: 15, color: Colors.white),
                ),
              ),
              if (caption != null) ...[
                const SizedBox(height: 3),
                Text(
                  caption!,
                  style: const TextStyle(color: Color(0x99FFFFFF), fontSize: 11, fontWeight: FontWeight.w500),
                ),
              ],
            ],
          ),
        ],
      ],
    );
  }
}

/// The status as a pill: green when settled, amber while it waits, red when
/// cancelled, grey when it ran out.
class StatusPill extends StatelessWidget {
  const StatusPill({super.key, required this.role, required this.state, this.onDark = false});

  final TicketRole role;
  final TripState state;

  /// On the navy ticket rather than on cream.
  final bool onDark;

  @override
  Widget build(BuildContext context) {
    final (Color bg, Color fg, IconData icon) = switch (state) {
      TripState.matched || TripState.completed => onDark
          ? (const Color(0x2E14A06A), Ink.greenOnNight, Icons.check_rounded)
          : (Ink.greenSoft, Ink.green, Icons.check_rounded),
      TripState.open => (Ink.amberSoft, Ink.amberInk, Icons.search_rounded),
      TripState.asking => (Ink.amberSoft, Ink.amberInk, Icons.hourglass_top_rounded),
      TripState.cancelled => (Ink.redSoft, Ink.red, Icons.close_rounded),
      TripState.expired => onDark
          ? (const Color(0x1FFFFFFF), const Color(0xCCFFFFFF), Icons.event_busy_outlined)
          : (Ink.segment, Ink.muted, Icons.event_busy_outlined),
    };
    return Container(
      padding: const EdgeInsets.fromLTRB(7, 5, 9, 5),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(999)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 15, color: fg),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              tripStatusText(role, state),
              style: TextStyle(color: fg, fontSize: 12, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}

/// A round badge with someone's initials.
class Avatar extends StatelessWidget {
  const Avatar({super.key, required this.initials, this.amber = false, this.size = 36});

  final String initials;
  final bool amber;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(shape: BoxShape.circle, color: amber ? Ink.amber : Ink.night2),
      child: Text(
        initials,
        textScaler: TextScaler.noScaling,
        style: TextStyle(
          color: amber ? Ink.night : Colors.white,
          fontSize: size / 3,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

/// A Greek number plate: the blue GR strip, then the number.
class PlateChip extends StatelessWidget {
  const PlateChip({super.key, required this.plate});

  final String plate;

  @override
  Widget build(BuildContext context) {
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(5),
        border: Border.all(color: const Color(0xFF222222), width: 1.5),
      ),
      child: IntrinsicHeight(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              color: Ink.plate,
              padding: const EdgeInsets.fromLTRB(3, 0, 3, 2),
              alignment: Alignment.bottomCenter,
              child: const Text(
                'GR',
                style: TextStyle(color: Colors.white, fontSize: 8, fontWeight: FontWeight.w600, height: 1),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
              child: Text(plate, style: monoStyle(size: 12, color: const Color(0xFF111111), letterSpacing: 0.5)),
            ),
          ],
        ),
      ),
    );
  }
}

/// The night banner over a ticket that could not be refreshed.
class StaleBanner extends StatelessWidget {
  const StaleBanner({super.key, required this.since, required this.onRetry});

  final String since;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final retry = onRetry;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(color: Ink.night, borderRadius: BorderRadius.circular(Ink.radiusControl)),
      child: Row(
        children: [
          const Icon(Icons.wifi_off_rounded, color: Ink.amber, size: 20),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Δεν ενημερώθηκε',
                  style: TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600),
                ),
                Text(
                  'Τελευταία ενημέρωση $since',
                  style: const TextStyle(color: Color(0xA6FFFFFF), fontSize: 12, fontWeight: FontWeight.w500),
                ),
              ],
            ),
          ),
          if (retry != null) ...[
            const SizedBox(width: 8),
            Material(
              color: Ink.amber,
              borderRadius: BorderRadius.circular(10),
              child: InkWell(
                onTap: retry,
                borderRadius: BorderRadius.circular(10),
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.refresh_rounded, size: 16, color: Ink.night),
                      SizedBox(width: 4),
                      Text('Ξανά', style: TextStyle(color: Ink.night, fontSize: 12, fontWeight: FontWeight.w600)),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
