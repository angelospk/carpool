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
      return IdentitySignInResult.signup(signup, json['expires_at'] as String?);
    }
    final access = json['access_token'] as String?;
    final refresh = json['refresh_token'] as String?;
    if (access == null || refresh == null) {
      throw const ApiException(
        500,
        'invalid_response',
        'the server returned no session',
      );
    }
    await api.tokens.write(access, refresh);
    return IdentitySignInResult.session();
  }

  Future<void> completeSignup({
    required String token,
    required String name,
    required String homePlaceId,
    required String dateOfBirth,
    String? inviteCode,
  }) => api.completeIdentitySignup(
    token: token,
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
  const IdentitySignInResult.signup(this.signupToken, this.expiresAt)
    : hasSession = false;
  const IdentitySignInResult.session()
    : signupToken = null,
      expiresAt = null,
      hasSession = true;
  final bool hasSession;
  final String? signupToken;
  final String? expiresAt;
}
