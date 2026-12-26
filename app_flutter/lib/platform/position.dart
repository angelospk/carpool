import 'package:geolocator/geolocator.dart';

/// Where the phone is, only if it may already say so. Never asks.
Future<({double lat, double lon})?> knownPosition() async {
  try {
    final permission = await Geolocator.checkPermission();
    if (permission != LocationPermission.always &&
        permission != LocationPermission.whileInUse) {
      return null;
    }
    final at = await Geolocator.getLastKnownPosition() ??
        await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.low,
            timeLimit: Duration(seconds: 5),
          ),
        );
    return (lat: at.latitude, lon: at.longitude);
  } catch (_) {
    return null;
  }
}
