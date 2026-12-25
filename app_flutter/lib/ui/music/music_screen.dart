import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../data/api.dart';
import '../../data/music.dart';
import '../me/page.dart';
import '../road/tokens.dart';
import '../road/widgets.dart';

/// «Τι ακούς;»: the tape turns and writes what you and whoever you travel with
/// both listen to.
class MusicScreen extends StatefulWidget {
  const MusicScreen({super.key, required this.api});

  final Api api;

  @override
  State<MusicScreen> createState() => _MusicScreenState();
}

class _MusicScreenState extends State<MusicScreen> with MeLoad<MusicScreen, Music> {
  final _new = TextEditingController();

  @override
  Future<Music> read() => widget.api.music();

  @override
  void dispose() {
    _new.dispose();
    super.dispose();
  }

  Future<void> _set(List<String> items) => save(() => widget.api.setMusic(items));

  Future<void> _add() async {
    final music = data;
    // Several at once, as a pasted line.
    final added = _new.text.split(',').map((s) => s.trim()).where((s) => s.isNotEmpty).toList();
    if (music == null || added.isEmpty) return;
    if (await save(() => widget.api.setMusic([...music.items, ...added])) && mounted) _new.clear();
  }

  @override
  Widget build(BuildContext context) {
    final r = Road.of(context);
    final music = data;
    return MePage(
      title: 'Τι ακούς;',
      loading: music == null,
      error: error,
      onRetry: load,
      children: [
        if (music != null) ...[
          _Cassette(
            lines: [
              for (final s in music.shared)
                'Με ${s.name}: ${s.items.join(', ')}',
            ],
          ),
          const SizedBox(height: 16),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final item in music.items)
              InputChip(
                label: Text(item, style: const TextStyle(fontSize: 16)),
                deleteButtonTooltipMessage: 'Βγάλε: $item',
                onDeleted: () => _set([...music.items]..remove(item)),
              ),
          ]),
          const SizedBox(height: 12),
          TextField(
            key: const Key('music-new'),
            controller: _new,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _add(),
            decoration: InputDecoration(
              labelText: 'Γράψε κι άλλο',
              suffixIcon: IconButton(
                  tooltip: 'Πρόσθεσε', onPressed: _add, icon: const RoadIcon('Plus')),
            ),
          ),
          const SizedBox(height: 16),
          Text('Ο άλλος βλέπει μόνο τα κοινά, αφού συμφωνήσετε.',
              style: TextStyle(color: r.text2, fontSize: 15)),
        ],
      ],
    );
  }
}

/// A tape with what is shared written on its label.
class _Cassette extends StatelessWidget {
  const _Cassette({required this.lines});

  final List<String> lines;

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: Road.inkLight, borderRadius: BorderRadius.circular(16)),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration:
            BoxDecoration(color: const Color(0xFFE79A4C), borderRadius: BorderRadius.circular(10)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              constraints: const BoxConstraints(minHeight: 32),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              decoration:
                  BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(4)),
              child: Text(
                lines.join('\n'),
                style: const TextStyle(
                    color: Road.inkLight, fontSize: 17, fontWeight: FontWeight.w700),
              ),
            ),
            const SizedBox(height: 12),
            ExcludeSemantics(
              child: TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: 1),
                duration: still ? Duration.zero : const Duration(milliseconds: 2600),
                curve: Road.ease,
                builder: (context, t, _) => Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    for (var i = 0; i < 2; i++) ...[
                      if (i > 0) const SizedBox(width: 48),
                      Transform.rotate(
                        angle: t * 3 * math.pi,
                        child: const CircleAvatar(
                          radius: 27,
                          backgroundColor: Colors.white,
                          child: Icon(Icons.settings, size: 34, color: Road.inkLight),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
