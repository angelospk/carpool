import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

import '../config.dart';
import '../data/api.dart';

/// The package name this build installs under, as Expo needs it to tell the
/// FCM token it is given from the app that will receive it.
const String _appId = 'gr.carpool.app.flutter';

/// The channel a foreground message is shown on.
const String _channelId = 'asks';

/// The platform name our backend stores for push registrations.
@visibleForTesting
String pushPlatformName({required bool isIos}) => isIos ? 'ios' : 'android';

/// Builds the JSON payload expected by Expo's push-token exchange endpoint.
@visibleForTesting
Map<String, Object?> expoPushTokenRequestBody({
  required bool isIos,
  required String deviceId,
  required String deviceToken,
  required String projectId,
  required bool isDebug,
}) => {
  'type': isIos ? 'apns' : 'fcm',
  'deviceId': deviceId,
  'development': isIos ? isDebug : false,
  'appId': _appId,
  'deviceToken': deviceToken,
  'projectId': projectId,
};

/// Telling this phone about a driver who said yes.
///
/// Push is optional at every step: no EAS project, no google-services.json,
/// no permission, no network — each leaves the app working and the next launch
/// trying again.
class Push {
  Push._();

  static bool _ready = false;

  /// One token-refresh listener per process: register runs on every sign-in.
  static bool _refreshListened = false;
  static void Function(Map<String, dynamic> data)? _onTap;

  static const FlutterSecureStorage _storage = FlutterSecureStorage();
  static const String _deviceKey = 'carpool_push_device_id';

  static final FlutterLocalNotificationsPlugin _notifications =
      FlutterLocalNotificationsPlugin();

  static bool get _isIos => !kIsWeb && Platform.isIOS;

  static Future<String?> _readDeviceToken({required bool isIos}) async {
    if (isIos) {
      // APNs tokens can arrive slightly after requestPermission() on iOS.
      for (var attempt = 0; attempt < 3; attempt++) {
        final apns = await FirebaseMessaging.instance.getAPNSToken();
        if (apns != null && apns.isNotEmpty) return apns;
        if (attempt < 2) {
          await Future<void>.delayed(const Duration(milliseconds: 500));
        }
      }
      return null;
    }
    // push.dart: the token this device's FCM registration carries; Expo's
    // endpoint takes exactly that, and `register()` hands out an installation
    // id instead.
    // ignore: deprecated_member_use
    return FirebaseMessaging.instance.getToken();
  }

  /// The system's question, for somebody who just said yes to notifications.
  /// Given, the phone registers at once.
  static Future<bool> allow(Api api) async {
    try {
      final android = _notifications.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      final ios = _notifications.resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin>();
      final yes = await android?.requestNotificationsPermission() ??
          await ios?.requestPermissions(alert: true, badge: true, sound: true) ??
          false;
      if (yes) unawaited(register(api));
      return yes;
    } catch (error) {
      debugPrint('notifications could not be asked for: $error');
      return false;
    }
  }

  /// Takes a token and hands it to the server, when notifications are allowed.
  ///
  /// Called on every launch while signed in, not once at sign-up: a token
  /// changes on reinstall and sometimes on its own, and somebody who denied
  /// notifications and later allowed them never tells the app.
  static Future<void> register(Api api) async {
    if (easProjectId.isEmpty) {
      debugPrint('push is off: this build has no EAS_PROJECT_ID');
      return;
    }
    try {
      await Firebase.initializeApp();
    } catch (error) {
      // No google-services.json, or no Play services: the app installs and
      // runs without notifications rather than dying at launch.
      debugPrint('push is off: Firebase is not configured ($error)');
      return;
    }

    try {
      await _setUpNotifications();

      // Never asks: that is [allow], when the person says yes.
      final settings = await FirebaseMessaging.instance.getNotificationSettings();
      final status = settings.authorizationStatus;
      if (status != AuthorizationStatus.authorized &&
          status != AuthorizationStatus.provisional) {
        debugPrint('push is off: notifications are not allowed');
        return;
      }

      final isIos = _isIos;
      final deviceToken = await _readDeviceToken(isIos: isIos);
      if (deviceToken == null || deviceToken.isEmpty) {
        debugPrint(
          isIos
              ? 'push is off: no APNs token yet'
              : 'push is off: no FCM token yet',
        );
        return;
      }
      await _sendToServer(api, deviceToken, isIos: isIos);

      // A rotation is not a rare event over a phone's life, and the server
      // retires the old token when it notices.
      if (_refreshListened) return;
      _refreshListened = true;
      // ignore: deprecated_member_use
      FirebaseMessaging.instance.onTokenRefresh.listen((fresh) async {
        try {
          // On iOS, onTokenRefresh emits an FCM token; re-read APNs so Expo
          // never receives an FCM token tagged as type='apns'.
          final token = isIos
              ? await FirebaseMessaging.instance.getAPNSToken()
              : fresh;
          if (token == null || token.isEmpty) return;
          await _sendToServer(api, token, isIos: isIos);
        } catch (error) {
          debugPrint('push token refresh could not be sent: $error');
        }
      });
    } catch (error) {
      // Every step here can fail for reasons that have nothing to do with
      // the person: Expo's token endpoint needs the network, and credentials
      // are a build-time concern. The next launch tries again.
      debugPrint('push registration failed: $error');
    }
  }

