/// What somebody listens to, and what they share with who they travel with.
library;

import 'api.dart';

typedef Music = ({List<String> items, List<({String name, List<String> items})> shared});

Music _music(Object? body) {
  final map = body as Map;
  return (
    items: [...(map['items'] as List).cast<String>()],
    shared: [
      for (final s in map['shared'] as List? ?? const [])
        (name: (s as Map)['name'] as String, items: [...(s['items'] as List).cast<String>()]),
    ],
  );
}

extension MusicApi on Api {
  Future<Music> music() async => _music(await request('GET', '/v1/me/music'));

  Future<Music> setMusic(List<String> items) async =>
      _music(await request('PUT', '/v1/me/music', body: {'items': items}));
}
