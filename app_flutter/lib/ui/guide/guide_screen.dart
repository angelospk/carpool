import 'package:flutter/material.dart';

import '../../data/api.dart';
import '../../data/circle.dart';
import '../circle/groups_screen.dart';
import '../circle/notify_screen.dart';
import '../circle/onion_screen.dart';
import '../home_screen.dart';
import '../radar/radar_screen.dart';
import '../road/tokens.dart';
import '../road/widgets.dart';
import '../tour/tour_screen.dart';
import '../trip/board_screen.dart';
import '../trunk_screen.dart';
import '../voice/voice_screen.dart';
import '../voice/voice_service.dart';
import 'sample_api.dart';

/// One chapter for each feature that has a real screen to show.
enum GuideChapter {
  circle('Eye', 'Ποιος σε βρίσκει',
      'Διάλεξε πόσο ανοιχτό είναι το κρεμμύδι σου. Αν δεν βρεθεί κανείς, σε ρωτάμε πριν το ανοίξεις.'),
  safety('Shield', 'Ασφάλεια',
      'Δύο λέξεις και η πινακίδα πριν μπεις. Μέσα στο ταξίδι, η ασπίδα έχει 112 και αποστολή θέσης.'),
  leaving('Clock', 'Πριν φύγεις',
      'Βλέπεις πότε ξεκινάς, πού στέκεσαι και αν αργεί. Δουλεύει και χωρίς σήμα.'),
  radar('Radar', 'Ραντάρ',
      'Πες μία φορά τι ψάχνεις και πότε μπορείς. Σε ειδοποιούμε όταν βγει.'),
  friends('Heart', 'Με φίλους',
      'Κράτα όσους σου άρεσαν στους αγαπημένους. Σε κάθε ταξίδι το μαθαίνουν πρώτοι.'),
  colleagues('Users', 'Με συναδέλφους',
      'Φτιάξε ομάδα και στείλε σύνδεσμο ή QR. Βλέπετε ποιος οδηγεί κάθε μέρα.'),
  trunk('Briefcase', 'Τι χωράει',
      'Βάλε μία φορά τι παίρνει το αμάξι. Μετά λες μόνο τι κουβαλάς σήμερα.'),
  voice('Mic', 'Μίλα της',
      'Πες το όπως θα το έλεγες σε φίλο. Πριν κλείσει κάτι, σε ρωτάει.');

  const GuideChapter(this.icon, this.title, this.text);

  final String icon;
  final String title;
  final String text;

  /// The chapters this phone can show: no voice, no chapter about it.
  static List<GuideChapter> shown(BuildContext context) => [
        for (final chapter in values)
          if (chapter != voice || VoiceScope.of(context) != null) chapter,
      ];
}

/// The «?» of a screen: opens its chapter.
class HelpButton extends StatelessWidget {
  const HelpButton(this.chapter, {super.key, this.api});

  final GuideChapter chapter;
  final Api? api;

  @override
  Widget build(BuildContext context) => IconButton(
        tooltip: 'Πώς δουλεύει',
        style: IconButton.styleFrom(minimumSize: const Size.square(48)),
        onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (_) => ChapterScreen(chapter: chapter, api: api, from: chapter),
        )),
        icon: const Text('?', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
      );
}

/// «Τι μπορώ να κάνω».
class GuideScreen extends StatelessWidget {
  const GuideScreen({super.key, required this.api});

  final Api api;

  void _replayTour(BuildContext context) {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (context) => TourScreen(
        permissions: PhonePermissions(api),
        onDone: () => Navigator.of(context).pop(),
      ),
    ));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
                  children: [
                    const RoadHead('Τι μπορώ να κάνω'),
                    const SizedBox(height: 8),
                    for (final chapter in GuideChapter.shown(context))
                      RoadRow(
                        icon: chapter.icon,
                        title: chapter.title,
                        onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                          builder: (_) => ChapterScreen(chapter: chapter, api: api),
                        )),
                      ),
                  ],
                ),
              ),
              RoadFooter(children: [
                RoadRow(
                  icon: 'Repeat',
                  title: 'Ξαναδές την ξενάγηση',
                  divider: false,
                  onTap: () => _replayTour(context),
                ),
              ]),
            ],
          ),
        ),
      );
}

