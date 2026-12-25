import 'package:flutter/material.dart';

import '../../data/api.dart';
import '../../data/rules.dart';
import '../me/page.dart';
import '../messages.dart';
import '../road/tokens.dart';

/// The six rules offered to everybody, off until switched on.
const _templates = [
  AnswerRule(kind: 'who', action: 'yes', who: 'group', minutes: 5),
  AnswerRule(kind: 'who', action: 'yes', who: 'favorite', minutes: 5),
  AnswerRule(kind: 'no_room', action: 'no'),
  AnswerRule(kind: 'no_reviews', action: 'ask'),
  AnswerRule(kind: 'long_detour', action: 'no', minutes: 5),
  AnswerRule(kind: 'pets', action: 'ask'),
  AnswerRule(kind: 'late', action: 'no', afterMin: 22 * 60),
  AnswerRule(kind: 'big_luggage', action: 'no'),
];

/// The saved rules, then every template that has no saved one of its kind.
List<AnswerRule> withTemplates(List<AnswerRule> saved) {
  bool taken(AnswerRule t) =>
      saved.any((r) => r.kind == t.kind && (t.kind != 'who' || r.who == t.who));
  return [...saved, for (final t in _templates) if (!taken(t)) t];
}

typedef _Word = ({String text, AnswerRule Function()? next});

/// «Οι κανόνες μου»: each rule a sentence; a tap on a strong word changes it
/// where it is.
class RulesScreen extends StatefulWidget {
  const RulesScreen({super.key, required this.api});

  final Api api;

  @override
  State<RulesScreen> createState() => _RulesScreenState();
}

class _RulesScreenState extends State<RulesScreen> with MeLoad<RulesScreen, Rules> {
  List<AnswerRule>? _rules;
  Future<void> _saving = Future.value();
  int _edits = 0;

  /// The rows the server keeps or somebody touched; an untouched template is
  /// not a rule of theirs.
  Set<int> _kept = {};

  @override
  Future<Rules> read() async {
    final edits = _edits;
    final rules = await widget.api.rules();
    // A row changed while this was out is newer than what it read.
    if (edits == _edits) {
      _rules = withTemplates(rules.rules);
      _kept = {for (var i = 0; i < rules.rules.length; i++) i};
    }
    return rules;
  }

  /// Saves run one after the other, so the last tap is what stays. The rows are
  /// not read back, or a row would move while it is being changed.
  void _change(int index, AnswerRule rule) {
    setState(() {
      error = null;
      _rules![index] = rule;
      _kept.add(index);
    });
    final api = widget.api;
    final session = api.session;
    final edit = ++_edits;
    _saving = _saving.then((_) => _save(api, session, edit));
  }

  /// Goes on after the screen is left, but never under another account.
  Future<void> _save(Api api, int session, int edit) async {
    if (session != api.session) return;
    try {
      final saved = await api.setRules([
        for (var i = 0; i < _rules!.length; i++)
          if (_kept.contains(i)) _rules![i],
      ]);
      if (mounted) setState(() => data = saved);
    } catch (e) {
      // A later save sends every row again, this one with it.
      if (!mounted || edit != _edits) return;
      await load();
      if (mounted) setState(() => error = failureText(e));
    }
  }

  T _next<T>(List<T> all, T now) => all[(all.indexOf(now) + 1) % all.length];

  List<_Word> _sentence(AnswerRule rule) {
    _Word plain(String text) => (text: text, next: null);
    _Word word(String text, AnswerRule Function() next) => (text: text, next: next);
    _Word answer() => word(
          rule.action == 'no' ? 'όχι' : 'ρώτα με',
          () => rule.copyWith(action: _next(const ['no', 'ask'], rule.action)),
        );
    _Word minutes() => word(
          '${rule.minutes}′',
          () => rule.copyWith(minutes: _next(const [3, 5, 10], rule.minutes ?? 5)),
        );
    // «Πες όχι», «Ρώτα με»: the answer at the head of a sentence.
    List<_Word> head() => rule.action == 'no'
        ? [plain('Πες '), answer()]
        : [word('Ρώτα με', () => rule.copyWith(action: 'no'))];
    return switch (rule.kind) {
      'who' => [
          plain('Πες '),
          word(
            const {'yes': 'ναι μόνος σου', 'ask': 'ρώτα με', 'no': 'όχι'}[rule.action]!,
            () => rule.copyWith(action: _next(const ['yes', 'ask', 'no'], rule.action)),
          ),
          plain(' αν είναι '),
          word(
            const {'group': 'συνάδελφος', 'favorite': 'αγαπημένος', 'anyone': 'όποιος'}[rule.who]!,
            () => rule.copyWith(who: _next(const ['group', 'favorite', 'anyone'], rule.who)),
          ),
          plain(' και η παράκαμψη είναι έως '),
          minutes(),
        ],
      'no_room' => [...head(), plain(' αν δεν χωράνε τα πράγματα')],
      'no_reviews' => [...head(), plain(' αν δεν έχει κριτικές')],
      'long_detour' => [...head(), plain(' αν η παράκαμψη είναι πάνω από '), minutes()],
      'pets' => [...head(), plain(' αν έχει ζώο')],
      'late' => [...head(), plain(' για διαδρομή μετά τις ${(rule.afterMin ?? 0) ~/ 60}:00')],
      _ => [...head(), plain(' αν έχει μεγάλες αποσκευές')],
    };
  }

  Widget _card(int index, AnswerRule rule) {
    final r = Road.of(context);
    const style = TextStyle(fontSize: 19, height: 1.3);
    return Card(
      key: ValueKey('rule-$index'),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
        child: Row(children: [
          Expanded(
            child: Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                for (final part in _sentence(rule))
                  if (part.next == null)
                    for (final w in part.text.trim().split(' '))
                      Text('$w ', style: style)
                  else
                    TextButton(
                      onPressed: () => _change(index, part.next!()),
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.only(right: 5),
                        minimumSize: const Size(44, 44),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      child: Text(part.text,
                          style: style.copyWith(
                              color: r.link,
                              fontWeight: FontWeight.w700,
                              decoration: TextDecoration.underline,
                              decorationColor: r.blue)),
                    ),
              ],
            ),
          ),
          Semantics(
            label: 'Κανόνας ${index + 1}',
            child: Switch(
              value: rule.enabled,
              onChanged: (on) => _change(index, rule.copyWith(enabled: on)),
            ),
          ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final r = Road.of(context);
    final rules = _rules;
    final week = data;
    return MePage(
      title: 'Οι κανόνες μου',
      loading: rules == null,
      error: error,
      onRetry: load,
      children: [
        if (rules != null) ...[
          for (var i = 0; i < rules.length; i++) _card(i, rules[i]),
          const SizedBox(height: 12),
          const Text('Αν ταιριάζουν δύο, κερδίζει ο πιο προσεκτικός',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
          const SizedBox(height: 4),
          Text('Όχι, μετά Ρώτα με, μετά Ναι', style: TextStyle(color: r.text2, fontSize: 15)),
          if (week != null && week.yes + week.no > 0)
            Padding(
              padding: const EdgeInsets.only(top: 16),
              child: Text(
                'Με αυτούς, την περασμένη εβδομάδα θα έλεγα ναι σε ${week.yes} και όχι σε ${week.no}.',
                style: const TextStyle(fontSize: 17),
              ),
            ),
        ],
      ],
    );
  }
}
