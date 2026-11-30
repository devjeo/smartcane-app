import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import '../../models/geo_point.dart';
import '../../models/route_model.dart' show PlaceDetails;
import '../../services/geo_utils.dart' show distanceM;
import '../../services/nav_engine.dart' show spokenDistance;
import '../../theme/app_colors.dart';
import '../routes/place_search_sheet.dart';
import 'geofence_editor_screen.dart' show GeofenceZone;

/// A regular polygon ([sides] corners) around [center], [radiusM] metres from
/// the middle. The map editor stores zones as polygons, so a "round" zone
/// typed in by address is saved as a 16-sided one. Pure, so it can be tested.
List<LatLng> circlePolygon(LatLng center, double radiusM, {int sides = 16}) {
  const metresPerDegLat = 111320.0;
  final dLat = radiusM / metresPerDegLat;
  final cosLat = math.cos(center.latitude * math.pi / 180).abs().clamp(0.01, 1.0);
  final dLng = radiusM / (metresPerDegLat * cosLat);
  return List.generate(sides, (i) {
    final a = 2 * math.pi * i / sides;
    return LatLng(center.latitude + dLat * math.sin(a), center.longitude + dLng * math.cos(a));
  });
}

/// "Safe zone, 16 points, about 180 meters by 180 meters" for lists and
/// screen readers (a zone on the map is only a coloured shape).
String describeZone(GeofenceZone z) {
  final kind = z.type == 'safe' ? 'Safe zone' : 'Danger zone';
  final pts = z.coordinates;
  if (pts.length < 2) return '$kind, ${pts.length} points';
  final lats = pts.map((p) => p.latitude), lngs = pts.map((p) => p.longitude);
  final minLat = lats.reduce(math.min), maxLat = lats.reduce(math.max);
  final minLng = lngs.reduce(math.min), maxLng = lngs.reduce(math.max);
  final midLat = (minLat + maxLat) / 2, midLng = (minLng + maxLng) / 2;
  final h = distanceM(GeoPoint(minLat, midLng), GeoPoint(maxLat, midLng));
  final w = distanceM(GeoPoint(midLat, minLng), GeoPoint(midLat, maxLng));
  return '$kind, ${pts.length} points, about ${spokenDistance(w)} by ${spokenDistance(h)}';
}

/// What the zones page asks the editor to do.
class ZoneAction {
  final String kind; // 'edit' | 'delete' | 'add'
  final String? zoneId;
  final String type; // for 'add': 'safe' | 'danger'
  final LatLng? center;
  final double radiusM;
  final String? address;
  const ZoneAction.edit(String id)
      : kind = 'edit', zoneId = id, type = '', center = null, radiusM = 0, address = null;
  const ZoneAction.delete(String id)
      : kind = 'delete', zoneId = id, type = '', center = null, radiusM = 0, address = null;
  const ZoneAction.add({required this.type, required LatLng this.center, required this.radiusM, this.address})
      : kind = 'add', zoneId = null;
}

/// A full-screen page that does everything the map does for zones, without
/// the map: list the zones (with Edit / Delete) and add a round zone by
/// searching an address and choosing a radius with a slider.
class GeofenceZonesPage extends StatefulWidget {
  final String deviceId;
  final String deviceName;
  final List<GeofenceZone> zones;
  final LatLng center;
  const GeofenceZonesPage({
    super.key,
    required this.deviceId,
    required this.deviceName,
    required this.zones,
    required this.center,
  });

  @override
  State<GeofenceZonesPage> createState() => _GeofenceZonesPageState();
}

class _GeofenceZonesPageState extends State<GeofenceZonesPage> {
  String _type = 'safe';
  PlaceDetails? _place;
  double _radius = 100;

  Future<void> _pick() async {
    final p = await showPlaceSearchSheet(
      context,
      deviceId: widget.deviceId,
      title: 'Where is the zone?',
      bias: GeoPoint(widget.center.latitude, widget.center.longitude),
    );
    if (p != null && mounted) setState(() => _place = p);
  }