class ChapterScreen extends StatefulWidget {
  const ChapterScreen({super.key, required this.chapter, this.api, this.from});

  final GuideChapter chapter;

  /// To go to the real screen; without it only the screen we came from can be
  /// gone back to.
  final Api? api;

  /// The screen whose «?» opened this.
  final GuideChapter? from;

  @override
  State<ChapterScreen> createState() => _ChapterScreenState();
}

class _ChapterScreenState extends State<ChapterScreen> {
  late GuideChapter _chapter = widget.chapter;
  final Api _sample = sampleApi();

  Widget _screen() => switch (_chapter) {
        GuideChapter.circle => OnionScreen(api: _sample),
        GuideChapter.friends => NotifyScreen(
            api: _sample,
            path: 'routes/sample',
            audience: const Audience(
              message: 'Πάω Κομοτηνή αύριο στις 08:10. Έχω 3 θέσεις.',
              favorites: 4,
              groups: [
                Group(id: 'g', name: 'Νοσοκομείο Κομοτηνής', members: 18, role: 'member'),
              ],
            ),
          ),
        GuideChapter.colleagues => GroupsScreen(api: _sample),
        GuideChapter.trunk => const TrunkScreen(),
        GuideChapter.safety => BoardScreen(api: _sample, trip: sampleTrip()),
        GuideChapter.leaving => HomeScreen(api: _sample, locate: () async => null),
        GuideChapter.radar => RadarScreen(api: _sample),
        GuideChapter.voice => VoiceScreen(api: _sample),
      };

  /// «Πήγαινέ με εκεί», where there is somewhere to go: back to the screen
  /// that asked, or to a screen that stands on its own.
  VoidCallback? get _go {
    if (widget.from == _chapter) return () => Navigator.of(context).pop();
    final api = widget.api;
    if (api == null) return null;
    final Widget? to = switch (_chapter) {
      GuideChapter.circle => OnionScreen(api: api),
      GuideChapter.colleagues => GroupsScreen(api: api),
      GuideChapter.radar => RadarScreen(api: api, back: true),
      GuideChapter.voice => VoiceScreen(api: api),
      // These belong to a ride, or are the screen behind this one.
      GuideChapter.friends ||
      GuideChapter.trunk ||
      GuideChapter.safety ||
      GuideChapter.leaving => null,
    };
    if (to == null) return null;
    return () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => to));
  }

  @override
  Widget build(BuildContext context) {
    final r = Road.of(context);
    final shown = GuideChapter.shown(context);
    final next = shown[(shown.indexOf(_chapter) + 1) % shown.length];
    final go = _go;
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  RoadHead(_chapter.title),
                  const SizedBox(height: 4),
                  Text(_chapter.text, style: const TextStyle(fontSize: 19, height: 1.35)),
                ],
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Center(
                  child: FittedBox(
                    child: Container(
                      width: 390,
                      height: 844,
                      clipBehavior: Clip.antiAlias,
                      decoration: BoxDecoration(
                        border: Border.all(color: r.line, width: 2),
                        borderRadius: BorderRadius.circular(32),
                      ),
                      // The real screen, to look at and not to touch.
                      child: ExcludeFocus(
                        child: ExcludeSemantics(
                          child: IgnorePointer(
                            child: MediaQuery(
                              data: MediaQuery.of(context).copyWith(
                                size: const Size(390, 844),
                                padding: EdgeInsets.zero,
                                viewPadding: EdgeInsets.zero,
                                viewInsets: EdgeInsets.zero,
                                textScaler: TextScaler.noScaling,
                              ),
                              child: ScaffoldMessenger(
                                child: KeyedSubtree(key: ValueKey(_chapter), child: _screen()),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            RoadFooter(children: [
              if (go != null) RoadButton('Πήγαινέ με εκεί', onPressed: go),
              TextButton(
                onPressed: () => setState(() => _chapter = next),
                style: TextButton.styleFrom(foregroundColor: r.ink, minimumSize: const Size(64, 48)),
                child: Text('Μετά: ${next.title}'),
              ),
            ]),
          ],
        ),
      ),
    );
  }
}
