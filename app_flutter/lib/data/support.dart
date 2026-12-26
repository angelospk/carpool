/// What running the app costs, as the deployment says.
library;

import 'api.dart';

typedef Support = ({
  List<({String label, double eur})> items,
  double? total,
  String donateUrl,
  String codeUrl,
});

extension SupportApi on Api {
  Future<Support> support() async {
    final body = await request('GET', '/v1/support') as Map;
    return (
      items: [
        for (final i in body['items'] as List)
          (label: (i as Map)['label'] as String, eur: (i['eur'] as num).toDouble()),
      ],
      total: (body['total_eur'] as num?)?.toDouble(),
      donateUrl: body['donate_url'] as String? ?? '',
      codeUrl: body['code_url'] as String? ?? '',
    );
  }
}