  Future<void> _confirmDelete(GeofenceZone z, String label) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Delete this zone?'),
        content: Text(label),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Delete')),
        ],
      ),
    );
    if (ok == true && mounted) Navigator.pop(context, ZoneAction.delete(z.id));
  }

  @override
  Widget build(BuildContext context) {
    final canAdd = _place != null;
    return Scaffold(
      backgroundColor: AppColors.bg,
      appBar: AppBar(
        backgroundColor: AppColors.bg,
        foregroundColor: AppColors.textMain,
        elevation: 0,
        title: Text('${widget.deviceName} zones', style: const TextStyle(fontWeight: FontWeight.bold)),
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Semantics(
            header: true,
            child: const Text('Saved zones',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: AppColors.textMain)),
          ),
          const SizedBox(height: 10),
          if (widget.zones.isEmpty)
            const Text('No zones yet. Add one below, or draw one on the map.',
                style: TextStyle(fontSize: 15, color: AppColors.textSub)),
          for (var i = 0; i < widget.zones.length; i++) _zoneCard(i, widget.zones[i]),
          const SizedBox(height: 24),
          Semantics(
            header: true,
            child: const Text('Add a round zone by address',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: AppColors.textMain)),
          ),
          const SizedBox(height: 10),
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'safe', label: Text('Safe zone'), icon: Icon(Icons.verified_user)),
              ButtonSegment(value: 'danger', label: Text('Danger zone'), icon: Icon(Icons.warning_amber_rounded)),
            ],
            selected: {_type},
            onSelectionChanged: (s) => setState(() => _type = s.first),
          ),
          const SizedBox(height: 12),
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 52, minWidth: double.infinity),
            child: OutlinedButton.icon(
              onPressed: _pick,
              icon: const Icon(Icons.search),
              label: Text(_place == null ? 'Search for an address' : 'Change address',
                  style: const TextStyle(fontSize: 16)),
            ),
          ),
          if (_place != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Semantics(
                liveRegion: true,
                container: true,
                child: Text('Centre: ${_place!.address}',
                    style: const TextStyle(fontSize: 15, color: AppColors.textMain)),
              ),
            ),
          const SizedBox(height: 14),
          Text('Radius: ${_radius.round()} meters',
              style: const TextStyle(fontSize: 15, color: AppColors.textMain)),
          Slider(
            value: _radius,
            min: 20,
            max: 500,
            divisions: 48, // steps of 10 m
            label: '${_radius.round()} m',
            semanticFormatterCallback: (v) => '${v.round()} meters',
            onChanged: (v) => setState(() => _radius = v),
          ),
          const SizedBox(height: 8),
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 56, minWidth: double.infinity),
            child: FilledButton.icon(
              onPressed: canAdd
                  ? () => Navigator.pop(
                        context,
                        ZoneAction.add(
                          type: _type,
                          center: LatLng(_place!.lat, _place!.lng),
                          radiusM: _radius,
                          address: _place!.address,
                        ),
                      )
                  : null,
              icon: const Icon(Icons.add_circle_outline),
              label: const Text('Add zone', style: TextStyle(fontSize: 16)),
            ),
          ),
          if (!canAdd)
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text('Search for an address first.',
                  style: TextStyle(fontSize: 14, color: AppColors.textSub)),
            ),
        ],
      ),
    );
  }

  Widget _zoneCard(int i, GeofenceZone z) {
    final label = '${i + 1}. ${describeZone(z)}';
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: AppColors.textMain)),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: OutlinedButton.icon(
                    onPressed: () => Navigator.pop(context, ZoneAction.edit(z.id)),
                    icon: const Icon(Icons.edit, size: 18),
                    label: Text('Edit zone ${i + 1}', semanticsLabel: 'Edit $label'),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: OutlinedButton.icon(
                    onPressed: () => _confirmDelete(z, label),
                    icon: const Icon(Icons.delete, size: 18, color: AppColors.alert),
                    label: Text('Delete zone ${i + 1}',
                        semanticsLabel: 'Delete $label',
                        style: const TextStyle(color: AppColors.alert)),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
