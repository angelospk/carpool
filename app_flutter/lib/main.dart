import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:http/http.dart' as http;

import 'config.dart';
import 'core/athens_time.dart';
import 'data/api.dart';
import 'data/trip_cache.dart';
import 'data/models.dart';
import 'platform/drive_tracker.dart';
import 'platform/deep_links.dart';
import 'platform/notification_router.dart';
import 'platform/push.dart';
import 'ui/guest/guest_req_screen.dart';
import 'ui/circle/groups_screen.dart';
import 'ui/app_scope.dart';
import 'ui/ask_screen.dart';
import 'ui/auth/welcome_screen.dart';
import 'ui/home_screen.dart';
import 'ui/map/carpool_map.dart';
import 'ui/map/map_spec.dart';
import 'ui/publish_screen.dart';
import 'ui/request_screen.dart';
import 'ui/search_screen.dart';
import 'ui/shared_route_screen.dart';
import 'ui/theme.dart';
import 'ui/tour/tour_screen.dart';
import 'ui/tour/tour_store.dart';
import 'ui/trip_screen.dart';
import 'platform/device_voice.dart';
import 'platform/settings_store.dart';
import 'ui/appearance.dart';
import 'ui/voice/voice_service.dart';

/// The one navigator that pushes and pops go through, including the ones a
/// tapped notification starts.
final GlobalKey<NavigatorState> carpoolNavigatorKey =
    GlobalKey<NavigatorState>();

/// Tells screens when a pushed screen closes, so the home lists read again.
final RouteObserver<ModalRoute<void>> carpoolRouteObserver =
    RouteObserver<ModalRoute<void>>();

/// Where platform deep links come from. The app listens to [DeepLinks]; an
/// end-to-end scenario swaps this for a controller it can fire links at.
typedef LinkListener = Future<void> Function(void Function(Uri uri) onLink);

/// Shares a text. Production opens the system sheet; a scenario records it.
typedef ShareText = Future<void> Function(String text);

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  initAthensTime();
  final String baseUrl;
  try {
    baseUrl = requireApiUrl();
  } on StateError catch (error) {
    // A build with no API_URL has no server to talk to, and must not borrow
    // one. Say so on the screen and in the log instead of guessing.
    debugPrint(error.message);
    runApp(_MissingApiUrl(error.message));
    return;
  }
  runApp(CarpoolApp(
    baseUrl: baseUrl,
    voice: VoiceService(DeviceRecognizer(), DeviceSpeaker()),
  ));
}

/// What a build without `API_URL` shows in place of the app.
class _MissingApiUrl extends StatelessWidget {
  const _MissingApiUrl(this.message);

  final String message;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      home: Scaffold(
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Center(
              child: Text(message, textDirection: TextDirection.ltr),
            ),
          ),
        ),
      ),
    );
  }
}

/// The app's shell: one Api, one session, one navigator.
///
/// Screens are pushed on top of the home screen rather than switched between,
/// so nobody loses their place in the map when a driver is answered.
class CarpoolApp extends StatefulWidget {
  const CarpoolApp({
    super.key,
    required this.baseUrl,
    this.client,
    this.tokens,
    this.pushTokens,
    this.mapBuilder = carpoolMap,
    this.listenLinks = DeepLinks.listen,
    this.shareText,
    this.tourStore,
    this.tourPermissions,
    this.voice,
    this.settings,
  });

  /// The server this build talks to; see `requireApiUrl`.
  final String baseUrl;

  /// Optional seams for end-to-end tests: the real app passes none of these,
  /// except the defaults above. A scenario gives its fake HTTP client, memory
  /// session, recorded map and link source so it starts clean.
  final http.Client? client;
  final TokenStore? tokens;
  final PushTokenStore? pushTokens;
  final MapBuilder mapBuilder;
  final LinkListener listenLinks;
  final ShareText? shareText;
  final TourStore? tourStore;
  final TourPermissions? tourPermissions;

  /// Null shows no voice anywhere.
  final VoiceService? voice;
  final SettingsStore? settings;

  @override
  State<CarpoolApp> createState() => _CarpoolAppState();
}

