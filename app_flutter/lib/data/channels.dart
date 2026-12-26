/// How somebody can be reached once a seat is agreed.
library;

import 'api.dart';

typedef Channels = ({Set<String> off, bool hidden});

/// The handles the person typed, from their own profile.
typedef Handles = ({String phone, String? facebook, String? instagram});

extension ChannelsApi on Api {
  Future<Channels> channels() async {
    final body = await request('GET', '/v1/me/channels') as Map;
    return (
      off: {...(body['off'] as List? ?? const []).cast<String>()},
      hidden: body['hidden'] as bool? ?? false,
    );
  }

  Future<void> setChannels(Channels c) =>
      request('PUT', '/v1/me/channels', body: {'off': c.off.toList(), 'hidden': c.hidden});

  Future<Handles> handles() async {
    final body = await request('GET', '/v1/me') as Map;
    return (
      phone: body['phone'] as String? ?? '',
      facebook: body['facebook_handle'] as String?,
      instagram: body['instagram_handle'] as String?,
    );
  }

  /// [network] is facebook or instagram.
  Future<void> setHandle(String network, String handle) =>
      request('PATCH', '/v1/me', body: {'${network}_handle': handle});
}