  /// Receives the `data` of every tapped notification.
  ///
  /// The callback is remembered before Firebase is even asked to exist, so a
  /// tap that launched the app reaches it; it decides when the session allows
  /// acting on it.
  static void listen(void Function(Map<String, dynamic> data) onTap) {
    _onTap = onTap;
  }

  /// Takes down the notifications this app drew itself, for the account that
  /// just signed out. Nothing to do when push never started.
  static Future<void> cancelLocal() async {
    if (!_ready) return;
    try {
      await _notifications.cancelAll();
    } catch (error) {
      debugPrint('local notifications were not cancelled: $error');
    }
  }

  static Future<void> _setUpNotifications() async {
    if (_ready) return;
    _ready = true;
    const android = AndroidInitializationSettings('ic_launcher');
    const darwin = DarwinInitializationSettings(
      requestAlertPermission: false,
      requestBadgePermission: false,
      requestSoundPermission: false,
    );
    await _notifications.initialize(
      settings: const InitializationSettings(android: android, iOS: darwin),
      // A tap on a notification the app drew itself, while it was open.
      onDidReceiveNotificationResponse: (response) {
        final payload = response.payload;
        if (payload == null || payload.isEmpty) return;
        try {
          final decoded = jsonDecode(payload);
          if (decoded is Map) _openRoute(decoded.cast<String, dynamic>());
        } catch (_) {
          // A payload that is not JSON has no ids in it.
        }
      },
    );
    final androidPlugin = _notifications.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    await androidPlugin?.createNotificationChannel(const AndroidNotificationChannel(
      _channelId,
      'Ερωτήσεις οδηγών',
      description: 'Ένας οδηγός ρωτά ή απαντά για τη διαδρομή σου.',
      importance: Importance.high,
    ));
    if (_isIos) {
      // Foreground banners are drawn by _showForeground so tap payload routing
      // stays identical to Android without double banners.
      await FirebaseMessaging.instance.setForegroundNotificationPresentationOptions(
        alert: false,
        badge: true,
        sound: true,
      );
    }

    FirebaseMessaging.onMessage.listen(_showForeground);

    // A tap that brought the app back from the background.
    FirebaseMessaging.onMessageOpenedApp.listen((message) => _openRoute(message.data));

    // A tap that launched the app from nothing. Read once: the library keeps
    // it until it is asked for.
    try {
      final initial = await FirebaseMessaging.instance.getInitialMessage();
      if (initial != null) _openRoute(initial.data);
    } catch (error) {
      debugPrint('the launch notification could not be read: $error');
    }

    // A tap on one the app drew itself while open, after the app was closed:
    // Firebase never saw that tap, so only this plugin can say what it was.
    try {
      final launch = await _notifications.getNotificationAppLaunchDetails();
      final payload = launch?.notificationResponse?.payload;
      if (launch?.didNotificationLaunchApp == true && payload != null && payload.isNotEmpty) {
        final decoded = jsonDecode(payload);
        if (decoded is Map) _openRoute(decoded.cast<String, dynamic>());
      }
    } catch (error) {
      debugPrint('the launch notification could not be read: $error');
    }
  }

  /// Hands a tapped notification's data to whoever [listen]s; reading it is
  /// `TapRouter`'s work.
  static void _openRoute(Map<String, dynamic> data) => _onTap?.call(data);

  static Future<void> _showForeground(RemoteMessage message) async {
    final notification = message.notification;
    if (notification == null) return;
    await _notifications.show(
      id: DateTime.now().millisecondsSinceEpoch.remainder(1 << 31),
      title: notification.title,
      body: notification.body ?? '',
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(
          _channelId,
          'Ερωτήσεις οδηγών',
          importance: Importance.high,
          priority: Priority.high,
        ),
        iOS: DarwinNotificationDetails(
          presentAlert: true,
          presentBadge: true,
          presentSound: true,
        ),
      ),
      payload: jsonEncode(message.data),
    );
  }

  static Future<void> _sendToServer(
    Api api,
    String deviceToken, {
    required bool isIos,
  }) async {
    final deviceId = await _deviceId();
    final response = await http.post(
      Uri.parse('https://exp.host/--/api/v2/push/getExpoPushToken'),
      headers: const {
        'content-type': 'application/json; charset=utf-8',
        'accept': 'application/json',
      },
      body: jsonEncode(
        expoPushTokenRequestBody(
          isIos: isIos,
          deviceId: deviceId,
          deviceToken: deviceToken,
          projectId: easProjectId,
          isDebug: kDebugMode,
        ),
      ),
    );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw http.ClientException(
        'Expo push token: ${response.statusCode} ${response.body}',
        response.request?.url,
      );
    }
    final decoded = jsonDecode(response.body);
    if (decoded is! Map) throw const FormatException('that is not an Expo answer');
    final data = decoded['data'];
    final token = data is Map ? data['expoPushToken'] : null;
    if (token is! String || token.isEmpty) {
      throw const FormatException('no expoPushToken in the answer');
    }
    await api.registerPushToken(token, pushPlatformName(isIos: isIos));
  }

  /// A stable id for this installation, so Expo does not mint a new token on
  /// every launch.
  static Future<String> _deviceId() async {
    final stored = await _storage.read(key: _deviceKey);
    if (stored != null && stored.isNotEmpty) return stored;
    final random = Random.secure();
    final buffer = StringBuffer();
    for (var i = 0; i < 16; i++) {
      buffer.write(random.nextInt(256).toRadixString(16).padLeft(2, '0'));
    }
    final id = buffer.toString();
    await _storage.write(key: _deviceKey, value: id);
    return id;
  }
}
