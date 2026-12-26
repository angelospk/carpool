import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/geo.dart';
import '../../data/api.dart';
import '../../data/models.dart';
import '../../data/trip_api.dart';
import '../messages.dart';
import '../road/widgets.dart';
import 'common.dart';

/// A photo from the phone as JPEG, or null when the person gave up.
typedef PhotoPicker = Future<Uint8List?> Function();

Future<Uint8List?> pickPhoto() async {
  final file = await ImagePicker().pickImage(
    source: ImageSource.gallery,
    maxWidth: 1600,
    imageQuality: 85,
  );
  return file?.readAsBytes();
}

/// «Φωτογραφία του σημείου», shown only where the server knows the point.
class PointPhoto extends StatefulWidget {
  const PointPhoto({
    super.key,
    required this.api,
    required this.point,
    this.picker = pickPhoto,
  });

  final Api api;
  final LatLon point;
  final PhotoPicker picker;

  @override
  State<PointPhoto> createState() => _PointPhotoState();
}

class _PointPhotoState extends State<PointPhoto> {
  MeetingSpot? _spot;
  Uint8List? _photo;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final spots = await widget.api.meetingSpotsNear(
        lon: widget.point.lon,
        lat: widget.point.lat,
      );
      final spot = spots
          .where(
            (s) =>
                s.id != null &&
                metersBetween(LatLon(s.lat, s.lon), widget.point) <= 30,
          )
          .firstOrNull;
      final url = spot?.photoUrl;
      // Not Image.network: the photo needs the session.
      final photo = url == null ? null : await widget.api.bytes(url);
      if (mounted) {
        setState(() {
          _spot = spot;
          _photo = photo;
        });
      }
    } catch (_) {
      // The point is still there without its photo.
    }
  }

  Future<void> _add(String id) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final bytes = await widget.picker();
      if (bytes != null) {
        await widget.api.putPointPhoto(id, bytes);
        await _load();
      }
    } catch (e) {
      if (mounted) say(context, failureText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final spot = _spot;
    if (spot == null) return const SizedBox.shrink();
    final photo = _photo;
    if (photo == null) {
      return RoadRow(
        icon: 'Camera',
        title: 'Φωτογραφία του σημείου',
        sub: 'Δεν υπάρχει ακόμα, βάλε την πρώτη',
        onTap: () => _add(spot.id!),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: Image.memory(
          photo,
          height: 140,
          fit: BoxFit.cover,
          semanticLabel: 'Φωτογραφία του σημείου',
          errorBuilder: (_, _, _) => const SizedBox.shrink(),
        ),
      ),
    );
  }
}
