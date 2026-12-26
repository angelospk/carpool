import 'package:flutter/foundation.dart';

import '../../data/signin.dart';

/// Where a screen gets the SDK adapter for a provider, or null when this build
/// has none. Then the screen shows no button for it.
typedef IdentitySource = IdentityProvider? Function(SignInProvider provider);

const bool _mockAsked = bool.fromEnvironment('MOCK_IDENTITY');

/// The mock signs anybody in, so a release build has it only when the build
/// says `--dart-define=MOCK_IDENTITY=true`.
bool mockIdentityAllowed({required bool release, required bool defined}) =>
    !release || defined;

// TODO(real-service): return the Google and Apple SDK adapters here.
IdentityProvider? appIdentity(SignInProvider provider) =>
    mockIdentityAllowed(release: kReleaseMode, defined: _mockAsked)
    ? FakeIdentityProvider('mock:dev-user')
    : null;
