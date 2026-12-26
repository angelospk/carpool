import 'package:flutter/material.dart';

import '../../data/models.dart';
import 'tokens.dart';
import 'widgets.dart';

/// A place to fill in: «Από», «Προς».
class PlaceField extends StatelessWidget {
  const PlaceField({
    super.key,
    required this.icon,
    required this.label,
    required this.place,
    required this.onTap,
    this.endPadding = 14,
  });

  /// Room on the right for a button laid over the field.
  final double endPadding;

  final String icon;
  final String label;
  final Place? place;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final r = Road.of(context);
    final p = place;
    return Semantics(
      button: true,
      child: Material(
        color: r.fill,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(14),
          child: Padding(
            padding: EdgeInsets.fromLTRB(14, 8, endPadding, 8),
            child: Row(
              children: [
                RoadIcon(icon, color: r.text2),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(label,
                          style: TextStyle(color: r.text2, fontSize: 14)),
                      Text(
                        p == null
                            ? 'Γράψε μια πόλη ή χωριό'
                            : p.area.isEmpty
                                ? p.name
                                : '${p.name} · ${p.area}',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w600,
                          color: p == null ? r.text2 : r.ink,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