class _CarpoolAppState extends State<CarpoolApp> {
  late final Api _api;

  late final TourStore _tour = widget.tourStore ?? SecureTourStore();

  late final Appearance _look =
      Appearance(widget.settings ?? SecureSettingsStore());

  /// Null until the stored tokens have been read; then whether a session is on.
  bool? _signedIn;

  /// Turns a tapped notification into a screen once the session is known; one
  /// tapped before that waits, and one with nobody signed in is dropped.
  late final TapRouter _taps;

  String? _pendingSharedRouteToken;
  String? _pendingGroupCode;

  /// Between «Αποσύνδεση» and the tokens being gone: a notification tapped
  /// now belongs to the account leaving, and opens nothing.
  bool _signingOut = false;

  @override
  void initState() {
    super.initState();
    _api = Api(
      baseUrl: widget.baseUrl,
      tokens: widget.tokens ?? SecureTokenStore(),
      pushTokens: widget.pushTokens ?? SecurePushTokenStore(),
      client: widget.client,
      onSessionEnded: _onSessionEnded,
    );
    unawaited(TripCache.shared.purge());
    unawaited(_look.load());
    // Asks the phone whether it has Greek; no permission, no prompt.
    unawaited(widget.voice?.start() ?? Future<void>.value());
    _taps = TapRouter(readRequest: _api.requestStatus, open: _openRoute);
    // Registered before the session is read: the callback is what a tap needs,
    // and the tap may have launched the app.
    Push.listen(_taps.handle);
    widget.listenLinks(_handleDeepLink);
    _restoreSession();
  }

  void _handleDeepLink(Uri uri) {
    final code = parseGroupCode(uri);
    if (code != null && !_signingOut) {
      _openGroups(code);
      return;
    }
    final token = parseSharedRouteToken(uri);
    if (token == null || token.isEmpty) return;
    if (_signingOut) return;
    if (_signedIn != true) {
      _pendingSharedRouteToken = token;
      return;
    }
    _openSharedRoute(token);
  }

  void _openSharedRoute(String token) {
    if (_signingOut) return;
    if (_signedIn != true) {
      _pendingSharedRouteToken = token;
      return;
    }
    _pendingSharedRouteToken = null;
    carpoolNavigatorKey.currentState?.push(
      MaterialPageRoute<void>(
        builder: (_) => SharedRouteScreen(api: _api, token: token),
      ),
    );
  }

  /// A group's link fills in the code; joining is still a tap.
  void _openGroups(String code) {
    if (_signedIn != true) {
      _pendingGroupCode = code;
      return;
    }
    _pendingGroupCode = null;
    carpoolNavigatorKey.currentState?.push(
      MaterialPageRoute<void>(
        builder: (_) => GroupsScreen(api: _api, joinCode: code),
      ),
    );
  }

  void _openPendingSharedRoute() {
    final token = _pendingSharedRouteToken;
    if (token != null) _openSharedRoute(token);
    final code = _pendingGroupCode;
    if (code != null) _openGroups(code);
  }

  Future<void> _restoreSession() async {
    ({String access, String refresh})? tokens;
    try {
      tokens = await _api.tokens.read();
    } catch (error) {
      // Keys the keystore can no longer decrypt (a restore, a reset): a
      // spinner on every launch would be the only thing left. Start over.
      debugPrint('the stored session could not be read: $error');
      try {
        await _api.tokens.clear();
      } catch (_) {}
    }
    if (!mounted) return;
    setState(() => _signedIn = tokens != null);
    if (_signedIn == true) {
      _registerPush();
      // A drive the system killed the app during goes on sharing; one the
      // server already closed stops at its first refused position.
      DriveTracker.resume(_api);
      _taps.sessionReady();
      _openPendingSharedRoute();
      _showTour();
    } else {
      _taps.sessionEnded();
    }
  }

  /// The first launch leaves the notification question to the tour. Later ones
  /// ask here, so that somebody who skipped it is still asked.
  Future<void> _registerPush() async {
    if (await _tour.seen()) {
      await Push.allow(_api);
    } else {
      await Push.register(_api);
    }
  }

