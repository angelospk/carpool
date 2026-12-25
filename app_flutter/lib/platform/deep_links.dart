import 'package:flutter/services.dart';

/// Extracts a shared-route token from app links handled by the platform.
///
/// Both the custom scheme and the web route are accepted. A token is one path
/// segment, so query strings and malformed links never become API paths.
String? parseSharedRouteToken(Uri uri) {
  final segments = uri.pathSegments
      .where((segment) => segment.isNotEmpty)
      .toList();
  if (uri.scheme == 'carpool' && uri.host == 'r' && segments.length == 1) {
    return segments.single;
  }
  if ((uri.scheme == 'http' || uri.scheme == 'https') &&
      ((segments.length == 3 && segments[0] == 'app' && segments[1] == 'r') ||
          (segments.length == 2 && segments[0] == 'r'))) {
    return segments.last;
  }
  return null;
}

/// The join code in a group's link: `carpool://j/{code}` or `/j/{code}`.
String? parseGroupCode(Uri uri) {
  final segments = uri.pathSegments
      .where((segment) => segment.isNotEmpty)
      .toList();
  if (uri.scheme == 'carpool' && uri.host == 'j' && segments.length == 1) {
    return segments.single;
  }
  if ((uri.scheme == 'http' || uri.scheme == 'https') &&
      segments.length == 2 &&
      segments[0] == 'j') {
    return segments.last;
  }
  return null;
}

/// The small platform bridge for deep links. Android and iOS send later links
/// as method calls and return the launch link from the same channel.
class DeepLinks {
  static const _channel = MethodChannel('gr.carpool.app/links');

  static Future<void> listen(void Function(Uri uri) onLink) async {
    _channel.setMethodCallHandler((call) async {
      if (call.method != 'onLink' || call.arguments is! String) return;
      final uri = Uri.tryParse(call.arguments as String);
      if (uri != null) onLink(uri);
    });
    try {
      final initial = await _channel.invokeMethod<String>('getInitialLink');
      if (initial == null || initial.isEmpty) return;
      final uri = Uri.tryParse(initial);
      if (uri != null) onLink(uri);
    } on PlatformException catch (_) {
      // Builds without this channel (desktop, tests) simply have no native
      // link source.
    } on MissingPluginException catch (_) {}
  }
}
