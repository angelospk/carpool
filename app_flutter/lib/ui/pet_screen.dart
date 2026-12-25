import 'package:flutter/material.dart';

import '../data/api.dart';
import '../data/models.dart';
import 'messages.dart';
import 'road/drawings.dart';
import 'road/tokens.dart';
import 'road/widgets.dart';

/// «Ποιος έρχεται μαζί;»: the card of the animal, filled once.
class PetScreen extends StatefulWidget {
  const PetScreen({super.key, required this.api, this.initial});

  final Api api;
  final Pet? initial;

  @override
  State<PetScreen> createState() => _PetScreenState();
}

const List<(String, String)> _species = [('dog', 'Σκύλος'), ('cat', 'Γάτα'), ('other', 'Άλλο')];

const List<(String, String, String, double)> _sizes = [
  ('small', 'Μικρό', 'έως 8 κιλά', .5),
  ('medium', 'Μεσαίο', '8 με 20', .72),
  ('large', 'Μεγάλο', 'πάνω από 20', .95),
];

class _PetScreenState extends State<PetScreen> {
  late String _kind = widget.initial?.species ?? 'dog';
  late String _size = widget.initial?.size ?? 'small';
  late bool _caged = widget.initial?.caged ?? false;
  late final _name = TextEditingController(text: widget.initial?.name);
  late final _note = TextEditingController(text: widget.initial?.note);
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
      if (mounted) Navigator.of(context).pop();
    } catch (error) {
      if (mounted) setState(() => _error = failureText(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _save() => _run(() => widget.api.savePet(Pet(
        species: _kind,
        size: _size,
        name: _name.text.trim(),
        caged: _caged,
        note: _note.text.trim(),
      )));

  @override
  Widget build(BuildContext context) {
    final r = Road.of(context);
    final art = _kind == 'dog' ? 'dog' : (_kind == 'cat' ? 'cat' : 'cage');
    InputDecoration field(String label) => InputDecoration(
          labelText: label,
          filled: true,
          fillColor: r.fill,
          counterText: '',
          border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
        );
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
                children: [
                  const RoadHead('Ποιος έρχεται μαζί;'),
                  const SizedBox(height: 8),
                  Wrap(spacing: 8, children: [
                    for (final (value, label) in _species)
                      RoadChip(label, on: _kind == value, onTap: () => setState(() => _kind = value)),
                  ]),
                  const SizedBox(height: 12),
                  Row(children: [
                    for (var i = 0; i < _sizes.length; i++) ...[
                      if (i > 0) const SizedBox(width: 8),
                      Expanded(child: _sizeCard(i, art)),
                    ],
                  ]),
                  const SizedBox(height: 12),
                  TextField(controller: _name, maxLength: 40, decoration: field('Όνομα')),
                  const SizedBox(height: 4),
                  RoadRow(
                    icon: 'Lock',
                    title: 'Ταξιδεύει σε κλουβί',
                    trailing: Switch(value: _caged, onChanged: (v) => setState(() => _caged = v)),
                  ),
                  const SizedBox(height: 12),
                  TextField(controller: _note, maxLength: 200, maxLines: 2, decoration: field('Δύο λόγια')),
                  const SizedBox(height: 12),
                  Text(
                    'Γράψε πώς φέρεται στο αμάξι. Ο οδηγός αποφασίζει πιο εύκολα όταν ξέρει τι θα έχει δίπλα του.',
                    style: TextStyle(color: r.text2, fontSize: 16),
                  ),
                  if (widget.initial != null)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton(
                        onPressed: _busy ? null : () => _run(widget.api.deletePet),
                        style: TextButton.styleFrom(foregroundColor: r.bad),
                        child: const Text('Σβήσε την καρτέλα'),
                      ),
                    ),
                  if (_error != null) Text(_error!, style: TextStyle(color: r.bad)),
                ],
              ),
            ),
            RoadFooter(children: [RoadButton('Αποθήκευση', onPressed: _save, busy: _busy)]),
          ],
        ),
      ),
    );
  }

  Widget _sizeCard(int i, String art) {
    final r = Road.of(context);
    final (value, label, sub, scale) = _sizes[i];
    final on = _size == value;
    return Semantics(
      button: true,
      selected: on,
      child: Material(
        color: on ? r.bg : r.fill,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: on ? BorderSide(color: r.blue, width: 2.5) : BorderSide.none,
        ),
        child: InkWell(
          onTap: () => setState(() => _size = value),
          borderRadius: BorderRadius.circular(14),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(4, 12, 4, 10),
            child: Column(
              children: [
                SizedBox(
                  height: 72,
                  child: Align(
                    alignment: Alignment.bottomCenter,
                    child: ThingPicture(art, scale: scale),
                  ),
                ),
                const SizedBox(height: 8),
                FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(label, style: const TextStyle(fontWeight: FontWeight.w600))),
                FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(sub, style: TextStyle(color: r.text2, fontSize: 14))),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
