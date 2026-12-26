/// «Οι κανόνες μου»: answers given in advance to asks.
library;

import 'api.dart';

class AnswerRule {
  const AnswerRule({
    required this.kind,
    required this.action,
    this.who,
    this.minutes,
    this.afterMin,
    this.enabled = false,
  });

  factory AnswerRule.fromJson(Map<String, dynamic> json) => AnswerRule(
        kind: json['kind'] as String,
        action: json['action'] as String,
        who: json['who'] as String?,
        minutes: (json['minutes'] as num?)?.toInt(),
        afterMin: (json['after_min'] as num?)?.toInt(),
        enabled: json['enabled'] as bool? ?? false,
      );

  /// who, no_room, no_reviews, long_detour, pets, late, big_luggage.
  final String kind;

  /// yes, no or ask.
  final String action;

  /// group, favorite or anyone.
  final String? who;
  final int? minutes;
  final int? afterMin;
  final bool enabled;

  AnswerRule copyWith({String? action, String? who, int? minutes, bool? enabled}) => AnswerRule(
        kind: kind,
        action: action ?? this.action,
        who: who ?? this.who,
        minutes: minutes ?? this.minutes,
        afterMin: afterMin,
        enabled: enabled ?? this.enabled,
      );

  Map<String, Object?> toJson() => {
        'kind': kind,
        'action': action,
        'who': ?who,
        'minutes': ?minutes,
        'after_min': ?afterMin,
        'enabled': enabled,
      };
}

typedef Rules = ({List<AnswerRule> rules, int yes, int no});

Rules _rules(Object? body) {
  final map = body as Map;
  final week = map['last_week'] as Map? ?? const {};
  return (
    rules: [
      for (final r in map['rules'] as List) AnswerRule.fromJson((r as Map).cast<String, dynamic>()),
    ],
    yes: (week['yes'] as num?)?.toInt() ?? 0,
    no: (week['no'] as num?)?.toInt() ?? 0,
  );
}

extension RulesApi on Api {
  Future<Rules> rules() async => _rules(await request('GET', '/v1/me/rules'));

  /// The whole list: a rule left out is forgotten.
  Future<Rules> setRules(List<AnswerRule> rules) async => _rules(await request(
        'PUT',
        '/v1/me/rules',
        body: {
          'rules': [for (final r in rules) r.toJson()],
        },
      ));
}