  /// The first run on this phone, over the home screen. A notification or a
  /// link that opened something comes first; the tour waits for another launch.
  Future<void> _showTour() async {
    if (await _tour.seen()) return;
    final navigator = carpoolNavigatorKey.currentState;
    if (!mounted || _signedIn != true || navigator == null || navigator.canPop()) return;
    await _tour.markSeen();
    late final MaterialPageRoute<void> route;
    route = MaterialPageRoute<void>(
      builder: (_) => TourScreen(
        permissions: widget.tourPermissions ?? PhonePermissions(_api),
        onDone: () {
          if (route.isCurrent) navigator.pop();
        },
      ),
    );
    navigator.push(route);
  }

  /// The server refused the session. The tokens are already gone, so the only
  /// work left is to forget the pushed screens and ask for a number.
  void _onSessionEnded() {
    _pendingSharedRouteToken = null;
    _pendingGroupCode = null;
    unawaited(TripCache.shared.clear());
    // No session, so no position goes anywhere; the service must not run on.
    DriveTracker.stop(_api, null);
    _taps.sessionEnded();
    carpoolNavigatorKey.currentState?.popUntil((route) => route.isFirst);
    if (!mounted) return;
    setState(() => _signedIn = false);
  }

  /// Somebody just signed in, from the phone, OTP or sign-up screen.
  void _onSignedIn() {
    carpoolNavigatorKey.currentState?.popUntil((route) => route.isFirst);
    if (!mounted) return;
    setState(() => _signedIn = true);
    // Not awaited: nothing on any screen waits for a push token, and a launch
    // that cannot get one must still open.
    _registerPush();
    _taps.sessionReady();
    _openPendingSharedRoute();
    // After the frame that puts the home screen under it.
    WidgetsBinding.instance.addPostFrameCallback((_) => _showTour());
  }

  Future<void> _onSignedOut() async {
    _signingOut = true;
    _pendingSharedRouteToken = null;
    _pendingGroupCode = null;
    _taps.sessionEnded();
    final navigator = carpoolNavigatorKey.currentState;
    navigator?.popUntil((route) => route.isFirst);
    // A drive in progress stops sharing the car's position with the person who
    // started it, and says so while the session can still say anything.
    await DriveTracker.stop(_api, null);
    unawaited(TripCache.shared.clear());
    // Takes this phone's push token back with the leaving session, then ends it.
    await _api.signOut();
    // What was drawn for the account that left must not outlive it.
    await Push.cancelLocal();
    _signingOut = false;
    if (!mounted) return;
    setState(() => _signedIn = false);
  }

  /// Opens `'/ask/<id>'`, `'/trip/<id>'`, `'/request/<id>'`, or the home screen for anything else.
  void _openRoute(String route) {
    if (_signingOut || _signedIn != true) return;
    final navigator = carpoolNavigatorKey.currentState;
    if (navigator == null) return;
    final ask = RegExp(r'^/ask/([0-9a-fA-F-]{1,64})$').firstMatch(route);
    if (ask != null) {
      _openAsk(ask.group(1)!);
      return;
    }
    final trip = RegExp(r'^/trip/([0-9a-fA-F-]{1,64})$').firstMatch(route);
    if (trip != null) {
      _openTrip(trip.group(1)!);
      return;
    }
    final request = RegExp(r'^/request/([0-9a-fA-F-]{1,64})$')
        .firstMatch(route);
    if (request != null) {
      _openRequest(request.group(1)!);
      return;
    }
    if (route == '/guest') {
      navigator.push(MaterialPageRoute<void>(builder: (_) => GuestReqScreen(api: _api)));
      return;
    }
    navigator.popUntil((r) => r.isFirst);
  }

  MaterialPageRoute<void> _tripRoute(String id) => MaterialPageRoute<void>(
    builder: (_) => TripScreen(
      api: _api,
      tripId: id,
      mapBuilder: widget.mapBuilder,
      share: widget.shareText,
      onStartDrive: _startDrive,
      onEndDrive: (trip) => DriveTracker.stop(_api, trip.id),
    ),
  );

  void _openTrip(String id) {
    carpoolNavigatorKey.currentState?.push(_tripRoute(id));
  }

