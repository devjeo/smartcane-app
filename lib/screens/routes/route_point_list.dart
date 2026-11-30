import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../models/geo_point.dart';
import '../../models/route_model.dart' show formatDistance;
import '../../services/geo_utils.dart' show distanceM;
import '../../theme/app_colors.dart';

/// Moves [p] by [meters] towards 'n', 's', 'e' or 'w'. Pure, so it can be
/// unit tested. A "nudge" is the screen-reader alternative to dragging a pin.
GeoPoint nudgePoint(GeoPoint p, String dir, double meters) {
  const metresPerDegLat = 111320.0;
  final dLat = meters / metresPerDegLat;
  final cosLat = math.cos(p.lat * math.pi / 180).abs().clamp(0.01, 1.0);
  final dLng = meters / (metresPerDegLat * cosLat);
  switch (dir) {
    case 'n':
      return GeoPoint(p.lat + dLat, p.lng);
    case 's':
      return GeoPoint(p.lat - dLat, p.lng);
    case 'e':
      return GeoPoint(p.lat, p.lng + dLng);
    case 'w':
      return GeoPoint(p.lat, p.lng - dLng);
  }
  return p;
}

const _dirNames = {'n': 'north', 's': 'south', 'e': 'east', 'w': 'west'};
String nudgeWords(String dir) => _dirNames[dir] ?? dir;

/// The points of a route as a list, so every pin can be reordered, moved a
/// little, or deleted without touching the map. Each row is one spoken item
/// ("Point 2 of 5, 120 meters from point 1") with one options menu.
class RoutePointList extends StatelessWidget {
  final String noun; // "Point", "Pass-through point"
  final List<GeoPoint> points;
  final double nudgeM;
  final bool canNudge;
  final void Function(int index, int delta) onMove;
  final void Function(int index) onDelete;
  final void Function(int index, String dir) onNudge;

  const RoutePointList({
    super.key,
    required this.noun,
    required this.points,
    required this.nudgeM,
    required this.onMove,
    required this.onDelete,
    required this.onNudge,
    this.canNudge = true,
  });

  String _gap(int i) {
    if (i == 0) return points.length == 1 ? 'only point' : 'first point';
    final d = distanceM(points[i - 1], points[i]).round();
    return '${formatDistance(d)} from $noun $i';
  }

  @override
  Widget build(BuildContext context) {
    if (points.isEmpty) return const SizedBox.shrink();
    return Column(
      children: [
        for (var i = 0; i < points.length; i++)
          Semantics(
            container: true,
            label: '$noun ${i + 1} of ${points.length}, ${_gap(i)}',
            excludeSemantics: true,
            child: Container(
              margin: const EdgeInsets.only(bottom: 6),
              padding: const EdgeInsets.only(left: 12),
              decoration: BoxDecoration(
                color: AppColors.bg,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text('${i + 1}. ${_gap(i)}',
                        style: const TextStyle(fontSize: 14, color: AppColors.textMain)),
                  ),
                  PopupMenuButton<String>(
                    tooltip: 'Options for $noun ${i + 1}',
                    constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                    onSelected: (v) {
                      switch (v) {
                        case 'up':
                          onMove(i, -1);
                          break;
                        case 'down':
                          onMove(i, 1);
                          break;
                        case 'delete':
                          onDelete(i);
                          break;
                        default:
                          onNudge(i, v);
                      }
                    },
                    itemBuilder: (_) => [
                      if (i > 0) const PopupMenuItem(value: 'up', child: Text('Move earlier in the route')),
                      if (i < points.length - 1)
                        const PopupMenuItem(value: 'down', child: Text('Move later in the route')),
                      if (canNudge)
                        for (final d in const ['n', 's', 'e', 'w'])
                          PopupMenuItem(
                              value: d, child: Text('Move ${nudgeM.round()} meters ${nudgeWords(d)}')),
                      const PopupMenuItem(value: 'delete', child: Text('Delete this point')),
                    ],
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
