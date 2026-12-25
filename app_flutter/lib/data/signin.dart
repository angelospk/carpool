import 'api.dart';

/// Identity providers supported by the server. No email is part of this API.
enum SignInProvider { google, apple }

/// A platform SDK adapter supplies an opaque identity token. The app keeps
/// provider SDK details out of the HTTP and screen layers.
abstract interface class IdentityProvider {
  Future<String> identityToken();
}

/// Deterministic provider for widget and integration tests. It never creates a
/// real credential and is safe to use with a fake server.
class FakeIdentityProvider implements IdentityProvider {
  FakeIdentityProvider(this.token);
  final String token;
  @override
  Future<String> identityToken() async => token;
}

/// Client-side identity flow. The welcome and profile screens can use this
/// class without knowing the JSON envelope or token storage details.
class SignInClient {
  SignInClient(this.api);
  final Api api;

  Future<IdentitySignInResult> signIn(
    SignInProvider provider,
    IdentityProvider credential,
  ) async {
    final json = await api.signInWithIdentity(
      provider.name,
      await credential.identityToken(),
    );
    final signup = json['signup_token'] as String?;
    if (signup != null && signup.isNotEmpty) {
      return IdentitySignInResult.signup(signup, json['display_name'] as String?);
    }
    if (json['access_token'] == null) {
      throw const ApiException(
        500,
        'invalid_response',
        'the server returned no session',
      );
    }
    return const IdentitySignInResult.session();
  }

  Future<void> completeSignup({
    required String signupToken,
    required String name,
    required String homePlaceId,
    required String dateOfBirth,
    String? inviteCode,
  }) => api.completeIdentitySignup(
    signupToken: signupToken,
    name: name,
    homePlaceId: homePlaceId,
    dateOfBirth: dateOfBirth,
    inviteCode: inviteCode,
  );

  Future<void> link(
    SignInProvider provider,
    IdentityProvider credential,
  ) async {
    await api.linkIdentity(provider.name, await credential.identityToken());
  }
}

class IdentitySignInResult {
  const IdentitySignInResult.signup(this.signupToken, this.displayName);
  const IdentitySignInResult.session() : signupToken = null, displayName = null;
  bool get hasSession => signupToken == null;
  final String? signupToken;

  /// What the provider calls them, to prefill the name. May be empty.
  final String? displayName;
}
