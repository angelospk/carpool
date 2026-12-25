/// «Ειδοποιήσεις»: what happened, read from the server each time.
library;

import 'api.dart';

class NewsItem {
  const NewsItem({
    required this.kind,
    required this.id,
    this.at,
    this.name = '',
    this.place = '',
    this.departAt,
    this.until,
    this.tags = const [],
  });

  factory NewsItem.fromJson(Map<String, dynamic> json) {
    DateTime? t(Object? v) => v == null ? null : DateTime.parse(v as String).toUtc();
    return NewsItem(
      kind: json['kind'] as String,
      id: json['id'] as String,
      at: t(json['at']),
      name: json['name'] as String? ?? '',
      place: json['place'] as String? ?? '',
      departAt: t(json['depart_at']),
      until: t(json['until']),
      tags: [...?(json['tags'] as List?)?.cast<String>()],
    );
  }

  /// ask, ask_expired, auto_yes, auto_no, watch, arrived, cancelled, review.
  final String kind;
  final String id;
  final DateTime? at;
  final String name;
  final String place;
  final DateTime? departAt;
  final DateTime? until;
  final List<String> tags;
}

extension NewsApi on Api {
  Future<List<NewsItem>> news() async {
    final body = await request('GET', '/v1/me/news') as Map;
    return [
      for (final item in body['items'] as List)
        NewsItem.fromJson((item as Map).cast<String, dynamic>()),
    ];
  }
}
