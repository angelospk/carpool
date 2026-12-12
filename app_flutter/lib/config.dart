/// Where the app talks to. Every build says so itself, with
/// `--dart-define=API_URL=http://10.0.2.2:8080` (an emulator) or
/// `--dart-define=API_URL=http://192.168.1.10:8080` (a phone on the local
/// network). There is no default: a build that forgot it must stop, not reach
/// a real server with test data. The release workflow names the public server
/// in its own build step.
const String apiUrl = String.fromEnvironment('API_URL');

/// [raw] as the base URL of the API, or a [StateError] that says what to pass.
String resolveApiUrl(String raw) {
  final url = raw.trim().replaceAll(RegExp(r'/+$'), '');
  final uri = Uri.tryParse(url);
  final valid = uri != null && (uri.scheme == 'http' || uri.scheme == 'https') && uri.host.isNotEmpty;
  if (!valid) {
    throw StateError(
      'API_URL is ${url.isEmpty ? 'not set' : 'not an http(s) address: "$url"'}. '
      'Build with --dart-define=API_URL=<server address>, for example '
      '--dart-define=API_URL=http://10.0.2.2:8080 for an emulator.',
    );
  }
  return url;
}

/// The API address this build was given; throws when it was given none.
String requireApiUrl() => resolveApiUrl(apiUrl);

/// The Expo project that issues this device's push token. Empty when the build
/// was given none, and then push notifications stay off while the rest of the
/// app works.
const String easProjectId = String.fromEnvironment('EAS_PROJECT_ID');
