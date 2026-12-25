import 'dart:async';

import 'package:flutter/material.dart' hide Ink;

import '../data/api.dart';
import '../data/models.dart';
import 'messages.dart';
import 'theme.dart';
import 'appearance.dart';

/// Asks for a settlement by typing its name, and returns the one picked.
///
/// The server is the only list of places there is: the app carries no dataset,
/// and a result that names an area is how somebody tells two villages with the
/// same name apart. Typing is debounced, because every keystroke would
/// otherwise be a request.
Future<Place?> pickPlace(
  BuildContext context,
  Api api, {
  String title = 'Πού;',
}) {
  return showDialog<Place>(
    context: context,
    builder: (context) => PlaceSearchDialog(api: api, title: title),
  );
}

class PlaceSearchDialog extends StatefulWidget {
  const PlaceSearchDialog({super.key, required this.api, required this.title});

  final Api api;
  final String title;

  @override
  State<PlaceSearchDialog> createState() => _PlaceSearchDialogState();
}

class _PlaceSearchDialogState extends State<PlaceSearchDialog> {
  final TextEditingController _controller = TextEditingController();
  Timer? _debounce;

  List<Place> _places = const [];
  bool _loading = false;
  String? _error;

  /// The query the shown list answers. An older answer that arrives late is
  /// dropped rather than replacing the list for what is now typed.
  String _answered = '';

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _onChanged(String value) {
    _debounce?.cancel();
    final query = value.trim();
    if (query.isEmpty) {
      setState(() {
        _places = const [];
        _loading = false;
        _error = null;
        _answered = '';
      });
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 250), () => _search(query));
  }

  Future<void> _search(String query) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final places = await widget.api.places(query);
      if (!mounted || _controller.text.trim() != query) return;
      setState(() {
        _places = places;
        _loading = false;
        _answered = query;
      });
    } catch (error) {
      if (!mounted || _controller.text.trim() != query) return;
      setState(() {
        _places = const [];
        _loading = false;
        _error = failureText(error);
      });
    }
  }

  @override
  Widget build(BuildContext context) => LightOnly(builder: _page);

  Widget _page(BuildContext context) {
    return Dialog.fullscreen(
      child: Scaffold(
        appBar: AppBar(
          title: Text(widget.title),
          leading: IconButton(
            icon: const Icon(Icons.close),
            tooltip: 'Άκυρο',
            onPressed: () => Navigator.of(context).pop(),
          ),
        ),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: Ink.paper,
                  borderRadius: BorderRadius.circular(Ink.radiusCard),
                  border: Border.all(color: Ink.line),
                ),
                child: TextField(
                  controller: _controller,
                  autofocus: true,
                  textInputAction: TextInputAction.search,
                  onChanged: _onChanged,
                  onSubmitted: (value) {
                    _debounce?.cancel();
                    if (value.trim().isNotEmpty) _search(value.trim());
                  },
                  decoration: const InputDecoration(
                    labelText: 'Πόλη ή χωριό',
                    hintText: 'π.χ. Φέρες',
                    prefixIcon: Icon(
                      Icons.search_rounded,
                      color: Ink.amberIcon,
                    ),
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                  ),
                ),
              ),
            ),
            if (_loading)
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: LinearProgressIndicator(minHeight: 3),
              ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: _SearchStatePanel(
                  icon: Icons.cloud_off_rounded,
                  message: _error!,
                  color: Ink.red,
                  background: Ink.redSoft,
                ),
              ),
            Expanded(
              child: _places.isEmpty
                  ? (!_loading && _error == null && _answered.isNotEmpty
                        ? const _SearchStatePanel(
                            icon: Icons.location_off_rounded,
                            message: 'Κανένα μέρος δεν ταιριάζει.',
                          )
                        : const SizedBox.shrink())
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                      itemCount: _places.length,
                      separatorBuilder: (_, _) => const Divider(height: 1),
                      itemBuilder: (context, index) {
                        final place = _places[index];
                        return _PlaceRow(
                          place: place,
                          onTap: () => Navigator.of(context).pop(place),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PlaceRow extends StatelessWidget {
  const _PlaceRow({required this.place, required this.onTap});

  final Place place;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(Ink.radiusControl),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 13, horizontal: 4),
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              alignment: Alignment.center,
              decoration: const BoxDecoration(
                color: Ink.amberSoft,
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.location_on_outlined,
                size: 19,
                color: Ink.amberIcon,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    place.name,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (place.area.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      place.area,
                      style: const TextStyle(color: Ink.muted, fontSize: 13),
                    ),
                  ],
                ],
              ),
            ),
            const Icon(Icons.chevron_right_rounded, color: Ink.muted),
          ],
        ),
      ),
    );
  }
}

class _SearchStatePanel extends StatelessWidget {
  const _SearchStatePanel({
    required this.icon,
    required this.message,
    this.color = Ink.muted,
    this.background = Ink.paper,
  });

  final IconData icon;
  final String message;
  final Color color;
  final Color background;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(Ink.radiusCard),
        border: Border.all(
          color: color == Ink.muted ? Ink.line : color.withValues(alpha: 0.18),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 21, color: color),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: TextStyle(color: color, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}