  /// A yes lands on the trip it made, in place of the answered ask: Back goes
  /// home, not to a question that is over.
  void _openAsk(String id) {
    late final MaterialPageRoute<void> route;
    route = MaterialPageRoute<void>(
      builder: (_) => AskScreen(
        api: _api,
        askId: id,
        mapBuilder: widget.mapBuilder,
        // This ask's own route, not whatever a notification pushed on top
        // while the yes was on the wire.
        onAccepted: (tripId) {
          final navigator = carpoolNavigatorKey.currentState;
          if (navigator == null || !route.isActive) return;
          if (route.isCurrent) {
            navigator.pushReplacement(_tripRoute(tripId));
          } else {
            navigator.replace(oldRoute: route, newRoute: _tripRoute(tripId));
          }
        },
      ),
    );
    carpoolNavigatorKey.currentState?.push(route);
  }

  void _openRequest(String id) {
    carpoolNavigatorKey.currentState?.push(
      MaterialPageRoute<void>(
        builder: (_) => RequestScreen(api: _api, requestId: id),
      ),
    );
  }

  void _openSearch() {
    carpoolNavigatorKey.currentState?.push(
      MaterialPageRoute<void>(
        builder: (_) => SearchScreen(api: _api, onRequested: _openRequest),
      ),
    );
  }

  void _openPublish([Place? destination]) {
    carpoolNavigatorKey.currentState?.push(
      MaterialPageRoute<void>(
        builder: (_) => PublishScreen(
          api: _api,
          mapBuilder: widget.mapBuilder,
          initialDestination: destination,
          onPublished: (result) {
            final id = result.firstOccurrenceId;
            if (id != null) _openTrip(id);
          },
        ),
      ),
    );
  }

  /// «Φεύγω» is what starts sharing a position, with the screen off.
  /// Reopening the trip of a drive already being shared changes nothing.
  Future<void> _startDrive(TripDetail trip) async {
    if (DriveTracker.isSharing(trip.id)) return;
    await DriveTracker.start(_api, trip.id);
  }

  @override
  Widget build(BuildContext context) {
    final signedIn = _signedIn;
    final app = AppScope(
      api: _api,
      signedIn: signedIn,
      onSignedIn: _onSignedIn,
      onSignedOut: _onSignedOut,
      openRoute: _openRoute,
      child: ValueListenableBuilder<ThemeMode>(
        valueListenable: _look,
        builder: (context, mode, _) => MaterialApp(
        title: 'Carpool',
        theme: carpoolTheme(),
        darkTheme: carpoolDarkTheme(),
        themeMode: mode,
        // Screens with no app bar need the status icons to follow too.
        builder: (context, child) => AnnotatedRegion<SystemUiOverlayStyle>(
          value: Theme.of(context).brightness == Brightness.dark
              ? SystemUiOverlayStyle.light
              : SystemUiOverlayStyle.dark,
          child: child!,
        ),
        navigatorKey: carpoolNavigatorKey,
        navigatorObservers: [carpoolRouteObserver],
        locale: const Locale('el', 'GR'),
        supportedLocales: const [Locale('el', 'GR'), Locale('en', 'US')],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: signedIn == null
            ? const _Starting()
            : signedIn
            ? HomeScreen(
                api: _api,
                mapBuilder: widget.mapBuilder,
                routeObserver: carpoolRouteObserver,
                onOpenTrip: _openTrip,
                onOpenAsk: _openAsk,
                onOpenRequest: _openRequest,
                onSearch: _openSearch,
                onPublish: _openPublish,
                onPublishTo: _openPublish,
                onSignOut: _onSignedOut,
              )
            : WelcomeScreen(api: _api),
        ),
      ),
    );
    final voice = widget.voice;
    return AppearanceScope(
      look: _look,
      child: voice == null ? app : VoiceScope(voice: voice, child: app),
    );
  }
}

/// The moment between opening the app and knowing whether somebody is signed
/// in. Short, and never presented as a question.
class _Starting extends StatelessWidget {
  const _Starting();

  @override
  Widget build(BuildContext context) {
    return const Scaffold(body: Center(child: CircularProgressIndicator()));
  }
}
