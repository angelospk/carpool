import 'package:flutter/material.dart' hide Ink;

import '../data/api.dart';
import '../data/models.dart';
import 'glyphs.dart';
import 'place_search.dart';
import 'theme.dart';
import 'trip_ticket.dart';

/// The fields both the driver and the passenger fill in: two places, a day, a
/// departure window and seats.
///
/// The widget holds no state of its own. The screen keeps the values, passes
/// them in, and owns every rule about them (what counts as valid, what goes
/// to the server). A day is always a plain date (`DateTime(y, m, d)`) and a
/// time is always an Athens wall-clock [TimeOfDay]: changing one never moves
/// the other, and the screen turns them into instants.
class JourneyFields extends StatelessWidget {
  const JourneyFields({
    super.key,
    required this.api,
    required this.from,
    required this.to,
    required this.onPlacesChanged,
    required this.today,
    required this.lastDay,
    required this.day,
    required this.onDayChanged,
    required this.windowStart,
    required this.windowEnd,
    required this.onWindowChanged,
    required this.seats,
    required this.maxSeats,
    required this.onSeatsChanged,
    this.windowLabel = 'Φεύγω μεταξύ',
    this.betweenPlacesAndDay,
    this.dayOverride,
    this.enabled = true,
  });

  final Api api;

  final Place? from;
  final Place? to;

  /// Both ends, after a pick or a swap.
  final void Function(Place? from, Place? to) onPlacesChanged;

  /// The first day that can be picked, as a date.
  final DateTime today;

  /// The last day that can be picked, as a date.
  final DateTime lastDay;

  /// The day picked, as a date.
  final DateTime day;
  final ValueChanged<DateTime> onDayChanged;

  /// The departure window, Athens wall clock. An end before the start means
  /// the window runs past midnight; the screen decides what that means.
  final TimeOfDay windowStart;
  final TimeOfDay windowEnd;
  final void Function(TimeOfDay start, TimeOfDay end) onWindowChanged;

  final int seats;
  final int maxSeats;
  final ValueChanged<int> onSeatsChanged;

  /// The title over the time axis.
  final String windowLabel;

  /// Something the screen shows under the places, such as the roads to pick.
  final Widget? betweenPlacesAndDay;

  /// Shown instead of the day chips, such as weekday chips for a weekly route.
  final Widget? dayOverride;

  final bool enabled;

  Future<void> _pick(BuildContext context, {required bool origin}) async {
    final place = await pickPlace(context, api, title: origin ? 'Από' : 'Προς');
    if (place == null) return;
    if (origin) {
      onPlacesChanged(place, to);
    } else {
      onPlacesChanged(from, place);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _PlacesCard(
          from: from,
          to: to,
          onPickFrom: enabled ? () => _pick(context, origin: true) : null,
          onPickTo: enabled ? () => _pick(context, origin: false) : null,
          onSwap: enabled ? () => onPlacesChanged(to, from) : null,
        ),
        if (betweenPlacesAndDay != null) ...[
          const SizedBox(height: 12),
          betweenPlacesAndDay!,
        ],
        const SizedBox(height: 12),
        dayOverride ??
            DayChips(
              today: today,
              lastDay: lastDay,
              day: day,
              onChanged: enabled ? onDayChanged : null,
            ),
        const SizedBox(height: 12),
        WindowAxis(
          label: windowLabel,
          start: windowStart,
          end: windowEnd,
          onChanged: enabled ? onWindowChanged : null,
        ),
        const SizedBox(height: 12),
        _Card(
          child: SeatStepper(
            seats: seats,
            max: maxSeats,
            onChanged: enabled ? onSeatsChanged : null,
          ),
        ),
      ],
    );
  }
}

String _hm(TimeOfDay t) =>
    '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

const List<String> _weekdays = [
  'Δευ',
  'Τρί',
  'Τετ',
  'Πέμ',
  'Παρ',
  'Σάβ',
  'Κυρ',
];

/// A white card with a hairline border.
class _Card extends StatelessWidget {
  const _Card({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Ink.paper,
        borderRadius: BorderRadius.circular(Ink.radiusCard),
        border: Border.all(color: Ink.line),
      ),
      child: child,
    );
  }
}

class _PlacesCard extends StatelessWidget {
  const _PlacesCard({
    required this.from,
    required this.to,
    required this.onPickFrom,
    required this.onPickTo,
    required this.onSwap,
  });

