import 'package:flutter/material.dart';

import '../../data/api.dart';
import '../../data/models.dart';
import '../messages.dart';
import '../road/tokens.dart';
import '../road/widgets.dart';
import 'onion.dart';
import '../../data/voice_commands.dart';
import '../voice/voice_bar.dart';

/// The five things said about a journey: topic, icon, name, the three answers.
const travelTopics = [
  ('smoking', 'Cigarette', 'Κάπνισμα', ['Όχι', 'Σε στάση', 'Ναι']),
  ('pets', 'PawPrint', 'Ζώα', ['Όχι', 'Σε κλουβί', 'Ναι']),
  ('talk', 'MessageCircle', 'Κουβέντα', ['Ησυχία', 'Λίγη', 'Πολλή']),
  ('music', 'Music', 'Μουσική', ['Όχι', 'Σιγά', 'Δυνατά']),
  ('ac', 'Snowflake', 'Κλιματισμός', ['Όχι', 'Όπως να ’ναι', 'Ναι']),
];

/// «Ταξιδεύω έτσι». Every tap is saved. A topic nobody answered shows no answer.
class PrefsScreen extends StatefulWidget {
  const PrefsScreen({super.key, required this.api});

  final Api api;

  @override
  State<PrefsScreen> createState() => _PrefsScreenState();
}

class _PrefsScreenState extends State<PrefsScreen> {
  Map<String, TravelPref>? _prefs;
  bool _ally = false;
  String? _error;

  /// Saves run one after the other, so the last tap is what stays.
  Future<void> _saving = Future.value();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final privacy = await widget.api.privacy();
      final prefs = await widget.api.travelPrefs();
      if (!mounted) return;
      setState(() {
        _ally = privacy.ally;
        _prefs = {for (final p in prefs) p.topic: p};
      });
    } catch (error) {
      if (mounted) setState(() => _error = failureText(error));
    }
  }

  void _save(Future<void> Function() send) {
    setState(() => _error = null);
    _saving = _saving.then((_) async {
      try {
        await send();
      } catch (error) {
        if (!mounted) return;
        final text = failureText(error);
        // What the screen shows is what the server has.
        await _load();
        if (mounted) setState(() => _error = text);
      }
    });
  }

  void _set(String topic, TravelPref? pref) {
    final prefs = _prefs!;
    setState(() => pref == null ? prefs.remove(topic) : prefs[topic] = pref);
    // Read when its turn comes: a failed save before it reloads what the
    // server has, and this must not send the failed change again.
    _save(() => widget.api.setTravelPrefs(_prefs!.values.toList()));
  }

  /// What a phrase answers, keeping whether it is a must.
  void _spoken(String topic, int value) {
    if (_prefs == null) return;
    _set(topic, TravelPref(topic: topic, value: value, must: _prefs![topic]?.must ?? false));
  }

  @override
  Widget build(BuildContext context) {
    final r = Road.of(context);
    final prefs = _prefs;
    return Scaffold(
      bottomNavigationBar: voiceBar(context, widget.api,
          left: 'Δεν καπνίζω',
          right: 'Ησυχία το πρωί',
          local: {
            VoiceKind.noSmoking: () => _spoken('smoking', 0),
            VoiceKind.quietMornings: () => _spoken('talk', 0),
          }),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
          children: [
            const RoadHead('Ταξιδεύω έτσι'),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(_error!, style: TextStyle(color: r.bad)),
              ),
            if (prefs == null)
              Center(
                child: _error == null
                    ? const Padding(
                        padding: EdgeInsets.all(24),
                        child: CircularProgressIndicator())
                    : TextButton(
                        onPressed: _load, child: const Text('Δοκίμασε ξανά')),
              )
            else ...[
              SwitchRow(
                icon: 'Heart',
                title: 'Είμαι σύμμαχος ΛΟΑΤΚΙ+',
                sub: 'Το βλέπουν μόνο όσοι το έχουν ανάψει κι αυτοί',
                value: _ally,
                onChanged: (on) {
                  setState(() => _ally = on);
                  _save(() => widget.api.setPrivacy(
                      {'ally': on, if (!on) 'allies_only': false}));
                },
              ),
              for (final (topic, icon, name, answers) in travelTopics)
                _topic(r, prefs[topic], topic, icon, name, answers),
              const SizedBox(height: 10),
              Text(
                'Το «απαραίτητο» κρύβει όποιον δεν ταιριάζει. Το «καλύτερα» απλώς τον βάζει πιο κάτω.',
                style: TextStyle(color: r.text2, fontSize: 15),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _topic(Road r, TravelPref? pref, String topic, String icon, String name,
      List<String> answers) {
    final must = pref?.must ?? false;
    return Container(
      key: Key('pref-$topic'),
      padding: const EdgeInsets.only(top: 8, bottom: 12),
      decoration:
          BoxDecoration(border: Border(bottom: BorderSide(color: r.line))),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              RoadIcon(icon, color: r.text2),
              const SizedBox(width: 12),
              Expanded(
                child: Text(name,
                    style: const TextStyle(
                        fontWeight: FontWeight.w600, fontSize: 17)),
              ),
              if (pref != null)
                TextButton(
                  style: TextButton.styleFrom(
                      foregroundColor: must ? r.link : r.text2),
                  onPressed: () => _set(topic,
                      TravelPref(topic: topic, value: pref.value, must: !must)),
                  child: Text(must ? 'Απαραίτητο' : 'Καλύτερα'),
                ),
            ],
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              for (var v = 0; v < answers.length; v++)
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(left: v == 0 ? 0 : 6),
                    child: RoadChip(
                      answers[v],
                      on: pref?.value == v,
                      // A second tap takes the answer back.
                      onTap: () => _set(
                          topic,
                          pref?.value == v
                              ? null
                              : TravelPref(topic: topic, value: v, must: must)),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
