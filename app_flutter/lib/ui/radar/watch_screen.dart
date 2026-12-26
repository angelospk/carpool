import 'package:flutter/material.dart';

import '../../data/api.dart';
import '../../data/models.dart';
import '../../data/radar.dart';
import '../circle/onion.dart';
import '../me/page.dart';
import '../messages.dart';
import '../place_search.dart';
import '../road/place_field.dart';
import '../road/widgets.dart';

/// Monday first, as people count; the values are the server's, Sunday is 0.
const _chips = [(1, 'Δευ'), (2, 'Τρί'), (3, 'Τετ'), (4, 'Πέμ'), (5, 'Παρ'), (6, 'Σάβ'), (0, 'Κυρ')];

/// «Νέο»: from where, to where or anywhere, and when.
class WatchScreen extends StatefulWidget {
  const WatchScreen({super.key, required this.api});

  final Api api;

  @override
  State<WatchScreen> createState() => _WatchScreenState();
}

class _WatchScreenState extends State<WatchScreen> {
  Place? _from;
  Place? _to;
  bool _anywhere = false;
  final Set<int> _days = {};
  TimeOfDay? _after;
  int? _road;
  bool _busy = false;
  String? _error;

  Future<void> _pick({required bool from}) async {
    final place = await pickPlace(context, widget.api, title: from ? 'Από' : 'Προς');
    if (place == null || !mounted) return;
    setState(() => from ? _from = place : _to = place);
  }

  Future<void> _pickTime() async {
    final time = await showTimePicker(
        context: context, initialTime: _after ?? const TimeOfDay(hour: 16, minute: 0));
    if (time != null && mounted) setState(() => _after = time);
  }

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.api.addWatch(RadarWatch(
        id: '',
        origin: _from!,
        destination: _anywhere ? null : _to,
        days: _days.toList()..sort(),
        afterMin: _after == null ? null : _after!.hour * 60 + _after!.minute,
        maxRoadMin: _anywhere ? _road : null,
      ));
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted) setState(() => _error = failureText(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ready = _from != null && (_anywhere || _to != null);
    final after = _after;
    return MePage(
      title: 'Τι ψάχνω',
      error: _error,
      footer: RoadFooter(children: [
        RoadButton('Έτοιμο', busy: _busy, onPressed: ready ? _save : null),
      ]),
      children: [
        PlaceField(icon: 'MapPin', label: 'Από', place: _from, onTap: () => _pick(from: true)),
        const SizedBox(height: 8),
        if (!_anywhere)
          PlaceField(icon: 'Flag', label: 'Προς', place: _to, onTap: () => _pick(from: false)),
        SwitchRow(
          title: 'Έκπληξέ με',
          sub: 'Όπου πάει κάποιος από εκεί',
          value: _anywhere,
          onChanged: (v) => setState(() => _anywhere = v),
        ),
        const SizedBox(height: 12),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final (day, label) in _chips)
            RoadChip(label,
                on: _days.contains(day),
                onTap: () => setState(() => _days.contains(day) ? _days.remove(day) : _days.add(day))),
        ]),
        RoadRow(
          icon: 'Clock',
          title: after == null ? 'Οποιαδήποτε ώρα' : 'Μετά τις ${after.format(context)}',
          onTap: _pickTime,
          trailing: after == null
              ? null
              : IconButton(
                  tooltip: 'Οποιαδήποτε ώρα',
                  onPressed: () => setState(() => _after = null),
                  icon: const RoadIcon('X', size: 20),
                ),
        ),
        if (_anywhere) ...[
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final minutes in const [30, 60, 90, 120])
              RoadChip('$minutes λεπτά',
                  on: _road == minutes,
                  onTap: () => setState(() => _road = _road == minutes ? null : minutes)),
          ]),
        ],
      ],
    );
  }
}