  final Place? from;
  final Place? to;
  final VoidCallback? onPickFrom;
  final VoidCallback? onPickTo;
  final VoidCallback? onSwap;

  @override
  Widget build(BuildContext context) {
    return _Card(
      child: Stack(
        alignment: Alignment.centerRight,
        children: [
          Column(
            children: [
              AnimatedSwitcher(
                duration: _motionDuration(context),
                switchInCurve: Curves.easeOutCubic,
                switchOutCurve: Curves.easeIn,
                transitionBuilder: (child, animation) => FadeTransition(
                  opacity: animation,
                  child: SlideTransition(
                    position: Tween<Offset>(
                      begin: const Offset(0.025, 0),
                      end: Offset.zero,
                    ).animate(animation),
                    child: child,
                  ),
                ),
                child: _PlaceRow(
                  key: ValueKey<String>(
                    'from:${from?.id ?? ''}:${from?.name ?? ''}',
                  ),
                  label: 'Από',
                  place: from,
                  icon: const CustomPaint(
                    painter: RouteLinePainter(RoutePart.origin),
                  ),
                  onTap: onPickFrom,
                  top: true,
                ),
              ),
              // From the text on, so the road between the two ends stays whole.
              const Divider(height: 1, indent: 46),
              AnimatedSwitcher(
                duration: _motionDuration(context),
                switchInCurve: Curves.easeOutCubic,
                switchOutCurve: Curves.easeIn,
                transitionBuilder: (child, animation) => FadeTransition(
                  opacity: animation,
                  child: SlideTransition(
                    position: Tween<Offset>(
                      begin: const Offset(0.025, 0),
                      end: Offset.zero,
                    ).animate(animation),
                    child: child,
                  ),
                ),
                child: _PlaceRow(
                  key: ValueKey<String>('to:${to?.id ?? ''}:${to?.name ?? ''}'),
                  label: 'Προς',
                  place: to,
                  icon: const PinGlyph(
                    size: 18,
                    color: Ink.amber,
                    dot: Ink.night,
                  ),
                  onTap: onPickTo,
                  top: false,
                ),
              ),
            ],
          ),
          // The same dashed road as on the ticket, from one end to the other.
          const Positioned(
            left: 16,
            top: 0,
            bottom: 0,
            width: 18,
            child: IgnorePointer(
              child: Center(
                child: SizedBox(
                  width: 18,
                  height: 24,
                  child: CustomPaint(
                    painter: RouteLinePainter(
                      RoutePart.connector,
                      lineEnd: Ink.seatOff,
                    ),
                  ),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 16),
            child: Tooltip(
              message: 'Αντιστροφή',
              child: Material(
                color: Ink.paper,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                  side: const BorderSide(color: Ink.line),
                ),
                child: InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: onSwap,
                  child: const SizedBox.square(
                    dimension: 40,
                    child: Icon(
                      Icons.swap_vert_rounded,
                      color: Ink.night,
                      size: 18,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PlaceRow extends StatelessWidget {
  const _PlaceRow({
    super.key,
    required this.label,
    required this.place,
    required this.icon,
    required this.onTap,
    required this.top,
  });

  final String label;
  final Place? place;

  /// The mark of this end of the road, 18 px.
  final Widget icon;
  final VoidCallback? onTap;
  final bool top;

  @override
  Widget build(BuildContext context) {
    final p = place;
    final radius = Radius.circular(Ink.radiusCard);
    return InkWell(
      onTap: onTap,
      borderRadius: top
          ? BorderRadius.vertical(top: radius)
          : BorderRadius.vertical(bottom: radius),
      child: Padding(
        // Room on the right for the swap button.
        padding: const EdgeInsets.fromLTRB(16, 8, 64, 8),
        child: Row(
          children: [
            SizedBox.square(dimension: 18, child: icon),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: const TextStyle(
                      color: Ink.muted,
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  Text(
                    p == null
                        ? 'Γράψε μια πόλη ή χωριό'
                        : p.area.isEmpty
                        ? p.name
                        : '${p.name} · ${p.area}',
                    style: p == null
                        ? const TextStyle(
                            color: Ink.muted,
                            fontSize: 14,
                            fontWeight: FontWeight.w500,
                          )
                        : const TextStyle(
                            color: Ink.ink,
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Duration _motionDuration(BuildContext context) =>
    (MediaQuery.maybeDisableAnimationsOf(context) ?? false)
    ? Duration.zero
    : const Duration(milliseconds: 220);

/// Σήμερα / Αύριο / Άλλη μέρα, as one segmented control.
class DayChips extends StatelessWidget {
  const DayChips({
    super.key,
    required this.today,
    required this.lastDay,
    required this.day,
    required this.onChanged,
  });

  final DateTime today;
  final DateTime lastDay;
  final DateTime day;
  final ValueChanged<DateTime>? onChanged;

  static DateTime _date(DateTime d) => DateTime(d.year, d.month, d.day);

  Future<void> _other(BuildContext context) async {
    final first = _date(today);
    final last = _date(lastDay);
    var initial = _date(day);
    if (initial.isBefore(first)) initial = first;
    if (initial.isAfter(last)) initial = last;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: first,
      lastDate: last,
      helpText: 'Πότε',
    );
    if (picked == null) return;
    onChanged?.call(_date(picked));
  }

  @override
  Widget build(BuildContext context) {
    final first = _date(today);
    final tomorrow = DateTime(first.year, first.month, first.day + 1);
    final picked = _date(day);
    final isToday = picked == first;
    final isTomorrow = picked == tomorrow;
    final change = onChanged;
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: Ink.segment,
        borderRadius: BorderRadius.circular(Ink.radiusControl),
      ),
      child: Row(
        children: [
          _Segment(
            key: const Key('journey-day-today'),
            label: 'Σήμερα',
            on: isToday,
            onTap: change == null ? null : () => change(first),
          ),
          _Segment(
            key: const Key('journey-day-tomorrow'),
            label: 'Αύριο',
            on: isTomorrow,
            onTap: change == null || tomorrow.isAfter(_date(lastDay))
                ? null
                : () => change(tomorrow),
          ),
          _Segment(
            key: const Key('journey-day-other'),
            label: isToday || isTomorrow
                ? 'Άλλη μέρα'
                : '${_weekdays[picked.weekday - 1]} ${picked.day}/${picked.month}',
            on: !isToday && !isTomorrow,
            onTap: change == null ? null : () => _other(context),
          ),
        ],
      ),
    );
  }
}

class _Segment extends StatelessWidget {
  const _Segment({
    super.key,
    required this.label,
    required this.on,
    required this.onTap,
  });

  final String label;
  final bool on;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Semantics(
        selected: on,
        button: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
            decoration: BoxDecoration(
              color: on ? Ink.paper : Colors.transparent,
              borderRadius: BorderRadius.circular(10),
              boxShadow: on
                  ? const [
                      BoxShadow(
                        color: Color(0x14000000),
                        blurRadius: 3,
                        offset: Offset(0, 1),
                      ),
                    ]
                  : null,
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                label,
                maxLines: 1,
                style: TextStyle(
                  color: on ? Ink.night : Ink.muted,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The departure window as an amber bar on a time axis.
///
/// Drag the bar to move the window, keeping its length; drag its ends, when
/// it is wide enough to hold them, to stretch it. Tap the times to type them.
/// Everything moves in five-minute steps and stays inside the day.
class WindowAxis extends StatefulWidget {
  const WindowAxis({
    super.key,
    required this.label,
    required this.start,
    required this.end,
    required this.onChanged,
  });

  final String label;
  final TimeOfDay start;
  final TimeOfDay end;
  final void Function(TimeOfDay start, TimeOfDay end)? onChanged;

  @override
  State<WindowAxis> createState() => _WindowAxisState();
}

enum _Drag { move, start, end }

class _WindowAxisState extends State<WindowAxis> {
  static const int _day = 24 * 60;
  static const int _step = 5;
  static const double _handle = 16;

  /// The axis while a drag is on, so the bar does not jump under the finger.
  (int, int)? _frozenAxis;
  _Drag? _drag;
  double _dragDx = 0;
  int _dragStart = 0;
  int _dragLength = 0;

  int get _start => widget.start.hour * 60 + widget.start.minute;

  /// Length in minutes; an end before the start runs past midnight.
  int get _length {
    final end = widget.end.hour * 60 + widget.end.minute;
    return (end - _start) % _day;
  }

  /// The hours the axis shows, as minutes from midnight: 06–10 when the
  /// window fits there, otherwise a span around it.
  (int, int) _axis() {
    final frozen = _frozenAxis;
    if (frozen != null) return frozen;
    final start = _start;
    final end = start + _length;
    if (start >= 6 * 60 && end <= 10 * 60) return (6 * 60, 10 * 60);
    final hours = ((_length / 60).ceil() + 2).clamp(4, 24);
    final first = (start ~/ 60 - 1).clamp(0, 24 - hours) * 60;
    return (first, first + hours * 60);
  }

  static TimeOfDay _time(int minutes) {
    final m = minutes % _day;
    return TimeOfDay(hour: m ~/ 60, minute: m % 60);
  }

  static int _snap(double minutes) => (minutes / _step).round() * _step;

  void _begin(Offset local, double width) {
    final (first, last) = _axis();
    final perPx = (last - first) / width;
    final left = (_start - first) / perPx;
    final right = (_start + _length - first) / perPx;
    final x = local.dx;
    final wide = right - left >= _handle * 3;
    _Drag? mode;
    if (wide && (x - left).abs() <= _handle) {
      mode = _Drag.start;
    } else if (wide && (x - right).abs() <= _handle) {
      mode = _Drag.end;
    } else if (x >= left - _handle && x <= right + _handle) {
      mode = _Drag.move;
    }
    setState(() {
      _drag = mode;
      _frozenAxis = mode == null ? null : (first, last);
      _dragDx = 0;
      _dragStart = _start;
      _dragLength = _length;
    });
  }

  void _update(double dx, double width) {
    final mode = _drag;
    final onChanged = widget.onChanged;
    if (mode == null || onChanged == null) return;
    final (first, last) = _axis();
    _dragDx += dx;
    final delta = _snap(_dragDx * (last - first) / width);
    const latest = _day - _step;
    var start = _dragStart;
    var end = _dragStart + _dragLength;
    switch (mode) {
      case _Drag.move:
        final length = _dragLength.clamp(_step, latest);
        start = (_dragStart + delta).clamp(0, latest - length);
        end = start + length;
      case _Drag.start:
        start = (_dragStart + delta).clamp(0, end - _step);
      case _Drag.end:
        end = (end + delta).clamp(
          start + _step,
          latest < start + _step ? start + _step : latest,
        );
    }
    if (start == _start && end - start == _length) return;
    onChanged(_time(start), _time(end));
  }

  void _finish() => setState(() {
    _drag = null;
    _frozenAxis = null;
  });

  Future<void> _type(BuildContext context) async {
    final onChanged = widget.onChanged;
    if (onChanged == null) return;
    final start = await showTimePicker(
      context: context,
      initialTime: widget.start,
      helpText: 'Από',
    );
    if (start == null || !context.mounted) return;
    final end = await showTimePicker(
      context: context,
      initialTime: widget.end,
      helpText: 'Έως',
    );
    onChanged(start, end ?? widget.end);
  }

  @override
  Widget build(BuildContext context) {
    final (first, last) = _axis();
    final hours = (last - first) ~/ 60;
    return _Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              runSpacing: 4,
              children: [
                SectionLabel(widget.label),
                InkWell(
                  key: const Key('journey-window-times'),
                  onTap: widget.onChanged == null ? null : () => _type(context),
                  borderRadius: BorderRadius.circular(8),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 2,
                    ),
                    child: AnimatedSwitcher(
                      duration: _motionDuration(context),
                      switchInCurve: Curves.easeOutCubic,
                      switchOutCurve: Curves.easeIn,
                      transitionBuilder: (child, animation) => FadeTransition(
                        opacity: animation,
                        child: SlideTransition(
                          position: Tween<Offset>(
                            begin: const Offset(0, 0.18),
                            end: Offset.zero,
                          ).animate(animation),
                          child: child,
                        ),
                      ),
                      child: Text(
                        '${_hm(widget.start)}–${_hm(widget.end)}',
                        key: ValueKey<String>(
                          '${_hm(widget.start)}–${_hm(widget.end)}',
                        ),
                        style: monoStyle(size: 16),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            LayoutBuilder(
              builder: (context, constraints) {
                final width = constraints.maxWidth;
                final perPx = (last - first) / width;
                final left = ((_start - first) / perPx).clamp(0.0, width);
                final right = ((_start + _length - first) / perPx).clamp(
                  0.0,
                  width,
                );
                return GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onHorizontalDragStart: widget.onChanged == null
                      ? null
                      : (details) => _begin(details.localPosition, width),
                  onHorizontalDragUpdate: widget.onChanged == null
                      ? null
                      : (details) => _update(details.delta.dx, width),
                  onHorizontalDragEnd: (_) => _finish(),
                  onHorizontalDragCancel: _finish,
                  child: SizedBox(
                    height: 34,
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Positioned.fill(
                          child: CustomPaint(
                            painter: _TrackPainter(halfHours: hours * 2),
                          ),
                        ),
                        Positioned(
                          left: left,
                          width: (right - left).clamp(6.0, width),
                          top: 0,
                          bottom: 0,
                          child: _Bar(
                            key: const Key('journey-window-bar'),
                            active: _drag != null,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
            const SizedBox(height: 5),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                for (var h = 0; h <= hours; h++)
                  if (hours <= 8 || h % (hours / 6).ceil() == 0 || h == hours)
                    Text(
                      ((first ~/ 60 + h) % 24).toString().padLeft(2, '0'),
                      style: monoStyle(
                        size: 11,
                        color: Ink.muted,
                        weight: FontWeight.w500,
                      ),
                    ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Bar extends StatelessWidget {
  const _Bar({super.key, required this.active});

  final bool active;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Ink.amber,
        borderRadius: BorderRadius.circular(10),
        boxShadow: active
            ? const [BoxShadow(color: Ink.amberSoft, spreadRadius: 4)]
            : null,
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth < 16) return const SizedBox.shrink();
          return const Padding(
            padding: EdgeInsets.symmetric(horizontal: 5, vertical: 8),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [_Grip(), _Grip()],
            ),
          );
        },
      ),
    );
  }
}

class _Grip extends StatelessWidget {
  const _Grip();

  @override
  Widget build(BuildContext context) => Container(
    width: 3,
    decoration: BoxDecoration(
      color: Ink.night,
      borderRadius: BorderRadius.circular(2),
    ),
  );
}

/// Cream track with a faint line every half hour.
class _TrackPainter extends CustomPainter {
  const _TrackPainter({required this.halfHours});

  final int halfHours;

  @override
  void paint(Canvas canvas, Size size) {
    final rrect = RRect.fromRectAndRadius(
      Offset.zero & size,
      const Radius.circular(10),
    );
    canvas.drawRRect(rrect, Paint()..color = Ink.cream);
    canvas.save();
    canvas.clipRRect(rrect);
    final line = Paint()
      ..color = const Color(0xFFE6E0D4)
      ..strokeWidth = 1;
    for (var i = 1; i < halfHours; i++) {
      final x = size.width * i / halfHours;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), line);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_TrackPainter old) => old.halfHours != halfHours;
}

/// Seats as seat icons that fill, with − and + steppers.
class SeatStepper extends StatelessWidget {
  const SeatStepper({
    super.key,
    required this.seats,
    required this.max,
    required this.onChanged,
  });

  final int seats;
  final int max;
  final ValueChanged<int>? onChanged;

  @override
  Widget build(BuildContext context) {
    final shown = seats > 4 ? seats : (max < 4 ? max : 4);
    final change = onChanged;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        children: [
          const SectionLabel('Θέσεις'),
          const SizedBox(width: 12),
          Expanded(
            child: Wrap(
              spacing: 4,
              runSpacing: 4,
              children: [
                for (var i = 0; i < shown; i++) SeatGlyph(filled: i < seats),
              ],
            ),
          ),
          _Step(
            tooltip: 'Μία λιγότερη',
            icon: Icons.remove_rounded,
            onTap: change != null && seats > 1 ? () => change(seats - 1) : null,
          ),
          SizedBox(
            width: 26,
            child: Text(
              '$seats',
              textAlign: TextAlign.center,
              style: monoStyle(size: 15),
            ),
          ),
          _Step(
            tooltip: 'Μία περισσότερη',
            icon: Icons.add_rounded,
            onTap: change != null && seats < max
                ? () => change(seats + 1)
                : null,
          ),
        ],
      ),
    );
  }
}

class _Step extends StatelessWidget {
  const _Step({required this.tooltip, required this.icon, required this.onTap});

  final String tooltip;
  final IconData icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final on = onTap != null;
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Ink.paper,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: const BorderSide(color: Ink.line),
        ),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(10),
          child: SizedBox.square(
            dimension: 36,
            child: Icon(icon, size: 18, color: on ? Ink.night : Ink.seatOff),
          ),
        ),
      ),
    );
  }
}
